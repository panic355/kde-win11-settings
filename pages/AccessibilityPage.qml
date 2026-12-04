import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../components"

Page {
    id: p
    // KDE: kdeglobals / kwinrc / kaccess. Hyprland: animations and zoom (hypr.py look)
    property var look: ({})
    function loadLook() { if (desk.isHyprland) sh.run(desk.hyprHelper + " look-get", o => { try { look = JSON.parse(o) } catch (e) {} }) }
    function hyprLook(o) { sh.run(desk.hyprHelper + " look " + sh.q(JSON.stringify(o)), () => { loadLook(); desk.refreshHypr() }) }
    Connections { target: desk; function onKindChanged() { p.loadLook() } }
    property real anim: 1
    property real lastAnim: 1        // speed to go back to when animations are turned on again
    property bool zoom: false
    property bool invert: false
    property bool shake: true
    property bool sticky: false
    function load() {
        sh.run("kreadconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --default 1;"
             + " kreadconfig6 --file kde-win11-settingsrc --group Accessibility --key LastAnimationFactor --default 1", o => {
            const v = o.trim().split("\n")
            anim = isNaN(+v[0]) ? 1 : +v[0]
            lastAnim = anim > 0 ? anim : (+v[1] > 0 ? +v[1] : 1)
        })
        sh.readConfig("kwinrc", "Plugins", "zoomEnabled", "true", v => zoom = v === "true")
        sh.readConfig("kwinrc", "Plugins", "invertEnabled", "false", v => invert = v === "true")
        sh.readConfig("kwinrc", "Plugins", "shakecursorEnabled", "true", v => shake = v === "true")
        sh.readConfig("kaccessrc", "Keyboard", "StickyKeys", "false", v => sticky = v === "true")
    }
    Component.onCompleted: { load(); loadLook() }
    function writeCmd(file, group, key, value, type) {
        return "kwriteconfig6 --notify --file " + sh.q(file) + " --group " + sh.q(group) + " --key " + sh.q(key)
             + (type ? " --type " + type : "") + " " + sh.q(value)
    }
    // write first, then tell KWin: in one shell so the reload never sees the old value
    function kwinPlugin(name, on) {
        sh.run(writeCmd("kwinrc", "Plugins", name + "Enabled", on ? "true" : "false", "bool") + " && qdbus6 org.kde.KWin /KWin reconfigure", null)
    }
    function setAnim(f) {
        anim = f
        if (f > 0) lastAnim = f
        sh.writeConfig("kdeglobals", "KDE", "AnimationDurationFactor", String(f), null)
    }
    // Win11 has a 0..1 slider; KDE's factor is inverse speed. Map slider 0..8 → factor.
    readonly property var factors: [8, 4, 2, 1.5, 1, 0.75, 0.5, 0.25, 0.125]

    SectionLabel { text: "Vision"; Layout.topMargin: 0 }
    HyprConfigBar {}
    SettingCard {
        visible: desk.isHyprland
        icon: "media-playback-start-symbolic"; title: "Animation effects"
        description: "Windows and workspaces slide and fade"
        Toggle { accessibleName: "Animation effects"; checked: p.look.animations !== false; onToggled: c => p.hyprLook({ animations: { enabled: c } }) }
    }
    SettingCard {
        visible: desk.isHyprland
        icon: "zoom-in-symbolic"; title: "Magnifier"
        description: "Zoom in around the mouse pointer · " + zoomSlider.value.toFixed(1) + "×"
                     + (desk.hypr.ii && desk.hypr.ii.inConfig ? " · also Super + = and Super + −" : "")
        FSlider {
            id: zoomSlider
            implicitWidth: 240; from: 1; to: 4; stepSize: 0.1
            value: p.look.zoom || 1
            Accessible.name: "Magnifier zoom"
            onMoved: zoomTimer.restart()
            Timer { id: zoomTimer; interval: 250; onTriggered: p.hyprLook({ cursor: { zoom_factor: Math.round(zoomSlider.value * 10) / 10 } }) }
        }
    }
    SettingCard {
        visible: desk.isHyprland
        icon: "font-symbolic"; title: "Text size"; description: "Make everything bigger with the display scale"
        clickable: true; onClicked: app.go("display")
    }
    SettingCard {
        visible: !desk.isHyprland
        requires: "kde"
        icon: "media-playback-start-symbolic"; title: "Animation effects"
        description: "Window and UI animations"
        Toggle {
            accessibleName: "Animation effects"
            checked: p.anim > 0
            onToggled: c => {
                if (!c) sh.writeConfig("kde-win11-settingsrc", "Accessibility", "LastAnimationFactor", String(p.lastAnim), null)
                p.setAnim(c ? p.lastAnim : 0)
            }
        }
    }
    SettingCard {
        visible: p.anim > 0 && !desk.isHyprland
        requires: "kde"
        icon: "speedometer-symbolic"; title: "Animation speed"; description: "Slower ← → Instant"
        FSlider {
            implicitWidth: 260; from: 0; to: p.factors.length - 1; stepSize: 1; snapMode: Slider.SnapAlways
            value: { let best = 0; p.factors.forEach((f, i) => { if (Math.abs(f - p.anim) < Math.abs(p.factors[best] - p.anim)) best = i }); return best }
            onMoved: p.setAnim(p.factors[value])
        }
    }
    SettingCard {
        visible: !desk.isHyprland
        requires: "kde"
        icon: "zoom-in-symbolic"; title: "Magnifier"; description: "Super + = / Super + − to zoom the screen"
        Toggle { accessibleName: "Magnifier"; checked: p.zoom; onToggled: c => { p.zoom = c; p.kwinPlugin("zoom", c) } }
    }
    SettingCard {
        requires: "kde"
        icon: "color-mode-invert-text-symbolic"; title: "Color filters — invert"; description: "Super + Ctrl + I inverts the screen colors"
        Toggle { accessibleName: "Invert colors"; checked: p.invert; onToggled: c => { p.invert = c; p.kwinPlugin("invert", c) } }
    }
    SettingCard {
        requires: "kde"
        icon: "input-mouse-symbolic"; title: "Shake cursor to find it"; description: "Make the pointer bigger when you shake the mouse"
        Toggle { accessibleName: "Shake cursor to find it"; checked: p.shake; onToggled: c => { p.shake = c; p.kwinPlugin("shakecursor", c) } }
    }
    SettingCard { visible: !desk.isHyprland; requires: "kde"; icon: "font-symbolic"; title: "Text size"; description: "Font sizes and scaling"; external: true; clickable: true; onClicked: sh.kcm("kcm_fonts") }
    // Plasma 6 moved colorblindness correction into the Accessibility module
    SettingCard { requires: "kde"; icon: "applications-graphics-symbolic"; title: "Colorblindness correction"; description: "Protanopia, deuteranopia and tritanopia filters"; external: true; clickable: true; onClicked: sh.run("for f in /usr/lib/qt6/plugins/plasma/kcms/*/kcm_colorblindnesscorrection.so; do [ -f \"$f\" ] && exit 0; done; exit 1", (o, code) => sh.kcm(code === 0 ? "kcm_colorblindnesscorrection" : "kcm_access")) }

    SectionLabel { text: "Interaction" }
    SettingCard {
        requires: "kde"
        icon: "input-keyboard-symbolic"; title: "Sticky keys"; description: "Press one key at a time for keyboard shortcuts"
        Toggle {
            accessibleName: "Sticky keys"
            checked: p.sticky
            onToggled: c => { p.sticky = c; sh.run(p.writeCmd("kaccessrc", "Keyboard", "StickyKeys", c ? "true" : "false", "bool") + " && { setsid -f kaccess >/dev/null 2>&1; true; }", null) }
        }
    }
    SettingCard { requires: "kde"; icon: "preferences-desktop-accessibility-symbolic"; title: "More accessibility options"; description: "Bell, modifier keys, keyboard filters, mouse navigation, screen reader"; external: true; clickable: true; onClicked: sh.kcm("kcm_access") }
}
