#!/bin/sh
# Installs the app for the current user and adds it to the app launcher. Safe to re-run.
set -e
SRC="$(dirname "$(readlink -f "$0")")"

# ---- ./install.sh --uninstall: remove this home-folder install (e.g. before switching to the package)
if [ "$1" = "--uninstall" ]; then
    # the bridge being on lives in systemd, not in our settings: remember it
    was_on=$(systemctl --user is-enabled kde-win11-settings-controller.service 2>/dev/null || true)
    systemctl --user disable --now kde-win11-settings-controller.service 2>/dev/null || true
    rm -rf -- "$HOME/.local/share/kde-win11-settings" "$HOME/.local/share/plasma/wallpapers/org.kde.win11settings.video"
    rm -f -- "$HOME/.local/bin/kde-win11-settings" \
             "$HOME/.local/share/applications/org.qt-project.kde-win11-settings.desktop" \
             "$HOME/.local/share/icons/hicolor/scalable/apps/org.qt-project.kde-win11-settings.svg" \
             "$HOME/.config/systemd/user/kde-win11-settings-controller.service"
    systemctl --user daemon-reload 2>/dev/null || true
    command -v kbuildsycoca6 >/dev/null && kbuildsycoca6 >/dev/null 2>&1 || true
    echo "Removed the home-folder install. Your settings (~/.config/kde-win11-settingsrc) are kept."
    if [ "$was_on" = enabled ]; then
        if [ -f /usr/lib/systemd/user/kde-win11-settings-controller.service ]; then
            # the package is already installed: hand the bridge over to its copy
            systemctl --user enable --now kde-win11-settings-controller.service 2>/dev/null \
                && echo "The Steam Controller bridge is running again from the installed package."
        else
            echo "The Steam Controller bridge was on: turn it on again in Gaming > Controllers after installing the package."
        fi
    fi
    exit 0
fi
DEST="$HOME/.local/share/kde-win11-settings"

# ---- requirements --------------------------------------------------------------
missing=""
command -v qml6 >/dev/null || missing="$missing qt6-declarative(qml6)"
[ -d /usr/lib/qt6/qml/org/kde/plasma/plasma5support ] || missing="$missing plasma5support"
[ -d /usr/lib/qt6/qml/org/kde/kirigami ] || missing="$missing kirigami"
if [ -n "$missing" ]; then
    echo "Missing:$missing" >&2
    exit 1
fi
if [ "$SRC" = "$DEST" ]; then
    echo "Run install.sh from the project folder, not from the installed copy." >&2
    exit 1
fi

# ---- app files -----------------------------------------------------------------
mkdir -p "$DEST" "$HOME/.local/bin" "$HOME/.local/share/applications"
# remove folders we fully own first, so files deleted from the project don't linger
# (a stale components/*.qml would still be picked up as a QML type)
case "$DEST" in
    "$HOME"/.local/share/kde-win11-settings)
        for d in components pages bridge helpers icons; do rm -rf -- "${DEST:?}/$d"; done ;;
esac
cp -r "$SRC"/main.qml "$SRC"/Theme.qml "$SRC"/Shell.qml "$SRC"/Desktop.qml "$SRC"/components "$SRC"/pages "$SRC"/icons "$SRC"/bridge "$SRC"/helpers "$SRC"/kde-win11-settings "$DEST"/
ln -sf "$DEST/kde-win11-settings" "$HOME/.local/bin/kde-win11-settings"

# ---- icon ------------------------------------------------------------------------
ICONDIR="$HOME/.local/share/icons/hicolor/scalable/apps"
mkdir -p "$ICONDIR"
cp "$SRC/icons/org.qt-project.kde-win11-settings.svg" "$ICONDIR/"
touch "$HOME/.local/share/icons/hicolor"   # nudge icon caches

# ---- video wallpaper plugin (Background → Video / Wallpaper Engine videos) ---------
PLUGDIR="$HOME/.local/share/plasma/wallpapers/org.kde.win11settings.video"
case "$PLUGDIR" in "$HOME"/.local/share/plasma/wallpapers/org.kde.win11settings.video) rm -rf -- "${PLUGDIR:?}" ;; esac
mkdir -p "$PLUGDIR"
cp -r "$SRC"/wallpaper-plugin/. "$PLUGDIR"/

# ---- Steam Controller bridge (Gaming → Controllers); only enabled from the app -----
mkdir -p "$HOME/.config/systemd/user"
sed "s|@APPDIR@|%h/.local/share/kde-win11-settings|" "$SRC/bridge/kde-win11-settings-controller.service" > "$HOME/.config/systemd/user/kde-win11-settings-controller.service"
systemctl --user daemon-reload 2>/dev/null || true
# restart it if it's running so it picks up the new version
systemctl --user try-restart kde-win11-settings-controller.service 2>/dev/null || true

# ---- launcher entry --------------------------------------------------------------
# The .desktop file name must equal the window's Wayland app ID (see the launcher)
# so Plasma shows our icon in the taskbar and task switcher.
rm -f "$HOME/.local/share/applications/kde-win11-settings.desktop"
# Quoted per the Desktop Entry spec: inside quotes \ " ` $ are backslash-escaped, the
# backslashes themselves are then escaped again for the string, and % becomes %%.
ESC=$(printf '%s' "$DEST/kde-win11-settings" | sed -e 's/[\\"`$]/\\&/g' -e 's/\\/\\\\/g' -e 's/%/%%/g')
EXEC="\"$ESC\""
cat > "$HOME/.local/share/applications/org.qt-project.kde-win11-settings.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Settings (Fluent)
Comment=Windows 11-style settings for KDE Plasma
Exec=$EXEC
Icon=org.qt-project.kde-win11-settings
Categories=Settings;Qt;KDE;
StartupWMClass=org.qt-project.kde-win11-settings
Actions=display;background;gaming;update;

[Desktop Action display]
Name=Display
Icon=monitor-symbolic
Exec=$EXEC --page=display

[Desktop Action background]
Name=Background
Icon=folder-pictures-symbolic
Exec=$EXEC --page=background

[Desktop Action gaming]
Name=Gaming
Icon=input-gamepad-symbolic
Exec=$EXEC --page=gaming

[Desktop Action update]
Name=Updates
Icon=system-software-update-symbolic
Exec=$EXEC --page=update
DESK
command -v kbuildsycoca6 >/dev/null && kbuildsycoca6 >/dev/null 2>&1 || true
echo "Installed. Find 'Settings (Fluent)' in your launcher, or run: kde-win11-settings"
