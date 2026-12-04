# TODO

## Controllers: keep the Steam Controller with Settings while Steam runs

Today the controller bridge (`bridge/steam-controller-bridge.py`) steps aside whenever Steam is
running, and Steam Input takes over. Wanted: an option to keep the controller with the bridge.

- Steam has no off switch for Steam Input on Valve's own controllers (its global switches only
  cover Xbox, PlayStation, Switch and generic pads), so it has to be done by the bridge holding
  the controller exclusively.
- Plan: a switch under Controllers, "Keep the controller when Steam starts". When on, the
  bridge doesn't step aside and opens the controller through libusb instead of hidraw:
  SDL hints `SDL_HIDAPI_LIBUSB=1`, `SDL_HIDAPI_LIBUSB_WHITELIST=0` (SDL3 dlopens
  `libusb-1.0.so.0`, which is installed). libusb detaches the kernel's usbhid driver from the
  puck (28de:1304), so its `/dev/hidraw*` nodes disappear and Steam can't see it; Steam then only
  sees the bridge's virtual Xbox 360 pad.
- Trade-off to state in the UI: no Steam Input layouts, gyro, trackpad mouse or Steam-button
  overlay for that controller while it's on.
- Check live with the controller: hidraw nodes vanish while the bridge holds it and come back when
  it lets go (also after a crash: the systemd service restart, or replugging the puck);
  Steam shows no Steam Controller; games see exactly one pad; rumble still works.

## Controllers: say "Restart to finish a kernel update" when uinput can't load

After a kernel update without a reboot, the running kernel's module folder
(`/usr/lib/modules/$(uname -r)`) is gone, so `uinput` can't be loaded. The bridge then fails every
2 seconds with `[Errno 19] No such device: '/dev/uinput'` and the controller does nothing (no pad,
no trackpad mouse), with no explanation in the app.

- Bridge: on ENODEV from `/dev/uinput`, write a status like `"state": "needs-reboot"` (when
  `/usr/lib/modules/$(uname -r)` is missing) or `"no-uinput"` otherwise, and log it once instead
  of every 2 seconds.
- Controllers page: show an InfoBar "Restart to finish a kernel update: the controller can't be
  used until then" with a Restart button (`systemctl reboot`, after a confirm); for `no-uinput`
  suggest loading the module (`/etc/modules-load.d/uinput.conf`).
- Could also be a general banner (Home/Updates): running kernel ≠ installed kernel.
