import QtQuick
import QtQuick.Layouts
import "../components"

// Builds a Steam "Launch options" string from the tools that are installed.
Page {
    id: p
    property var have: ({})        // tool -> installed
    property var o: ({             // current selections (saved between visits)
        mangohud: false, gamemode: false, vkbasalt: false, opti: false,
        wayland: false, hdr: false, nvapi: false, fsr4: false, log: false,
        gs: false, gsW: 0, gsH: 0, gsR: 0, gsRenderW: 0, gsRenderH: 0, gsFilter: "", gsFull: true, gsVrr: false, gsHdr: false,
        extra: ""
    })
    property bool ready: false

    Component.onCompleted: {
        sh.run("for t in mangohud gamemoderun gamescope; do command -v $t >/dev/null && echo $t; done; ls /usr/share/vulkan/implicit_layer.d/vkBasalt* >/dev/null 2>&1 && echo vkbasalt;"
             + " [ -x \"$HOME/.local/share/goverlay/gameconfig/global/bgmod\" ] && echo \"bgmod:$HOME/.local/share/goverlay/gameconfig/global/bgmod\";"
             + " echo ---; kscreen-doctor -j", out => {
            const parts = out.split("---\n")
            const h = {}
            parts[0].trim().split("\n").forEach(t => { if (t.startsWith("bgmod:")) { h.bgmod = true; bgmodPath = t.slice(6) } else if (t) h[t] = true })
            have = h
            // default Gamescope output to the primary monitor
            try {
                const prim = JSON.parse(parts[1]).outputs.filter(x => x.enabled).sort((a, b) => a.priority - b.priority)[0]
                const m = prim.modes.find(x => x.id === prim.currentModeId)
                monitor = { w: m.size.width, h: m.size.height, r: Math.round(m.refreshRate) }
            } catch (e) {}
            sh.readConfig("kde-win11-settingsrc", "LaunchOptions", "State", "", v => {
                try { if (v) o = Object.assign({}, o, JSON.parse(v)) } catch (e) {}
                ready = true
            })
        })
    }
    property var monitor: ({ w: 1920, h: 1080, r: 60 })
    property string bgmodPath: ""
    function set(key, value) {
        const n = Object.assign({}, o); n[key] = value; o = n
        if (ready) sh.writeConfig("kde-win11-settingsrc", "LaunchOptions", "State", JSON.stringify(o), null)
    }

    readonly property bool renderBoth: !!o.gsRenderW && !!o.gsRenderH
    readonly property bool renderHalf: !renderBoth && (!!o.gsRenderW || !!o.gsRenderH)
    readonly property string command: {
        const env = [], wrap = []
        if (o.wayland) env.push("PROTON_ENABLE_WAYLAND=1")
        if (o.hdr) env.push("PROTON_ENABLE_HDR=1", "DXVK_HDR=1")
        if (o.nvapi) env.push("PROTON_ENABLE_NVAPI=1")
        if (o.fsr4) env.push("PROTON_FSR4_UPGRADE=1")
        if (o.log) env.push("PROTON_LOG=1")
        if (o.vkbasalt && have.vkbasalt) env.push("ENABLE_VKBASALT=1")
        const useGs = o.gs && have.gamescope
        if (useGs) {
            const g = ["gamescope"]
            g.push("-W", o.gsW || monitor.w, "-H", o.gsH || monitor.h)
            // Gamescope needs both render dimensions; a single one is ignored (see the hint below)
            if (renderBoth) g.push("-w", o.gsRenderW, "-h", o.gsRenderH)
            g.push("-r", o.gsR || monitor.r)
            if (o.gsFilter) g.push("-F", o.gsFilter)
            if (o.gsFull) g.push("-f")
            if (o.gsVrr) g.push("--adaptive-sync")
            if (o.gsHdr) g.push("--hdr-enabled")
            // Proton's Wayland driver needs a Wayland socket inside gamescope
            if (o.wayland) g.push("--expose-wayland")
            // inside gamescope, mangoapp replaces the mangohud layer
            if (o.mangohud && have.mangohud) g.push("--mangoapp")
            g.push("--")
            wrap.push(g.join(" "))
        }
        if (o.gamemode && have.gamemoderun) wrap.push("gamemoderun")
        if (o.mangohud && have.mangohud && !useGs) wrap.push("mangohud")
        // GOverlay's wrapper goes right before the game so it sees the game's own command
        if (o.opti && have.bgmod) wrap.push("\"" + bgmodPath + "\"")
        return env.concat(wrap).concat(["%command%"]).concat(o.extra ? [o.extra] : []).join(" ")
    }

    component OptionCard: SettingCard {
        id: oc
        property string key
        property string tool: ""          // required tool; empty = always available
        property string about: ""
        readonly property bool toolInstalled: tool === "" || !!p.have[tool]
        opacity: toolInstalled ? 1 : 0.55
        description: toolInstalled ? about : "Not installed, so it's left out of the command" + (about ? " · " + about : "")
        Toggle { accessibleName: oc.title; enabled: oc.toolInstalled; checked: !!p.o[oc.key] && oc.toolInstalled; onToggled: c => p.set(oc.key, c) }
    }

    // result
    Rectangle {
        Layout.fillWidth: true; implicitHeight: res.implicitHeight + 40; Layout.bottomMargin: 8
        radius: theme.radius; color: theme.card; border.color: theme.accent; border.width: 1
        ColumnLayout {
            id: res
            anchors.fill: parent; anchors.margins: 20; spacing: 10
            Txt { text: "Paste into Steam → right-click a game → Properties → Launch options"; secondary: true; font.pixelSize: 12 }
            RowLayout {
                spacing: 12
                TextEdit {
                    id: cmdText
                    Layout.fillWidth: true
                    text: p.command; readOnly: true; selectByMouse: true; wrapMode: TextEdit.WrapAnywhere
                    color: theme.text; selectionColor: theme.accent
                    font.family: "monospace"; font.pixelSize: 14
                }
                FButton {
                    id: copyBtn; text: "Copy"; accent: true
                    onClicked: { cmdText.selectAll(); cmdText.copy(); cmdText.deselect(); text = "Copied ✓"; resetCopy.restart() }
                    Timer { id: resetCopy; interval: 2000; onTriggered: copyBtn.text = "Copy" }
                }
            }
        }
    }

    SectionLabel { text: "Tools" }
    OptionCard { key: "mangohud"; tool: "mangohud"; icon: "speedometer-symbolic"; title: "MangoHud overlay"; about: "FPS and hardware stats in game" + (p.o.opti && p.have.bgmod ? " · not needed with OptiScaler: GOverlay's launcher turns MangoHud on itself (set in GOverlay)" : "") }
    OptionCard { key: "gamemode"; tool: "gamemoderun"; icon: "computer-symbolic"; title: "GameMode"; about: "Performance CPU governor and priority while playing" }
    OptionCard { key: "vkbasalt"; tool: "vkbasalt"; icon: "color-picker-symbolic"; title: "vkBasalt"; about: "Sharpening and anti-aliasing post-processing" }
    OptionCard { key: "opti"; tool: "bgmod"; icon: "image-resize-symbolic"; title: "OptiScaler"; about: "FSR 4, XeSS or DLSS and frame generation, through GOverlay's launcher · set up on the OptiScaler page" }

    SectionLabel { text: "Gamescope" }
    OptionCard { key: "gs"; tool: "gamescope"; icon: "monitor-symbolic"; title: "Run inside Gamescope"; about: "Upscaling, frame pacing and HDR in a nested compositor" }
    ColumnLayout {
        visible: p.o.gs && !!p.have.gamescope
        Layout.fillWidth: true; spacing: 4
        SettingCard {
            icon: "view-fullscreen-symbolic"; title: "Output resolution"; description: "Defaults to your primary monitor (" + p.monitor.w + "×" + p.monitor.h + " @ " + p.monitor.r + " Hz)"
            FTextField { implicitWidth: 80; placeholderText: p.monitor.w; text: p.o.gsW || ""; inputMethodHints: Qt.ImhDigitsOnly; onEditingFinished: p.set("gsW", parseInt(text) || 0) }
            Txt { text: "×" }
            FTextField { implicitWidth: 80; placeholderText: p.monitor.h; text: p.o.gsH || ""; inputMethodHints: Qt.ImhDigitsOnly; onEditingFinished: p.set("gsH", parseInt(text) || 0) }
        }
        SettingCard {
            icon: "zoom-fit-best-symbolic"; title: "Game render resolution"; description: p.renderHalf ? "Enter both width and height; with only one, it's ignored and the game renders at output resolution"
                                     : "Lower than output to upscale. Leave empty to render at output resolution"
            FTextField { implicitWidth: 80; placeholderText: "width"; text: p.o.gsRenderW || ""; inputMethodHints: Qt.ImhDigitsOnly; onEditingFinished: p.set("gsRenderW", parseInt(text) || 0) }
            Txt { text: "×" }
            FTextField { implicitWidth: 80; placeholderText: "height"; text: p.o.gsRenderH || ""; inputMethodHints: Qt.ImhDigitsOnly; onEditingFinished: p.set("gsRenderH", parseInt(text) || 0) }
        }
        SettingCard {
            icon: "image-resize-symbolic"; title: "Upscaling filter"
            FCombo {
                readonly property var opts: [["Default (linear)", ""], ["AMD FSR", "fsr"], ["NVIDIA NIS", "nis"], ["Nearest", "nearest"], ["Pixel (integer)", "pixel"]]
                model: opts.map(x => x[0]); currentIndex: Math.max(0, opts.findIndex(x => x[1] === p.o.gsFilter))
                onActivated: i => p.set("gsFilter", opts[i][1])
            }
        }
        SettingCard {
            icon: "speedometer-symbolic"; title: "Refresh rate"
            FCombo {
                readonly property var opts: [0, 60, 75, 90, 120, 144, 165, 240]
                model: opts.map(r => r === 0 ? "Monitor (" + p.monitor.r + " Hz)" : r + " Hz"); currentIndex: Math.max(0, opts.indexOf(p.o.gsR))
                onActivated: i => p.set("gsR", opts[i])
            }
        }
        OptionCard { key: "gsFull"; icon: "view-fullscreen-symbolic"; title: "Fullscreen" }
        OptionCard { key: "gsVrr"; icon: "monitor-symbolic"; title: "Adaptive sync (VRR)" }
        OptionCard { key: "gsHdr"; icon: "brightness-high-symbolic"; title: "HDR" }
    }

    SectionLabel { text: "Proton" }
    OptionCard { key: "wayland"; icon: "window-symbolic"; title: "Native Wayland"; about: "PROTON_ENABLE_WAYLAND · Proton 10+, avoids XWayland" + (p.o.gs && p.have.gamescope ? " · adds --expose-wayland to Gamescope" : "") }
    OptionCard { key: "hdr"; icon: "brightness-high-symbolic"; title: "HDR"; about: "PROTON_ENABLE_HDR + DXVK_HDR · needs native Wayland or Gamescope" }
    OptionCard { key: "nvapi"; icon: "video-display-brightness-symbolic"; title: "NVAPI (DLSS)"; about: "PROTON_ENABLE_NVAPI · NVIDIA GPUs only" }
    OptionCard { key: "fsr4"; icon: "image-resize-symbolic"; title: "Upgrade FSR 3.1 to FSR 4"; about: "PROTON_FSR4_UPGRADE · Proton-GE / CachyOS Proton, RDNA 4 GPUs" }
    OptionCard { key: "log"; icon: "document-save-symbolic"; title: "Write a Proton log"; about: "PROTON_LOG · saves steam-<appid>.log in your home folder, for troubleshooting" }

    SectionLabel { text: "Extra" }
    SettingCard {
        icon: "utilities-terminal-symbolic"; title: "Game arguments"; description: "Passed to the game after %command%, e.g. -dx11 -skipintro"
        FTextField { implicitWidth: 260; text: p.o.extra; onEditingFinished: p.set("extra", text.trim()) }
    }
    SettingCard {
        icon: "edit-clear-history-symbolic"; title: "Start over"
        FButton {
            text: "Reset"
            onClicked: { p.o = { mangohud: false, gamemode: false, vkbasalt: false, opti: false, wayland: false, hdr: false, nvapi: false, fsr4: false, log: false, gs: false, gsW: 0, gsH: 0, gsR: 0, gsRenderW: 0, gsRenderH: 0, gsFilter: "", gsFull: true, gsVrr: false, gsHdr: false, extra: "" }; p.set("extra", "") }
        }
    }
}
