import QtQuick
import QtQuick.Layouts
import "../components"

// Controllers: what games can see, the Steam Controller bridge (virtual Xbox pad without
// Steam) and a live input test.
Page {
    id: p
    readonly property string unit: "kde-win11-settings-controller.service"
    // next to the app, wherever it's installed (~/.local/share or /usr/share)
    readonly property string dir: decodeURIComponent(Qt.resolvedUrl("../bridge").toString().replace(/^file:\/\//, ""))
    readonly property string runDir: "${XDG_RUNTIME_DIR:-/tmp}/kde-win11-settings"

    property var pads: []            // [{ name, vendor, product }]
    property bool scanned: false
    property bool svcEnabled: false  // service enabled (starts at sign-in)
    property string active: ""       // systemd ActiveState
    property var bridge: ({})        // contents of controller-bridge.json
    property bool installedBridge: true
    property var live: null

    // The bridge's virtual pad shows up as a plain wired Xbox 360 pad (045E:028E). Only call
    // one "virtual" when the bridge is running and says it is mirroring that many controllers;
    // any extra 045E:028E pads are real ones.
    readonly property int virtualCount: bridgeRunning && bridge.controllers ? bridge.controllers.length : 0
    readonly property var padRows: {
        let seen = 0
        return pads.map(x => {
            // list-controllers.py marks the bridge's own pad by its device phys; fall back to
            // counting for an older helper that doesn't report it
            const x360 = x.vendor === 0x045E && x.product === 0x028E
            const virt = x.bridge !== undefined ? !!x.bridge : (x360 && seen < virtualCount)
            if (x360) seen++
            return Object.assign({ virtual: virt }, x)
        })
    }
    readonly property bool bridgeRunning: active === "active" && bridge.state === "running"
    readonly property bool bridgePaused: active === "active" && bridge.state === "paused-steam"

    function scanPads() {
        sh.run("timeout 10 python3 -I \"" + dir + "/list-controllers.py\"", o => {
            try { pads = JSON.parse(o) } catch (e) { pads = [] }
            scanned = true
        })
    }
    function loadStatus() {
        sh.run("[ -f \"" + dir + "/steam-controller-bridge.py\" ] || echo missing; systemctl --user is-enabled " + unit + " 2>/dev/null; echo \"@$(systemctl --user is-active " + unit + " 2>/dev/null)\"; cat \"" + runDir + "/controller-bridge.json\" 2>/dev/null", o => {
            installedBridge = !/^missing$/m.test(o)
            svcEnabled = /^enabled$/m.test(o)
            const a = o.match(/^@(\w*)/m); active = a ? a[1] : ""
            const j = o.match(/\{.*\}/); try { bridge = j ? JSON.parse(j[0]) : {} } catch (e) { bridge = {} }
        })
    }
    function setBridge(on) {
        svcEnabled = on
        sh.run("systemctl --user " + (on ? "enable --now " : "disable --now ") + unit, () => { loadStatus(); rescan.restart() })
    }
    Timer { id: rescan; interval: 2500; onTriggered: p.scanPads() }
    Timer { interval: 2000; running: true; repeat: true; onTriggered: p.loadStatus() }
    Component.onCompleted: { scanPads(); loadStatus(); loadCfg() }

    // ---- live test: tell the bridge to publish its state while the test is open ----
    property bool testing: testCard.expanded && bridgeRunning
    onTestingChanged: sh.run(testing ? "mkdir -p \"" + runDir + "\" && touch \"" + runDir + "/controller-test\""
                                     : "rm -f \"" + runDir + "/controller-test\"", null)
    Component.onDestruction: {
        sh.run("rm -f \"${XDG_RUNTIME_DIR:-/tmp}/kde-win11-settings/controller-test\"", null)
        // a debounced mapping change would otherwise be lost when navigating away
        if (saveTimer.running) { saveTimer.stop(); writeCfg() }
    }
    Timer {
        interval: 150; repeat: true; running: p.testing
        onTriggered: sh.run("cat \"" + p.runDir + "/controller-live.json\" 2>/dev/null", o => { try { p.live = JSON.parse(o) } catch (e) {} })
    }
    // keep the flag fresh: the bridge ignores a test flag older than a few seconds (e.g. left
    // behind by a crash), so it doesn't publish live state forever
    Timer {
        interval: 2000; repeat: true; running: p.testing
        onTriggered: sh.run("touch \"" + p.runDir + "/controller-test\"", null)
    }

    // Rumble the virtual pad exactly like a game would (kernel force feedback → bridge → SDL).
    property string rumbleState: ""      // "" | busy | ok | error text
    function testRumble() {
        rumbleState = "busy"
        sh.run("timeout 10 python3 -I \"" + dir + "/rumble-test.py\" 2>&1", o => {
            rumbleState = o.trim() === "ok" ? "ok" : (o.trim().split("\n").pop() || "Rumble test failed")
            rumbleReset.restart()
        })
    }
    Timer { id: rumbleReset; interval: 3000; onTriggered: if (p.rumbleState === "ok") p.rumbleState = "" }

    // ---- trackpad / gyro / back-button mapping (read live by the bridge) ----
    readonly property string cfgFile: "\"${XDG_CONFIG_HOME:-$HOME/.config}/kde-win11-settings/controller.json\""
    property var cfg: ({ rightPad: "mouse", leftPad: "scroll", padSpeed: 1.0, padHaptics: "medium", gyro: "off", gyroWhen: "always",
                         gyroSpeed: 1.0, gyroInvertY: false, paddles: { L4: "", L5: "", R4: "", R5: "" } })
    // Same rules as the bridge's load_config(): anything it would reject falls back to the
    // default here too, so the page never shows a value the bridge isn't actually using.
    readonly property var cfgDefaults: ({ rightPad: "mouse", leftPad: "scroll", padSpeed: 1.0, padHaptics: "medium", gyro: "off",
                                          gyroWhen: "always", gyroSpeed: 1.0, gyroInvertY: false, paddles: { L4: "", L5: "", R4: "", R5: "" } })
    readonly property var cfgChoices: ({ rightPad: ["mouse", "camera", "scroll", "off"], leftPad: ["scroll", "dpad", "mouse", "off"],
                                         padHaptics: ["off", "light", "medium", "strong"], gyro: ["off", "camera", "mouse"],
                                         gyroWhen: ["always", "rightPadTouch", "L4", "L5", "R4", "R5"] })
    readonly property var cfgRanges: ({ padSpeed: [0.1, 5], gyroSpeed: [0.1, 8] })
    function sanitize(u) {
        const c = JSON.parse(JSON.stringify(cfgDefaults))
        if (!u || typeof u !== "object" || Array.isArray(u)) return c
        for (const k in cfgChoices) if (cfgChoices[k].includes(u[k])) c[k] = u[k]
        for (const k in cfgRanges) if (typeof u[k] === "number") c[k] = Math.min(cfgRanges[k][1], Math.max(cfgRanges[k][0], u[k]))
        if (u.gyroInvertY !== undefined) c.gyroInvertY = !!u.gyroInvertY
        if (u.paddles && typeof u.paddles === "object")
            for (const n in c.paddles) if (paddleTargets.includes(u.paddles[n])) c.paddles[n] = u.paddles[n]
        return c
    }
    property bool cfgLoaded: false
    property var cfgEdits: ({})          // changes made before the file finished loading
    function loadCfg() {
        sh.run("cat " + cfgFile + " 2>/dev/null", o => {
            let u = null
            try { u = JSON.parse(o) } catch (e) {}
            const c = sanitize(u)
            for (const k in cfgEdits) {
                // a back-button edit made before loading only changes that one button
                if (k === "paddles") { for (const n in cfgEdits.paddles) if (cfgEdits.paddles[n] !== cfgDefaults.paddles[n]) c.paddles[n] = cfgEdits.paddles[n] }
                else c[k] = cfgEdits[k]
            }
            const migrate = u !== null && JSON.stringify(c) !== JSON.stringify(Object.assign({}, cfgDefaults, u))
            cfg = c
            cfgLoaded = true
            if (migrate || Object.keys(cfgEdits).length) saveTimer.restart()   // rewrite outdated/invalid values
            cfgEdits = ({})
        })
    }
    function setCfg(key, value) {
        const c = Object.assign({}, cfg); c[key] = value; cfg = c
        if (!cfgLoaded) { const e = Object.assign({}, cfgEdits); e[key] = value; cfgEdits = e; return }   // paddles: see setPaddle
        saveTimer.restart()
    }
    function setPaddle(name, value) {
        const pd = Object.assign({}, cfg.paddles); pd[name] = value
        setCfg("paddles", pd)
    }
    // sliders fire often; write the file once things settle
    function writeCfg() { sh.run("mkdir -p \"$(dirname " + cfgFile + ")\" && printf '%s' " + sh.q(JSON.stringify(cfg)) + " > " + cfgFile, null) }
    Timer { id: saveTimer; interval: 250; onTriggered: p.writeCfg() }
    readonly property var padModes: [["Mouse cursor", "mouse"], ["Camera (right stick)", "camera"], ["Scroll", "scroll"], ["D-pad (click a side)", "dpad"], ["Off", "off"]]
    readonly property var gyroModes: [["Off", "off"], ["Camera (right stick)", "camera"], ["Mouse (best for aiming)", "mouse"]]
    readonly property var gyroWhens: [["Always", "always"], ["While touching the right trackpad", "rightPadTouch"], ["While holding L4", "L4"], ["While holding L5", "L5"], ["While holding R4", "R4"], ["While holding R5", "R5"]]
    readonly property var paddleTargets: ["", "A", "B", "X", "Y", "LB", "RB", "L3", "R3", "View", "Menu", "Up", "Down", "Left", "Right"]

    function describe(x) {
        if (x.virtual) return "Virtual Xbox 360 pad from the Steam Controller bridge, what games use"
        if (x.vendor === 0x28DE) return p.bridgeRunning ? "Valve · mirrored to games as an Xbox 360 pad"
                                       : p.bridgePaused ? "Valve · handled by Steam Input while Steam is open"
                                       : "Valve · games outside Steam can't use it until the bridge is on"
        if (x.vendor === 0x045E) return "Microsoft Xbox"
        if (x.vendor === 0x054C) return "Sony PlayStation"
        if (x.vendor === 0x057E) return "Nintendo"
        return "Ready"
    }

    // ---- hero --------------------------------------------------------------
    HeroCard {
        icon: "input-gamepad-symbolic"
        busy: !p.scanned
        title: !p.scanned ? "Looking for controllers…" : p.pads.length ? p.pads.length + " controller" + (p.pads.length === 1 ? "" : "s") + " connected" : "No controllers found"
        subtitle: p.scanned && !p.pads.length ? "Switch your controller on, or plug it in" : "What games see right now"
        FButton { text: "Refresh"; onClicked: { p.scanned = false; p.scanPads() } }
    }
    Repeater {
        model: p.padRows
        SettingCard {
            icon: modelData.virtual ? "link-symbolic" : "input-gamepad-symbolic"
            title: modelData.name
            description: p.describe(modelData)
        }
    }

    // ---- Steam Controller bridge ------------------------------------------------
    SectionLabel { text: "Steam Controller without Steam" }
    SettingCard {
        icon: "input-gamepad-symbolic"
        title: "Use the Steam Controller in every game"
        description: !p.installedBridge ? "Run install.sh again to add the bridge"
            : p.bridgeRunning ? "On · " + (p.bridge.controllers && p.bridge.controllers.length ? "mirroring " + p.bridge.controllers.join(", ") + " as an Xbox 360 pad" : "waiting for a Steam Controller")
            : p.bridgePaused ? "On · paused while Steam is open, so Steam Input handles the controller there"
            : p.active === "active" && ["needs-reboot", "no-uinput", "no-access"].indexOf(p.bridge.state) >= 0 ? "On · but it can't make the virtual pad right now (see below)"
            : p.active === "failed" ? "Stopped with an error; turn it off and on, or check: journalctl --user -u " + p.unit
            : p.svcEnabled ? "Starting…"
            : "Lutris, Heroic, emulators and native games see a normal Xbox controller. Steps aside automatically while Steam runs."
        Toggle { accessibleName: "Use the Steam Controller in every game"; enabled: p.installedBridge; checked: p.svcEnabled; onToggled: c => p.setBridge(c) }
    }
    // the bridge can't make its virtual pad: say why and offer the fix
    property bool confirmReboot: false
    property string fixError: ""
    InfoBar {
        id: uinputBar
        readonly property string st: p.active === "active" ? (p.bridge.state || "") : ""
        visible: st === "needs-reboot" || st === "no-uinput" || st === "no-access"
        severity: "warning"
        title: st === "needs-reboot" ? "Restart to finish a kernel update" : st === "no-uinput" ? "The uinput module isn't loaded" : "No access to /dev/uinput"
        message: p.fixError ? p.fixError
               : st === "needs-reboot" ? (p.confirmReboot ? "Restart the computer now? Save your work in other apps first."
                                                          : "The kernel was updated, so the running one can't load the module the controller needs (uinput) until you restart.")
               : st === "no-uinput" ? "The controller needs it to show up as an Xbox pad. Loading it also makes it load at every start."
               : "Install Steam's device rules (the steam-devices or steam package), then sign out and back in."
        FButton {
            visible: uinputBar.st === "needs-reboot"
            accent: p.confirmReboot
            text: p.confirmReboot ? "Restart" : "Restart now"
            onClicked: p.confirmReboot ? sh.run("systemctl reboot", null) : p.confirmReboot = true
        }
        FButton { visible: uinputBar.st === "needs-reboot" && p.confirmReboot; text: "Cancel"; onClicked: p.confirmReboot = false }
        FButton {
            visible: uinputBar.st === "no-uinput"
            text: "Load it"; accent: true
            onClicked: sh.run(sh.agent + "pkexec sh -c 'modprobe uinput && echo uinput > /etc/modules-load.d/uinput.conf'", (o, code, err) => {
                p.fixError = code === 0 ? "" : code === 126 || code === 127 ? "" : "Couldn't load it: " + ((err || o).trim() || "exit code " + code)
                p.loadStatus()
            })
        }
    }

    ColumnLayout {
        visible: p.svcEnabled
        Layout.fillWidth: true; spacing: 4
        SectionLabel { text: "Trackpads" }
        SettingCard {
            icon: "input-touchpad-symbolic"; title: "Right trackpad"
            description: p.cfg.rightPad === "mouse" ? "Click to left-click" : p.cfg.rightPad === "camera" ? "Swipe to look around; click for R3" : p.cfg.rightPad === "scroll" ? "Swipe to scroll; click for middle-click" : ""
            FCombo {
                readonly property var opts: p.padModes.filter(m => m[1] !== "dpad")
                model: opts.map(m => m[0]); currentIndex: Math.max(0, opts.findIndex(m => m[1] === p.cfg.rightPad))
                onActivated: i => p.setCfg("rightPad", opts[i][1])
            }
        }
        SettingCard {
            icon: "input-touchpad-symbolic"; title: "Left trackpad"
            description: p.cfg.leftPad === "mouse" ? "Click to right-click" : p.cfg.leftPad === "scroll" ? "Swipe to scroll; click for middle-click" : p.cfg.leftPad === "dpad" ? "Click the top, bottom, left or right edge" : ""
            FCombo {
                // camera is only supported on the right pad
                readonly property var opts: p.padModes.filter(m => m[1] !== "camera")
                model: opts.map(m => m[0]); currentIndex: Math.max(0, opts.findIndex(m => m[1] === p.cfg.leftPad))
                onActivated: i => p.setCfg("leftPad", opts[i][1])
            }
        }
        SettingCard {
            icon: "speedometer-symbolic"; title: "Trackpad speed"
            Txt { text: tps.value.toFixed(1) + "×"; secondary: true; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight }
            FSlider { id: tps; from: 0.3; to: 3; stepSize: 0.1; value: p.cfg.padSpeed; onThrottledMoved: v => p.setCfg("padSpeed", Math.round(v * 10) / 10) }
        }
        SettingCard {
            icon: "input-touchpad-symbolic"; title: "Trackpad haptics"
            description: "Ticks as you swipe, a click when you press"
            FCombo {
                readonly property var opts: [["Off", "off"], ["Light", "light"], ["Medium", "medium"], ["Strong", "strong"]]
                model: opts.map(o => o[0]); currentIndex: Math.max(0, opts.findIndex(o => o[1] === p.cfg.padHaptics))
                onActivated: i => p.setCfg("padHaptics", opts[i][1])
            }
        }

        SectionLabel { text: "Gyro" }
        SettingCard {
            icon: "object-rotate-right-symbolic"; title: "Motion controls"
            description: "Tilt and turn the controller to aim or look around"
            FCombo {
                model: p.gyroModes.map(m => m[0]); currentIndex: Math.max(0, p.gyroModes.findIndex(m => m[1] === p.cfg.gyro))
                onActivated: i => p.setCfg("gyro", p.gyroModes[i][1])
            }
        }
        SettingCard {
            visible: p.cfg.gyro !== "off"
            icon: "input-touchpad-symbolic"; title: "Gyro is active"
            description: "Turning it on only while touching or holding something lets you put the controller down without the view drifting"
            FCombo {
                implicitWidth: 280
                model: p.gyroWhens.map(m => m[0]); currentIndex: Math.max(0, p.gyroWhens.findIndex(m => m[1] === p.cfg.gyroWhen))
                onActivated: i => p.setCfg("gyroWhen", p.gyroWhens[i][1])
            }
        }
        SettingCard {
            visible: p.cfg.gyro !== "off"
            icon: "speedometer-symbolic"; title: "Gyro speed"
            Txt { text: gys.value.toFixed(1) + "×"; secondary: true; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight }
            FSlider { id: gys; from: 0.3; to: 4; stepSize: 0.1; value: p.cfg.gyroSpeed; onThrottledMoved: v => p.setCfg("gyroSpeed", Math.round(v * 10) / 10) }
        }
        SettingCard {
            visible: p.cfg.gyro !== "off"
            icon: "object-flip-vertical-symbolic"; title: "Invert up and down"
            Toggle { accessibleName: "Invert gyro up and down"; checked: p.cfg.gyroInvertY; onToggled: c => p.setCfg("gyroInvertY", c) }
        }

        SectionLabel { text: "Back buttons" }
        ExpanderCard {
            icon: "input-gamepad-symbolic"; title: "Back buttons (L4, L5, R4, R5)"
            description: {
                const set = ["L4", "L5", "R4", "R5"].filter(n => p.cfg.paddles[n]).map(n => n + " → " + p.cfg.paddles[n])
                return set.length ? set.join(", ") : "Not assigned · an Xbox controller has no back buttons, so pick what each one presses"
            }
            Repeater {
                model: ["L4", "L5", "R4", "R5"]
                SettingCard {
                    indent: true; title: modelData
                    description: p.cfg.gyroWhen === modelData && p.cfg.gyro !== "off" ? "Also turns the gyro on while held" : ""
                    FCombo {
                        implicitWidth: 180
                        model: p.paddleTargets.map(t => t || "Not assigned")
                        currentIndex: Math.max(0, p.paddleTargets.indexOf(p.cfg.paddles[modelData] || ""))
                        onActivated: i => p.setPaddle(modelData, p.paddleTargets[i])
                    }
                }
            }
        }
        SectionLabel { text: "Try it" }
    }

    ExpanderCard {
        id: testCard
        visible: p.bridgeRunning
        icon: "games-config-options-symbolic"; title: "Test your controller"
        description: testCard.expanded ? "Press buttons and move the sticks" : "See what games receive"
        header: FButton {
            text: p.rumbleState === "busy" ? "Rumbling…" : p.rumbleState === "ok" ? "Rumble sent ✓" : "Test rumble"
            enabled: p.rumbleState !== "busy"
            onClicked: p.testRumble()
        }
        Item {
            id: liveBox
            Layout.fillWidth: true; implicitHeight: 330
            readonly property var lv: p.live || { buttons: [], left: [0, 0], right: [0, 0], lt: 0, rt: 0, dpad: [0, 0] }

            component Stick: Rectangle {
                property var v: [0, 0]
                property bool pressed
                width: 96; height: 96; radius: 48
                color: "transparent"; border.color: pressed ? theme.accent : theme.controlBorder; border.width: 2
                Rectangle { anchors.centerIn: parent; width: 1; height: parent.height - 16; color: theme.divider }
                Rectangle { anchors.centerIn: parent; height: 1; width: parent.width - 16; color: theme.divider }
                Rectangle {
                    width: 22; height: 22; radius: 11; color: theme.accent
                    x: parent.width / 2 - 11 + parent.v[0] * 36; y: parent.height / 2 - 11 + parent.v[1] * 36
                }
            }
            component Bar: ColumnLayout {
                property real v: 0
                property string label
                spacing: 4
                Rectangle {
                    implicitWidth: 18; implicitHeight: 96; radius: 4; color: theme.controlBorder
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: parent.height * parent.parent.v; radius: 4; color: theme.accent }
                }
                Txt { text: parent.label; font.pixelSize: 11; secondary: true; Layout.alignment: Qt.AlignHCenter }
            }
            component Chip: Rectangle {
                property string label
                property bool on
                implicitWidth: Math.max(34, ct.implicitWidth + 16); implicitHeight: 28; radius: 14
                color: on ? theme.accent : "transparent"; border.color: on ? theme.accent : theme.controlBorder
                Txt { id: ct; anchors.centerIn: parent; text: parent.label; font.pixelSize: 12; color: parent.on ? theme.accentText : theme.text }
            }

            component PadView: Rectangle {
                property var t: [false, 0, 0]
                property bool clicked
                property string label
                width: 120; height: 90; radius: 10
                color: "transparent"; border.width: 2; border.color: clicked ? theme.accent : theme.controlBorder
                Rectangle {
                    visible: parent.t[0]
                    width: 18; height: 18; radius: 9; color: parent.clicked ? theme.accent : theme.text
                    x: parent.t[1] * (parent.width - 18); y: parent.t[2] * (parent.height - 18)
                }
                Txt { anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.bottom; anchors.topMargin: 4; text: parent.label; font.pixelSize: 11; secondary: true }
            }
            RowLayout {
                anchors { left: parent.left; leftMargin: 58; bottom: parent.bottom; bottomMargin: 26 }
                spacing: 24
                PadView { label: "Left trackpad"; t: (liveBox.lv.pads || [[false, 0, 0]])[0]; clicked: (liveBox.lv.padClicks || [false])[0] }
                PadView { label: "Right trackpad"; t: (liveBox.lv.pads || [[false, 0, 0], [false, 0, 0]])[1]; clicked: (liveBox.lv.padClicks || [false, false])[1] }
                ColumnLayout {
                    spacing: 6
                    Rectangle {
                        // gyro: the dot leans with how fast you turn / tilt the controller
                        implicitWidth: 90; implicitHeight: 90; radius: 45; color: "transparent"
                        border.width: 2; border.color: liveBox.lv.gyroActive ? theme.accent : theme.controlBorder
                        readonly property var g: liveBox.lv.gyro || [0, 0, 0]
                        Rectangle {
                            width: 16; height: 16; radius: 8; color: liveBox.lv.gyroActive ? theme.accent : theme.textTertiary
                            x: 37 + Math.max(-37, Math.min(37, -parent.g[1] * 20)); y: 37 + Math.max(-37, Math.min(37, -parent.g[0] * 20))
                        }
                    }
                    Txt { text: liveBox.lv.gyroActive ? "Gyro active" : p.cfg.gyro === "off" ? "Gyro off" : "Gyro idle"; font.pixelSize: 11; secondary: true; Layout.alignment: Qt.AlignHCenter }
                }
                Flow {
                    Layout.preferredWidth: 150; spacing: 6
                    Repeater {
                        model: ["L4", "L5", "R4", "R5"]
                        Chip { label: modelData; on: (liveBox.lv.paddles || []).includes(modelData) }
                    }
                }
            }
            RowLayout {
                anchors { left: parent.left; leftMargin: 58; top: parent.top; topMargin: 16 }
                spacing: 24
                Bar { label: "LT"; v: liveBox.lv.lt }
                Stick { v: liveBox.lv.left; pressed: liveBox.lv.buttons.includes("L3") }
                GridLayout {
                    columns: 3; rowSpacing: 4; columnSpacing: 4
                    Item { implicitWidth: 28; implicitHeight: 28 }
                    Chip { label: "▲"; on: liveBox.lv.dpad[1] < 0 }
                    Item { implicitWidth: 28; implicitHeight: 28 }
                    Chip { label: "◀"; on: liveBox.lv.dpad[0] < 0 }
                    Item { implicitWidth: 28; implicitHeight: 28 }
                    Chip { label: "▶"; on: liveBox.lv.dpad[0] > 0 }
                    Item { implicitWidth: 28; implicitHeight: 28 }
                    Chip { label: "▼"; on: liveBox.lv.dpad[1] > 0 }
                }
                Flow {
                    Layout.preferredWidth: 220; spacing: 6
                    Repeater {
                        model: ["A", "B", "X", "Y", "LB", "RB", "View", "Menu", "Steam", "L3", "R3"]
                        Chip { label: modelData; on: liveBox.lv.buttons.includes(modelData) }
                    }
                }
                Stick { v: liveBox.lv.right; pressed: liveBox.lv.buttons.includes("R3") }
                Bar { label: "RT"; v: liveBox.lv.rt }
            }
        }
    }

    SettingCard {
        visible: p.rumbleState !== "" && p.rumbleState !== "busy" && p.rumbleState !== "ok"
        icon: "data-warning"; title: "Rumble test didn't work"; description: p.rumbleState
    }
    SettingCard {
        visible: p.svcEnabled
        icon: "data-information"
        title: "Good to know"
        description: "Games that read controllers through SDL directly may list the Steam Controller twice (the real one and the Xbox pad). That only matters in local multiplayer. Rumble from games is passed through to the controller."
    }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "input-gamepad-symbolic"; title: "Game controllers"; description: "Calibrate and test with KDE's tool"; external: true; clickable: true; onClicked: sh.kcm("kcm_gamecontroller") }
    SettingCard { icon: "steam"; iconMask: false; title: "Steam Input settings"; description: "Layouts for games launched from Steam"; external: true; clickable: true; onClicked: sh.launch("steam steam://open/settings/controller") }
}
