# KDE Win11 Settings

A settings app for KDE Plasma 6 laid out like Windows 11 Settings, written in pure QML.
It works on top of Plasma's own tools (kscreen-doctor, pactl/wpctl, nmcli, bluetoothctl,
kwriteconfig6, pacman, flatpak …) and opens the matching System Settings module for
anything it doesn't cover itself.

## Pages

- **System**: display, sound and per-app volume mixer, power, storage, about
- **Bluetooth & devices**, **Network & internet** (Wi-Fi)
- **Personalization**: background (per monitor, video and Wallpaper Engine), colors, themes
- **Apps**: installed apps with size and uninstall (pacman, AUR, Flatpak)
- **Accounts**, **Time & language**, **Accessibility**, **Privacy & security**
- **Gaming**: tool overview and readiness checks, MangoHud, GameMode, vkBasalt, Steam,
  launch options builder, controllers (Steam Controller without Steam), OptiScaler via GOverlay
- **Updates**: official repos, AUR, Flatpak and firmware (fwupd), without Discover
- Search for any individual setting

## Requirements

- KDE Plasma 6 with `qt6-declarative` (`qml6`), Kirigami and `plasma5support`
- Arch Linux for the package features (pacman; paru or yay for the AUR)
- Optional: the tools each page manages (MangoHud, GameMode, GOverlay, fwupd, …). Pages
  offer to install what's missing.

## Install

```sh
./install.sh
```

Installs to `~/.local/share/kde-win11-settings` and adds **Settings (Fluent)** to the app
launcher. Run it again after changes. Start from a terminal with `kde-win11-settings`.

## Development

```sh
qml6 -a widget main.qml -- --page=gaming   # run from the project folder
tests/run.sh                               # Python + QML tests
tools/gen-search-index.py                  # after changing card titles
```
