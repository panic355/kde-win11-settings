#!/usr/bin/env python3
"""Prints the gamepads SDL3 can see as JSON: what games see. Used by Gaming → Controllers."""
import ctypes, json, os, time
sdl = ctypes.CDLL("libSDL3.so.0")
sdl.SDL_Init.argtypes = [ctypes.c_uint32]; sdl.SDL_Init.restype = ctypes.c_bool
sdl.SDL_GetGamepads.argtypes = [ctypes.POINTER(ctypes.c_int)]; sdl.SDL_GetGamepads.restype = ctypes.POINTER(ctypes.c_uint32)
for fn in ("Vendor", "Product"):
    f = getattr(sdl, f"SDL_GetGamepad{fn}ForID"); f.argtypes = [ctypes.c_uint32]; f.restype = ctypes.c_uint16
sdl.SDL_GetGamepadNameForID.argtypes = [ctypes.c_uint32]; sdl.SDL_GetGamepadNameForID.restype = ctypes.c_char_p
sdl.SDL_GetGamepadPathForID.argtypes = [ctypes.c_uint32]; sdl.SDL_GetGamepadPathForID.restype = ctypes.c_char_p
BRIDGE_PHYS = "kde-win11-settings/steam-controller-bridge"


def is_bridge(path):
    """True if this /dev/input/eventN belongs to the Steam Controller bridge's virtual pad."""
    if not path or not path.startswith("/dev/input/event"):
        return False
    try:
        with open("/sys/class/input/%s/device/phys" % os.path.basename(path)) as f:
            return f.read().strip().startswith(BRIDGE_PHYS)
    except OSError:
        return False
out = []
if sdl.SDL_Init(0x2000):
    time.sleep(0.8)
    sdl.SDL_PumpEvents()
    n = ctypes.c_int(0); ids = sdl.SDL_GetGamepads(ctypes.byref(n))
    for i in range(n.value):
        g = ids[i]
        path = (sdl.SDL_GetGamepadPathForID(g) or b"").decode()
        out.append({"name": (sdl.SDL_GetGamepadNameForID(g) or b"Controller").decode(),
                    "vendor": sdl.SDL_GetGamepadVendorForID(g), "product": sdl.SDL_GetGamepadProductForID(g),
                    "bridge": is_bridge(path)})
print(json.dumps(out))
