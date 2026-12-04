import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property string wallpaper: ""
    // Hyprland window look: corners, spacing, animations (hypr.py look-get)
    property var look: ({})
    property string lookError: ""
    readonly property var corners: [["Square", 0], ["Slightly rounded", 4], ["Rounded", 10], ["Very rounded", 16]]
    readonly property var spacings: [["None", 0, 0], ["Compact", 2, 6], ["Comfortable", 5, 20], ["Spacious", 10, 32]]
    function loadLook() {
        if (desk.isHyprland) sh.run(desk.hyprHelper + " look-get", o => { try { look = JSON.parse(o) } catch (e) {} })
    }
    function setLook(o) {
        lookError = ""
        sh.run(desk.hyprHelper + " look " + sh.q(JSON.stringify(o)), (out, code, err) => {
            if (code !== 0) lookError = (err || out).trim() || "exit code " + code
            loadLook(); desk.refreshHypr()
        })
    }
    Connections { target: desk; function onKindChanged() { p.loadLook() } }
    readonly property string videoPlugin: "org.kde.win11settings.video"
    readonly property string wpePlugin: "com.github.catsout.wallpaperEngineKde"
    // Preview of what the first monitor's desktop shows, whatever kind of wallpaper it is
    // (same lookup as the Background page; the read-only script only prints).
    // Hyprland: what hyprpaper / illogical-impulse shows (the first monitor that has a picture)
    function loadHyprWallpaper() {
        sh.run(desk.hyprHelper + " wallpapers", o => {
            try { wallpaper = (JSON.parse(o).find(m => m.path) || {}).path || "" } catch (e) {}
        })
    }
    Connections { target: desk; function onKindChanged() { if (desk.isHyprland) p.loadHyprWallpaper() } }
    Component.onCompleted: {
        loadLook()
        if (desk.isHyprland) { loadHyprWallpaper(); return }
        const script = "var ds = desktopsForActivity(currentActivity()); var d = null;"
            + "for (var i = 0; i < ds.length; i++) { if (ds[i].screen >= 0 && (!d || ds[i].screen < d.screen)) d = ds[i] }"
            + "function rd(plug, key) { d.currentConfigGroup = ['Wallpaper', plug, 'General']; return d.readConfig(key) || '' }"
            + "if (d) print([d.wallpaperPlugin, rd('org.kde.image', 'Image'), rd('" + videoPlugin + "', 'VideoPath'), rd('" + wpePlugin + "', 'WallpaperSource')].join('|') + '\\n')"
        sh.run(sh.decFn + " qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript " + sh.q(script)
             + " | head -1 | { IFS='|' read -r plug img vid wpe; img=$(dec \"${img#file://}\"); vid=${vid#file://}; r=;"
             + " case \"$plug\" in"
             + "  " + videoPlugin + ") d=\"$HOME/.cache/kde-win11-settings/thumbs\"; t=\"$d/$(printf %s \"$vid\" | md5sum | cut -c1-16).jpg\";"
             + "   if [ ! -s \"$t\" ] && [ -f \"$vid\" ]; then mkdir -p \"$d\"; ffmpeg -loglevel error -y -ss 1 -i \"$vid\" -frames:v 1 -vf scale=640:-2 \"$t\" </dev/null >/dev/null 2>&1; fi; [ -s \"$t\" ] && r=$t;;"
             + "  " + wpePlugin + ") wd=${wpe#file://}; wd=$(dirname \"${wd%+*}\"); r=$(ls \"$wd\"/preview.* 2>/dev/null | head -1);;"
             + "  *) r=$img; if [ -d \"$img\" ]; then f=$(ls -S \"$img\"/contents/images/* 2>/dev/null | head -1); [ -n \"$f\" ] && r=$f; fi;;"
             + " esac; echo \"$r\"; }", o => wallpaper = o.trim())
    }

    // Win11-style preview of the desktop
    RowLayout {
        Layout.fillWidth: true; Layout.bottomMargin: 16; spacing: 24
        Rectangle {
            implicitWidth: 300; implicitHeight: 180; radius: 8; color: "#000"; clip: true
            Preview { anchors.fill: parent; anchors.margins: 6; path: p.wallpaper; decodeWidth: 600; playing: false }
            Rectangle {   // mock window
                x: 70; y: 40; width: 160; height: 90; radius: 4
                color: theme.window; border.color: theme.controlBorder
                Rectangle { x: 10; y: 12; width: 60; height: 6; radius: 3; color: theme.textTertiary }
                Rectangle { x: 10; y: 26; width: 100; height: 6; radius: 3; color: theme.textTertiary; opacity: 0.6 }
                Rectangle { x: 10; y: 64; width: 48; height: 16; radius: 3; color: theme.accent }
            }
            Rectangle { anchors.bottom: parent.bottom; anchors.bottomMargin: 6; x: 6; width: parent.width - 12; height: 20; color: Qt.rgba(theme.window.r, theme.window.g, theme.window.b, 0.85)
                Row { anchors.centerIn: parent; spacing: 6; Repeater { model: 5; Rectangle { width: 12; height: 12; radius: 3; color: index === 0 ? theme.accent : theme.textTertiary } } }
            }
        }
        Item { Layout.fillWidth: true }
    }

    SettingCard { icon: "folder-pictures-symbolic"; title: "Background"; description: "Background image, slideshow"; clickable: true; onClicked: app.go("background") }
    SettingCard { icon: "lighttable-symbolic"; title: "Colors"; description: "Accent color, light/dark mode"; clickable: true; onClicked: app.go("colors") }
    SettingCard { icon: "preferences-desktop-theme-global-symbolic"; title: "Themes"; description: "Global theme, icons, cursor"; clickable: true; onClicked: app.go("themes") }
    SettingCard { requires: "kde"; icon: "system-lock-screen-symbolic"; title: "Lock screen"; description: "Lock screen image, timeout"; external: true; clickable: true; onClicked: sh.kcm("kcm_screenlocker") }
    SettingCard { requires: "kde"; icon: "font-symbolic"; title: "Fonts"; description: "Install, manage, font sizes"; external: true; clickable: true; onClicked: sh.kcm("kcm_fonts") }
    SettingCard { requires: "kde"; icon: "start-here-kde-symbolic"; title: "Taskbar & panels"; description: "Enter edit mode to change panels and widgets"; external: true; clickable: true; onClicked: sh.run("qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.editMode true", null) }
    HyprConfigBar {}
    InfoBar { visible: p.lookError !== ""; severity: "error"; title: "Couldn't change the window look"; message: p.lookError }
    ExpanderCard {
        requires: "hyprland"; visible: desk.isHyprland
        icon: "window-symbolic"; title: "Window look"
        description: desk.hypr.ii && desk.hypr.ii.inConfig ? "Corners, space between windows, animations · illogical-impulse's own settings and Game mode come first"
                                                          : "Corners, space between windows, animations"
        SettingCard {
            indent: true; title: "Window corners"
            FCombo {
                model: p.corners.map(c => c[0])
                currentIndex: { const r = p.look.rounding || 0; let best = 0; p.corners.forEach((c, i) => { if (Math.abs(c[1] - r) < Math.abs(p.corners[best][1] - r)) best = i }); return best }
                onActivated: i => p.setLook({ decoration: { rounding: p.corners[i][1] } })
            }
        }
        SettingCard {
            indent: true; title: "Space between windows"
            FCombo {
                model: p.spacings.map(s => s[0])
                currentIndex: { const g = p.look.gapsOut || 0; let best = 0; p.spacings.forEach((s, i) => { if (Math.abs(s[2] - g) < Math.abs(p.spacings[best][2] - g)) best = i }); return best }
                onActivated: i => p.setLook({ general: { gaps_in: p.spacings[i][1], gaps_out: p.spacings[i][2] } })
            }
        }
        SettingCard {
            indent: true; title: "Animation effects"; description: "Windows and workspaces slide and fade"
            Toggle {
                accessibleName: "Animation effects"
                checked: p.look.animations !== false
                onToggled: c => p.setLook({ animations: { enabled: c } })
            }
        }
    }
    SettingCard { requires: "kde"; icon: "kstars_stars-symbolic"; title: "Desktop effects"; description: "Blur, wobbly windows, animations"; external: true; clickable: true; onClicked: sh.kcm("kcm_kwin_effects") }
    SettingCard { requires: "kde"; icon: "window-symbolic"; title: "Window decorations"; description: "Title bar theme and buttons"; external: true; clickable: true; onClicked: sh.kcm("kcm_kwindecoration") }
}
