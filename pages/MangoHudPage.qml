import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property bool installed: true
    property bool hasVkcube: false
    property string version: ""
    ConfFile { id: conf; path: "~/.config/MangoHud/MangoHud.conf" }
    Component.onCompleted: {

        sh.run("command -v mangohud >/dev/null && echo y; command -v vkcube >/dev/null && echo cube; pacman -Q mangohud 2>/dev/null | awk '{print $2}'", o => {
            installed = /^y$/m.test(o); hasVkcube = /^cube$/m.test(o); version = o.trim().split("\n").filter(l => /^\d/.test(l))[0] || ""
        })
    }

    // MangoHud shows these unless they are turned off with key=0 - but only in its classic
    // layout. With legacy_layout=0 (GOverlay writes that) it shows only what the file lists,
    // so nothing is on by default and an empty list means an empty overlay.
    readonly property var defaultOn: ["fps", "frametime", "frame_timing", "cpu_stats", "gpu_stats"]
    readonly property bool legacy: { conf.lines; const v = String(conf.get("legacy_layout") ?? "1").toLowerCase(); return !(v === "0" || v === "false") }
    function isOn(key) {
        conf.lines   // re-evaluate bindings when the file changes
        const v = conf.get(key)
        if (legacy && defaultOn.includes(key)) return v === undefined || v !== "0"
        return v !== undefined && v !== "0"
    }
    function setOn(key, on) {
        if (legacy && defaultOn.includes(key)) conf.set(key, on ? null : "0")
        else conf.set(key, on ? "" : null)
    }
    readonly property bool empty: conf.exists && !legacy && !val("preset", null) && !groups.some(g => g.items.some(it => isOn(it[0])))
    function val(key, def) { conf.lines; const v = conf.get(key); return v === undefined || v === "" ? def : v }

    readonly property var groups: [
        { title: "Frame rate", icon: "speedometer-symbolic", items: [
            ["fps", "FPS", "Frames per second"], ["frametime", "Frametime", "Milliseconds per frame"],
            ["frame_timing", "Frametime graph", "Line graph of recent frametimes"], ["fps_metrics", "1% / 0.1% lows", "Avg and low percentile FPS", "avg,0.01,0.001"],
            ["show_fps_limit", "Show FPS limit", "Current limiter value"] ] },
        { title: "GPU", icon: "video-display-brightness-symbolic", items: [
            ["gpu_stats", "GPU load", "Usage in percent"], ["gpu_temp", "GPU temperature", ""], ["gpu_junction_temp", "GPU junction temperature", "Hotspot"],
            ["gpu_core_clock", "GPU core clock", ""], ["gpu_mem_clock", "VRAM clock", ""], ["gpu_power", "GPU power draw", ""],
            ["gpu_fan", "GPU fan speed", ""], ["vram", "VRAM usage", ""], ["gpu_name", "GPU name", ""], ["vulkan_driver", "Vulkan driver", ""] ] },
        { title: "CPU & memory", icon: "computer-symbolic", items: [
            ["cpu_stats", "CPU load", ""], ["cpu_temp", "CPU temperature", ""], ["cpu_mhz", "CPU clock", ""], ["cpu_power", "CPU power draw", ""],
            ["core_load", "Per-core load", "One row per core"], ["ram", "RAM usage", ""], ["swap", "Swap usage", ""], ["procmem", "Game memory usage", ""] ] },
        { title: "Extra info", icon: "help-about-symbolic", items: [
            ["engine_version", "Graphics API & version", "Vulkan, DXVK, VKD3D, OpenGL"], ["wine", "Wine / Proton version", ""], ["arch", "64/32-bit", ""],
            ["resolution", "Resolution", ""], ["present_mode", "Present mode", "VSync mode in use"], ["gamemode", "GameMode status", ""], ["vkbasalt", "vkBasalt status", ""],
            ["fsr", "FSR status (Gamescope)", ""], ["hdr", "HDR status", ""], ["time", "Clock", ""], ["battery", "Battery", ""], ["network", "Network traffic", ""] ] }
    ]
    readonly property var positions: [["Top left", "top-left"], ["Top center", "top-center"], ["Top right", "top-right"], ["Middle left", "middle-left"], ["Middle right", "middle-right"], ["Bottom left", "bottom-left"], ["Bottom center", "bottom-center"], ["Bottom right", "bottom-right"]]
    readonly property var fpsLimits: [0, 30, 45, 60, 72, 90, 120, 144, 165, 240]
    readonly property var vsyncModes: [["Application default", null], ["Adaptive", "0"], ["Off (immediate)", "1"], ["Mailbox", "2"], ["On (FIFO)", "3"]]
    readonly property var presets: [["Custom", null], ["FPS only", "1"], ["Horizontal", "2"], ["Extended", "3"], ["Detailed", "4"]]   // MangoHud's own preset names

    NotInstalledCard { visible: !p.installed; tool: "MangoHud"; pkg: "mangohud lib32-mangohud" }

    // status hero
    property bool confirmReset: false
    HeroCard {
        visible: p.installed
        icon: "speedometer-symbolic"
        title: "MangoHud" + (p.version ? " " + p.version : "")
        subtitle: conf.exists ? "Using ~/.config/MangoHud/MangoHud.conf · changes apply live in running games" : "No config file yet · MangoHud's defaults are in use"
        FButton { text: "Preview"; visible: p.hasVkcube && !p.confirmReset; onClicked: sh.launch("mangohud vkcube") }
        FButton { text: "Open file"; visible: !p.confirmReset; enabled: conf.exists; onClicked: conf.open() }
        FButton { text: "Reset"; visible: !p.confirmReset; enabled: conf.exists; onClicked: p.confirmReset = true }
        Txt { text: "Delete your MangoHud config?"; visible: p.confirmReset }
        FButton { text: "Reset"; accent: true; visible: p.confirmReset; onClicked: { p.confirmReset = false; conf.reset() } }
        FButton { text: "Cancel"; visible: p.confirmReset; onClicked: p.confirmReset = false }
    }

    InfoBar {
        visible: p.installed && p.empty
        severity: "warning"
        title: "The overlay is empty"
        message: "This config uses MangoHud's newer layout (legacy_layout=0), which shows only the metrics it lists, and it lists none, so games show nothing. GOverlay writes configs like this."
        FButton { text: "Show FPS, CPU and GPU"; accent: true; onClicked: ["fps", "frame_timing", "cpu_stats", "gpu_stats"].forEach(k => p.setOn(k, true)) }
    }

    SectionLabel { text: "Enable" }
    EnvToggleCard { title: "Show MangoHud in all Vulkan games"; varName: "MANGOHUD"; fileName: "mangohud" }
    SettingCard {
        icon: "utilities-terminal-symbolic"; title: "Per game"
        description: "In Steam: Properties → Launch options →  mangohud %command%"
        FButton { text: "Launch options builder"; onClicked: app.go("launchopts") }
    }

    SectionLabel { text: "Layout" }
    SettingCard {
        icon: "view-list-icons-symbolic"; title: "Preset"; description: "A preset overrides the metrics chosen below"
        FCombo {
            model: p.presets.map(x => x[0])
            currentIndex: Math.max(0, p.presets.findIndex(x => x[1] === p.val("preset", null)))
            onActivated: i => conf.set("preset", p.presets[i][1])
        }
    }
    SettingCard {
        icon: "zoom-fit-best-symbolic"; title: "Position"
        FCombo {
            model: p.positions.map(x => x[0])
            currentIndex: Math.max(0, p.positions.findIndex(x => x[1] === p.val("position", "top-left")))
            onActivated: i => conf.set("position", i === 0 ? null : p.positions[i][1])
        }
    }
    SettingCard {
        icon: "font-symbolic"; title: "Font size"
        Txt { text: Math.round(fs.value); secondary: true; Layout.preferredWidth: 28; horizontalAlignment: Text.AlignRight }
        FSlider { id: fs; from: 12; to: 48; value: +p.val("font_size", 24); onMoved: conf.set("font_size", value === 24 ? null : String(value)) }
    }
    SettingCard {
        icon: "color-fill-symbolic"; title: "Background opacity"
        Txt { text: Math.round(bg.value) + "%"; secondary: true; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight }
        FSlider { id: bg; from: 0; to: 100; value: Math.round(+p.val("background_alpha", 0.5) * 100); onMoved: conf.set("background_alpha", (value / 100).toFixed(2)) }
    }
    SettingCard {
        icon: "view-split-left-right-symbolic"; title: "Horizontal layout"; description: "Show everything on one line, good for the top edge"
        Toggle { accessibleName: "Horizontal layout"; checked: p.isOn("horizontal"); onToggled: c => p.setOn("horizontal", c) }
    }
    SettingCard {
        icon: "view-list-details-symbolic"; title: "Compact"; description: "Smaller padding and shorter labels"
        Toggle { accessibleName: "Compact"; checked: p.isOn("hud_compact"); onToggled: c => p.setOn("hud_compact", c) }
    }
    SettingCard {
        icon: "view-hidden-symbolic"; title: "Hidden at launch"; description: "Start hidden and show with the toggle key"
        Toggle { accessibleName: "Hidden at launch"; checked: p.isOn("no_display"); onToggled: c => p.setOn("no_display", c) }
    }

    SectionLabel { text: "Show on HUD" }
    Repeater {
        model: p.groups
        ExpanderCard {
            id: grp
            readonly property var g: modelData
            icon: g.icon; title: g.title
            description: g.items.filter(it => p.isOn(it[0])).map(it => it[1]).join(", ") || "Nothing shown"
            Repeater {
                model: grp.g.items
                SettingCard {
                    indent: true; title: modelData[1]; description: modelData[2]
                    Toggle {
                        showLabel: false
                        accessibleName: modelData[1]
                        checked: p.isOn(modelData[0])
                        onToggled: c => { if (modelData[3] && c) conf.set(modelData[0], modelData[3]); else p.setOn(modelData[0], c) }
                    }
                }
            }
        }
    }

    SectionLabel { text: "Performance" }
    SettingCard {
        icon: "speedometer-symbolic"; title: "FPS limit"; description: "Cap the frame rate for smoother frametimes and lower power"
        FCombo {
            model: p.fpsLimits.map(f => f === 0 ? "Unlimited" : f + " FPS")
            currentIndex: Math.max(0, p.fpsLimits.indexOf(+p.val("fps_limit", "0").split(",")[0]))
            onActivated: i => conf.set("fps_limit", i === 0 ? null : String(p.fpsLimits[i]))
        }
    }
    SettingCard {
        icon: "chronometer-symbolic"; title: "Limiter method"; description: "Late has the lowest input latency, early gives the smoothest frametimes"
        FCombo {
            model: ["Late (default)", "Early"]
            currentIndex: p.val("fps_limit_method", "late") === "early" ? 1 : 0
            onActivated: i => conf.set("fps_limit_method", i === 1 ? "early" : null)
        }
    }
    SettingCard {
        icon: "monitor-symbolic"; title: "VSync (Vulkan)"
        FCombo {
            model: p.vsyncModes.map(x => x[0])
            currentIndex: Math.max(0, p.vsyncModes.findIndex(x => x[1] === p.val("vsync", null)))
            onActivated: i => conf.set("vsync", p.vsyncModes[i][1])
        }
    }

    SectionLabel { text: "Keyboard shortcuts" }
    Repeater {
        model: [["toggle_hud", "Show / hide HUD", "Shift_R+F12"], ["toggle_fps_limit", "Cycle FPS limit", "Shift_L+F1"], ["toggle_logging", "Start / stop logging", "Shift_L+F2"], ["reload_cfg", "Reload config", "Shift_L+F4"]]
        SettingCard {
            icon: "input-keyboard-symbolic"; title: modelData[1]; description: "Default " + modelData[2]
            FTextField {
                implicitWidth: 180
                text: p.val(modelData[0], modelData[2])
                onEditingFinished: conf.set(modelData[0], text === modelData[2] || text === "" ? null : text)
            }
        }
    }

    SectionLabel { text: "Logging" }
    SettingCard {
        icon: "document-save-symbolic"; title: "Log folder"; description: "Where benchmark logs are written (toggle with the logging key)"
        FTextField {
            implicitWidth: 260; placeholderText: "Not set"
            text: p.val("output_folder", "")
            onEditingFinished: conf.set("output_folder", text === "" ? null : text)
        }
    }
    SettingCard { icon: "goverlay"; iconMask: false; title: "Advanced editor"; description: "Every MangoHud option in GOverlay"; external: true; clickable: true; onClicked: sh.launch("goverlay") }
}
