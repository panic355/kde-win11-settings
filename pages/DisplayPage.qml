import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property var displays: []      // brightness (DDC/backlight) displays
    property var outputs: []       // kscreen outputs
    property bool nightLight: false
    property var pendingRevert: null
    property var pendingKeep: null     // Hyprland: saving a kept change (KDE saves by itself)
    property string error: ""

    function loadBrightness() {
        sh.run("for d in $(qdbus6 org.kde.ScreenBrightness | grep '/display'); do i=org.kde.ScreenBrightness.Display; echo \"$d|$(qdbus6 org.kde.ScreenBrightness $d $i.Label)|$(qdbus6 org.kde.ScreenBrightness $d $i.Brightness)|$(qdbus6 org.kde.ScreenBrightness $d $i.MaxBrightness)\"; done", o => {
            if (desk.isHyprland) return
            displays = o.trim().split("\n").filter(l => l).map(l => { const f = l.split("|"); return { path: f[0], label: f[1], value: +f[2], max: +f[3] } })
        })
    }
    function load() {
        if (desk.kind === "") return        // not detected yet: onKindChanged loads
        if (desk.isHyprland) {
            displays = []          // brightness goes through KDE's PowerDevil
            sh.run(desk.hyprHelper + " monitors", o => { try { outputs = JSON.parse(o).sort((a, b) => a.x - b.x || a.y - b.y) } catch (e) {} })
            desk.refreshHypr(() => nightLight = !!(desk.hypr.nightlight && desk.hypr.nightlight.on))
            return
        }
        loadBrightness()
        sh.run("kscreen-doctor -j", o => { try { outputs = JSON.parse(o).outputs.filter(x => x.connected && x.enabled).sort((a, b) => a.priority - b.priority) } catch (e) {} })
        sh.readConfig("kwinrc", "NightColor", "Active", "false", v => nightLight = v === "true")
    }
    Component.onCompleted: load()
    Connections { target: desk; function onKindChanged() { p.load() } }
    // brightness can change behind our back (keyboard keys, the panel applet): re-read it
    // whenever the page or the window comes back into view
    onVisibleChanged: if (visible && desk.isKde) loadBrightness()
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive && desk.isKde) p.loadBrightness() }
    }

    function sizes(o) {
        const seen = {}, out = []
        o.modes.slice().sort((a, b) => b.size.width * b.size.height - a.size.width * a.size.height).forEach(m => {
            const k = m.size.width + " × " + m.size.height
            if (!seen[k]) { seen[k] = 1; out.push(k) }
        })
        return out
    }
    function rates(o, sizeKey) {
        return o.modes.filter(m => m.size.width + " × " + m.size.height === sizeKey)
            .sort((a, b) => b.refreshRate - a.refreshRate)
    }
    function currentMode(o) { return o.modes.find(m => m.id === o.currentModeId) }
    // Hyprland: a kscreen-doctor style change ("scale.1.5", "mode.<id>", "rotation.left",
    // "vrrpolicy.always") → the full monitor rule hypr.py applies
    readonly property var transforms: ({ normal: 0, left: 1, inverted: 2, right: 3 })
    readonly property var vrrs: ({ never: 0, always: 1, automatic: 2 })
    function hyprRule(o, arg) {
        const r = { mode: o.currentModeId, pos: o.pos.x + "x" + o.pos.y, scale: o.scale, transform: o.transform, vrr: o.vrrPolicy }
        const i = arg ? arg.indexOf(".") : -1
        const k = i > 0 ? arg.slice(0, i) : "", v = i > 0 ? arg.slice(i + 1) : ""
        if (k === "mode") r.mode = v
        else if (k === "scale") r.scale = +v
        else if (k === "rotation") r.transform = transforms[v] !== undefined ? transforms[v] : 0
        else if (k === "vrrpolicy") r.vrr = vrrs[v] !== undefined ? vrrs[v] : 0
        return desk.hyprHelper + " monitor " + [o.name, r.mode, r.pos, r.scale, r.transform, r.vrr].map(x => sh.q(String(x))).join(" ")
    }
    function applyDisplay(o, arg, revertArg) {
        error = ""
        if (desk.isHyprland) {
            const cmd = hyprRule(o, arg)
            // without a "keep?" question (VRR) it's saved right away; otherwise only once kept
            sh.run(cmd + (revertArg ? "" : " save"), (out, code, err) => {
                load()
                if (code !== 0) { error = (err || out).trim() || "hyprctl failed (exit code " + code + ")"; return }
                if (revertArg) { pendingRevert = hyprRule(o, null); pendingKeep = cmd + " save"; keepDialog.open() }
                else desk.refreshHypr()
            })
            return
        }
        sh.run("kscreen-doctor output." + o.name + "." + arg, (out, code, err) => {
            load()
            if (code !== 0) { error = (err || out).trim() || "kscreen-doctor failed (exit code " + code + ")"; return }
            // only ask "Keep these display settings?" once the change has actually been applied
            if (revertArg) { pendingRevert = "kscreen-doctor output." + o.name + "." + revertArg; keepDialog.open() }
        })
    }
    function setNightLight(on) {
        nightLight = on
        if (desk.isHyprland) {
            const t = desk.hypr.nightlight && desk.hypr.nightlight.temp ? desk.hypr.nightlight.temp : 4500
            sh.run(desk.hyprHelper + " nightlight " + (on ? "on " : "off ") + t, (o, code, err) => {
                if (code !== 0) error = "Couldn't change night light: " + ((err || o).trim() || "exit code " + code)
                desk.refreshHypr(() => nightLight = !!(desk.hypr.nightlight && desk.hypr.nightlight.on))
            })
            return
        }
        // one shell, in order: KWin must re-read the config only after it has been written
        sh.run("kwriteconfig6 --notify --file kwinrc --group NightColor --key Active --type bool " + (on ? "true" : "false")
               + " && qdbus6 org.kde.KWin /KWin reconfigure", (o, code, err) => {
            if (code !== 0) error = "Couldn't change night light: " + ((err || o).trim() || "exit code " + code)
            sh.readConfig("kwinrc", "NightColor", "Active", "false", v => nightLight = v === "true")
        })
    }
    readonly property var rotations: [["Landscape", "normal", 1], ["Portrait", "left", 2], ["Landscape (flipped)", "inverted", 4], ["Portrait (flipped)", "right", 8]]
    readonly property var scales: [1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 3]
    // the preset scales, plus the output's current one if it isn't a preset (e.g. 115 %)
    function scalesFor(o) {
        const l = scales.slice()
        if (!l.some(s => Math.abs(s - o.scale) < 0.005)) { l.push(o.scale); l.sort((a, b) => a - b) }
        return l
    }

    InfoBar {
        visible: p.error !== ""
        severity: "error"; title: "Couldn't apply display settings"; message: p.error
        FButton { text: "Dismiss"; onClicked: p.error = "" }
    }
    HyprConfigBar {}

    SectionLabel { text: "Brightness & color"; Layout.topMargin: 0 }
    Repeater {
        model: p.displays
        SettingCard {
            icon: "brightness-high-symbolic"
            title: p.displays.length > 1 ? "Brightness — " + modelData.label : "Brightness"
            description: "Adjust the brightness of the built-in display or DDC/CI monitor"
            FSlider {
                implicitWidth: 240
                from: 0; to: modelData.max; stepSize: modelData.max / 100
                value: modelData.value
                onThrottledMoved: sh.run("qdbus6 org.kde.ScreenBrightness " + modelData.path + " org.kde.ScreenBrightness.Display.SetBrightness " + Math.round(value) + " 0", null)
            }
        }
    }
    SettingCard {
        id: nlCard
        icon: "redshift-status-on-symbolic"
        title: "Night light"
        requires: "kde,hyprland"            // KWin's night light, or hyprsunset
        readonly property bool missing: !!(desk.isHyprland && desk.hypr.hyprsunset && !desk.hypr.hyprsunset.installed)
        description: missing ? "Needs hyprsunset, Hyprland's blue-light filter" : "Use warmer colors to help block blue light"
        FButton {
            visible: nlCard.missing
            text: "Install hyprsunset"
            onClicked: installer.install({ name: "hyprsunset", pkgs: "hyprsunset", fp: "" }, ok => desk.refreshHypr())
        }
        Toggle {
            visible: !nlCard.missing
            accessibleName: "Night light"
            checked: p.nightLight
            onToggled: c => p.setNightLight(c)
        }
    }

    Repeater {
        model: p.outputs
        ColumnLayout {
            id: oc
            Layout.fillWidth: true
            spacing: 4
            readonly property var o: modelData
            readonly property var mode: p.currentMode(o)
            readonly property string sizeKey: mode ? mode.size.width + " × " + mode.size.height : ""

            SectionLabel { text: "Scale & layout — " + oc.o.name + (oc.o.priority === 1 ? " (primary)" : "") }
            SettingCard {
                icon: "zoom-fit-best-symbolic"; title: "Scale"
                description: "Change the size of text, apps, and other items"
                FCombo {
                    readonly property var list: p.scalesFor(oc.o)
                    model: list.map(s => Math.round(s * 100) + "%" + (s === 1 ? " (Recommended)" : ""))
                    currentIndex: list.findIndex(s => Math.abs(s - oc.o.scale) < 0.005)
                    onActivated: i => p.applyDisplay(oc.o, "scale." + list[i], "scale." + oc.o.scale)
                }
            }
            SettingCard {
                icon: "view-fullscreen-symbolic"; title: "Display resolution"
                description: "Adjust the resolution to fit your connected display"
                FCombo {
                    model: p.sizes(oc.o)
                    currentIndex: model.indexOf(oc.sizeKey)
                    onActivated: i => {
                        const m = p.rates(oc.o, model[i])[0]
                        p.applyDisplay(oc.o, "mode." + m.id, "mode." + oc.o.currentModeId)
                    }
                }
            }
            SettingCard {
                icon: "speedometer-symbolic"; title: "Refresh rate"
                description: "A higher rate gives smoother motion"
                FCombo {
                    readonly property var rs: p.rates(oc.o, oc.sizeKey)
                    model: rs.map(m => (Math.round(m.refreshRate * 100) / 100) + " Hz")
                    currentIndex: rs.findIndex(m => m.id === oc.o.currentModeId)
                    onActivated: i => p.applyDisplay(oc.o, "mode." + rs[i].id, "mode." + oc.o.currentModeId)
                }
            }
            SettingCard {
                icon: "object-rotate-right-symbolic"; title: "Display orientation"
                FCombo {
                    model: p.rotations.map(r => r[0])
                    currentIndex: Math.max(0, p.rotations.findIndex(r => r[2] === oc.o.rotation))
                    onActivated: i => {
                        const prev = p.rotations.find(r => r[2] === oc.o.rotation) || p.rotations[0]
                        p.applyDisplay(oc.o, "rotation." + p.rotations[i][1], "rotation." + prev[1])
                    }
                }
            }
            SettingCard {
                icon: "games-config-options-symbolic"; title: "Adaptive sync (VRR)"
                description: "Reduce tearing in games and video"
                FCombo {
                    model: ["Never", "Always", "Automatic"]
                    currentIndex: oc.o.vrrPolicy
                    onActivated: i => p.applyDisplay(oc.o, "vrrpolicy." + ["never", "always", "automatic"][i], null)
                }
            }
        }
    }

    SectionLabel { text: "Related settings" }
    SettingCard { requires: "kde"; icon: "monitor-symbolic"; title: "Advanced display"; description: "Arrange monitors, HDR, color profile, overscan"; external: true; clickable: true; onClicked: sh.kcm("kcm_kscreen") }
    SettingCard { requires: "kde"; icon: "redshift-status-on-symbolic"; title: "Night light schedule"; description: "Color temperature, sunset to sunrise"; external: true; clickable: true; onClicked: sh.kcm("kcm_nightlight") }

    // Win11-style "Keep these display settings?" dialog
    Popup {
        id: keepDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        closePolicy: Popup.NoAutoClose
        width: 460; padding: 0
        property int secs: 15
        onOpened: { secs = 15; countdown.start() }
        onClosed: countdown.stop()
        Timer { id: countdown; interval: 1000; repeat: true; onTriggered: { if (--keepDialog.secs <= 0) revertBtn.clicked() } }
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.4) }
        background: Rectangle { color: theme.popup; radius: 8; border.color: theme.controlBorder }
        contentItem: ColumnLayout {
            spacing: 0
            ColumnLayout {
                Layout.margins: 24; spacing: 12
                Txt { text: "Keep these display settings?"; font.pixelSize: 20; font.weight: Font.DemiBold }
                Txt { text: "Reverting to previous display settings in " + keepDialog.secs + " seconds."; Layout.fillWidth: true; wrapMode: Text.Wrap }
            }
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 80; color: theme.window; radius: 8
                RowLayout {
                    anchors.fill: parent; anchors.margins: 24; spacing: 8
                    FButton { text: "Keep changes"; accent: true; Layout.fillWidth: true; onClicked: { if (p.pendingKeep) sh.run(p.pendingKeep, () => desk.refreshHypr()); p.pendingKeep = null; p.pendingRevert = null; keepDialog.close() } }
                    FButton { id: revertBtn; text: "Revert"; Layout.fillWidth: true; onClicked: { if (p.pendingRevert) sh.run(p.pendingRevert, () => p.load()); p.pendingKeep = null; p.pendingRevert = null; keepDialog.close() } }
                }
            }
        }
    }
}
