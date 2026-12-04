import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property var displays: []      // brightness (DDC/backlight) displays
    property var outputs: []       // kscreen outputs
    property bool nightLight: false
    // strength (color temperature) and schedule: "constant" | "sun" (KDE only) | "times"
    property int nightTemp: 4500
    property string nightMode: "constant"
    property string nightStart: "20:00"
    property string nightEnd: "07:00"
    property var kwinModes: []          // KDE: the Mode choices this KWin knows
    readonly property string kwinSun: kwinModes.indexOf("DarkLight") >= 0 ? "DarkLight" : "Automatic"
    function readNight() {
        if (desk.isHyprland) {
            const nl = desk.hypr.nightlight || {}
            nightLight = !!nl.on; nightTemp = nl.temp || 4500
            nightMode = nl.schedule ? "times" : "constant"
            if (nl.schedule) { nightStart = nl.schedule.start; nightEnd = nl.schedule.end }
            return
        }
        // KWin's modes differ by version: 6.8 has Constant and DarkLight (Plasma's day/night
        // cycle); older ones Automatic, Location, Timings and Constant. Ask its own schema.
        sh.run("sed -n '/name=\"Mode\"/,/<\\/entry>/s/.*<choice name=\"\\([A-Za-z]*\\)\".*/\\1/p' /usr/share/config.kcfg/nightlightsettings.kcfg 2>/dev/null | tr '\\n' ' '; echo;"
             + " for k in Active Mode NightTemperature EveningBeginFixed MorningBeginFixed; do kreadconfig6 --file kwinrc --group NightColor --key $k; echo; done", o => {
            const all = o.split("\n")
            kwinModes = all[0].trim().split(" ").filter(x => x)
            const l = all.slice(1).filter((x, i) => i % 2 === 0)
            const hm = s => s && s.length >= 3 ? s.slice(0, -2).padStart(2, "0") + ":" + s.slice(-2) : ""
            nightLight = l[0] === "true"
            nightMode = l[1] === "Constant" ? "constant" : l[1] === "Timings" ? "times" : "sun"
            nightTemp = +l[2] || 4500
            nightStart = hm(l[3]) || "18:00"; nightEnd = hm(l[4]) || "06:00"
        })
    }
    // strength as Windows shows it: 0 % (no change) … 100 % (warmest)
    function strengthOf(t) { return Math.round((6500 - t) / (6500 - 1900) * 100) }
    function tempOf(s) { return Math.round((6500 - s / 100 * (6500 - 1900)) / 100) * 100 }
    function validTime(t) { return /^([01]?\d|2[0-3]):[0-5]\d$/.test(t) }
    function setNight(on, temp, mode, start, end) {
        const changedMode = mode !== nightMode || (mode === "times" && (start !== nightStart || end !== nightEnd))
        error = ""
        nightLight = on; nightTemp = temp; nightMode = mode; nightStart = start; nightEnd = end
        if (desk.isHyprland) {
            const sch = mode === "times" ? " " + sh.q(start) + " " + sh.q(end) : ""
            sh.run(desk.hyprHelper + " nightlight " + (on ? "on " : "off ") + temp + sch, (o, code, err) => {
                if (code !== 0) error = "Couldn't change night light: " + ((err || o).trim() || "exit code " + code)
                desk.refreshHypr(() => p.readNight())
            })
            return
        }
        const w = (k, v) => "kwriteconfig6 --notify --file kwinrc --group NightColor --key " + k + " " + sh.q(v) + " && "
        // the mode only when the schedule itself changed: writing it every time would replace
        // a mode set elsewhere (manual location…) with ours
        let cmd = w("Active", on ? "true" : "false") + w("NightTemperature", String(temp))
        if (changedMode) {
            cmd += w("Mode", mode === "constant" ? "Constant" : mode === "times" ? "Timings" : kwinSun)
            if (mode === "times") cmd += w("EveningBeginFixed", start.replace(":", "").padStart(4, "0")) + w("MorningBeginFixed", end.replace(":", "").padStart(4, "0"))
        }
        sh.run(cmd + "qdbus6 org.kde.KWin /KWin reconfigure", (o, code, err) => {
            if (code !== 0) error = "Couldn't change night light: " + ((err || o).trim() || "exit code " + code)
            p.readNight()
        })
    }
    property var pendingRevert: null
    property var pendingKeep: null     // Hyprland: saving a kept change (KDE saves by itself)
    property string error: ""

    function loadBrightness() {
        sh.run("for d in $(qdbus6 org.kde.ScreenBrightness | grep '/display'); do i=org.kde.ScreenBrightness.Display; echo \"$d|$(qdbus6 org.kde.ScreenBrightness $d $i.Label)|$(qdbus6 org.kde.ScreenBrightness $d $i.Brightness)|$(qdbus6 org.kde.ScreenBrightness $d $i.MaxBrightness)\"; done", o => {
            if (desk.isHyprland) return
            displays = o.trim().split("\n").filter(l => l).map(l => { const f = l.split("|"); return { path: f[0], label: f[1], value: +f[2], max: +f[3] } })
        })
    }
    // outside Plasma: external monitors over DDC/CI with ddcutil ({ bus, label, value, max })
    function loadDdc() {
        sh.run("command -v ddcutil >/dev/null || exit 0; ddcutil detect --brief 2>/dev/null | awk '/I2C bus:/{b=$3} /DRM connector:/{c=$3} /Monitor:/{sub(/^ *Monitor: */,\"\"); print b\"|\"c\"|\"$0}'"
             + " | while IFS='|' read -r b c m; do n=${b#/dev/i2c-}; v=$(ddcutil --bus \"$n\" getvcp 10 --brief 2>/dev/null); set -- $v;"
             + " [ \"$1\" = VCP ] && echo \"$n|${c#card*-}|$m|$4|$5\"; done", o => {
            if (!desk.isHyprland) return
            displays = o.trim().split("\n").filter(l => l).map(l => {
                const f = l.split("|"), mon = (f[2] || "").split(":")
                return { bus: f[0], label: f[1] + (mon[1] ? " (" + mon[1] + ")" : ""), value: +f[3], max: +f[4] || 100 }
            })
        })
    }
    function setBrightness(d, v) {
        if (d.bus) sh.run("flock \"${XDG_RUNTIME_DIR:-/tmp}/kws-ddc.lock\" ddcutil --noverify --bus " + sh.q(d.bus) + " setvcp 10 " + Math.round(v), null)
        else sh.run("qdbus6 org.kde.ScreenBrightness " + d.path + " org.kde.ScreenBrightness.Display.SetBrightness " + Math.round(v) + " 0", null)
    }
    function load() {
        if (desk.kind === "") return        // not detected yet: onKindChanged loads
        if (desk.isHyprland) {
            displays = []
            loadDdc()
            sh.run(desk.hyprHelper + " monitors", o => { try { outputs = JSON.parse(o).sort((a, b) => a.x - b.x || a.y - b.y) } catch (e) {} })
            desk.refreshHypr(() => p.readNight())
            return
        }
        loadBrightness()
        sh.run("kscreen-doctor -j", o => { try { outputs = JSON.parse(o).outputs.filter(x => x.connected && x.enabled).sort((a, b) => a.priority - b.priority) } catch (e) {} })
        readNight()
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
        if (k === "position") r.pos = v.replace(",", "x")
        else if (k === "mode") r.mode = v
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
    // ---- arrangement (Windows' "Rearrange your displays") ----
    // logical size: the mode's pixels / scale, turned for portrait
    function logicalOf(o) {
        const m = currentMode(o) || { size: { width: 1920, height: 1080 } }
        const portrait = [2, 8, 32, 128].indexOf(o.rotation) >= 0      // KScreen: left/right, and flipped ones
        const w = m.size.width / (o.scale || 1), h = m.size.height / (o.scale || 1)
        return { w: Math.round(portrait ? h : w), h: Math.round(portrait ? w : h) }
    }
    // numbered left to right, top to bottom (also what Identify shows)
    readonly property var numbered: outputs.slice().sort((a, b) => a.pos.x - b.pos.x || a.pos.y - b.pos.y).map(o => o.name)
    // every display reachable from every other through shared edges (else the mouse can't get there)
    function touching(a, b) {
        const xOverlap = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x)
        const yOverlap = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y)
        return (xOverlap > 0 && (a.y + a.h === b.y || b.y + b.h === a.y)) || (yOverlap > 0 && (a.x + a.w === b.x || b.x + b.w === a.x))
    }
    function connected(rects) {
        const seen = [0]
        for (let k = 0; k < seen.length; k++)
            rects.forEach((r, j) => { if (seen.indexOf(j) < 0 && touching(rects[seen[k]], r)) seen.push(j) })
        return seen.length === rects.length
    }
    function overlaps(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h }
    // where a dropped monitor goes: touching the nearest other monitor's edge, lined up with its
    // top/bottom (or left/right) when close, never overlapping; then shifted so the top-left is 0,0
    function snap(rects, i, nx, ny) {
        const r = rects[i], others = rects.filter((_, j) => j !== i)
        if (!others.length) return rects
        const near = (a, b) => Math.abs(a - b) < 80
        const cands = []
        for (const o of others) {
            const mY = Math.min(100, r.h / 4, o.h / 4), mX = Math.min(100, r.w / 4, o.w / 4)
            let y = Math.max(o.y - r.h + mY, Math.min(ny, o.y + o.h - mY))
            if (near(y, o.y)) y = o.y; else if (near(y + r.h, o.y + o.h)) y = o.y + o.h - r.h
            let x = Math.max(o.x - r.w + mX, Math.min(nx, o.x + o.w - mX))
            if (near(x, o.x)) x = o.x; else if (near(x + r.w, o.x + o.w)) x = o.x + o.w - r.w
            cands.push({ x: o.x + o.w, y: y }, { x: o.x - r.w, y: y }, { x: x, y: o.y + o.h }, { x: x, y: o.y - r.h })
        }
        let best = null, bestD = Infinity
        for (const c of cands) {
            const moved = Object.assign({}, r, c)
            if (others.some(o => overlaps(moved, o))) continue
            if (!connected(rects.map((x, j) => j === i ? moved : x))) continue   // would cut another display off
            const d = Math.hypot(c.x - nx, c.y - ny)
            if (d < bestD) { bestD = d; best = c }
        }
        if (!best) return rects
        const out = rects.map((x, j) => j === i ? Object.assign({}, x, best) : Object.assign({}, x))
        const minX = Math.min(...out.map(x => x.x)), minY = Math.min(...out.map(x => x.y))
        return out.map(x => Object.assign(x, { x: Math.round(x.x - minX), y: Math.round(x.y - minY) }))
    }
    function applyArrangement(rects) {
        error = ""
        const changed = rects.filter(r => { const o = outputs.find(x => x.name === r.name); return o && (o.pos.x !== r.x || o.pos.y !== r.y) })
        if (!changed.length) return
        if (desk.isHyprland) {
            const cmd = rects.map(r => hyprRule(outputs.find(x => x.name === r.name), "position." + r.x + "," + r.y)).join(" && ")
            const revert = outputs.map(o => hyprRule(o, null)).join(" && ")
            sh.run(cmd, (out, code, err) => {
                load()
                if (code !== 0) { error = (err || out).trim() || "hyprctl failed (exit code " + code + ")"; sh.run(revert, () => load()); return }
                pendingRevert = revert
                pendingKeep = rects.map(r => hyprRule(outputs.find(x => x.name === r.name), "position." + r.x + "," + r.y) + " save").join(" && ")
                keepDialog.open()
            })
            return
        }
        const args = rects.map(r => "output." + r.name + ".position." + r.x + "," + r.y).join(" ")
        const revert = "kscreen-doctor " + outputs.map(o => "output." + o.name + ".position." + o.pos.x + "," + o.pos.y).join(" ")
        sh.run("kscreen-doctor " + args, (out, code, err) => {
            load()
            if (code !== 0) { error = (err || out).trim() || "kscreen-doctor failed (exit code " + code + ")"; return }
            pendingRevert = revert; keepDialog.open()
        })
    }
    function setNightLight(on) { setNight(on, nightTemp, nightMode, nightStart, nightEnd) }
    readonly property var rotations: [["Landscape", "normal", 1], ["Portrait", "left", 2], ["Landscape (flipped)", "inverted", 4], ["Portrait (flipped)", "right", 8]]
    readonly property var scales: [0.75, 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 3]   // below 100 %: Plasma and Hyprland allow it (Windows doesn't)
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
    IdentifyScreens { id: identify }

    // ---- Rearrange your displays ----
    Rectangle {
        id: arr
        visible: p.outputs.length > 0
        Layout.fillWidth: true
        implicitHeight: arrCol.implicitHeight + 32
        radius: theme.radius; color: theme.card; border.color: theme.cardBorder
        property var rects: []          // { name, x, y, w, h } logical; edited copy of the outputs
        property string selected: ""
        readonly property bool dirty: rects.some(r => { const o = p.outputs.find(x => x.name === r.name); return o && (o.pos.x !== r.x || o.pos.y !== r.y) })
        function reset() {
            rects = p.outputs.map(o => Object.assign({ name: o.name, x: o.pos.x, y: o.pos.y }, p.logicalOf(o)))
            // like Windows: one display is always selected, and its settings are the ones shown
            if (!p.outputs.some(o => o.name === selected)) selected = p.numbered[0] || ""
        }
        function focusSelected() {
            for (let i = 0; i < tiles.count; i++) { const t = tiles.itemAt(i); if (t && t.modelData.name === selected) t.forceActiveFocus() }
        }
        function step(d) {
            const i = p.numbered.indexOf(selected)
            selected = p.numbered[Math.max(0, Math.min(p.numbered.length - 1, i + d))] || selected
        }
        Connections { target: p; function onOutputsChanged() { arr.reset() } }
        readonly property real minX: rects.length ? Math.min(...rects.map(r => r.x)) : 0
        readonly property real minY: rects.length ? Math.min(...rects.map(r => r.y)) : 0
        readonly property real spanW: rects.length ? Math.max(...rects.map(r => r.x + r.w)) - minX : 1
        readonly property real spanH: rects.length ? Math.max(...rects.map(r => r.y + r.h)) - minY : 1
        ColumnLayout {
            id: arrCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 12
            Txt {
                text: p.outputs.length > 1 ? "Select a display to change its settings. Drag displays to rearrange them."
                                           : "One display connected"
                secondary: true; wrapMode: Text.Wrap; Layout.fillWidth: true
            }
            Item {
                id: area
                Layout.fillWidth: true
                implicitHeight: 220
                // tiles at 75 % of the space so there's room to drag around them
                readonly property real sc: Math.min(width * 0.75 / arr.spanW, height * 0.75 / arr.spanH)
                readonly property real offX: (width - arr.spanW * sc) / 2
                readonly property real offY: (height - arr.spanH * sc) / 2
                Repeater {
                    id: tiles
                    model: arr.rects
                    Rectangle {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property int num: p.numbered.indexOf(modelData.name) + 1
                        x: area.offX + (modelData.x - arr.minX) * area.sc
                        y: area.offY + (modelData.y - arr.minY) * area.sc
                        width: modelData.w * area.sc - 4; height: modelData.h * area.sc - 4
                        radius: 6
                        color: arr.selected === modelData.name ? theme.accent : theme.control
                        border.color: arr.selected === modelData.name ? theme.accent : theme.controlBorder
                        border.width: 2
                        z: drag.drag.active ? 2 : 1
                        Accessible.role: Accessible.Button
                        Accessible.name: "Display " + num + ", " + modelData.name + (arr.selected === modelData.name ? ", selected" : "")
                        Accessible.onPressAction: arr.selected = modelData.name
                        activeFocusOnTab: true
                        Keys.onReturnPressed: arr.selected = modelData.name
                        Keys.onSpacePressed: arr.selected = modelData.name
                        Keys.onLeftPressed: { arr.step(-1); arr.focusSelected() }
                        Keys.onRightPressed: { arr.step(1); arr.focusSelected() }
                        onActiveFocusChanged: if (activeFocus) arr.selected = modelData.name
                        FocusRing { visible: tile.activeFocus }
                        Txt {
                            anchors.centerIn: parent
                            text: tile.num; font.pixelSize: Math.max(18, Math.min(parent.height * 0.4, 44)); font.weight: Font.DemiBold
                            color: arr.selected === modelData.name ? theme.accentText : theme.text
                        }
                        Txt {
                            anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 4 }
                            text: modelData.name; font.pixelSize: 11
                            color: arr.selected === modelData.name ? theme.accentText : theme.textSecondary
                        }
                        MouseArea {
                            id: drag
                            anchors.fill: parent
                            cursorShape: p.outputs.length > 1 ? Qt.OpenHandCursor : Qt.ArrowCursor
                            drag.target: p.outputs.length > 1 ? tile : null
                            drag.threshold: 4
                            onPressed: arr.selected = tile.modelData.name
                            onReleased: if (drag.drag.active || tile.x !== area.offX + (tile.modelData.x - arr.minX) * area.sc) {
                                const lx = (tile.x - area.offX) / area.sc + arr.minX, ly = (tile.y - area.offY) / area.sc + arr.minY
                                arr.rects = p.snap(arr.rects, tile.index, lx, ly)
                                // dragging broke the tile's position bindings, and the Repeater doesn't
                                // rebuild when the snapped layout equals the old one: bind again
                                tile.x = Qt.binding(() => area.offX + (tile.modelData.x - arr.minX) * area.sc)
                                tile.y = Qt.binding(() => area.offY + (tile.modelData.y - arr.minY) * area.sc)
                            }
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                FButton {
                    text: "Identify"
                    onClicked: identify.show(p.outputs.map(o => ({ screen: o.name, label: String(p.numbered.indexOf(o.name) + 1) })))
                }
                Item { Layout.fillWidth: true }
                FButton { visible: arr.dirty; text: "Cancel"; onClicked: arr.reset() }
                FButton { visible: arr.dirty; text: "Apply"; accent: true; onClicked: p.applyArrangement(arr.rects) }
            }
        }
    }
    SettingCard {
        id: mainCard
        readonly property var sel: p.outputs.find(o => o.name === arr.selected) || null
        visible: desk.isKde && p.outputs.length > 1 && !!sel
        requires: "kde"
        icon: "monitor-symbolic"; title: "Make this my main display"
        description: sel ? "Display " + (p.numbered.indexOf(sel.name) + 1) + " (" + sel.name + ") gets the taskbar and new windows first" : ""
        Toggle {
            accessibleName: "Make this my main display"
            checked: !!mainCard.sel && mainCard.sel.priority === 1
            enabled: !checked
            onToggled: c => { if (c && mainCard.sel) sh.run("kscreen-doctor output." + mainCard.sel.name + ".priority.1", (o, code, err) => {
                if (code !== 0) p.error = (err || o).trim() || "kscreen-doctor failed"
                p.load()
            }) }
        }
    }

    SectionLabel { text: "Brightness & color" }
    Repeater {
        model: p.displays
        SettingCard {
            icon: "brightness-high-symbolic"
            title: p.displays.length > 1 ? "Brightness — " + modelData.label : "Brightness"
            description: modelData.bus ? "External monitor, set over DDC/CI" : "Adjust the brightness of the built-in display or DDC/CI monitor"
            FSlider {
                implicitWidth: 240
                from: 0; to: modelData.max; stepSize: modelData.max / 100
                value: modelData.value
                onThrottledMoved: p.setBrightness(modelData, value)
            }
        }
    }
    ExpanderCard {
        id: nlCard
        icon: "redshift-status-on-symbolic"
        title: "Night light"
        requires: "kde,hyprland"            // KWin's night light, or hyprsunset
        readonly property bool missing: !!(desk.isHyprland && desk.hypr.hyprsunset && !desk.hypr.hyprsunset.installed)
        description: missing ? "Needs hyprsunset, Hyprland's blue-light filter"
                   : desk.hypr.nightlight && desk.hypr.nightlight.ii ? (!p.nightLight ? "illogical-impulse's night light · off"
                       : p.nightMode === "times" ? "illogical-impulse's night light · on from " + p.nightStart + " to " + p.nightEnd : "illogical-impulse's night light · on")
                   : !p.nightLight ? "Use warmer colors to help block blue light"
                   : p.nightMode === "times" ? "On from " + p.nightStart + " to " + p.nightEnd
                   : p.nightMode === "sun" ? "On from sunset to sunrise" : "On"
        header: Row {
            spacing: 8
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
        SettingCard {
            indent: true; title: "Strength"
            description: Math.round(nlStrength.value) + " % · " + p.tempOf(nlStrength.value) + " K"
            FSlider {
                id: nlStrength
                implicitWidth: 240
                from: 0; to: 100; stepSize: 1
                value: p.strengthOf(p.nightTemp)
                onMoved: nlTimer.restart()
                Timer { id: nlTimer; interval: 400; onTriggered: p.setNight(p.nightLight, p.tempOf(nlStrength.value), p.nightMode, p.nightStart, p.nightEnd) }
            }
        }
        SettingCard {
            id: nlSched
            indent: true; title: "Schedule night light"
            readonly property var modes: desk.isHyprland ? [["Always on", "constant"], ["Set hours", "times"]]
                : [["Always on", "constant"], [p.kwinSun === "DarkLight" ? "Follow day and night" : "Sunset to sunrise", "sun"]]
                  .concat(p.kwinModes.indexOf("Timings") >= 0 ? [["Set hours", "times"]] : [])
            FCombo {
                model: nlSched.modes.map(m => m[0])
                currentIndex: Math.max(0, nlSched.modes.findIndex(m => m[1] === p.nightMode))
                onActivated: i => p.setNight(p.nightLight, p.nightTemp, nlSched.modes[i][1], p.nightStart, p.nightEnd)
            }
        }
        SettingCard {
            indent: true; title: "Hours"; visible: p.nightMode === "times"
            description: p.validTime(nlFrom.text) && p.validTime(nlTo.text) ? "Turn on, then turn off (24-hour clock)" : "Use times like 21:00"
            FTextField { id: nlFrom; Accessible.name: "Turn night light on at"; implicitWidth: 90; text: p.nightStart; placeholderText: "21:00"; onEditingFinished: if (p.validTime(text) && text !== p.nightStart) p.setNight(p.nightLight, p.nightTemp, "times", text, p.nightEnd) }
            Txt { text: "to"; secondary: true }
            FTextField { id: nlTo; Accessible.name: "Turn night light off at"; implicitWidth: 90; text: p.nightEnd; placeholderText: "07:00"; onEditingFinished: if (p.validTime(text) && text !== p.nightEnd) p.setNight(p.nightLight, p.nightTemp, "times", p.nightStart, text) }
        }
    }

    Repeater {
        model: p.outputs
        ColumnLayout {
            id: oc
            visible: p.outputs.length < 2 || modelData.name === arr.selected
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
    SettingCard { requires: "kde"; icon: "redshift-status-on-symbolic"; title: "More night light settings"; description: "Location, transition length"; external: true; clickable: true; onClicked: sh.kcm("kcm_nightlight") }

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
