# TODO

## Controllers: keep the Steam Controller with Settings while Steam runs

Today the controller bridge (`bridge/steam-controller-bridge.py`) steps aside whenever Steam is
running, and Steam Input takes over. Wanted: an option to keep the controller with the bridge.

- Steam has no off switch for Steam Input on Valve's own controllers (its global switches only
  cover Xbox, PlayStation, Switch and generic pads), so the bridge would have to hold the
  controller exclusively, so Steam can't open it.
- **Tried and ruled out (Dec 2026):** making SDL3 open it through libusb, which would detach the
  kernel's hid driver and hide the puck's `/dev/hidraw*` from Steam.
  - With `SDL_HIDAPI_LIBUSB_WHITELIST=0`, SDL prefers hidraw over libusb for the same device;
    with the whitelist on, libusb is only used for devices in SDL's built-in list (not 28de:1304).
  - SDL only drops its hidraw backend when it can't load libudev, but libusb itself links libudev,
    so blocking udev (a decoy libudev.so.1 in LD_LIBRARY_PATH) breaks libusb too (hid_init = -1).
- Ideas left:
  - Detach the interfaces ourselves (usbfs `USBDEVFS_DISCONNECT`, allowed with the uaccess ACL)
    and talk to the controller over libusb directly: needs the controller's protocol, which SDL
    implements today.
  - Wait for SDL to gain a hint for "libusb for this device" (or patch/bundle SDL).
  - Ask the user to set each Steam game's Controller option to "Disable Steam Input" and check what
    Steam then does with a Valve controller.
