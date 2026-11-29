import QtQuick
import QtQuick.Layouts
import "../components"

// Gaming › OptiScaler, through GOverlay's own launch wrapper (bgmod) instead of a copy of it:
//  · bgmod.conf (next to the wrapper in gameconfig/global) turns OptiScaler on, picks the
//    build channel and the DLL name it's loaded as
//  · OptiScaler.ini / fakenvapi.ini in that folder hold the upscaler settings; bgmod copies
//    them into each game folder when the game starts (and syncs in-game changes back)
//  · a game uses it once its Steam launch options start with the wrapper, or (Lutris) once the
//    wrapper is its "Command prefix"; bgmod finds the game folder from the .exe in either case
// Edits change only the lines they touch (helpers/ini.py), so GOverlay keeps working with
// the same files.
Page {
    id: p
    readonly property string helpers: decodeURIComponent(Qt.resolvedUrl("../helpers/").toString().replace(/^file:\/\//, ""))
    readonly property string ini: "python3 -I " + sh.q(helpers + "ini.py")
    readonly property string gov: "$HOME/.local/share/goverlay"
    readonly property string cfgDir: gov + "/gameconfig/global"

    property bool loaded: false
    property bool hasGoverlay: true
    property bool hasWrapper: false
    property bool hasLutris: false
    property var channels: []          // build folders with OptiScaler.dll: "stable", "edge", "custom"
    property var vars: ({})            // goverlay.vars: versions of the bundled DLLs
    property var conf: ({})            // bgmod.conf [Config]
    property var opti: ({})            // OptiScaler.ini, section → key → value
    property var nv: ({})              // fakenvapi.ini [fakenvapi]
    property var games: []
    property var profiles: []          // per-game config folders made in GOverlay
    property var leftovers: []         // [{ dir, name, remove, restore }]: OptiScaler still in a game no longer set up
    property var cleaning: ({})        // dir → true while it's being removed
    property string home: ""
    property string gpu: ""            // amd / nvidia / intel
    property string error: ""

    readonly property bool on: conf.GOVERLAY_OPTISCALER === "1"
    readonly property string channel: conf.OPT_CHANNEL || "stable"
    readonly property bool ready: hasWrapper && channels.length > 0
    readonly property string wrapper: home + "/.local/share/goverlay/gameconfig/global/bgmod"
    readonly property string launchCmd: "\"" + wrapper + "\" %command%"
    readonly property string uninstallCmd: "\"" + wrapper + "-uninstaller\" %command%"
    readonly property string lutrisPrefix: "\"" + wrapper + "\""
    readonly property string lutrisUninstall: "\"" + wrapper + "-uninstaller\""

    property int loadGen: 0
    function load() {
        const g = gov, c = cfgDir, gen = ++loadGen
        sh.run("echo \"$HOME\"; command -v goverlay >/dev/null && echo gov; [ -x \"" + c + "/bgmod\" ] && echo wrapper;"
             + " { command -v lutris >/dev/null || flatpak info net.lutris.Lutris >/dev/null 2>&1; } && echo lutris;"
             + " for ch in stable edge custom; do [ -f \"" + g + "/optiscaler-$ch/OptiScaler.dll\" ] && echo \"ch:$ch\"; done;"
             + " v=$(cat /sys/class/drm/card*/device/vendor 2>/dev/null | sort -u | paste -sd' '); echo \"gpu:$v\";"
             + " echo @@; cat \"" + c + "/goverlay.vars\" 2>/dev/null || cat \"" + g + "/optiscaler-stable/goverlay.vars\" 2>/dev/null;"
             + " echo @@; " + ini + " get \"" + c + "/bgmod.conf\";"
             + " echo @@; f=\"" + c + "/OptiScaler.ini\"; [ -f \"$f\" ] || f=\"" + g + "/optiscaler-stable/OptiScaler.ini\"; " + ini + " get \"$f\";"
             + " echo @@; f=\"" + c + "/fakenvapi.ini\"; [ -f \"$f\" ] || f=\"" + g + "/optiscaler-stable/fakenvapi.ini\"; " + ini + " get \"$f\";"
             + " echo @@; python3 -I " + sh.q(helpers + "bgmod-games.py") + ";"
             + " echo @@; for d in \"" + g + "/gameconfig\"/*/; do n=$(basename \"$d\"); [ \"$n\" = global ] || echo \"$n\"; done;"
             + " echo @@; python3 -I " + sh.q(helpers + "bgmod-clean.py") + " scan", o => {
            // a newer load started, or edits are still being written: this result is stale
            if (gen !== loadGen || writing || queue.length) return
            const part = o.split(/\n?@@\n/)
            const head = (part[0] || "").trim().split("\n")
            home = head[0] || ""
            hasGoverlay = head.includes("gov")
            hasWrapper = head.includes("wrapper")
            hasLutris = head.includes("lutris")
            channels = head.filter(l => l.startsWith("ch:")).map(l => l.slice(3))
            const v = (head.find(l => l.startsWith("gpu:")) || "").slice(4)
            gpu = /0x1002/.test(v) ? "amd" : /0x10de/.test(v) ? "nvidia" : /0x8086/.test(v) ? "intel" : ""
            const vv = {}
            ;(part[1] || "").split("\n").forEach(l => { const i = l.indexOf("="); if (i > 0) vv[l.slice(0, i).trim()] = l.slice(i + 1).trim() })
            vars = vv
            const js = (s, d) => { try { return JSON.parse(s) } catch (e) { return d } }
            conf = (js(part[2], {}) || {}).Config || {}
            opti = js(part[3], {})
            nv = (js(part[4], {}) || {}).fakenvapi || {}
            games = js(part[5], [])
            profiles = (part[6] || "").trim().split("\n").filter(x => x && x !== "*")
            leftovers = js(part[7], [])
            loaded = true
        })
    }
    Component.onCompleted: load()
    onVisibleChanged: if (visible && loaded) load()

    // Edits are written one at a time, in order (each one rewrites the whole file, so two at
    // once would lose one). A newer edit of the same key replaces one still waiting (slider
    // drags). Once everything is written the page re-reads the files.
    property var queue: []         // [{ id, cmd }]
    property bool writing: false
    function enqueue(id, cmd) {
        loadGen++                  // a load already running read the files before this edit
        queue = queue.filter(j => j.id !== id).concat([{ id: id, cmd: cmd }])
        pump()
    }
    function pump() {
        if (writing || queue.length === 0) return
        const job = queue[0]
        queue = queue.slice(1)
        writing = true
        sh.run(locked(job.cmd), (o, code, err) => {
            writing = false
            if (code !== 0) error = (err || o || "").trim() || "Couldn't save the change"
            else if (queue.length === 0) error = ""
            if (queue.length) pump(); else reloadAfterWrite.restart()
        })
    }
    // leaving the page destroys it: still write what's waiting (sh outlives the page; ini.py's
    // lock keeps it behind the write that's running)
    Component.onDestruction: if (queue.length) sh.run(locked(queue.map(j => "(" + j.cmd + ")").join("; ")), null)
    // one job at a time even across pages (a flush on leaving vs. the write still running);
    // not the config folder itself, which ini.py locks per call
    function locked(cmd) { return "flock \"${XDG_RUNTIME_DIR:-/tmp}/kde-win11-settings-optiscaler.lock\" sh -c " + sh.q(cmd) }
    Timer { id: reloadAfterWrite; interval: 400; onTriggered: if (!p.writing && p.queue.length === 0) p.load() }
    // bgmod.conf [Config]; a one-time backup first, since GOverlay owns this file
    function setConf(key, value) {
        const c = Object.assign({}, conf); c[key] = value; conf = c
        const f = cfgDir + "/bgmod.conf"
        // never create bgmod.conf ourselves: without GOverlay's file the wrapper isn't set up
        enqueue("conf:" + key, "[ -f \"" + f + "\" ] || { echo \"bgmod.conf from GOverlay is missing. Open GOverlay once to set it up.\" >&2; exit 1; }; "
             + "[ -f \"" + f + ".kde-settings.bak\" ] || cp -p \"" + f + "\" \"" + f + ".kde-settings.bak\"; "
             + ini + " set \"" + f + "\" Config " + sh.q(key) + " " + sh.q(value))
    }
    // OptiScaler.ini / fakenvapi.ini in the config folder, created from the bundled template
    // like GOverlay does the first time
    function setOpti(section, key, value) { setOptiMany([[section, key, value]]) }
    function setOptiMany(triples) {         // [[section, key, value], …] in one write
        const o = Object.assign({}, opti)
        for (const t of triples) { o[t[0]] = Object.assign({}, o[t[0]] || {}); o[t[0]][t[1]] = t[2] }
        opti = o
        writeIni("OptiScaler.ini", triples)
    }
    function setNv(key, value) {
        const n = Object.assign({}, nv); n[key] = value; nv = n
        writeIni("fakenvapi.ini", [["fakenvapi", key, value]])
    }
    function writeIni(file, triples) {
        const dst = cfgDir + "/" + file
        const tpl = gov + "/optiscaler-" + (channels.includes(channel) ? channel : "stable") + "/" + file
        enqueue(file + ":" + triples.map(t => t[0] + "." + t[1]).join(","),
                "t=\"" + tpl + "\"; [ -f \"$t\" ] || t=\"" + gov + "/optiscaler-stable/" + file + "\"; "
              + ini + " init \"" + dst + "\" \"$t\" && " + ini + " set \"" + dst + "\" " + triples.map(t => t.map(x => sh.q(x)).join(" ")).join(" "))
    }
    // OptiScaler left in a game folder: GOverlay's files go to the Trash, backed-up originals return
    function removeLeftover(d) {
        const c = Object.assign({}, cleaning); c[d] = true; cleaning = c
        sh.run("python3 -I " + sh.q(helpers + "bgmod-clean.py") + " clean " + sh.q(d), (o, code, err) => {
            const c2 = Object.assign({}, cleaning); delete c2[d]; cleaning = c2
            error = code === 0 ? "" : ((err || o || "").trim() || "Couldn't remove OptiScaler from " + d)
            load()
        })
    }
    function val(section, key) { const s = opti[section]; return s && s[key] !== undefined ? s[key] : "auto" }
    function copy(text, btn) {
        if (resetCopy.running) resetCopy.triggered()          // put back the label of the previous button
        clip.text = text; clip.selectAll(); clip.copy()
        resetCopy.target = btn; resetCopy.label = btn.text; btn.text = "Copied ✓"; resetCopy.restart()
    }
    TextEdit { id: clip; visible: false }
    Timer { id: resetCopy; property var target: null; property string label; interval: 2000; onTriggered: { if (target) target.text = label; target = null } }

    // A combo for one OptiScaler.ini key: opts = [[label, value], …]; "auto" is OptiScaler's default.
    component IniCombo: FCombo {
        property string section
        property string key
        property var opts: []
        property bool nvapi: false            // fakenvapi.ini instead of OptiScaler.ini
        implicitWidth: 240
        readonly property string cur: nvapi ? (p.nv[key] !== undefined ? p.nv[key] : "") : p.val(section, key)
        // a value set elsewhere (in game, in GOverlay) that isn't in the list is shown as is
        readonly property var list: cur === "" || opts.some(x => x[1].toLowerCase() === cur.toLowerCase()) ? opts : opts.concat([["Custom (" + cur + ")", cur]])
        model: list.map(x => x[0])
        currentIndex: Math.max(0, list.findIndex(x => x[1].toLowerCase() === cur.toLowerCase()))
        property bool manual: false           // emit picked() instead of saving
        signal picked(string value)
        onActivated: i => {
            const v = list[i][1]
            if (manual) { picked(v); return }    // may need to fix related keys even if unchanged
            if (v === cur) return
            if (nvapi) p.setNv(key, v); else p.setOpti(section, key, v)
        }
    }
    readonly property var tri: [["Default", "auto"], ["On", "true"], ["Off", "false"]]

    // ---- status ---------------------------------------------------------------------
    NotInstalledCard { visible: p.loaded && !p.hasGoverlay; tool: "GOverlay"; pkg: "goverlay" }
    InfoBar {
        visible: p.loaded && p.hasGoverlay && !p.ready
        severity: "warning"
        title: p.hasWrapper ? "OptiScaler hasn't been downloaded yet" : "GOverlay hasn't set up its launch wrapper yet"
        message: "Open GOverlay, go to the OptiScaler tab and install it once. Its settings show up here afterwards."
        FButton { text: "Open GOverlay"; onClicked: sh.launch("goverlay") }
    }
    InfoBar { visible: p.error !== ""; severity: "error"; title: "Couldn't save the change"; message: p.error }
    InfoBar {
        visible: p.leftovers.length > 0
        severity: "warning"
        title: "OptiScaler is still active in " + (p.leftovers.length === 1 ? p.leftovers[0].name : p.leftovers.length + " games")
        message: "The launch option was removed, but its files stay in the game folder and keep loading. Remove them under Games below."
    }

    HeroCard {
        visible: p.ready
        icon: "image-resize-symbolic"
        title: p.on ? "OptiScaler is on" : "OptiScaler is off"
        subtitle: [p.vars.OptiScalerVersion ? "OptiScaler " + p.vars.OptiScalerVersion.replace(/^stable-|^edge-/, "") + " (" + p.channel + ")" : "",
                   p.vars.fsrversion ? "FSR " + p.vars.fsrversion : "", p.vars.xessversion ? "XeSS " + p.vars.xessversion : "",
                   p.vars.FakeNvapiVersion ? "fakenvapi " + p.vars.FakeNvapiVersion : ""].filter(x => x).join("  ·  ")
                  + "\nFor games that start through GOverlay's launcher"
        Toggle { accessibleName: "OptiScaler"; checked: p.on; onToggled: c => p.setConf("GOVERLAY_OPTISCALER", c ? "1" : "0") }
    }

    ColumnLayout {
        visible: p.ready
        Layout.fillWidth: true; spacing: 4

        // ---- set up a game ----------------------------------------------------------------
        SectionLabel { text: "Add a game" }
        SettingCard {
            icon: "applications-games-symbolic"; title: "Steam launch options"
            description: "Steam → right-click a game → Properties → Launch options, then paste:\n" + p.launchCmd
            descriptionLines: 4
            FButton { id: copyLaunch; text: "Copy"; accent: true; onClicked: p.copy(p.launchCmd, copyLaunch) }
        }
        SettingCard {
            visible: p.hasLutris
            icon: "lutris"; iconMask: false; iconFallback: "folder-games"; title: "Lutris command prefix"
            description: "Lutris → right-click a game → Configure → System options (turn on Advanced) → Command prefix, then paste:\n" + p.lutrisPrefix
                       + "\nFor every game at once, use Lutris → Preferences → Global options or a runner's options instead"
            descriptionLines: 5
            FButton { id: copyLutris; text: "Copy"; accent: true; onClicked: p.copy(p.lutrisPrefix, copyLutris) }
        }
        SettingCard {
            icon: "utilities-terminal-symbolic"; title: "Combine with other tools"
            description: "Build one command with GameMode, Gamescope or Proton options as well"
            clickable: true; onClicked: app.go("launchopts")
        }
        SettingCard {
            icon: "help-about-symbolic"; title: "How it works"
            readonly property string key: p.keyName(p.val("Menu", "ShortcutKey"))
            description: "When the game starts, OptiScaler is copied next to its .exe and the original files are backed up. "
                       + (key === "No key" ? "OptiScaler's own menu has no key set (see In-game menu below)."
                          : "Press " + (key || "the menu key") + " in game for OptiScaler's own menu.")
            descriptionLines: 4
        }

        // ---- upscaling ----------------------------------------------------------------------
        SectionLabel { text: "Upscaling" }
        SettingCard {
            icon: "image-resize-symbolic"; title: "DirectX 12 upscaler"
            description: "Replaces the DLSS, FSR or XeSS the game offers. FSR 3.1 becomes FSR 4 on supported AMD GPUs"
            IniCombo { section: "Upscalers"; key: "Dx12Upscaler"; opts: [["Default", "auto"], ["FSR 3.1 / FSR 4", "fsr31"], ["XeSS", "xess"], ["FSR 2.2", "fsr22"], ["FSR 2.1", "fsr21"], ["DLSS (NVIDIA)", "dlss"]] }
        }
        SettingCard {
            icon: "image-resize-symbolic"; title: "DirectX 11 upscaler"
            IniCombo { section: "Upscalers"; key: "Dx11Upscaler"; opts: [["Default", "auto"], ["FSR 3.1 / FSR 4 (via DX12)", "fsr31_12"], ["XeSS (via DX12)", "xess_12"], ["FSR 2.2", "fsr22"], ["FSR 3.1", "fsr31"], ["XeSS (Intel Arc only)", "xess"], ["FSR 2.2 (via DX12)", "fsr22_12"], ["FSR 2.1 (via DX12)", "fsr21_12"], ["DLSS (NVIDIA)", "dlss"]] }
        }
        SettingCard {
            icon: "image-resize-symbolic"; title: "Vulkan upscaler"
            IniCombo { section: "Upscalers"; key: "VulkanUpscaler"; opts: [["Default", "auto"], ["FSR 3.1 / FSR 4 (via DX12)", "fsr31_12"], ["FSR 3.1", "fsr31"], ["FSR 2.1 (via DX12)", "fsr21_12"], ["XeSS", "xess"], ["FSR 2.2", "fsr22"], ["FSR 2.1", "fsr21"], ["DLSS (NVIDIA)", "dlss"]] }
        }
        SettingCard {
            icon: "draw-brush-symbolic"; title: "Override sharpness"
            description: "Use the strength below instead of the game's own sharpening"
            Toggle { accessibleName: "Override sharpness"; checked: p.val("Sharpness", "OverrideSharpness") === "true"; onToggled: c => p.setOpti("Sharpness", "OverrideSharpness", c ? "true" : "false") }
        }
        SettingCard {
            visible: p.val("Sharpness", "OverrideSharpness") === "true"
            indent: true; title: "Sharpness"
            Txt { text: shp.value.toFixed(2); secondary: true; Layout.preferredWidth: 36; horizontalAlignment: Text.AlignRight }
            FSlider {
                id: shp; from: 0; to: 1.3; stepSize: 0.05
                value: { const v = parseFloat(p.val("Sharpness", "Sharpness")); return isNaN(v) ? 0.3 : v }
                onThrottledMoved: v => p.setOpti("Sharpness", "Sharpness", v.toFixed(2))
            }
        }

        // ---- frame generation ----------------------------------------------------------------
        SectionLabel { text: "Frame generation" }
        SettingCard {
            icon: "media-playback-start-symbolic"; title: "Frame generation output"
            description: "What makes the extra frames. FSR frame generation works on any GPU"
            // OptiScaler only makes frames with [FrameGen] Enabled=true (default false), so it follows the output
            IniCombo {
                section: "FrameGen"; key: "FGOutput"
                opts: [["Default (off)", "auto"], ["Off", "nofg"], ["FSR frame generation", "fsrfg"], ["XeSS frame generation", "xefg"], ["Nukem's DLSSG to FSR3", "nukems"]]
                manual: true
                onPicked: v => p.setOptiMany([["FrameGen", "FGOutput", v], ["FrameGen", "Enabled", v === "auto" ? "auto" : v === "nofg" ? "false" : "true"]])
            }
        }
        SettingCard {
            icon: "go-next-symbolic"; title: "Frame generation input"
            // an output does nothing without an input (both default to none)
            readonly property bool missing: !["auto", "nofg"].includes(p.val("FrameGen", "FGOutput")) && ["auto", "nofg"].includes(p.val("FrameGen", "FGInput"))
            description: missing ? "Choose one, or no frames are made: the output above needs an input"
                                 : "Which of the game's own frame generation options to take over"
            IniCombo { section: "FrameGen"; key: "FGInput"; opts: [["Default (none)", "auto"], ["None", "nofg"], ["DLSS frame generation", "dlssg"], ["FSR 3.1 frame generation", "fsrfg"], ["FSR 3.0 frame generation", "fsrfg30"], ["Nukem's DLSSG to FSR3", "nukems"], ["From the upscaler (needs HUD fix)", "upscaler"]] }
        }

        // ---- GPU ----------------------------------------------------------------------------
        SectionLabel { text: p.gpu === "amd" ? "AMD and FSR 4" : "GPU" }
        SettingCard {
            icon: "update-none-symbolic"; title: "Upgrade FSR 3.1 to FSR 4"
            description: "Default: on for Radeon RX 6000 and newer and AMD APUs"
            IniCombo { section: "FSR"; key: "Fsr4Update"; opts: p.tri }
        }
        SettingCard {
            icon: "speedometer-symbolic"; title: "FSR 4 INT8 model"
            description: "A lighter FSR 4 for GPUs without FP8 support, like the RX 6000 and 7000 series"
            IniCombo { section: "FSR"; key: "Fsr4ForceEnableInt8"; opts: [["Default", "auto"], ["Off", "0"], ["INT8", "1"], ["INT8 for RDNA 2", "2"], ["INT8 Lite", "3"]] }
        }
        SettingCard {
            icon: "monitor-symbolic"; title: "Report the GPU as NVIDIA"
            description: "Lets games show their DLSS options so OptiScaler can replace them. Default: on for AMD and Intel"
            IniCombo { section: "Spoofing"; key: "Dxgi"; opts: p.tri }
        }
        SettingCard {
            icon: "preferences-system-symbolic"; title: "Use fakenvapi"
            description: "Stands in for NVIDIA's driver library, needed for Reflex and DLSS frame generation. Default: on for AMD and Intel"
            IniCombo { section: "NvApi"; key: "OverrideNvapiDll"; opts: p.tri }
        }
        SettingCard {
            icon: "chronometer-symbolic"; title: "Reflex"
            description: "Low-latency mode, through fakenvapi"
            IniCombo { nvapi: true; key: "force_reflex"; opts: [["Follow the game", "0"], ["Force off", "1"], ["Force on", "2"]] }
        }
        SettingCard {
            icon: "chronometer-symbolic"; title: "LatencyFlex"
            description: "Lowers latency in games that have FSR frame generation but no Reflex"
            Toggle { accessibleName: "LatencyFlex"; checked: p.nv.force_latencyflex === "1"; onToggled: c => p.setNv("force_latencyflex", c ? "1" : "0") }
        }

        // ---- overlay ------------------------------------------------------------------------
        SectionLabel { text: "In-game menu" }
        SettingCard {
            icon: "input-keyboard-symbolic"; title: "Menu key"
            description: "Opens OptiScaler's menu while playing"
            IniCombo { section: "Menu"; key: "ShortcutKey"; opts: p.keys }
        }
        SettingCard {
            icon: "zoom-in-symbolic"; title: "Menu size"
            IniCombo { section: "Menu"; key: "Scale"; opts: [["Default", "auto"], ["75 %", "0.75"], ["100 %", "1.0"], ["125 %", "1.25"], ["150 %", "1.5"], ["200 %", "2.0"]] }
        }
        SettingCard {
            icon: "speedometer-symbolic"; title: "FPS counter"
            Toggle { accessibleName: "FPS counter"; checked: p.val("Menu", "ShowFps") === "true"; onToggled: c => p.setOpti("Menu", "ShowFps", c ? "true" : "false") }
        }
        SettingCard {
            icon: "help-about-symbolic"; title: "Startup message"
            description: "The note OptiScaler shows when a game starts"
            Toggle { accessibleName: "Startup message"; checked: p.val("Menu", "DisableSplash") !== "true"; onToggled: c => p.setOpti("Menu", "DisableSplash", c ? "false" : "true") }
        }

        // ---- wrapper -------------------------------------------------------------------------
        SectionLabel { text: "Advanced" }
        SettingCard {
            visible: p.channels.length > 1
            icon: "vcs-branch-symbolic"; title: "Build"
            description: "Bleeding edge has the newest fixes but can break games"
            FCombo {
                readonly property var opts: p.channels
                model: opts.map(c => c === "stable" ? "Stable" : c === "edge" ? "Bleeding edge" : "Custom")
                currentIndex: Math.max(0, opts.indexOf(p.channel))
                onActivated: i => p.setConf("OPT_CHANNEL", opts[i])
            }
        }
        SettingCard {
            icon: "extension-symbolic"; title: "Load as"
            description: "The DLL name OptiScaler takes in the game folder. Try another one if a game ignores it"
            FCombo {
                readonly property var opts: ["dxgi.dll", "winmm.dll", "version.dll", "dbghelp.dll", "d3d12.dll", "wininet.dll", "winhttp.dll"]
                model: opts; currentIndex: Math.max(0, opts.indexOf(p.conf.DLL || "dxgi.dll"))
                onActivated: i => p.setConf("DLL", opts[i])
            }
        }
        SettingCard {
            icon: "document-save-symbolic"; title: "Keep changes made in game"
            description: "Settings changed in OptiScaler's menu are kept and copied back here, but a later change on this page wins the next time the game starts. Off: every start uses the settings on this page"
            Toggle { accessibleName: "Keep changes made in game"; checked: (p.conf.PRESERVE_INI || "true") === "true"; onToggled: c => p.setConf("PRESERVE_INI", c ? "true" : "false") }
        }
        SettingCard {
            icon: "plugins-symbolic"; iconFallback: "preferences-plugin"; title: "Load ASI plugins"
            description: "Runs the bundled OptiPatcher, which unlocks upscaler options in some games"
            Toggle { accessibleName: "Load ASI plugins"; checked: p.val("Plugins", "LoadAsiPlugins") === "true"; onToggled: c => p.setOpti("Plugins", "LoadAsiPlugins", c ? "true" : "false") }
        }
        SettingCard {
            icon: "view-list-text-symbolic"; title: "OptiScaler log detail"
            IniCombo { section: "Log"; key: "LogLevel"; opts: [["Default (everything)", "auto"], ["Debug", "1"], ["Info", "2"], ["Warnings", "3"], ["Errors only", "4"]] }
        }
        SettingCard {
            icon: "view-list-text-symbolic"; title: "Launcher log"
            description: "What GOverlay's launcher did on the last game start: files copied, DLL overrides, MangoHud and OptiScaler"
            external: true; clickable: true
            onClicked: sh.launch("xdg-open \"" + p.gov + "/logs/global/bgmod.log\"")
        }
        SettingCard {
            icon: "folder-symbolic"; title: "Settings folder"
            description: "bgmod.conf, OptiScaler.ini and fakenvapi.ini"
            external: true; clickable: true
            onClicked: sh.launch("xdg-open \"" + p.cfgDir + "\"")
        }

        // ---- games -----------------------------------------------------------------------------
        SectionLabel { text: "Games" }
        SettingCard {
            visible: p.games.length === 0 && p.leftovers.length === 0
            icon: "applications-games-symbolic"; title: p.games.length === 0 ? "No games use it yet" : ""   // status, not a setting: kept out of search
            description: "Games show up here once their Steam launch options or Lutris command prefix use the commands above"
        }
        Repeater {
            model: p.games
            SettingCard {
                icon: "applications-games-symbolic"
                title: modelData.name
                description: (modelData.source === "steam" ? "Steam · " : modelData.source === "lutris" ? "Lutris · " : "")
                           + (modelData.uninstall ? "Set to remove OptiScaler on its next start" : modelData.source === "log" ? "Has run through GOverlay's launcher" : "Starts through GOverlay's launcher")
                           // a game pointed at its own wrapper copy uses that folder's settings, not this page's
                           + (modelData.options && modelData.options.indexOf("gameconfig/global/bgmod") < 0 && !modelData.uninstall ? " · uses its own settings from GOverlay" : "")
                           + (modelData.log ? " · has a log" : "")
                FButton { visible: modelData.log !== ""; text: "Log"; onClicked: sh.launch("xdg-open " + sh.q(modelData.log)) }
            }
        }
        Repeater {
            model: p.leftovers
            SettingCard {
                icon: "data-warning"; title: modelData.name
                description: "OptiScaler is still in this game's folder and loads every time, but the game no longer starts through GOverlay's launcher. Removing moves "
                           + modelData.remove.length + " files to the Trash" + (modelData.restore.length ? " and puts back " + modelData.restore.length + " original" + (modelData.restore.length > 1 ? "s" : "") : "")
                descriptionLines: 4
                FButton {
                    readonly property bool busy: !!p.cleaning[modelData.dir]
                    text: busy ? "Removing…" : "Remove"; enabled: !busy; accent: true
                    onClicked: p.removeLeftover(modelData.dir)
                }
            }
        }
        SettingCard {
            visible: p.profiles.length > 0
            icon: "document-edit-symbolic"; title: "Games with their own settings"
            description: p.profiles.join(", ") + " · these use their own copy and are edited in GOverlay"
            FButton { text: "Open GOverlay"; onClicked: sh.launch("goverlay") }
        }
        SettingCard {
            icon: "edit-delete-symbolic"; title: "Remove OptiScaler from a game"
            description: "Keep the launch option and turn OptiScaler off: it's removed from each game the next time it starts. If you take the launch option out first, the files stay and show up above. To put the original files back right away, start the game once with:\n"
                       + "Steam: " + p.uninstallCmd + (p.hasLutris ? "\nLutris command prefix: " + p.lutrisUninstall : "")
            descriptionLines: 8
            FButton { id: copyUn; text: p.hasLutris ? "Copy for Steam" : "Copy"; onClicked: p.copy(p.uninstallCmd, copyUn) }
            FButton { id: copyUnL; visible: p.hasLutris; text: "Copy for Lutris"; onClicked: p.copy(p.lutrisUninstall, copyUnL) }
        }
    }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "goverlay"; iconMask: false; iconFallback: "configure"; title: "GOverlay"; description: "Download OptiScaler updates, FSR 4 versions and per-game settings"; external: true; clickable: true; onClicked: sh.launch("goverlay") }
    SettingCard { icon: "speedometer-symbolic"; title: "MangoHud"; description: "Also turned on per game by GOverlay's launcher"; clickable: true; onClicked: app.go("mangohud") }

    // Windows virtual-key codes OptiScaler accepts for ShortcutKey
    readonly property var keys: [["Default (Insert)", "auto"], ["Insert", "0x2D"], ["Home", "0x24"], ["End", "0x23"], ["Page Up", "0x21"], ["Page Down", "0x22"],
                                 ["F10", "0x79"], ["F11", "0x7A"], ["F12", "0x7B"], ["Pause", "0x13"], ["Scroll Lock", "0x91"], ["Backspace", "0x08"], ["No key", "-1"]]
    function keyName(v) {
        if (String(v) === "auto") return "Insert"
        const k = keys.find(x => x[1].toLowerCase() === String(v).toLowerCase())
        return k ? k[0] : ""
    }
}
