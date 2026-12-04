# KDE Win11 Settings

A settings app for KDE Plasma 6 and Hyprland laid out like Windows 11 Settings, written in pure QML.
It works on top of Plasma's own tools (kscreen-doctor, pactl/wpctl, nmcli, bluetoothctl,
kwriteconfig6, pacman, flatpak …) and opens the matching System Settings module for
anything it doesn't cover itself.

## KDE Plasma and Hyprland

The app works on both. It detects which one you're running, and settings that only exist on
the other are shown dimmed with a note ("Only on KDE Plasma"), so nothing silently does nothing.

On Hyprland:
- **Display** (resolution, refresh rate, scale, orientation, VRR) goes through `hyprctl`
- **Background** pictures go through hyprpaper, **night light** through hyprsunset
- **Keyboard** (layouts, switch keys, repeat, NumLock) and **mouse & touchpad** set Hyprland's
  `input` options
- **Window look** (corners, spacing, animations), accent-colored borders, transparency, the
  mouse cursor, and light/dark mode for GTK apps too
- **Do not disturb** works with SwayNC, dunst or mako (and offers to install SwayNC if nothing
  shows notifications)
- **Night light** on a schedule (hyprsunset profiles), **screen off / lock / sleep** timers
  (hypridle + hyprlock), **Print Screen** (hyprshot), monitor **brightness** over DDC/CI (ddcutil)
- **Multitasking** (window layout, focus on hover), **startup apps**, a **keyboard shortcuts** list
- Starts KDE's password prompt (polkit agent) so installs and other admin actions can ask you
- **Hyprland setups** (Themes): install full dotfiles such as illogical-impulse (end-4) with
  their own installer, after the app saves every file they replace; switch back to a saved setup
  any time
- Changes apply right away and are saved to `~/.config/hypr/kde-win11-settings.lua` (or `.conf`
  on older Hyprland) and a marked block in `hyprpaper.conf`. Your own config is only changed when
  you press **Load at startup**, which adds the one line that loads that file.
- **Smart tab** (Gaming): tap Super to hide a fullscreen game and tap again to bring it back;
  otherwise Super opens your launcher (Noctalia, ii search, fuzzel, rofi, wofi or a command)
- Wi‑Fi, Bluetooth, sound, apps, gaming, updates and storage work the same as on KDE
- Global themes, accessibility and other KDE configuration are shown but can't be changed

## Pages

- **System**: display (night light schedule), sound and per-app volume mixer, power, storage,
  multitasking, do not disturb, about
- **Bluetooth & devices**: keyboard layouts and typing, mouse & touchpad; **Network & internet** (Wi-Fi)
- **Personalization**: background (per monitor, video and Wallpaper Engine), colors, themes
- **Apps**: installed apps with size and uninstall (pacman, AUR, Flatpak), startup apps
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

**Arch Linux, ready-made package:** download `kde-win11-settings-<version>-any.pkg.tar.zst` from
[Releases](https://github.com/panic355/kde-win11-settings/releases) and install it:

```sh
sudo pacman -U kde-win11-settings-*-any.pkg.tar.zst
```

**Arch Linux, build it yourself:**

```sh
git clone https://github.com/panic355/kde-win11-settings.git
cd kde-win11-settings/packaging/arch/kde-win11-settings       # latest release
# or: cd kde-win11-settings/packaging/arch/kde-win11-settings-git   (latest commit)
makepkg -si
```

Either way it installs system-wide (`/usr/share/kde-win11-settings`, launcher entry, icon,
video wallpaper plugin and the controller bridge's user service).

If you used `./install.sh` before, remove that copy first with `./install.sh --uninstall`:
files in your home folder take priority over the package's.

**Just for your user, without a package:**

```sh
./install.sh
```

This installs to `~/.local/share/kde-win11-settings` and adds **Settings (Fluent)** to the app
launcher. Run it again after changes. Start it from a terminal with `kde-win11-settings`.
`./install.sh --uninstall` removes it again.

## License

GPL-2.0-or-later, see [LICENSE](LICENSE).

## Development

```sh
qml6 -a widget main.qml -- --page=gaming   # run from the project folder
tests/run.sh                               # Python + QML tests
tools/gen-search-index.py                  # after changing card titles
```
