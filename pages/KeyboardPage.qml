import QtQuick
import QtQuick.Layouts
import "../components"

// Keyboard layouts (input languages), the key that switches between them, key repeat and NumLock.
// KDE: kxkbrc / kcminputrc through KWin; Hyprland: input options in our generated config.
Page {
    id: p
    requires: "kde,hyprland"
    readonly property string helper: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("../helpers/input.py").toString().replace(/^file:\/\//, "")))
    readonly property string dk: desk.isHyprland ? "hyprland" : "kde"
    property var cat: ({ layouts: [], switches: [] })
    property var kb: null
    property string error: ""
    property bool busy: false

    readonly property var layouts: kb ? kb.layouts : []
    readonly property var variants: kb ? kb.variants : []
    readonly property var otherOptions: kb ? kb.options.split(",").filter(o => o && !o.startsWith("grp:")) : []
    readonly property string switchOption: kb ? (kb.options.split(",").find(o => o.startsWith("grp:")) || "") : ""
    // the usual switch keys; anything else set elsewhere is shown as it is
    readonly property var switchKeys: [
        ["None", ""], ["Alt+Shift", "grp:alt_shift_toggle"], ["Win+Space", "grp:win_space_toggle"],
        ["Ctrl+Shift", "grp:ctrl_shift_toggle"], ["Alt+Space", "grp:alt_space_toggle"], ["Ctrl+Space", "grp:ctrl_space_toggle"],
        ["Caps Lock", "grp:caps_toggle"], ["Shift+Caps Lock", "grp:shift_caps_toggle"], ["Both Shift keys", "grp:shifts_toggle"]
    ]
    readonly property var switchChoices: switchOption && !switchKeys.some(k => k[1] === switchOption)
        ? switchKeys.concat([[(cat.switches.find(s => s.id === switchOption) || { name: switchOption }).name, switchOption]])
        : switchKeys

    function load() {
        if (desk.kind === "" || !requiresMet) return
        sh.run(helper + " " + dk + " get", o => { try { kb = JSON.parse(o).keyboard } catch (e) {} })
    }
    function set(ch) {
        error = ""; busy = true
        sh.run(helper + " " + dk + " set " + sh.q(JSON.stringify({ keyboard: ch })), (o, code, err) => {
            busy = false
            if (code !== 0) error = (err || o).trim() || "exit code " + code
            load()
            desk.refreshHypr()
        })
    }
    function setLayouts(lays, vars) {
        set({ layouts: lays, variants: vars, options: options(switchOption) })
    }
    // a switch key only makes sense with two or more layouts
    function options(sw) { return otherOptions.concat(sw ? [sw] : []).join(",") }
    function switchTo(i) {
        error = ""
        sh.run(helper + " " + dk + " switch " + i, (o, code, err) => {
            if (code !== 0) error = (err || o).trim() || "exit code " + code
            load()
        })
    }
    function move(i, d) {
        const l = layouts.slice(), v = variants.slice()
        l.splice(i + d, 0, l.splice(i, 1)[0]); v.splice(i + d, 0, v.splice(i, 1)[0])
        setLayouts(l, v)
    }
    function remove(i) {
        const l = layouts.slice(), v = variants.slice()
        l.splice(i, 1); v.splice(i, 1)
        set({ layouts: l, variants: v, options: options(l.length > 1 ? switchOption : "") })
    }
    function add(id, variant) {
        if (layouts.some((l, i) => l === id && variants[i] === variant)) return
        // adding a second layout without any way to switch: use Alt+Shift, like Windows
        set({ layouts: layouts.concat([id]), variants: variants.concat([variant]),
              options: options(switchOption || (layouts.length === 1 ? "grp:alt_shift_toggle" : "")) })
    }
    function layoutName(id, variant) {
        const l = cat.layouts.find(x => x.id === id)
        if (!l) return id + (variant ? " (" + variant + ")" : "")
        const v = variant ? l.variants.find(x => x.id === variant) : null
        return v ? v.name : l.name
    }

    Component.onCompleted: {
        sh.run(helper + " catalog", o => { try { cat = JSON.parse(o) } catch (e) {} })
        load()
    }
    Connections { target: desk; function onKindChanged() { p.load() } }
    // the layout may have been switched with the keyboard meanwhile
    Connections { target: Qt.application; function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) p.load() } }

    HyprConfigBar {}
    InfoBar { visible: p.error !== ""; severity: "error"; title: "Couldn't change that"; message: p.error; FButton { text: "Dismiss"; onClicked: p.error = "" } }

    SectionLabel { text: "Keyboard layouts"; Layout.topMargin: 0 }
    Repeater {
        model: p.layouts
        SettingCard {
            id: lc
            required property int index
            required property string modelData
            readonly property bool inUse: p.kb && p.kb.current === index && p.layouts.length > 1
            icon: "input-keyboard-symbolic"
            title: p.layoutName(modelData, p.variants[index] || "")
            description: [index === 0 ? "Default" : "", inUse ? "In use now" : ""].filter(x => x).join(" · ")
            FButton { visible: p.layouts.length > 1 && !lc.inUse; text: "Use now"; Accessible.name: "Use " + lc.title + " now"; enabled: !p.busy; onClicked: p.switchTo(index) }
            FButton { visible: index > 0; text: "Move up"; Accessible.name: "Move " + lc.title + " up"; enabled: !p.busy; onClicked: p.move(index, -1) }
            FButton { visible: p.layouts.length > 1; text: "Remove"; Accessible.name: "Remove " + lc.title; enabled: !p.busy; onClicked: p.remove(index) }
        }
    }
    SettingCard {
        id: addCard
        icon: "list-add-symbolic"; title: "Add a keyboard layout"
        description: p.layouts.length >= 4 ? "You can have up to 4 layouts" : "Pick a language, then a variant if you need one"
        readonly property var lay: p.cat.layouts[layCombo.currentIndex] || null
        FCombo {
            id: layCombo
            implicitWidth: 220
            enabled: p.layouts.length < 4
            model: p.cat.layouts.map(l => l.name)
            currentIndex: -1
            onModelChanged: currentIndex = -1
            displayText: currentIndex >= 0 ? currentText : "Choose a layout"
        }
        FCombo {
            id: varCombo
            implicitWidth: 220
            visible: !!addCard.lay && addCard.lay.variants.length > 0
            model: addCard.lay ? ["Standard"].concat(addCard.lay.variants.map(v => v.name)) : []
            onModelChanged: currentIndex = 0
        }
        FButton {
            text: "Add"; accent: true
            enabled: !!addCard.lay && p.layouts.length < 4 && !p.busy
            onClicked: {
                const v = varCombo.visible && varCombo.currentIndex > 0 ? addCard.lay.variants[varCombo.currentIndex - 1].id : ""
                p.add(addCard.lay.id, v)
                layCombo.currentIndex = -1
            }
        }
    }
    SettingCard {
        icon: "preferences-desktop-keyboard-shortcut-symbolic"; title: "Switch layouts with"
        description: p.layouts.length > 1 ? "Press these keys to go to the next layout" : "Add a second layout to switch between them"
        FCombo {
            enabled: p.layouts.length > 1 && !p.busy
            model: p.switchChoices.map(k => k[0])
            currentIndex: Math.max(0, p.switchChoices.findIndex(k => k[1] === p.switchOption))
            onActivated: i => p.set({ options: p.options(p.switchChoices[i][1]) })
        }
    }

    SectionLabel { text: "Typing" }
    SettingCard {
        icon: "chronometer-symbolic"; title: "Repeat delay"
        description: "How long to hold a key before it starts repeating · " + Math.round(delay.value) + " ms"
        FSlider {
            id: delay
            implicitWidth: 240
            from: 150; to: 1000; stepSize: 10
            value: p.kb ? p.kb.repeatDelay : 600
            onMoved: delayTimer.restart()
            Timer { id: delayTimer; interval: 400; onTriggered: p.set({ repeatDelay: Math.round(delay.value) }) }
        }
    }
    SettingCard {
        icon: "media-seek-forward-symbolic"; title: "Repeat rate"
        description: "How fast a held key repeats · " + Math.round(rate.value) + " per second"
        FSlider {
            id: rate
            implicitWidth: 240
            from: 5; to: 60; stepSize: 1
            value: p.kb ? p.kb.repeatRate : 25
            onMoved: rateTimer.restart()
            Timer { id: rateTimer; interval: 400; onTriggered: p.set({ repeatRate: Math.round(rate.value) }) }
        }
    }
    SettingCard {
        icon: "edit-symbolic"; title: "Try it"
        description: "Hold a key down here to test the repeat"
        FTextField { implicitWidth: 240; placeholderText: "Type here" }
    }
    SettingCard {
        id: numCard
        icon: "input-num-on"; iconFallback: "input-keyboard-symbolic"; title: "NumLock when you sign in"
        readonly property var choices: desk.isHyprland ? [["On", "on"], ["Off", "off"]] : [["On", "on"], ["Off", "off"], ["Leave as it was", "unchanged"]]
        FCombo {
            enabled: !p.busy
            model: numCard.choices.map(c => c[0])
            currentIndex: Math.max(0, numCard.choices.findIndex(c => p.kb && c[1] === p.kb.numlock))
            onActivated: i => p.set({ numlock: numCard.choices[i][1] })
        }
    }

    SettingCard {
        id: prtCard
        visible: desk.isHyprland
        requires: "hyprland"
        icon: "camera-photo-symbolic"; title: "Use the Print Screen key to open screen capture"
        readonly property bool missing: !desk.hypr.hyprshot
        // illogical-impulse already binds Print (screenshot to the clipboard): don't offer to replace it
        readonly property bool iiPrint: !!desk.hypr.ii && desk.hypr.ii.inConfig === true && !desk.hypr.printScreen
        readonly property var inst: installer.state["hyprshot"] || {}
        description: iiPrint ? "illogical-impulse already uses Print for screenshots (copied to the clipboard), so this stays off"
                   : inst.busy ? "Installing hyprshot…" : inst.error ? "Couldn't install: " + inst.error
                   : missing ? "Needs hyprshot" : "Print: pick an area · Shift+Print: the whole screen · Alt+Print: a window. Saved to Pictures and copied."
        FButton {
            visible: prtCard.missing && !prtCard.iiPrint; accent: true; enabled: !prtCard.inst.busy
            text: prtCard.inst.busy ? "Installing…" : "Install hyprshot"
            onClicked: installer.install({ name: "hyprshot", pkgs: "hyprshot", fp: "" }, ok => desk.refreshHypr())
        }
        Toggle {
            visible: !prtCard.missing && !prtCard.iiPrint
            accessibleName: "Use the Print Screen key to open screen capture"
            checked: !!desk.hypr.printScreen
            onToggled: c => { p.error = ""; sh.run(desk.hyprHelper + " printscreen " + (c ? "on" : "off"), (o, code, err) => {
                if (code !== 0) p.error = (err || o).trim() || "exit code " + code
                desk.refreshHypr()
            }) }
        }
    }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "preferences-desktop-keyboard-shortcut-symbolic"; title: "Keyboard shortcuts"; description: "Every shortcut, searchable"; clickable: true; onClicked: app.go("shortcuts") }
    SettingCard { icon: "input-mouse-symbolic"; title: "Mouse & touchpad"; description: "Pointer speed, scrolling, taps"; clickable: true; onClicked: app.go("mouse") }
    SettingCard {
        requires: "kde"; icon: "preferences-desktop-keyboard-symbolic"; title: "More keyboard settings"
        description: "Keyboard model, extra key options, virtual keyboard"; external: true; clickable: true; onClicked: sh.kcm("kcm_keyboard")
    }
}
