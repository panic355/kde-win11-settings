import QtQuick
import QtQuick.Layouts
import "../components"

// Feral GameMode — config in ~/.config/gamemode.ini (INI, edited with kwriteconfig6).
Page {
    id: p
    property bool installed: true
    property string gmState: ""
    property var cfg: ({})
    readonly property string ini: "$HOME/.config/gamemode.ini"
    readonly property var keys: [["general", "renice", "0"], ["general", "softrealtime", "off"], ["general", "inhibit_screensaver", "1"],
                                 ["general", "desiredgov", "performance"], ["general", "ioprio", "off"],
                                 ["gpu", "apply_gpu_optimisations", "0"], ["gpu", "amd_performance_level", "auto"], ["custom", "start", ""], ["custom", "end", ""]]
    function load() {
        sh.run("command -v gamemoded >/dev/null || exit 1; echo yes; gamemoded -s 2>&1 | tail -1", (o, code) => { installed = code === 0; gmState = o.split("\n")[1] || "" })
        let s = ""
        keys.forEach(k => s += "echo " + k[0] + "." + k[1] + "=$(kreadconfig6 --file \"" + ini + "\" --group " + k[0] + " --key " + k[1] + " --default " + sh.q(k[2]) + ");")
        sh.run(s, o => { const c = {}; o.trim().split("\n").forEach(l => { const i = l.indexOf("="); c[l.slice(0, i)] = l.slice(i + 1) }); cfg = c })
    }
    Component.onCompleted: load()
    function set(group, key, value) {
        const c = Object.assign({}, cfg); c[group + "." + key] = value; cfg = c
        sh.run("mkdir -p \"$HOME/.config\" && kwriteconfig6 --file \"" + ini + "\" --group " + group + " --key " + key + " " + sh.q(value), null)
    }
    readonly property var govs: ["performance", "powersave", "schedutil", "ondemand"]
    readonly property var govLabels: ["Performance", "Powersave", "Schedutil", "Ondemand"]

    NotInstalledCard { visible: !p.installed; tool: "GameMode"; pkg: "gamemode lib32-gamemode" }

    HeroCard {
        visible: p.installed
        icon: "games-config-options-symbolic"
        title: /\bactive/.test(p.gmState) && !/inactive/.test(p.gmState) ? "GameMode is active" : "GameMode is idle"
        subtitle: "It turns on automatically for games started with gamemoderun"
        FButton { text: "Refresh"; onClicked: p.load() }
    }

    SectionLabel { text: "Enable" }
    SettingCard {
        icon: "utilities-terminal-symbolic"; title: "Per game"
        description: "In Steam: Properties → Launch options →  gamemoderun %command%"
        FButton { text: "Launch options builder"; onClicked: app.go("launchopts") }
    }

    SectionLabel { text: "CPU" }
    SettingCard {
        icon: "speedometer-symbolic"; title: "CPU governor while gaming"
        FCombo { model: p.govLabels; currentIndex: Math.max(0, p.govs.indexOf(p.cfg["general.desiredgov"])); onActivated: i => p.set("general", "desiredgov", p.govs[i]) }
    }
    SettingCard {
        icon: "view-sort-descending-symbolic"; title: "Process priority boost"; description: "Renice the game (0 = off, higher = more priority) · needs your user in the gamemode group"
        Txt { text: Math.round(rn.value); secondary: true; Layout.preferredWidth: 24; horizontalAlignment: Text.AlignRight }
        FSlider { id: rn; from: 0; to: 20; value: +(p.cfg["general.renice"] || 0); onThrottledMoved: v => p.set("general", "renice", String(Math.round(v))) }
    }
    SettingCard {
        icon: "chronometer-symbolic"; title: "Soft real-time scheduling"; description: "SCHED_ISO, only on kernels that support it · needs your user in the gamemode group"
        FCombo {
            readonly property var opts: ["off", "on", "auto"]
            model: ["Off", "On", "Auto"]; currentIndex: Math.max(0, opts.indexOf(p.cfg["general.softrealtime"]))
            onActivated: i => p.set("general", "softrealtime", opts[i])
        }
    }
    SettingCard {
        icon: "drive-harddisk-symbolic"; title: "I/O priority"; description: "0 is highest, 7 lowest"
        FCombo {
            readonly property var opts: ["off", "0", "1", "2", "3", "4", "5", "6", "7"]
            model: ["Off"].concat(opts.slice(1)); currentIndex: Math.max(0, opts.indexOf(p.cfg["general.ioprio"]))
            onActivated: i => p.set("general", "ioprio", opts[i])
        }
    }
    SettingCard {
        icon: "system-lock-screen-symbolic"; title: "Block the screensaver while gaming"
        Toggle { accessibleName: "Block the screensaver while gaming"; checked: p.cfg["general.inhibit_screensaver"] !== "0"; onToggled: c => p.set("general", "inhibit_screensaver", c ? "1" : "0") }
    }

    SectionLabel { text: "GPU" }
    SettingCard {
        icon: "video-display-brightness-symbolic"; title: "Apply GPU optimizations"; description: "Requires GameMode's privileged helper; may change clocks"
        Toggle { accessibleName: "Apply GPU optimizations"; checked: p.cfg["gpu.apply_gpu_optimisations"] === "accept-responsibility"; onToggled: c => p.set("gpu", "apply_gpu_optimisations", c ? "accept-responsibility" : "0") }
    }
    SettingCard {
        id: amdLevel
        icon: "speedometer-symbolic"; title: "AMD performance level"
        readonly property bool gpuOpt: p.cfg["gpu.apply_gpu_optimisations"] === "accept-responsibility"
        description: gpuOpt ? "High keeps the GPU at its top clocks while gaming" : "Only used when \"Apply GPU optimizations\" is on"
        FCombo {
            enabled: amdLevel.gpuOpt
            readonly property var opts: ["auto", "high"]
            model: ["Auto", "High"]; currentIndex: Math.max(0, opts.indexOf(p.cfg["gpu.amd_performance_level"]))
            onActivated: i => p.set("gpu", "amd_performance_level", opts[i])
        }
    }

    SectionLabel { text: "Scripts" }
    Repeater {
        model: [["start", "Run when a game starts", "e.g. notify-send 'GameMode on'"], ["end", "Run when the game ends", "e.g. notify-send 'GameMode off'"]]
        SettingCard {
            icon: "system-run-symbolic"; title: modelData[1]
            FTextField { implicitWidth: 300; placeholderText: modelData[2]; text: p.cfg["custom." + modelData[0]] || ""; onEditingFinished: p.set("custom", modelData[0], text) }
        }
    }
    SettingCard { icon: "document-open-symbolic"; title: "Open gamemode.ini"; external: true; clickable: true; onClicked: sh.launch("xdg-open \"$HOME/.config/gamemode.ini\"") }
}
