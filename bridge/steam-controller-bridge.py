#!/usr/bin/env python3
"""Steam Controller bridge for Settings (Fluent).

Reads Valve Steam Controllers through SDL3 (which supports the 2026 controller and its
wireless puck without Steam) and mirrors each one as a standard virtual Xbox 360 gamepad
via /dev/uinput, so every game sees a normal controller: Lutris/Proton, native, emulators.

While the Steam client is running it steps aside completely (closes the controller and
removes the virtual pads), so Steam Input keeps working there without double input.

No dependencies beyond Python's standard library and libSDL3.
Status is written to $XDG_RUNTIME_DIR/kde-win11-settings/controller-bridge.json.
"""
import ctypes, errno, fcntl, json, os, signal, struct, sys, time

# ---------------------------------------------------------------- uinput ----
EV_SYN, EV_KEY, EV_ABS = 0x00, 0x01, 0x03
SYN_REPORT = 0
BTN_A, BTN_B, BTN_X, BTN_Y = 0x130, 0x131, 0x133, 0x134
BTN_TL, BTN_TR, BTN_SELECT, BTN_START, BTN_MODE, BTN_THUMBL, BTN_THUMBR = 0x136, 0x137, 0x13a, 0x13b, 0x13c, 0x13d, 0x13e
ABS_X, ABS_Y, ABS_Z, ABS_RX, ABS_RY, ABS_RZ, ABS_HAT0X, ABS_HAT0Y = 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x10, 0x11

UI_DEV_CREATE, UI_DEV_DESTROY = 0x5501, 0x5502
UI_DEV_SETUP = 0x405C5503      # _IOW('U', 3, struct uinput_setup)      (92 bytes)
UI_ABS_SETUP = 0x401C5504      # _IOW('U', 4, struct uinput_abs_setup)  (28 bytes)
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT = 0x40045564, 0x40045565, 0x40045567
UI_SET_PHYS = 0x4008556C       # _IOW('U', 108, char *)
BUS_USB = 0x03
PHYS = b"kde-win11-settings/steam-controller-bridge"

# ------------------------------------------------------- force feedback ----
# Games upload a rumble "effect" to the virtual pad and then play it. The kernel hands each
# upload/erase to us as an EV_UINPUT request we must answer; plays arrive as EV_FF events.
EV_FF, EV_UINPUT = 0x15, 0x0101
FF_RUMBLE, FF_GAIN = 0x50, 0x60
UI_FF_UPLOAD, UI_FF_ERASE = 1, 2
UI_SET_FFBIT = 0x4004556B          # _IOW('U', 107, int)
UI_BEGIN_FF_UPLOAD = 0xC06855C8    # _IOWR('U', 200, struct uinput_ff_upload)  (104 bytes)
UI_END_FF_UPLOAD = 0x406855C9      # _IOW('U', 201, struct uinput_ff_upload)
UI_BEGIN_FF_ERASE = 0xC00C55CA     # _IOWR('U', 202, struct uinput_ff_erase)   (12 bytes)
UI_END_FF_ERASE = 0x400C55CB       # _IOW('U', 203, struct uinput_ff_erase)
FF_EFFECTS_MAX = 16
EINVAL = 22


class FFRumble(ctypes.Structure):
    _fields_ = [("strong", ctypes.c_uint16), ("weak", ctypes.c_uint16)]


class FFPeriodic(ctypes.Structure):   # only here so the union gets its real (largest) size
    _fields_ = [("waveform", ctypes.c_uint16), ("period", ctypes.c_uint16), ("magnitude", ctypes.c_int16),
                ("offset", ctypes.c_int16), ("phase", ctypes.c_uint16), ("envelope", ctypes.c_uint16 * 4),
                ("custom_len", ctypes.c_uint32), ("custom_data", ctypes.c_void_p)]


class FFUnion(ctypes.Union):
    _fields_ = [("rumble", FFRumble), ("periodic", FFPeriodic)]


class FFEffect(ctypes.Structure):     # struct ff_effect (48 bytes on 64-bit)
    _fields_ = [("type", ctypes.c_uint16), ("id", ctypes.c_int16), ("direction", ctypes.c_uint16),
                ("trigger", ctypes.c_uint16 * 2), ("length", ctypes.c_uint16), ("delay", ctypes.c_uint16),
                ("u", FFUnion)]


class FFUpload(ctypes.Structure):     # struct uinput_ff_upload
    _fields_ = [("request_id", ctypes.c_uint32), ("retval", ctypes.c_int32), ("effect", FFEffect), ("old", FFEffect)]


class FFErase(ctypes.Structure):      # struct uinput_ff_erase
    _fields_ = [("request_id", ctypes.c_uint32), ("retval", ctypes.c_int32), ("effect_id", ctypes.c_uint32)]


assert ctypes.sizeof(FFEffect) == 48 and ctypes.sizeof(FFUpload) == 104 and ctypes.sizeof(FFErase) == 12

KEYS = [BTN_A, BTN_B, BTN_X, BTN_Y, BTN_TL, BTN_TR, BTN_SELECT, BTN_START, BTN_MODE, BTN_THUMBL, BTN_THUMBR]
# code, min, max, fuzz, flat (same ranges the xpad driver reports for a real Xbox 360 pad)
ABSES = [(ABS_X, -32768, 32767, 16, 128), (ABS_Y, -32768, 32767, 16, 128),
         (ABS_RX, -32768, 32767, 16, 128), (ABS_RY, -32768, 32767, 16, 128),
         (ABS_Z, 0, 255, 0, 0), (ABS_RZ, 0, 255, 0, 0),
         (ABS_HAT0X, -1, 1, 0, 0), (ABS_HAT0Y, -1, 1, 0, 0)]


class VirtualPad:
    """A uinput device that looks like a wired Xbox 360 controller."""
    def __init__(self):
        # read+write: force-feedback requests come back on the same fd
        self.fd = os.open("/dev/uinput", os.O_RDWR | os.O_NONBLOCK)
        try:
            self._setup()
        except OSError:
            os.close(self.fd)
            raise
        self.state = {}
        self.effects = {}        # effect id → (strong, weak, length_ms)
        self.playing = None      # effect id currently playing
        self.playing_until = None  # when a finite effect ends by itself
        self.gain = 0xFFFF

    def _setup(self):
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_KEY)
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_ABS)
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_FF)
        fcntl.ioctl(self.fd, UI_SET_FFBIT, FF_RUMBLE)
        fcntl.ioctl(self.fd, UI_SET_FFBIT, FF_GAIN)
        for k in KEYS:
            fcntl.ioctl(self.fd, UI_SET_KEYBIT, k)
        for code, lo, hi, fuzz, flat in ABSES:
            fcntl.ioctl(self.fd, UI_SET_ABSBIT, code)
            fcntl.ioctl(self.fd, UI_ABS_SETUP, struct.pack("H2x6i", code, 0, lo, hi, fuzz, flat, 0))
        fcntl.ioctl(self.fd, UI_SET_PHYS, PHYS + b"\0")
        # Microsoft X-Box 360 pad: the identity every game and Wine/Proton maps correctly
        setup = struct.pack("4H80sI", BUS_USB, 0x045E, 0x028E, 0x0110, b"Microsoft X-Box 360 pad", FF_EFFECTS_MAX)
        fcntl.ioctl(self.fd, UI_DEV_SETUP, setup)
        fcntl.ioctl(self.fd, UI_DEV_CREATE)

    def poll_ff(self):
        """Answer pending effect uploads/erases; return the rumble to apply now:
        None (no change) or (strong, weak, length_ms) — (0, 0, 0) stops."""
        if self.playing_until is not None and time.monotonic() > self.playing_until:
            self.playing, self.playing_until = None, None
        try:
            data = os.read(self.fd, 24 * 64)
        except BlockingIOError:
            return None
        result = None
        for off in range(0, len(data) - 23, 24):
            _, _, etype, code, value = struct.unpack_from("llHHi", data, off)
            if etype == EV_UINPUT and code == UI_FF_UPLOAD:
                req = FFUpload(request_id=value)
                fcntl.ioctl(self.fd, UI_BEGIN_FF_UPLOAD, req)
                e = req.effect
                if e.type == FF_RUMBLE:
                    self.effects[e.id] = (e.u.rumble.strong, e.u.rumble.weak, e.length)
                    req.retval = 0
                    if self.playing == e.id:          # games update a running effect in place
                        result = self.scaled(e.id)
                else:
                    req.retval = -EINVAL               # an Xbox 360 pad only rumbles
                fcntl.ioctl(self.fd, UI_END_FF_UPLOAD, req)
            elif etype == EV_UINPUT and code == UI_FF_ERASE:
                req = FFErase(request_id=value)
                fcntl.ioctl(self.fd, UI_BEGIN_FF_ERASE, req)
                self.effects.pop(req.effect_id, None)
                if self.playing == req.effect_id:
                    self.playing, result = None, (0, 0, 0)
                req.retval = 0
                fcntl.ioctl(self.fd, UI_END_FF_ERASE, req)
            elif etype == EV_FF and code == FF_GAIN:
                self.gain = max(0, min(0xFFFF, value))
                if self.playing is not None:
                    result = self.scaled(self.playing)
            elif etype == EV_FF and code in self.effects:
                if value > 0:
                    self.playing, result = code, self.scaled(code)
                    length = self.effects[code][2]
                    self.playing_until = time.monotonic() + length / 1000 if length else None
                elif self.playing == code:
                    self.playing, result = None, (0, 0, 0)
        return result

    def scaled(self, eid):
        strong, weak, length = self.effects[eid]
        return (strong * self.gain // 0xFFFF, weak * self.gain // 0xFFFF, length)

    def emit(self, changes):
        """changes: list of (type, code, value); only values that changed are written."""
        out = b""
        for t, c, v in changes:
            if self.state.get((t, c)) == v:
                continue
            self.state[(t, c)] = v
            out += struct.pack("llHHi", 0, 0, t, c, v)
        if out:
            os.write(self.fd, out + struct.pack("llHHi", 0, 0, EV_SYN, SYN_REPORT, 0))

    def close(self):
        try:
            fcntl.ioctl(self.fd, UI_DEV_DESTROY)
        finally:
            os.close(self.fd)


# ----------------------------------------------------------------- mouse ----
EV_REL = 0x02
REL_X, REL_Y, REL_HWHEEL, REL_WHEEL = 0x00, 0x01, 0x06, 0x08
REL_WHEEL_HI_RES, REL_HWHEEL_HI_RES = 0x0B, 0x0C
BTN_LEFT, BTN_RIGHT, BTN_MIDDLE = 0x110, 0x111, 0x112


class VirtualMouse:
    """Mouse for trackpad cursor/scrolling and gyro aiming. Keeps sub-pixel remainders."""
    def __init__(self):
        self.fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        try:
            self._setup()
        except OSError:
            os.close(self.fd)
            raise
        self.rest = [0.0, 0.0, 0.0, 0.0]   # x, y, wheel(hi-res), hwheel(hi-res)
        self.notch = [0.0, 0.0]            # hi-res units not yet sent as whole notches
        self.buttons = set()

    def _setup(self):
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_KEY)
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_REL)
        for k in (BTN_LEFT, BTN_RIGHT, BTN_MIDDLE):
            fcntl.ioctl(self.fd, UI_SET_KEYBIT, k)
        for r in (REL_X, REL_Y, REL_WHEEL, REL_HWHEEL, REL_WHEEL_HI_RES, REL_HWHEEL_HI_RES):
            fcntl.ioctl(self.fd, 0x40045566, r)          # UI_SET_RELBIT
        fcntl.ioctl(self.fd, UI_SET_PHYS, PHYS + b"/mouse\0")
        fcntl.ioctl(self.fd, UI_DEV_SETUP, struct.pack("4H80sI", BUS_USB, 0x28DE, 0x1304, 1, b"Steam Controller Mouse (Settings bridge)", 0))
        fcntl.ioctl(self.fd, UI_DEV_CREATE)

    def move(self, dx, dy, wheel, hwheel, buttons):
        r = self.rest
        r[0] += dx; r[1] += dy; r[2] += wheel; r[3] += hwheel
        ix, iy, iw, ih = int(r[0]), int(r[1]), int(r[2]), int(r[3])
        r[0] -= ix; r[1] -= iy; r[2] -= iw; r[3] -= ih
        out = b""
        ev = lambda t, c, v: struct.pack("llHHi", 0, 0, t, c, v)
        if ix: out += ev(EV_REL, REL_X, ix)
        if iy: out += ev(EV_REL, REL_Y, iy)
        for i, (hi, lo, val) in enumerate(((REL_WHEEL_HI_RES, REL_WHEEL, iw), (REL_HWHEEL_HI_RES, REL_HWHEEL, ih))):
            if val:
                out += ev(EV_REL, hi, val)
                self.notch[i] += val
                whole = int(self.notch[i] / 120)
                if whole:
                    out += ev(EV_REL, lo, whole)
                    self.notch[i] -= whole * 120
        for b in (BTN_LEFT, BTN_RIGHT, BTN_MIDDLE):
            down = b in buttons
            if down != (b in self.buttons):
                out += ev(EV_KEY, b, int(down))
        self.buttons = set(buttons)
        if out:
            os.write(self.fd, out + ev(EV_SYN, SYN_REPORT, 0))

    def close(self):
        try:
            fcntl.ioctl(self.fd, UI_DEV_DESTROY)
        finally:
            os.close(self.fd)


# ---------------------------------------------------------------- config ----
# Written by Gaming → Controllers; re-read whenever it changes.
CONFIG = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "kde-win11-settings", "controller.json")
DEFAULTS = {
    "rightPad": "mouse",        # mouse | camera | scroll | off
    "leftPad": "scroll",        # scroll | dpad | mouse | off
    "padSpeed": 1.0,
    "padHaptics": "medium",     # off | light | medium | strong — Steam-style ticks on the trackpads
    "gyro": "off",              # off | camera | mouse
    "gyroWhen": "always",       # always | rightPadTouch | L4 | L5 | R4 | R5
    "gyroSpeed": 1.0,
    "gyroInvertY": False,
    "paddles": {"L4": "", "L5": "", "R4": "", "R5": ""},   # "" or an Xbox button name
}


CHOICES = {"rightPad": ("mouse", "camera", "scroll", "off"), "leftPad": ("scroll", "dpad", "mouse", "off"),
           "padHaptics": ("off", "light", "medium", "strong"), "gyro": ("off", "camera", "mouse"),
           "gyroWhen": ("always", "rightPadTouch", "L4", "L5", "R4", "R5")}
RANGES = {"padSpeed": (0.1, 5.0), "gyroSpeed": (0.1, 8.0)}


def load_config():
    """Defaults, overlaid with whatever valid values controller.json has. Anything malformed
    is ignored key by key, so a bad file can never crash the bridge."""
    cfg = json.loads(json.dumps(DEFAULTS))
    try:
        with open(CONFIG) as f:
            user = json.load(f)
    except (OSError, ValueError):
        return cfg
    if not isinstance(user, dict):
        return cfg
    for k, v in user.items():
        if k in CHOICES:
            if v in CHOICES[k]:
                cfg[k] = v
        elif k in RANGES:
            if isinstance(v, (int, float)) and not isinstance(v, bool):
                lo, hi = RANGES[k]
                cfg[k] = min(hi, max(lo, float(v)))
        elif k == "gyroInvertY":
            cfg[k] = bool(v)
        elif k == "paddles" and isinstance(v, dict):
            for name, target in v.items():
                if name in cfg["paddles"] and (target == "" or target in TARGETS):
                    cfg["paddles"][name] = target
    return cfg


# ------------------------------------------------------------------- SDL ----
SDL_INIT_GAMEPAD = 0x2000
SDL_EVENT_GAMEPAD_ADDED, SDL_EVENT_GAMEPAD_REMOVED = 0x653, 0x654
SDL_SENSOR_GYRO = 2
VALVE = 0x28DE
# SDL_GamepadButton → evdev key (Xbox 360 layout); d-pad becomes the hat axes
BUTTONS = {0: BTN_A, 1: BTN_B, 2: BTN_X, 3: BTN_Y, 4: BTN_SELECT, 5: BTN_MODE, 6: BTN_START,
           7: BTN_THUMBL, 8: BTN_THUMBR, 9: BTN_TL, 10: BTN_TR}
DPAD_UP, DPAD_DOWN, DPAD_LEFT, DPAD_RIGHT = 11, 12, 13, 14
# Measured on the 2026 Steam Controller: touchpad 0 = left, 1 = right; left pad click is
# SDL's TOUCHPAD button, right pad click is MISC2; back buttons are the four paddles.
LEFT_PAD_CLICK, RIGHT_PAD_CLICK = 20, 21
PADDLES = {"R4": 16, "L4": 17, "R5": 18, "L5": 19}
LEFTX, LEFTY, RIGHTX, RIGHTY, LTRIG, RTRIG = range(6)
# Built-in haptic effects of the 2026 controller ("Triton"): HID output report 0x82 =
# side (1 left, 2 right, 3 both), effect (1 tick, 2 click), gain in dB. Layout from SDL's
# SDL_hidapi_steam_triton.c / controller_structs.h. Newer SDL can send these itself via
# SDL_SendGamepadEffect; SDL 3.4.20 can't yet, so we write the report to the hidraw node.
ID_OUT_REPORT_HAPTIC_COMMAND = 0x82
HAPTIC_SIDE_LEFT, HAPTIC_SIDE_RIGHT = 1, 2
HAPTIC_TICK, HAPTIC_CLICK = 1, 2
# what a back button can be assigned to
TARGETS = {"A": BTN_A, "B": BTN_B, "X": BTN_X, "Y": BTN_Y, "LB": BTN_TL, "RB": BTN_TR,
           "L3": BTN_THUMBL, "R3": BTN_THUMBR, "View": BTN_SELECT, "Menu": BTN_START,
           "Up": "up", "Down": "down", "Left": "left", "Right": "right"}

sdl = ctypes.CDLL("libSDL3.so.0")
sdl.SDL_SetHint.argtypes = [ctypes.c_char_p, ctypes.c_char_p]; sdl.SDL_SetHint.restype = ctypes.c_bool
sdl.SDL_Init.argtypes = [ctypes.c_uint32]; sdl.SDL_Init.restype = ctypes.c_bool
sdl.SDL_Quit.argtypes = []
sdl.SDL_GetError.restype = ctypes.c_char_p
sdl.SDL_GetGamepads.argtypes = [ctypes.POINTER(ctypes.c_int)]; sdl.SDL_GetGamepads.restype = ctypes.POINTER(ctypes.c_uint32)
sdl.SDL_free.argtypes = [ctypes.c_void_p]
sdl.SDL_GetGamepadVendorForID.argtypes = [ctypes.c_uint32]; sdl.SDL_GetGamepadVendorForID.restype = ctypes.c_uint16
sdl.SDL_GetGamepadNameForID.argtypes = [ctypes.c_uint32]; sdl.SDL_GetGamepadNameForID.restype = ctypes.c_char_p
sdl.SDL_GetGamepadPathForID.argtypes = [ctypes.c_uint32]; sdl.SDL_GetGamepadPathForID.restype = ctypes.c_char_p
sdl.SDL_OpenGamepad.argtypes = [ctypes.c_uint32]; sdl.SDL_OpenGamepad.restype = ctypes.c_void_p
sdl.SDL_CloseGamepad.argtypes = [ctypes.c_void_p]
sdl.SDL_GetGamepadButton.argtypes = [ctypes.c_void_p, ctypes.c_int]; sdl.SDL_GetGamepadButton.restype = ctypes.c_bool
sdl.SDL_GetGamepadAxis.argtypes = [ctypes.c_void_p, ctypes.c_int]; sdl.SDL_GetGamepadAxis.restype = ctypes.c_int16
sdl.SDL_WaitEventTimeout.argtypes = [ctypes.c_void_p, ctypes.c_int32]; sdl.SDL_WaitEventTimeout.restype = ctypes.c_bool
sdl.SDL_PollEvent.argtypes = [ctypes.c_void_p]; sdl.SDL_PollEvent.restype = ctypes.c_bool
sdl.SDL_RumbleGamepad.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_uint16, ctypes.c_uint32]
sdl.SDL_RumbleGamepad.restype = ctypes.c_bool
sdl.SDL_GetGamepadTouchpadFinger.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_bool),
                                             ctypes.POINTER(ctypes.c_float), ctypes.POINTER(ctypes.c_float), ctypes.POINTER(ctypes.c_float)]
sdl.SDL_GetGamepadTouchpadFinger.restype = ctypes.c_bool
sdl.SDL_GamepadHasSensor.argtypes = [ctypes.c_void_p, ctypes.c_int]; sdl.SDL_GamepadHasSensor.restype = ctypes.c_bool
sdl.SDL_SetGamepadSensorEnabled.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_bool]; sdl.SDL_SetGamepadSensorEnabled.restype = ctypes.c_bool
sdl.SDL_GetGamepadSensorData.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_float), ctypes.c_int]
sdl.SDL_GetGamepadSensorData.restype = ctypes.c_bool
RUMBLE_FOREVER_MS = 10_000   # FF length 0 = "until stopped": re-issued before SDL's timer runs out
FRAME = 1 / 250   # update the virtual pad at most 250×/s: plenty for games, cheap on CPU


def log(*a):
    print(*a, flush=True)


def steam_running():
    for pid in os.listdir("/proc"):
        if pid.isdigit():
            try:
                with open(f"/proc/{pid}/comm") as f:
                    if f.read().strip() == "steam":
                        return True
            except OSError:
                pass
    return False


STATUS_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "kde-win11-settings")
STATUS = os.path.join(STATUS_DIR, "controller-bridge.json")
# While the settings page's live test is open it creates TEST_FLAG; we then publish the
# current input state to LIVE (at most 15 times a second).
TEST_FLAG = os.path.join(STATUS_DIR, "controller-test")
LIVE = os.path.join(STATUS_DIR, "controller-live.json")
NAMES = {BTN_A: "A", BTN_B: "B", BTN_X: "X", BTN_Y: "Y", BTN_TL: "LB", BTN_TR: "RB", BTN_SELECT: "View",
         BTN_START: "Menu", BTN_MODE: "Steam", BTN_THUMBL: "L3", BTN_THUMBR: "R3"}


def uinput_problem():
    """'' when virtual devices can be made; else why not. After a kernel update without a
    restart the running kernel's modules are gone, so uinput can't be loaded."""
    try:
        os.close(os.open("/dev/uinput", os.O_RDWR | os.O_NONBLOCK))
        return ""
    except OSError as e:
        if e.errno in (errno.EACCES, errno.EPERM):
            return "no-access"
        if e.errno == errno.ENODEV and not os.path.isdir("/usr/lib/modules/" + os.uname().release):
            return "needs-reboot"
        return "no-uinput"


def write_status(state, pads):
    try:
        os.makedirs(STATUS_DIR, exist_ok=True)
        tmp = STATUS + ".tmp"
        with open(tmp, "w") as f:
            json.dump({"state": state, "controllers": pads, "pid": os.getpid(), "time": time.time()}, f)
        os.replace(tmp, STATUS)
    except OSError as e:
        log("can't write status:", e)   # only the settings page reads it


def clamp(v, lo=-1.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


class Mapper:
    """Turns trackpads, gyro and back buttons into things an Xbox pad + mouse can express."""
    PAD_PIXELS = 1400      # cursor pixels per full trackpad width at speed 1.0
    SCROLL_UNITS = 2400    # hi-res wheel units (120 = one notch) per full trackpad height
    GYRO_PIXELS = 900      # cursor pixels per radian of rotation at speed 1.0
    GYRO_DEADZONE = 0.012  # rad/s: hides sensor noise when holding still
    # Trackpad haptics like Steam's: the controller's own built-in TICK effect every
    # TICK_DISTANCE of finger travel (fraction of the pad width) and its CLICK effect on press,
    # played on the side being touched. Strength is the effect gain in dB (0 = full).
    TICK_DISTANCE = 0.055
    HAPTIC_GAIN_DB = {"light": -18, "medium": -12, "strong": -6}
    CLICK_BOOST_DB = 4

    def __init__(self):
        self.prev = [None, None]           # last (x, y) per touchpad while touched
        self.cam = [0.0, 0.0]              # right-stick deflection from the right trackpad
        self.gyro_raw = [0.0, 0.0, 0.0]
        self.gyro_on = False
        self.touch = [(False, 0.0, 0.0), (False, 0.0, 0.0)]
        self.fd = ctypes.c_bool(); self.fx = ctypes.c_float(); self.fy = ctypes.c_float(); self.fp = ctypes.c_float()
        self.gbuf = (ctypes.c_float * 3)()
        self.travel = [0.0, 0.0]           # finger travel since the last haptic tick, per pad
        self.was_clicked = [False, False]

    def finger(self, gp, pad):
        sdl.SDL_GetGamepadTouchpadFinger(gp, pad, 0, ctypes.byref(self.fd), ctypes.byref(self.fx), ctypes.byref(self.fy), ctypes.byref(self.fp))
        return bool(self.fd.value), self.fx.value, self.fy.value

    def delta(self, pad, down, x, y):
        prev = self.prev[pad]
        self.prev[pad] = (x, y) if down else None
        if not down or prev is None:
            return 0.0, 0.0
        dx, dy = x - prev[0], y - prev[1]
        if abs(dx) > 0.3 or abs(dy) > 0.3:     # finger lifted and landed elsewhere in one frame
            return 0.0, 0.0
        return dx, dy

    def step(self, gp, cfg, dt):
        """Returns (keys pressed, hat override (x, y) or None, right-stick add (x, y),
        mouse (dx, dy, wheel, hwheel, buttons))."""
        b = lambda i: sdl.SDL_GetGamepadButton(gp, i)
        keys, hat = set(), [0, 0]
        mdx = mdy = wheel = hwheel = 0.0
        mbtn = set()
        cam_target = [0.0, 0.0]
        speed = float(cfg.get("padSpeed", 1.0))
        gain = self.HAPTIC_GAIN_DB.get(cfg.get("padHaptics", "medium"))
        haptic = []                        # (side, effect, gain dB) to play this frame

        for pad, mode, click in ((1, cfg["rightPad"], RIGHT_PAD_CLICK), (0, cfg["leftPad"], LEFT_PAD_CLICK)):
            down, x, y = self.finger(gp, pad)
            self.touch[pad] = (down, x, y)
            dx, dy = self.delta(pad, down, x, y)
            clicked = b(click)
            if gain is not None and mode != "off":
                side = HAPTIC_SIDE_LEFT if pad == 0 else HAPTIC_SIDE_RIGHT
                self.travel[pad] = self.travel[pad] + (dx * dx + dy * dy) ** 0.5 if down else 0.0
                if clicked and not self.was_clicked[pad]:
                    haptic.append((side, HAPTIC_CLICK, min(0, gain + self.CLICK_BOOST_DB)))
                    self.travel[pad] = 0.0
                elif self.travel[pad] >= self.TICK_DISTANCE:
                    self.travel[pad] = 0.0
                    haptic.append((side, HAPTIC_TICK, gain))
            self.was_clicked[pad] = clicked
            if mode == "mouse":
                mdx += dx * self.PAD_PIXELS * speed; mdy += dy * self.PAD_PIXELS * speed
                if clicked:
                    mbtn.add(BTN_LEFT if pad == 1 else BTN_RIGHT)
            elif mode == "scroll":
                wheel += -dy * self.SCROLL_UNITS * speed; hwheel += dx * self.SCROLL_UNITS * speed
                if clicked:
                    mbtn.add(BTN_MIDDLE)
            elif mode == "camera" and dt > 0:
                # "joystick mouse": swipe speed becomes stick deflection
                cam_target = [clamp(cam_target[0] + dx / dt * 0.8 * speed), clamp(cam_target[1] + dy / dt * 0.8 * speed)]
                if clicked:
                    keys.add(BTN_THUMBR if pad == 1 else BTN_THUMBL)
            elif mode == "dpad" and clicked and down:
                cx, cy = x - 0.5, y - 0.5
                if abs(cx) > 0.15 and abs(cx) >= abs(cy) * 0.5:
                    hat[0] = 1 if cx > 0 else -1
                if abs(cy) > 0.15 and abs(cy) >= abs(cx) * 0.5:
                    hat[1] = 1 if cy > 0 else -1

        # smooth the trackpad camera so it doesn't stutter between reports, and let go quickly
        for i in (0, 1):
            self.cam[i] = self.cam[i] * 0.55 + cam_target[i] * 0.45
            if abs(self.cam[i]) < 0.01:
                self.cam[i] = 0.0
        stick = list(self.cam)

        # back buttons
        held = {name for name, idx in PADDLES.items() if b(idx)}
        for name in held:
            t = TARGETS.get(cfg["paddles"].get(name, ""))
            if t == "up": hat[1] = -1
            elif t == "down": hat[1] = 1
            elif t == "left": hat[0] = -1
            elif t == "right": hat[0] = 1
            elif t:
                keys.add(t)

        # gyro
        gmode, when = cfg["gyro"], cfg["gyroWhen"]
        self.gyro_on = gmode != "off" and (when == "always" or (when == "rightPadTouch" and self.touch[1][0]) or when in held)
        # read whenever the sensor is on (gyro mapping, or the settings page's live test)
        if sdl.SDL_GetGamepadSensorData(gp, SDL_SENSOR_GYRO, self.gbuf, 3):
            self.gyro_raw = list(self.gbuf)
        if self.gyro_on and dt > 0:
            pitch, yaw = self.gyro_raw[0], self.gyro_raw[1]
            dz = self.GYRO_DEADZONE
            pitch = 0.0 if abs(pitch) < dz else pitch - dz * (1 if pitch > 0 else -1)
            yaw = 0.0 if abs(yaw) < dz else yaw - dz * (1 if yaw > 0 else -1)
            inv = -1 if cfg.get("gyroInvertY") else 1
            gs = float(cfg.get("gyroSpeed", 1.0))
            if gmode == "mouse":
                mdx += -yaw * dt * self.GYRO_PIXELS * gs
                mdy += -pitch * dt * self.GYRO_PIXELS * gs * inv
            else:   # camera: turning speed becomes stick deflection
                stick[0] = clamp(stick[0] - yaw * 0.7 * gs)
                stick[1] = clamp(stick[1] - pitch * 0.7 * gs * inv)
        return keys, (hat if hat != [0, 0] else None), stick, (mdx, mdy, wheel, hwheel, mbtn), haptic


class Pad:
    def __init__(self, gp, name, path):
        self.gp, self.name = gp, name
        self.vp = VirtualPad()
        try:
            self.mouse = VirtualMouse()
        except OSError:
            self.vp.close()
            raise
        self.map = Mapper()
        self.hid = None
        if path and path.startswith("/dev/hidraw"):
            try:
                self.hid = os.open(path, os.O_WRONLY | os.O_NONBLOCK)
            except OSError as e:
                log("no trackpad haptics:", e)

    def haptic(self, side, effect, gain_db):
        if self.hid is not None:
            try:
                os.write(self.hid, struct.pack("<BBBb", ID_OUT_REPORT_HAPTIC_COMMAND, side, effect, gain_db))
            except OSError:
                pass   # a dropped tick is harmless

    def close(self):
        # release everything even if one part fails (the device may already be gone)
        for release in (self.vp.close, self.mouse.close,
                        lambda: self.hid is not None and os.close(self.hid),
                        lambda: sdl.SDL_CloseGamepad(self.gp)):
            try:
                release()
            except OSError as e:
                log("cleanup:", e)


class Bridge:
    def __init__(self):
        self.pads = {}        # SDL instance id → Pad
        self.sdl_up = False
        self.event = ctypes.create_string_buffer(128)   # SDL_Event is a 128-byte union
        self.testing, self.last_flag_check, self.last_live = False, 0.0, 0.0
        self.cfg, self.cfg_mtime = load_config(), None
        self.problem = ""            # uinput_problem(), logged once
        self.last_frame = time.monotonic()

    def start_sdl(self):
        # don't let SDL emulate or eat anything; we only want Valve controllers via HIDAPI
        sdl.SDL_SetHint(b"SDL_JOYSTICK_HIDAPI_STEAM", b"1")
        sdl.SDL_SetHint(b"SDL_JOYSTICK_HIDAPI_STEAMDECK", b"1")
        if not sdl.SDL_Init(SDL_INIT_GAMEPAD):
            raise RuntimeError(sdl.SDL_GetError().decode())
        self.sdl_up = True
        self.scan()

    def stop_sdl(self):
        for gid in list(self.pads):
            self.drop(gid)
        if self.sdl_up:
            sdl.SDL_Quit()
            self.sdl_up = False

    def want_gyro(self):
        return self.cfg["gyro"] != "off" or self.testing

    def apply_sensors(self):
        for pad in self.pads.values():
            if sdl.SDL_GamepadHasSensor(pad.gp, SDL_SENSOR_GYRO):
                sdl.SDL_SetGamepadSensorEnabled(pad.gp, SDL_SENSOR_GYRO, self.want_gyro())

    def scan(self):
        n = ctypes.c_int(0)
        ids = sdl.SDL_GetGamepads(ctypes.byref(n))
        found = [ids[i] for i in range(n.value)]
        sdl.SDL_free(ids)
        for gid in found:
            if gid in self.pads or sdl.SDL_GetGamepadVendorForID(gid) != VALVE:
                continue   # skip non-Valve pads, including our own virtual Xbox pads
            name = (sdl.SDL_GetGamepadNameForID(gid) or b"Steam Controller").decode()
            gp = sdl.SDL_OpenGamepad(gid)
            if not gp:
                log("can't open", name, sdl.SDL_GetError().decode())
                continue
            path = (sdl.SDL_GetGamepadPathForID(gid) or b"").decode()
            try:
                self.pads[gid] = Pad(gp, name, path)
            except OSError as e:
                problem = uinput_problem() or "error"
                if problem != self.problem:      # once, not every 2 s
                    log("can't create virtual devices for", name, ":", e, "(" + problem + ")")
                    self.problem = problem
                sdl.SDL_CloseGamepad(gp)
                continue
            log("bridging", name)
            self.apply_sensors()
        for gid in list(self.pads):
            if gid not in found:
                self.drop(gid)

    def drop(self, gid):
        pad = self.pads.pop(gid)
        pad.close()
        log("released", pad.name)

    def check_files(self, force=False):
        """Every 0.5 s: has the config changed, and is the live test open?"""
        now = time.monotonic()
        if now - self.last_flag_check < 0.5 and not force:
            return
        self.last_flag_check = now
        try:
            testing = time.time() - os.stat(TEST_FLAG).st_mtime < 5   # the page touches it every 2 s
        except OSError:
            testing = False
        try:
            mtime = os.stat(CONFIG).st_mtime
        except OSError:
            mtime = None
        changed = mtime != self.cfg_mtime
        if changed:
            self.cfg_mtime = mtime
            self.cfg = load_config()
        if changed or testing != self.testing:
            self.testing = testing
            self.apply_sensors()

    def pump(self):
        # The controller streams reports continuously, so handle everything that queued up
        # in one go, then rest until the next frame instead of waking for every report.
        got = sdl.SDL_WaitEventTimeout(self.event, 20)   # short: rumble requests wait on us
        rescan = False
        while got:
            etype = struct.unpack_from("I", self.event.raw)[0]
            if etype in (SDL_EVENT_GAMEPAD_ADDED, SDL_EVENT_GAMEPAD_REMOVED):
                rescan = True
            got = sdl.SDL_PollEvent(self.event)
        if rescan:
            self.scan()
        self.check_files()
        now = time.monotonic()
        dt, self.last_frame = min(now - self.last_frame, 0.1), now
        failed = []
        for gid, pad in list(self.pads.items()):
            gp = pad.gp
            b = lambda i: int(sdl.SDL_GetGamepadButton(gp, i))
            a = lambda i: sdl.SDL_GetGamepadAxis(gp, i)
            keys, hat, stick, mouse, haptic = pad.map.step(gp, self.cfg, dt)
            ev = [(EV_KEY, key, int(b(btn) or key in keys)) for btn, key in BUTTONS.items()]
            hx = b(DPAD_RIGHT) - b(DPAD_LEFT)
            hy = b(DPAD_DOWN) - b(DPAD_UP)
            if hat:
                hx, hy = hx or hat[0], hy or hat[1]
            rx = int(clamp(a(RIGHTX) / 32767 + stick[0]) * 32767)
            ry = int(clamp(a(RIGHTY) / 32767 + stick[1]) * 32767)
            ev += [(EV_ABS, ABS_X, a(LEFTX)), (EV_ABS, ABS_Y, a(LEFTY)),
                   (EV_ABS, ABS_RX, rx), (EV_ABS, ABS_RY, ry),
                   (EV_ABS, ABS_Z, max(0, a(LTRIG)) * 255 // 32767),
                   (EV_ABS, ABS_RZ, max(0, a(RTRIG)) * 255 // 32767),
                   (EV_ABS, ABS_HAT0X, hx), (EV_ABS, ABS_HAT0Y, hy)]
            try:
                pad.vp.emit(ev)
                pad.mouse.move(*mouse)
                self.rumble(gp, pad.vp)
            except OSError as e:
                # the virtual device broke: drop the controller so the next scan re-creates it
                log("device error, re-creating", pad.name, ":", e)
                failed.append(gid)
            for side, effect, gain in haptic:
                pad.haptic(side, effect, gain)
        for gid in failed:
            self.drop(gid)
        if failed:
            time.sleep(1)          # don't spin if it keeps failing
            self.scan()
        try:
            self.publish_live()
        except OSError:
            pass                   # the live test is best effort
        time.sleep(FRAME)

    def rumble(self, gp, vp):
        now = time.monotonic()
        r = vp.poll_ff()
        if r is not None:
            strong, weak, length = r
            sdl.SDL_RumbleGamepad(gp, strong, weak, length or RUMBLE_FOREVER_MS)
            vp.forever_until = now + RUMBLE_FOREVER_MS / 1000 - 1 if (strong or weak) and not length else None
        elif getattr(vp, "forever_until", None) and now > vp.forever_until and vp.playing is not None:
            strong, weak, _ = vp.scaled(vp.playing)
            sdl.SDL_RumbleGamepad(gp, strong, weak, RUMBLE_FOREVER_MS)
            vp.forever_until = now + RUMBLE_FOREVER_MS / 1000 - 1

    def publish_live(self):
        now = time.monotonic()
        if not self.testing or now - self.last_live < 1 / 15 or not self.pads:
            return
        self.last_live = now
        pad = next(iter(self.pads.values()))
        st, m = pad.vp.state, pad.map
        live = {
            "buttons": [NAMES[k] for k in KEYS if st.get((EV_KEY, k))],
            "left": [st.get((EV_ABS, ABS_X), 0) / 32767, st.get((EV_ABS, ABS_Y), 0) / 32767],
            "right": [st.get((EV_ABS, ABS_RX), 0) / 32767, st.get((EV_ABS, ABS_RY), 0) / 32767],
            "lt": st.get((EV_ABS, ABS_Z), 0) / 255, "rt": st.get((EV_ABS, ABS_RZ), 0) / 255,
            "dpad": [st.get((EV_ABS, ABS_HAT0X), 0), st.get((EV_ABS, ABS_HAT0Y), 0)],
            "pads": [list(m.touch[0]), list(m.touch[1])],
            "padClicks": [bool(sdl.SDL_GetGamepadButton(pad.gp, LEFT_PAD_CLICK)), bool(sdl.SDL_GetGamepadButton(pad.gp, RIGHT_PAD_CLICK))],
            "paddles": [n for n, i in PADDLES.items() if sdl.SDL_GetGamepadButton(pad.gp, i)],
            "gyro": [round(v, 3) for v in m.gyro_raw], "gyroActive": m.gyro_on,
        }
        tmp = LIVE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(live, f)
        os.replace(tmp, LIVE)

    def run(self):
        running = True

        def stop(*_):
            nonlocal running
            running = False
        signal.signal(signal.SIGTERM, stop)
        signal.signal(signal.SIGINT, stop)

        last_check, last_status = 0.0, None
        try:
            while running:
                now = time.monotonic()
                if now - last_check > 2:          # Steam check every 2 s
                    last_check = now
                    self.check_files(force=True)  # settings may change while paused too
                    steam = steam_running()
                    if steam and self.sdl_up:
                        log("Steam started: stepping aside")
                        self.stop_sdl()
                    elif not steam and not self.sdl_up:
                        self.start_sdl()
                    problem = uinput_problem()
                    if problem != self.problem:
                        if problem:
                            log("can't make virtual devices:", problem)
                        self.problem = problem
                    if self.sdl_up:
                        self.scan()
                    state = self.problem or ("paused-steam" if steam else "running")
                    status = (state, sorted(p.name for p in self.pads.values()))
                    if status != last_status:
                        write_status(*status)
                        last_status = status
                if self.sdl_up:
                    self.pump()
                else:
                    time.sleep(0.5)
        finally:
            self.stop_sdl()
            write_status("stopped", [])


if __name__ == "__main__":
    if not os.access("/dev/uinput", os.W_OK):
        log("No write access to /dev/uinput (install Steam's device rules: steam-devices / steam)")
        sys.exit(2)
    Bridge().run()
