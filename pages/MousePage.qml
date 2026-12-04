import QtQuick
import QtQuick.Layouts
import "../components"

// Mouse and touchpad: primary button, pointer speed and acceleration, scrolling, taps.
// KDE: KWin's input devices over D-Bus (applied to every mouse / touchpad, KWin saves them);
// Hyprland: input options in our generated config.
Page {
    id: p
    requires: "kde,hyprland"
    readonly property string helper: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("../helpers/input.py").toString().replace(/^file:\/\//, "")))
    readonly property string dk: desk.isHyprland ? "hyprland" : "kde"
    property var st: null
    property string error: ""
    property bool busy: false
    readonly property var m: st ? st.mouse : ({})
    readonly property var t: st ? st.touchpad : ({})

    function load() {
        if (desk.kind === "" || !requiresMet) return
        sh.run(helper + " " + dk + " get", o => { try { st = JSON.parse(o) } catch (e) {} })
    }
    function set(dev, ch) {
        error = ""; busy = true
        const all = {}; all[dev] = ch
        sh.run(helper + " " + dk + " set " + sh.q(JSON.stringify(all)), (o, code, err) => {
            busy = false
            if (code !== 0) error = (err || o).trim() || "exit code " + code
            load()
            desk.refreshHypr()
        })
    }
    Component.onCompleted: load()
    Connections { target: desk; function onKindChanged() { p.load() } }

    readonly property var directions: ["Down motion scrolls down", "Down motion scrolls up"]

    HyprConfigBar {}
    InfoBar { visible: p.error !== ""; severity: "error"; title: "Couldn't change that"; message: p.error }
    InfoBar {
        visible: !!p.st && !p.m.present && !p.t.present
        title: "No mouse or touchpad found"
        message: desk.isKde ? "KWin didn't report any pointer devices." : "Hyprland didn't report any pointer devices."
    }

    SectionLabel { text: "Mouse"; Layout.topMargin: 0; visible: !!p.m.present }
    SettingCard {
        visible: !!p.m.present
        icon: "input-mouse-symbolic"; title: "Primary mouse button"
        FCombo {
            enabled: !p.busy
            model: ["Left", "Right"]
            currentIndex: p.m.leftHanded ? 1 : 0
            onActivated: i => p.set("mouse", { leftHanded: i === 1 })
        }
    }
    SettingCard {
        visible: !!p.m.present
        icon: "speedometer-symbolic"; title: "Mouse pointer speed"
        FSlider {
            id: speed
            implicitWidth: 240
            from: -1; to: 1; stepSize: 0.05
            value: p.m.speed || 0
            onMoved: speedTimer.restart()
            Timer { id: speedTimer; interval: 300; onTriggered: p.set("mouse", { speed: Math.round(speed.value * 100) / 100 }) }
        }
    }
    SettingCard {
        visible: !!p.m.present
        icon: "transform-move-symbolic"; title: "Enhance pointer precision"
        description: "The pointer moves further when you move the mouse quickly. Many gamers turn this off."
        Toggle {
            accessibleName: "Enhance pointer precision"
            enabled: !p.busy
            checked: p.m.precision !== false
            onToggled: c => p.set("mouse", { precision: c })
        }
    }
    SettingCard {
        visible: !!p.m.present
        icon: "transform-scale-symbolic"; title: "Scroll speed"
        description: "How far one notch of the wheel scrolls · " + scroll.value.toFixed(1) + "×"
        FSlider {
            id: scroll
            implicitWidth: 240
            from: 0.2; to: 3; stepSize: 0.1
            value: p.m.scrollFactor || 1
            onMoved: scrollTimer.restart()
            Timer { id: scrollTimer; interval: 300; onTriggered: p.set("mouse", { scrollFactor: Math.round(scroll.value * 10) / 10 }) }
        }
    }
    SettingCard {
        visible: !!p.m.present
        icon: "view-sort-descending-symbolic"; title: "Scrolling direction"
        FCombo {
            implicitWidth: 260
            enabled: !p.busy
            model: p.directions
            currentIndex: p.m.naturalScroll ? 1 : 0
            onActivated: i => p.set("mouse", { naturalScroll: i === 1 })
        }
    }

    SectionLabel { text: "Touchpad"; visible: !!p.t.present }
    SettingCard {
        visible: !!p.t.present
        icon: "input-touchpad-symbolic"; title: "Tap to click"
        description: "Tap with one finger to click"
        Toggle {
            accessibleName: "Tap to click"
            enabled: !p.busy
            checked: !!p.t.tapToClick
            onToggled: c => p.set("touchpad", { tapToClick: c })
        }
    }
    SettingCard {
        visible: !!p.t.present && desk.isKde
        icon: "speedometer-symbolic"; title: "Cursor speed"
        FSlider {
            id: tspeed
            implicitWidth: 240
            from: -1; to: 1; stepSize: 0.05
            value: p.t.speed || 0
            onMoved: tspeedTimer.restart()
            Timer { id: tspeedTimer; interval: 300; onTriggered: p.set("touchpad", { speed: Math.round(tspeed.value * 100) / 100 }) }
        }
    }
    SettingCard {
        visible: !!p.t.present
        icon: "view-sort-descending-symbolic"; title: "Scrolling direction"
        FCombo {
            implicitWidth: 260
            enabled: !p.busy
            model: p.directions
            currentIndex: p.t.naturalScroll ? 1 : 0
            onActivated: i => p.set("touchpad", { naturalScroll: i === 1 })
        }
    }
    SettingCard {
        visible: !!p.t.present
        icon: "input-keyboard-symbolic"; title: "Turn off the touchpad while typing"
        Toggle {
            accessibleName: "Turn off the touchpad while typing"
            enabled: !p.busy
            checked: !!p.t.disableWhileTyping
            onToggled: c => p.set("touchpad", { disableWhileTyping: c })
        }
    }

    SectionLabel { text: "Gaming mouse" }
    AppCard { icon: "input-mouse-symbolic"; title: "DPI, polling rate, buttons"; tool: "Piper"; cmd: "piper"; pkg: "piper"; what: "Set up Logitech, SteelSeries, Razer and other gaming mice (libratbag)" }
    AppCard { icon: "color-management"; iconFallback: "fill-color-symbolic"; title: "RGB lighting"; tool: "OpenRGB"; cmd: "openrgb"; pkg: "openrgb"; fp: "org.openrgb.OpenRGB"; what: "One place for the lighting of your mouse, keyboard and other devices" }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "input-keyboard-symbolic"; title: "Keyboard"; description: "Layouts, repeat delay, NumLock"; clickable: true; onClicked: app.go("keyboard") }
    SettingCard { requires: "kde"; icon: "preferences-desktop-cursors"; title: "Mouse pointer"; description: "Cursor theme and size"; clickable: true; onClicked: app.go("themes") }
    SettingCard {
        requires: "kde"; icon: "input-mouse-symbolic"; title: "More mouse settings"
        description: "Per-device settings, middle-click emulation, gestures"; external: true; clickable: true
        onClicked: sh.kcm(p.t.present ? "kcm_touchpad" : "kcm_mouse")
    }
}
