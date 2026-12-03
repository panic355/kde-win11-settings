import QtQuick
import "../components"

Page {
    id: p
    // id, name, description, icon (+ a distinct Breeze fallback when the app ships none), how to detect (command or /path glob), flatpak id, Arch package, settings route
    readonly property var tools: [
        { id: "mangohud",  name: "MangoHud",    desc: "FPS, frametime and hardware overlay",        fallback: "speedometer", icon: "mangohud",  cmd: "mangohud",  fp: "", pkg: "mangohud", pkgs: "mangohud lib32-mangohud",  route: "mangohud" },
        { id: "gamemode",  name: "GameMode",    desc: "CPU governor, priority and GPU tweaks while gaming", fallback: "chronometer-symbolic", icon: "gamemode", cmd: "gamemoded", fp: "", pkg: "gamemode", pkgs: "gamemode lib32-gamemode", route: "gamemode" },
        { id: "gamescope", name: "Gamescope",   desc: "Micro-compositor: upscaling, frame limiting, HDR",  fallback: "monitor-symbolic", icon: "gamescope", cmd: "gamescope", fp: "", pkg: "gamescope", route: "launchopts" },
        { id: "vkbasalt",  name: "vkBasalt",    desc: "Post-processing: sharpening (CAS), SMAA, FXAA",    fallback: "draw-brush-symbolic", icon: "vkbasalt",  cmd: "/usr/share/vulkan/implicit_layer.d/vkBasalt*", fp: "", pkg: "vkbasalt", pkgs: "vkbasalt lib32-vkbasalt", route: "vkbasalt" },
        { id: "optiscaler", name: "OptiScaler", desc: "Swap in FSR 4, XeSS or DLSS and add frame generation, via GOverlay", fallback: "image-resize-symbolic", icon: "image-resize-symbolic", cmd: "~/.local/share/goverlay/optiscaler-*/OptiScaler.dll", fp: "", pkg: "", pkgs: "goverlay", setup: true, route: "optiscaler" },
        { id: "steam",     name: "Steam",       desc: "Libraries, Proton versions, shader cache",          fallback: "applications-games", icon: "steam",     cmd: "steam",     fp: "com.valvesoftware.Steam", pkg: "steam", route: "steam" },
        { id: "lutris",    name: "Lutris",      desc: "Game launcher for many stores and emulators",       fallback: "folder-games", icon: "lutris",    cmd: "lutris",    fp: "net.lutris.Lutris", pkg: "lutris", route: "" },
        { id: "heroic",    name: "Heroic",      desc: "Epic, GOG and Amazon games launcher",               fallback: "media-playback-start", icon: "com.heroicgameslauncher.hgl", cmd: "heroic", fp: "com.heroicgameslauncher.hgl", pkg: "heroic-games-launcher-bin", route: "" },
        { id: "bottles",   name: "Bottles",     desc: "Manage Wine prefixes",                              fallback: "package", icon: "com.usebottles.bottles", cmd: "bottles", fp: "com.usebottles.bottles", pkg: "bottles", route: "" },
        { id: "protonup",  name: "ProtonUp-Qt", desc: "Install Proton-GE and other compatibility tools",   fallback: "archive-extract", icon: "net.davidotek.pupgui2", cmd: "protonup-qt", fp: "net.davidotek.pupgui2", pkg: "protonup-qt", route: "" },
        { id: "goverlay",  name: "GOverlay",    desc: "Graphical editor for MangoHud and vkBasalt",        fallback: "configure", icon: "goverlay",  cmd: "goverlay",  fp: "", pkg: "goverlay", route: "" },
        { id: "corectrl",  name: "CoreCtrl",    desc: "GPU/CPU profiles, fan curves, overclocking",        fallback: "system-run-symbolic", icon: "corectrl",  cmd: "corectrl",  fp: "", pkg: "corectrl", route: "" },
        { id: "lact",      name: "LACT",        desc: "AMD/NVIDIA GPU control: clocks, power, fans",       fallback: "configure-symbolic", icon: "io.github.ilya_zlobintsev.LACT", cmd: "lact", fp: "io.github.ilya_zlobintsev.LACT", pkg: "lact", route: "" }
    ]
    property var status: ({})     // id -> { state: 0 missing / 1 native / 2 flatpak, version }
    property var checks: ({})
    property bool scanned: false
    readonly property var installed: tools.filter(t => status[t.id] && status[t.id].state > 0)
    readonly property var missing: tools.filter(t => scanned && !(status[t.id] && status[t.id].state > 0))

    function scan() {
        let s = "fl=$(flatpak list --app --columns=application 2>/dev/null);"
              + " chk(){ s=0; v=; case \"$2\" in \"~/\"*) ls \"$HOME\"/${2#\\~/} >/dev/null 2>&1 && s=1;; /*) ls $2 >/dev/null 2>&1 && s=1;; *) command -v \"$2\" >/dev/null 2>&1 && s=1;; esac;"
              + " if [ $s = 1 ]; then v=$(pacman -Q \"$4\" 2>/dev/null | awk '{print $2}'); elif [ -n \"$3\" ] && echo \"$fl\" | grep -qx \"$3\"; then s=2; fi; echo \"$1|$s|$v\"; };"
        tools.forEach(t => s += " chk " + [t.id, t.cmd, t.fp || "''", t.pkg].map(x => x === "''" ? x : sh.q(x)).join(" ") + ";")
        sh.run(s, o => {
            const st = {}
            o.trim().split("\n").forEach(l => { const f = l.split("|"); st[f[0]] = { state: +f[1], version: f[2] } })
            status = st; scanned = true
        })
        sh.run("vk=$(vulkaninfo --summary 2>/dev/null); echo \"gpu|$(echo \"$vk\" | grep -m1 deviceName | cut -d= -f2 | xargs)\"; echo \"driver|$(echo \"$vk\" | grep -m1 driverName | cut -d= -f2 | xargs) $(echo \"$vk\" | grep -m1 driverInfo | cut -d= -f2 | xargs)\";"
             + " echo \"pacman|$(command -v pacman >/dev/null && echo 1)\"; echo \"lib32vk|$(pacman -Qq 2>/dev/null | grep -E '^lib32-(vulkan-(radeon|intel|nouveau)|amdvlk|nvidia-utils)$' | paste -sd' ')\";"
             + " echo \"lib32mango|$(pacman -Q lib32-mangohud >/dev/null 2>&1 && echo 1)\"; echo \"mapcount|$(sysctl -n vm.max_map_count)\"; echo \"nofile|$(ulimit -Hn)\";"
             + " echo \"ntsync|$([ -e /dev/ntsync ] && echo 1)\"; echo \"gov|$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null)\"; c=/sys/devices/system/cpu/cpu0/cpufreq; echo \"cpudrv|$(cat $c/scaling_driver 2>/dev/null)\"; echo \"epp|$(cat $c/energy_performance_preference 2>/dev/null)\"; echo \"kernel|$(uname -r)\"", o => {
            const c = {}
            o.trim().split("\n").forEach(l => { const i = l.indexOf("|"); c[l.slice(0, i)] = l.slice(i + 1).trim() })
            checks = c
        })
    }
    Component.onCompleted: scan()
    // smart tab's state (parked game, fallback) lives in Hyprland: re-read it when coming back
    onVisibleChanged: if (visible) desk.refreshHypr()

    // ---- Smart tab (Hyprland): Super hides / brings back a fullscreen game ----------------
    property string smartError: ""
    readonly property var smartTab: desk.hypr.smartTab || ({})
    // what Super does when nothing is fullscreen: [label, preset, kind, value]
    readonly property var fallbacks: [
        ["Open the Noctalia launcher", "noctalia", "exec", "noctalia msg panel-toggle launcher"],
        ["Toggle ii search", "ii", "dispatch", 'hl.dsp.global("quickshell:searchToggleRelease")'],
        ["Open fuzzel", "fuzzel", "exec", "pkill fuzzel || fuzzel"],
        ["Open rofi", "rofi", "exec", "pkill rofi || rofi -show drun"],
        ["Open wofi", "wofi", "exec", "pkill wofi || wofi --show drun"],
        ["Nothing", "none", "none", ""],
        ["Run a command…", "custom", "exec", ""]
    ]
    function smartRun(args) {
        smartError = ""
        sh.run(desk.hyprHelper + " " + args, (o, code, err) => {
            if (code !== 0) smartError = (err || o).trim() || "exit code " + code
            desk.refreshHypr()
        })
    }
    function setFallback(preset, kind, value) {
        smartRun("smarttab-fallback " + kind + " " + sh.q(value || "-") + " " + preset)
    }

    function launch(t) {
        const st = status[t.id]
        sh.launch(st && st.state === 2 ? "flatpak run " + t.fp : t.cmd)
    }

    // hero: GPU + driver
    HeroCard {
        icon: "input-gamepad-symbolic"
        title: p.checks.gpu || "Detecting graphics…"
        subtitle: (p.checks.driver ? "Vulkan driver: " + p.checks.driver : "") + (p.checks.kernel ? "  ·  Kernel " + p.checks.kernel : "")
        FButton { text: "Rescan"; onClicked: p.scan() }
    }

    ExpanderCard {
        id: ready
        icon: "security-high-symbolic"; title: "System readiness"
        readonly property int warnings: [warnVk, warn32, warnMap, warnNofile, warnNt, warnMango32].filter(x => x).length
        readonly property bool warnVk: p.checks.gpu === ""
        // the 32-bit driver has to match the GPU vendor (Steam may pull in the wrong one)
        readonly property var want32: {
            const d = (p.checks.driver || "").toLowerCase()
            return d.includes("radv") || d.includes("amd") ? ["lib32-vulkan-radeon", "lib32-amdvlk"]
                 : d.includes("intel") || d.includes("anv") ? ["lib32-vulkan-intel"]
                 : d.includes("nvidia") ? ["lib32-nvidia-utils"]
                 : d.includes("nouveau") || d.includes("nvk") ? ["lib32-vulkan-nouveau"] : []
        }
        readonly property var have32: (p.checks.lib32vk || "").split(" ").filter(x => x)
        readonly property bool match32: want32.length === 0 ? have32.length > 0 : want32.some(x => have32.includes(x))
        readonly property bool warn32: p.checks.pacman === "1" && !!p.checks.driver && !match32
        readonly property bool warnMap: +p.checks.mapcount < 1048576
        readonly property bool warnNofile: +p.checks.nofile < 524288
        readonly property bool warnNt: p.checks.ntsync !== "1"
        readonly property bool warnMango32: p.checks.pacman === "1" && !!(p.status.mangohud && p.status.mangohud.state === 1) && p.checks.lib32mango !== "1"
        description: !p.checks.kernel ? "Checking…" : warnings ? warnings + " suggestion" + (warnings > 1 ? "s" : "") + " to improve compatibility" : "Everything looks good for gaming"
        expanded: warnings > 0
        CheckRow { level: ready.warnVk ? 1 : 0; title: "Vulkan driver"; description: ready.warnVk ? "No Vulkan device found. Install the Vulkan driver for your GPU." : (p.checks.driver || "") }
        CheckRow {
            visible: p.checks.pacman === "1"
            level: ready.warn32 ? 1 : 0; title: "32-bit Vulkan driver"
            description: ready.match32 ? ready.have32.filter(x => ready.want32.length === 0 || ready.want32.includes(x)).join(", ") + " is installed"
                       : ready.have32.length ? "Only " + ready.have32.join(", ") + " is installed, which doesn't match your GPU. 32-bit Vulkan games won't run on it."
                       : "Needed by Steam and many Windows games"
            fix: ready.warn32 && ready.want32.length ? "sudo pacman -S " + ready.want32[0] : ""
        }
        CheckRow {
            level: ready.warnMap ? 1 : 0; title: "Memory map limit (vm.max_map_count)"
            description: "Currently " + p.checks.mapcount + (ready.warnMap ? ". Some games crash below 1048576." : "")
            fix: ready.warnMap ? "echo 'vm.max_map_count = 1048576' | sudo tee /etc/sysctl.d/80-gamecompatibility.conf && sudo sysctl --system" : ""
        }
        CheckRow {
            level: ready.warnNofile ? 1 : 0; title: "Open file limit"
            description: "Hard limit " + p.checks.nofile + (ready.warnNofile ? ". Esync needs at least 524288." : "")
        }
        CheckRow {
            level: ready.warnNt ? 2 : 0; title: "NTSYNC"
            description: ready.warnNt ? "/dev/ntsync not found. Proton 10+ uses it for faster Windows sync when available." : "Kernel NT synchronization is available"
            fix: ready.warnNt ? "sudo modprobe ntsync && echo ntsync | sudo tee /etc/modules-load.d/ntsync.conf" : ""
        }
        CheckRow {
            visible: p.checks.pacman === "1" && !!(p.status.mangohud && p.status.mangohud.state === 1)
            level: ready.warnMango32 ? 1 : 0; title: "32-bit MangoHud"
            description: ready.warnMango32 ? "Without lib32-mangohud the overlay won't show in 32-bit games" : "lib32-mangohud is installed"
            fix: ready.warnMango32 ? "sudo pacman -S lib32-mangohud" : ""
        }
        CheckRow {
            // EPP drivers (amd-pstate-epp, intel_pstate) boost fine under "powersave"; the hint (EPP) decides.
            // On older drivers "powersave" pins the CPU to its lowest clock, which hurts games.
            readonly property bool epp: /pstate/.test(p.checks.cpudrv || "") && !!p.checks.epp
            readonly property bool slow: !!p.checks.gov && (epp ? /^power$/.test(p.checks.epp) : p.checks.gov === "powersave")
            level: !p.checks.gov ? 2 : slow ? 1 : 0
            title: "CPU frequency governor"
            description: !p.checks.gov ? "Not available"
                : (p.checks.gov + (p.checks.cpudrv ? " · " + p.checks.cpudrv : "") + (epp ? " · energy preference: " + p.checks.epp : "")
                   + (slow ? (epp ? ". Favors battery over speed; set Power mode to Balanced or Performance." : ". The CPU stays at its lowest clock; use schedutil or performance.") : ""))
            fix: slow && !epp ? "echo schedutil | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor" : ""
        }
    }

    SectionLabel { text: "Installed tools" + (p.scanned ? " (" + p.installed.length + ")" : "") }
    Repeater {
        model: p.installed
        SettingCard {
            icon: modelData.icon; iconMask: false; iconSize: 22; iconFallback: modelData.fallback
            title: modelData.name
            description: modelData.desc + "  ·  " + (p.status[modelData.id].state === 2 ? "Flatpak" : p.status[modelData.id].version ? "v" + p.status[modelData.id].version : "Installed")
            clickable: modelData.route !== ""
            onClicked: app.go(modelData.route)
            FButton {
                visible: modelData.route === "" || modelData.id === "steam"
                text: "Open"; onClicked: p.launch(modelData)
            }
        }
    }

    SettingCard {
        icon: "utilities-terminal-symbolic"; title: "Launch options builder"
        description: "Combine MangoHud, GameMode, Gamescope and Proton options into a Steam launch command"
        clickable: true; onClicked: app.go("launchopts")
    }

    SectionLabel { text: "Not installed"; visible: p.missing.length > 0 }
    Repeater {
        model: p.missing
        SettingCard {
            id: mc
            readonly property var tool: ({ name: modelData.name, pkgs: modelData.pkgs || modelData.pkg, fp: modelData.fp })
            readonly property var st: installer.state[modelData.name] || {}
            property string source: ""
            // OptiScaler is downloaded in GOverlay, not installed as a package: link to its page
            Component.onCompleted: if (!modelData.setup) installer.resolve(tool, m => source = m.label)
            icon: modelData.icon; iconMask: false; iconSize: 22; iconFallback: modelData.fallback
            title: modelData.name
            description: mc.st.busy ? "Installing from " + mc.st.source + "…"
                       : mc.st.error ? "Couldn't install: " + mc.st.error
                       : modelData.setup ? modelData.desc + "  ·  not set up yet"
                       : modelData.desc + (mc.source ? "  ·  from " + mc.source : "")
            FButton {
                enabled: !mc.st.busy
                text: modelData.setup ? "Set up" : mc.st.busy ? "Installing…" : mc.st.error ? "Try again" : "Install"
                onClicked: modelData.setup ? app.go(modelData.route) : installer.install(mc.tool)
            }
        }
    }
    Connections { target: installer; function onFinished(name, ok) { if (ok) p.scan() } }

    SectionLabel { text: "Fullscreen games" }
    HyprConfigBar {}
    InfoBar {
        visible: p.smartError !== ""
        severity: "error"; title: "Couldn't change smart tab"; message: p.smartError
        FButton { text: "Dismiss"; onClicked: p.smartError = "" }
    }
    ExpanderCard {
        id: smart
        requires: "hyprland"
        icon: "view-fullscreen-symbolic"; title: "Smart tab"
        readonly property bool oldHyprland: desk.hypr.flavour === "conf"
        readonly property var parked: p.smartTab.parked || ({})
        description: oldHyprland ? "Needs Hyprland 0.55 or newer"
                   : parked.title ? "Hidden now: " + parked.title + " · tap Super to bring it back"
                   : "Tap Super to hide a fullscreen game, and tap it again to bring it back. The game keeps running meanwhile."
        header: Toggle {
            accessibleName: "Smart tab"
            enabled: !smart.oldHyprland
            checked: !!p.smartTab.enabled
            onToggled: c => p.smartRun("smarttab " + (c ? "on" : "off"))
        }
        SettingCard {
            indent: true; title: "When nothing is fullscreen"
            description: "What tapping Super does otherwise. Smart tab takes over the Super key from your config's own bind."
            FCombo {
                id: fbCombo
                implicitWidth: 260
                readonly property var sh_: p.smartTab.shells || ({})
                readonly property string cur: (p.smartTab.fallback || {}).preset || "none"
                model: p.fallbacks.map(f => f[0] + (["noctalia", "ii", "fuzzel", "rofi", "wofi"].includes(f[1]) && sh_[f[1]] === undefined ? " (not installed)" : ""))
                currentIndex: Math.max(0, p.fallbacks.findIndex(f => f[1] === cur))
                onActivated: i => {
                    const f = p.fallbacks[i]
                    if (f[1] === "custom") p.setFallback("custom", "exec", cmdField.text.trim() || (p.smartTab.fallback || {}).value || "")
                    else p.setFallback(f[1], f[2], f[3])
                }
            }
        }
        SettingCard {
            indent: true; title: "Command"
            visible: fbCombo.cur === "custom"
            description: "Runs in a shell when you tap Super and nothing is fullscreen"
            FTextField {
                id: cmdField
                implicitWidth: 300
                placeholderText: "e.g. walker"
                text: (p.smartTab.fallback || {}).preset === "custom" ? (p.smartTab.fallback || {}).value || "" : ""
                onEditingFinished: if (text.trim()) p.setFallback("custom", "exec", text.trim()); else p.setFallback("custom", "none", "")
            }
        }
        SettingCard {
            indent: true; visible: !!smart.parked.title
            icon: "window-restore-symbolic"; title: "Hidden game"
            description: smart.parked.title + (smart.parked.class ? " · " + smart.parked.class : "")
            FButton { text: "Bring it back"; onClicked: sh.run(desk.superTap + " restore", () => desk.refreshHypr()) }
        }
    }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "input-gamepad-symbolic"; title: "Controllers"; description: "Connected controllers, Steam Controller without Steam, live test"; clickable: true; onClicked: app.go("controllers") }
    SettingCard { icon: "monitor-symbolic"; title: "Adaptive sync & refresh rate"; description: "VRR / FreeSync per monitor"; clickable: true; onClicked: app.go("display") }
    SettingCard { icon: "speedometer-symbolic"; title: "Power mode"; clickable: true; onClicked: app.go("power") }
}
