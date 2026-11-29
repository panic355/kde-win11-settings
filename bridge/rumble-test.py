#!/usr/bin/env python3
"""Rumbles the bridge's virtual Xbox pad the way a game would (evdev force feedback),
which exercises the whole chain: game → kernel → bridge → SDL → Steam Controller.
Prints "ok" or an error message. Used by Gaming → Controllers → Test rumble."""
import ctypes, fcntl, glob, os, struct, sys, time

PHYS = "kde-win11-settings/steam-controller-bridge"
EV_FF, FF_RUMBLE = 0x15, 0x50
EVIOCSFF = 0x40304580   # _IOW('E', 0x80, struct ff_effect)  (48 bytes)
EVIOCRMFF = 0x40044581  # _IOW('E', 0x81, int)


class FFRumble(ctypes.Structure):
    _fields_ = [("strong", ctypes.c_uint16), ("weak", ctypes.c_uint16)]


class FFPeriodic(ctypes.Structure):   # largest union member; contains a pointer → 8-byte aligned
    _fields_ = [("waveform", ctypes.c_uint16), ("period", ctypes.c_uint16), ("magnitude", ctypes.c_int16),
                ("offset", ctypes.c_int16), ("phase", ctypes.c_uint16), ("envelope", ctypes.c_uint16 * 4),
                ("custom_len", ctypes.c_uint32), ("custom_data", ctypes.c_void_p)]


class FFUnion(ctypes.Union):
    _fields_ = [("rumble", FFRumble), ("periodic", FFPeriodic)]


class FFEffect(ctypes.Structure):     # struct ff_effect: the union starts at offset 16
    _fields_ = [("type", ctypes.c_uint16), ("id", ctypes.c_int16), ("direction", ctypes.c_uint16),
                ("trigger", ctypes.c_uint16 * 2), ("length", ctypes.c_uint16), ("delay", ctypes.c_uint16),
                ("u", FFUnion)]


assert ctypes.sizeof(FFEffect) == 48 and FFEffect.u.offset == 16
dev = None
for d in glob.glob("/sys/class/input/input*"):
    try:
        if open(d + "/phys").read().strip() == PHYS:
            ev = [e for e in os.listdir(d) if e.startswith("event")]
            if ev:
                dev = "/dev/input/" + ev[0]
    except OSError:
        pass
if not dev:
    print("The bridge isn't running, so there's no virtual pad to rumble"); sys.exit(1)
try:
    fd = os.open(dev, os.O_RDWR)
except PermissionError:
    print("No permission to open " + dev); sys.exit(1)
eff = FFEffect(type=FF_RUMBLE, id=-1, length=700)
eff.u.rumble.strong, eff.u.rumble.weak = 0xC000, 0x9000
fcntl.ioctl(fd, EVIOCSFF, eff)                      # upload (kernel fills in eff.id)
os.write(fd, struct.pack("llHHi", 0, 0, EV_FF, eff.id, 1))   # play once
time.sleep(0.8)
fcntl.ioctl(fd, EVIOCRMFF, eff.id)
os.close(fd)
print("ok")
