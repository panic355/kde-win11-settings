import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.kirigami as K
import "../components"

// Desktop background: picture, video (our own plugin) or Wallpaper Engine (Steam Workshop),
// per monitor or for all monitors at once.
Page {
    id: p
    readonly property string imagePlugin: "org.kde.image"
    readonly property string videoPlugin: "org.kde.win11settings.video"
    readonly property string wpePlugin: "com.github.catsout.wallpaperEngineKde"

    // One entry per monitor's desktop in the current activity:
    // { id, screen, x, y, w, h, plugin, image, fill, video, wpe, preview, name }
    property var screens: []
    property int target: -1          // -1 = all monitors, otherwise index into screens
    property var walls: []
    property var recent: []          // user-picked images, newest first
    property var recentVideos: []    // [{ path, thumb }]
    property bool recentLoaded: false
    property string kind: ""         // shown section: image | video | wpe  ("" = follow current wallpaper)

    // hyprpaper (Hyprland) has no "Center"
    readonly property var modes: desk.isHyprland ? [["Fill", "2"], ["Fit", "1"], ["Stretch", "0"], ["Tile", "3"]]
                                                 : [["Fill", "2"], ["Fit", "1"], ["Stretch", "0"], ["Center", "6"], ["Tile", "3"]]
    readonly property var targets: target >= 0 && target < screens.length ? [screens[target]] : screens
    function same(f) { return targets.length && targets.every(s => f(s) === f(targets[0])) ? f(targets[0]) : "" }
    readonly property string currentPlugin: same(s => s.plugin)
    readonly property string currentImage: currentPlugin === imagePlugin ? same(s => s.image) : ""
    readonly property string currentFill: same(s => s.fill)
    readonly property string currentVideo: currentPlugin === videoPlugin ? same(s => s.video) : ""
    readonly property string currentWpe: currentPlugin === wpePlugin ? same(s => s.wpe) : ""
    // video settings of the first targeted monitor that plays a video
    readonly property var vs: targets.find(s => s.plugin === videoPlugin) || { vfill: 2, vmuted: true, vvol: 50, vspeed: 1, vpause: 1 }
    readonly property bool targetsUseVideo: targets.some(s => s.plugin === videoPlugin)
    // sound toggle: shows the requested state right away, until the reloaded config confirms it
    property var soundOverride: undefined
    readonly property bool soundOn: soundOverride !== undefined ? soundOverride : !vs.vmuted
    onVsChanged: soundOverride = undefined
    readonly property bool targetsUseWpe: targets.some(s => s.plugin === wpePlugin)
    readonly property string shownKind: kind !== "" ? kind
        : currentPlugin === videoPlugin ? "video" : currentPlugin === wpePlugin ? "wpe" : "image"

    readonly property string thumbFn: "thumb(){ d=\"$HOME/.cache/kde-win11-settings/thumbs\"; mkdir -p \"$d\"; t=\"$d/$(printf %s \"$1\" | md5sum | cut -c1-16).jpg\";"
        + " [ -s \"$t\" ] || ffmpeg -loglevel error -y -ss 1 -i \"$1\" -frames:v 1 -vf scale=640:-2 \"$t\" </dev/null >/dev/null 2>&1"
        + " || ffmpeg -loglevel error -y -i \"$1\" -frames:v 1 -vf scale=640:-2 \"$t\" </dev/null >/dev/null 2>&1; [ -s \"$t\" ] && echo \"$t\"; };"

    // decodes a %-encoded path from a file:// URL (Plasma stores # ? % encoded)

    function plasma(script, cb) {
        sh.run("qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript " + sh.q(script), cb)
    }

    // Hyprland: hyprpaper's fit modes for the page's Fill / Fit / Stretch / Center / Tile
    readonly property var hyprFits: ({ "2": "cover", "1": "contain", "0": "fill", "6": "contain", "3": "tile" })
    readonly property var fillOfFit: ({ cover: "2", contain: "1", fill: "0", tile: "3" })
    function loadHypr() {
        sh.run(desk.hyprHelper + " wallpapers", o => {
            let l = []
            try { l = JSON.parse(o) } catch (e) {}
            screens = l.map((m, i) => ({ id: i, screen: i, x: m.x, y: m.y, w: m.w, h: m.h, plugin: imagePlugin,
                                         image: m.source || m.path, fill: fillOfFit[m.fit] || "2", video: "", wpe: "",
                                         preview: m.path, name: m.name, vfill: 2, vmuted: true, vvol: 50, vspeed: 1, vpause: 1, wdm: 0 }))
                .sort((a, b) => a.x - b.x || a.y - b.y)
            if (target >= screens.length) target = -1
            seedCurrent()
        })
        desk.refreshHypr()
    }
    function load() {
        if (desk.kind === "") return        // not detected yet: onKindChanged loads
        if (desk.isHyprland) { loadHypr(); loadWalls(); return }
        const script = "var ds = desktopsForActivity(currentActivity());"
            + "function rd(d, plug, key) { d.currentConfigGroup = ['Wallpaper', plug, 'General']; return d.readConfig(key) || '' }"
            + "for (var i = 0; i < ds.length; i++) { var d = ds[i]; if (d.screen < 0) continue; var g = screenGeometry(d.screen);"
            + " print([d.id, d.screen, g.x, g.y, g.width, g.height, d.wallpaperPlugin,"
            + " rd(d, '" + imagePlugin + "', 'Image'), rd(d, '" + imagePlugin + "', 'FillMode'),"
            + " rd(d, '" + videoPlugin + "', 'VideoPath'), rd(d, '" + wpePlugin + "', 'WallpaperSource'),"
            + " ['FillMode', 'Muted', 'Volume', 'Speed', 'PauseMode'].map(function (k) { return rd(d, '" + videoPlugin + "', k) }).join(','), rd(d, '" + wpePlugin + "', 'DisplayMode')].join('|') + '\\n') }"
        // Work out a preview image for each monitor, whatever kind of wallpaper it has.
        sh.run(thumbFn + sh.decFn + " qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript " + sh.q(script)
               + " | while IFS='|' read -r id scr x y w h plug img fill vid wpe vopt wdm; do [ -n \"$id\" ] || continue; img=$(dec \"${img#file://}\"); vid=${vid#file://}; r=;"
               + " case \"$plug\" in"
               + "  " + videoPlugin + ") r=$(thumb \"$vid\");;"
               + "  " + wpePlugin + ") wd=${wpe#file://}; wd=$(dirname \"${wd%+*}\"); r=$(ls \"$wd\"/preview.* 2>/dev/null | head -1);;"
               + "  *) r=$img; if [ -d \"$img\" ]; then f=$(ls -S \"$img\"/contents/images/* 2>/dev/null | head -1); [ -n \"$f\" ] && r=$f; fi;;"
               + " esac; echo \"$id|$scr|$x|$y|$w|$h|$plug|$img|$fill|$vid|$wpe|$r|$vopt|$wdm\"; done; echo ---; kscreen-doctor -j", o => {
            const parts = o.split("---\n")
            let outs = []
            try { outs = JSON.parse(parts[1]).outputs.filter(x => x.enabled) } catch (e) {}
            screens = parts[0].trim().split("\n").filter(l => l).map(l => {
                const f = l.split("|")
                const s = { id: +f[0], screen: +f[1], x: +f[2], y: +f[3], w: +f[4], h: +f[5], plugin: f[6], image: f[7],
                            fill: f[8] || "2", video: f[9], wpe: f[10], preview: f[11], name: "" }
                const v = (f[12] || "").split(",")
                s.vfill = v[0] === "" || v[0] === undefined ? 2 : +v[0]
                s.vmuted = v[1] !== "false"
                s.vvol = v[2] ? +v[2] : 50
                s.vspeed = v[3] ? +v[3] : 1
                s.vpause = v[4] === "" || v[4] === undefined ? 1 : +v[4]
                s.wdm = f[13] === "" || f[13] === undefined ? 0 : +f[13]
                const out = outs.find(o => o.pos.x === s.x && o.pos.y === s.y)
                if (out) s.name = out.name
                return s
            }).sort((a, b) => a.x - b.x || a.y - b.y)
            if (target >= screens.length) target = -1
            seedCurrent()
        })
        loadWalls()
        sh.run("[ -d \"$HOME/.local/share/plasma/wallpapers/" + videoPlugin + "\" ] || [ -d \"/usr/share/plasma/wallpapers/" + videoPlugin + "\" ]", (o, code) => videoPluginInstalled = code === 0)
    }
    // Plasma's wallpaper packages (also usable on Hyprland: hyprpaper gets the package's image)
    function loadWalls() {
        sh.run("for d in /usr/share/wallpapers/*/ $HOME/.local/share/wallpapers/*/; do [ -d \"$d/contents\" ] || continue; t=\"$d/contents/screenshot.png\"; [ -f \"$t\" ] || t=$(ls -S \"$d\"/contents/images/* 2>/dev/null | tail -1); echo \"${d%/}|$t\"; done", o => {
            walls = o.trim().split("\n").filter(l => l).map(l => { const f = l.split("|"); return { dir: f[0], thumb: f[1], name: f[0].split("/").pop() } })
        })
    }
    Connections { target: desk; function onKindChanged() { p.load() } }
    property bool videoPluginInstalled: true

    property bool recentVideosLoaded: false
    property var pendingRecent: []        // picked before the saved lists were read
    property var pendingVideos: []
    function loadRecent() {
        sh.readConfig("kde-win11-settingsrc", "Background", "Recent", "[]", v => {
            try { recent = JSON.parse(v) } catch (e) { recent = [] }
            recentLoaded = true
            const q = pendingRecent; pendingRecent = []
            q.forEach(x => remember(x))
            seedCurrent()
        })
        sh.readConfig("kde-win11-settingsrc", "Background", "RecentVideos", "[]", v => {
            let list = []
            try { list = JSON.parse(v) } catch (e) {}
            recentVideos = list.map(x => ({ path: x, thumb: "" }))
            recentVideosLoaded = true
            const q = pendingVideos; pendingVideos = []
            q.forEach(x => rememberVideo(x))
            if (list.length) makeThumbs(list)
        })
    }
    // fills in video thumbnails (cached in ~/.cache) without touching the list itself
    function makeThumbs(paths) {
        sh.run(thumbFn + paths.map(x => "echo \"$(thumb " + sh.q(x) + ")\";").join(" "), o => {
            const t = o.split("\n")
            recentVideos = recentVideos.map(r => { const i = paths.indexOf(r.path); return i >= 0 && t[i] ? { path: r.path, thumb: t[i] } : r })
        })
    }
    // Custom images set elsewhere (e.g. via Plasma's own dialog) also count as recent.
    function seedCurrent() {
        if (!recentLoaded) return
        screens.forEach(s => { if (s.plugin === imagePlugin && s.image && !s.image.includes("/wallpapers/") && !recent.includes(s.image)) remember(s.image) })
    }
    function remember(path) {
        if (!recentLoaded) { pendingRecent = pendingRecent.concat([path]); return }
        recent = [path].concat(recent.filter(x => x !== path)).slice(0, 10)
        sh.writeConfig("kde-win11-settingsrc", "Background", "Recent", JSON.stringify(recent), null)
    }
    // Updates the list in memory (re-reading right after writing could still return the
    // old list and drop the new video) and only makes a thumbnail for the new entry.
    function rememberVideo(path) {
        if (!recentVideosLoaded) { pendingVideos = pendingVideos.concat([path]); return }
        const list = [path].concat(recentVideos.map(x => x.path).filter(x => x !== path)).slice(0, 10)
        sh.writeConfig("kde-win11-settingsrc", "Background", "RecentVideos", JSON.stringify(list), null)
        const old = recentVideos.find(r => r.path === path)
        recentVideos = list.map(x => (recentVideos.find(r => r.path === x) || { path: x, thumb: "" }))
        if (!old || !old.thumb) makeThumbs([path])
    }
    Component.onCompleted: { load(); loadRecent(); loadWpe(); if (app.routeArg) kind = app.routeArg; else if (app.arg("bgkind")) kind = app.arg("bgkind") }

    function screenLabel(i) { return "Monitor " + (i + 1) + (screens[i].name ? " (" + screens[i].name + ")" : "") }
    function listFor(screenIdx) { return screenIdx === undefined || screenIdx === null ? targets : screenIdx < 0 ? screens : [screens[screenIdx]] }

    // Switch the given monitors to `plugin` and write its settings.
    // Hyprland: hyprpaper on the given monitors (all of them → one rule for every monitor)
    property string hyprError: ""
    function hyprSet(list, path, fill) {
        const mons = list.length === screens.length ? "*" : list.map(s => s.name).join(",")
        hyprError = ""
        sh.run(desk.hyprHelper + " wallpaper " + sh.q(mons) + " " + sh.q(path) + " " + (hyprFits[String(fill)] || "cover") + " save",
               (o, code, err) => { if (code !== 0) hyprError = (err || o).trim() || "hyprpaper failed (exit code " + code + ")"; load() })
    }
    function setWallpaper(list, plugin, values) {
        const ids = list.map(s => s.id)
        let js = "var ids = " + JSON.stringify(ids) + "; var v = " + JSON.stringify(values) + ";"
            + "for (var i = 0; i < ids.length; i++) { var d = desktopById(ids[i]); if (!d) continue;"
            + (plugin ? " d.wallpaperPlugin = " + JSON.stringify(plugin) + ";" : "")
            + " d.currentConfigGroup = ['Wallpaper', d.wallpaperPlugin, 'General'];"
            + " for (var k in v) d.writeConfig(k, v[k]); d.reloadConfig() }"
        plasma(js, () => load())
    }
    // Change settings of the targeted monitors that already use `plugin`.
    function setOption(plugin, key, value) {
        if (desk.isHyprland) {
            // the fit: set each targeted monitor's picture again with the new fit
            if (key === "FillMode") targets.filter(s => s.image).forEach(s => hyprSet([s], s.image, value))
            return
        }
        setWallpaper(targets.filter(s => s.plugin === plugin), null, { [key]: value })
    }

    function applyImage(path, isFile, screenIdx) {
        if (isFile) remember(path)
        if (desk.isHyprland) { hyprSet(listFor(screenIdx), path, currentFill || "2"); return }
        setWallpaper(listFor(screenIdx), imagePlugin, { Image: sh.url(path) })
    }
    function applyVideo(path, screenIdx) {
        rememberVideo(path)
        setWallpaper(listFor(screenIdx), videoPlugin, { VideoPath: path })
    }

    // ---- Wallpaper Engine ------------------------------------------------
    property var wpeItems: []        // { id, title, type, dir, file, preview, lib }
    property var wpeLibs: []
    property bool wpeInstalled: false
    property bool wpePluginInstalled: false
    // shared libraries the plugin's native part can't find (it then fails to load → black desktop)
    property var wpeMissing: []
    readonly property bool wpePluginWorks: wpePluginInstalled && wpeMissing.length === 0
    // library → Arch package that provides it
    readonly property var libPackages: ({ "libmpv": "mpv" })
    readonly property string wpeFixPkgs: wpeMissing.map(l => libPackages[l.split(".so")[0]] || "").filter(x => x).join(" ")
    property bool needsPlasmaRestart: false
    property bool wpeScanned: false
    property string wpeFilter: "all"
    property string wpeNotice: ""
    // plugin DisplayMode: 0 Aspect (fit, black bars), 1 Crop (fill), 2 Scale (stretch)
    readonly property int wpeFillMode: { const t = targets.find(s => s.plugin === wpePlugin); return t ? t.wdm : 1 }
    readonly property var wpeShown: wpeItems.filter(w => (wpeFilter === "all" || w.type === wpeFilter)
                                                          && (!wpeSearch.text || w.title.toLowerCase().includes(wpeSearch.text.toLowerCase())))
    function loadWpe() {
        // Steam libraries → Workshop items for Wallpaper Engine (app 431960) + its bundled default projects
        const override = app.arg("wpe-dir")   // dev/testing: a folder laid out like a Steam library
        sh.run("libs=; for d in \"$HOME/.local/share/Steam\" \"$HOME/.steam/steam\" \"$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam\"; do"
             + " [ -f \"$d/steamapps/libraryfolders.vdf\" ] && libs=$(grep -E '^\\s*\"path\"' \"$d/steamapps/libraryfolders.vdf\" | cut -d'\"' -f4) && break; done;"
             + (override ? " libs=" + sh.q(override) + ";" : "")
             + " echo \"$libs\" | while read -r l; do [ -n \"$l\" ] || continue; echo \"@@LIB|$l\";"
             + "  [ -d \"$l/steamapps/common/wallpaper_engine\" ] && echo \"@@WE|$l\";"
             + "  for p in \"$l\"/steamapps/workshop/content/431960/*/project.json \"$l\"/steamapps/common/wallpaper_engine/projects/defaultprojects/*/project.json; do"
             + "   [ -f \"$p\" ] || continue; echo \"@@ITEM|$l|$(dirname \"$p\")\"; tr -d '\\n\\r' < \"$p\"; echo; done; done;"
             + " for d in /usr/share/plasma/wallpapers/" + wpePlugin + " \"$HOME/.local/share/plasma/wallpapers/" + wpePlugin + "\"; do [ -d \"$d\" ] && echo \"@@PLUGIN\"; done;"
             + " for so in /usr/lib/qt6/qml/com/github/catsout/wallpaperEngineKde/*.so; do [ -f \"$so\" ] && ldd \"$so\" 2>/dev/null | awk '/not found/ {print \"@@MISSING|\" $1}'; done", o => {
            const items = [], libs = []
            let we = false, plug = false
            const missing = []
            const lines = o.split("\n")
            for (let i = 0; i < lines.length; i++) {
                const l = lines[i]
                if (l.startsWith("@@LIB|")) libs.push(l.slice(6))
                else if (l.startsWith("@@WE|")) we = true
                else if (l === "@@PLUGIN") plug = true
                else if (l.startsWith("@@MISSING|")) { if (!missing.includes(l.slice(10))) missing.push(l.slice(10)) }
                else if (l.startsWith("@@ITEM|")) {
                    const f = l.split("|"), json = lines[++i] || ""
                    try {
                        const pj = JSON.parse(json)
                        const type = String(pj.type || "").toLowerCase()
                        if (!["video", "scene", "web"].includes(type)) continue
                        items.push({ id: f[2].split("/").pop(), title: pj.title || f[2].split("/").pop(), type: type,
                                     dir: f[2], file: pj.file || "", preview: pj.preview ? f[2] + "/" + pj.preview : "", lib: f[1] })
                    } catch (e) {}
                }
            }
            items.sort((a, b) => a.title.localeCompare(b.title))
            wpeItems = items; wpeLibs = libs; wpeInstalled = we || items.length > 0; wpePluginInstalled = plug; wpeMissing = missing; wpeScanned = true
        })
    }
    function applyWpe(w, screenIdx) {
        wpeNotice = ""
        if (w.type === "video") {
            // plain videos play fine in our own lightweight video plugin
            if (!videoPluginInstalled) {
                wpeNotice = "“" + w.title + "” is a video wallpaper, which needs this app's video wallpaper plugin. Run install.sh from the app's folder again to add it."
                return
            }
            applyVideo(w.dir + "/" + w.file, screenIdx)
            return
        }
        if (wpePluginInstalled && !wpePluginWorks) {
            wpeNotice = "The Wallpaper Engine plugin can't load because " + wpeMissing.join(", ") + " is missing, so “" + w.title + "” would show a black screen. Fix it below first."
            return
        }
        if (!wpePluginInstalled) {
            wpeNotice = "“" + w.title + "” is a " + w.type + " wallpaper. Install the Wallpaper Engine plugin below to use scene and web wallpapers."
            return
        }
        setWallpaper(listFor(screenIdx), wpePlugin, {
            // plain (unencoded) file:// paths: exactly the format the plugin itself writes
            SteamLibraryPath: "file://" + w.lib,
            WallpaperWorkShopId: w.id,
            WallpaperSource: "file://" + w.dir + "/" + w.file + "+" + w.type,
            DisplayMode: wpeFillMode
        })
    }
    function wpeIsCurrent(w) {
        return (currentWpe && currentWpe.includes("/" + w.id + "/")) || (currentVideo && w.type === "video" && currentVideo === w.dir + "/" + w.file)
    }

    // ---- Hyprland: hyprpaper status ----
    HyprConfigBar {}
    InfoBar {
        visible: p.hyprError !== ""
        severity: "error"; title: "Couldn't set the background"; message: p.hyprError
        FButton { text: "Dismiss"; onClicked: p.hyprError = "" }
    }
    SettingCard {
        visible: desk.isHyprland && !p.iiWall && !!desk.hypr.hyprpaper && !desk.hypr.hyprpaper.installed
        icon: "data-warning"; title: "hyprpaper isn't installed"
        description: "Hyprland shows backgrounds with hyprpaper. Pictures can be set once it's installed."
        FButton { text: "Install hyprpaper"; accent: true; onClicked: installer.install({ name: "hyprpaper", pkgs: "hyprpaper", fp: "" }, ok => p.load()) }
    }
    // illogical-impulse draws its own wallpaper over hyprpaper's: the app sets it through ii
    readonly property bool iiWall: desk.isHyprland && desk.hypr.shellWallpaper === "ii"
    onIiWallChanged: if (iiWall) target = -1
    InfoBar {
        visible: p.iiWall
        title: "illogical-impulse draws your wallpaper"
        message: "Pictures set here go to illogical-impulse, which uses one picture for all screens and makes its colors from it."
    }
    InfoBar {
        visible: desk.isHyprland && !p.iiWall && desk.hypr.otherWallpapers === true
        title: "hyprpaper.conf also sets backgrounds"
        message: "Your hyprpaper.conf has its own wallpaper entries besides the ones set here, and they may win when hyprpaper starts."
    }

    // ---- monitor picker (Win11 display-arrangement style) ----
    Rectangle {
        Layout.fillWidth: true; Layout.bottomMargin: 8
        implicitHeight: 250
        radius: theme.radius; color: theme.card; border.color: theme.cardBorder

        Item {
            id: arrangement
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: picker.top; margins: 16 }
            readonly property real minX: p.screens.length ? Math.min(...p.screens.map(s => s.x)) : 0
            readonly property real minY: p.screens.length ? Math.min(...p.screens.map(s => s.y)) : 0
            readonly property real totalW: p.screens.length ? Math.max(...p.screens.map(s => s.x + s.w)) - minX : 1
            readonly property real totalH: p.screens.length ? Math.max(...p.screens.map(s => s.y + s.h)) - minY : 1
            readonly property real zoom: Math.min((width - 8 * p.screens.length) / totalW, height / totalH)
            readonly property real offX: (width - totalW * zoom - 8 * (p.screens.length - 1)) / 2

            Repeater {
                model: p.screens
                Rectangle {
                    id: mon
                    readonly property bool selected: p.target === -1 || p.target === index
                    function pick() { if (p.iiWall) return; p.target = index; p.kind = "" }
                    activeFocusOnTab: true
                    Keys.onReturnPressed: pick()
                    Keys.onSpacePressed: pick()
                    Accessible.role: Accessible.Button
                    Accessible.name: p.screenLabel(index) + (p.target === index ? ", selected" : "")
                    Accessible.onPressAction: pick()
                    FocusRing { visible: mon.activeFocus }
                    x: arrangement.offX + (modelData.x - arrangement.minX) * arrangement.zoom + 8 * index
                    y: (arrangement.height - arrangement.totalH * arrangement.zoom) / 2 + (modelData.y - arrangement.minY) * arrangement.zoom
                    width: modelData.w * arrangement.zoom; height: modelData.h * arrangement.zoom
                    radius: 6; color: "#000"; clip: true
                    border.width: selected ? 3 : 1
                    border.color: selected ? theme.accent : theme.controlBorder
                    Preview {
                        id: monPrev
                        anchors.fill: parent; anchors.margins: 3
                        path: modelData.preview
                        decodeWidth: 800
                        opacity: parent.selected ? 1 : 0.55
                    }
                    Txt {
                        // e.g. the wallpaper lives on a drive that isn't mounted
                        visible: modelData.preview !== "" && monPrev.status === Image.Error
                        anchors.centerIn: parent; width: parent.width - 20
                        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                        text: "Wallpaper file not found\n" + modelData.preview.split("/").slice(0, -1).join("/")
                        color: "#ddd"; font.pixelSize: 11; maximumLineCount: 3
                    }
                    // what kind of wallpaper this monitor has
                    Rectangle {
                        visible: modelData.plugin !== p.imagePlugin
                        anchors { right: parent.right; top: parent.top; margins: 8 }
                        width: kindTxt.implicitWidth + 14; height: 20; radius: 10; color: Qt.rgba(0, 0, 0, 0.65)
                        Txt { id: kindTxt; anchors.centerIn: parent; color: "white"; font.pixelSize: 11
                              text: modelData.plugin === p.videoPlugin ? "▶ Video" : modelData.plugin === p.wpePlugin ? "Wallpaper Engine" : modelData.plugin.split(".").pop() }
                    }
                    Rectangle {
                        anchors { left: parent.left; bottom: parent.bottom; margins: 10 }
                        width: 26; height: 26; radius: 13
                        color: parent.selected ? theme.accent : Qt.rgba(0, 0, 0, 0.6)
                        Txt { anchors.centerIn: parent; text: index + 1; color: parent.parent.selected ? theme.accentText : "white"; font.weight: Font.DemiBold }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor; hoverEnabled: true
                        onClicked: mon.pick()
                        ToolTip.visible: containsMouse; ToolTip.delay: 400; ToolTip.text: p.screenLabel(index)
                    }
                }
            }
        }
        RowLayout {
            id: picker
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 16 }
            Txt { text: "Apply to"; secondary: true; Layout.fillWidth: true }
            Repeater {
                model: [-1].concat(p.screens.map((s, i) => i))
                FButton {
                    text: modelData === -1 ? "All monitors" : p.screenLabel(modelData)
                    accent: p.target === modelData
                    visible: p.screens.length > 1 || modelData === -1
                    enabled: !p.iiWall || modelData === -1
                    onClicked: { p.target = modelData; p.kind = "" }
                }
            }
        }
    }

    // Right-click menu on thumbnails: set for a specific monitor without changing the selection.
    Menu {
        id: thumbMenu
        property var action          // function(screenIdx)
        property Item owner          // thumbnail whose ⋯ button opened the menu
        background: Rectangle { implicitWidth: 240; color: theme.popup; radius: 8; border.color: theme.controlBorder }
        Instantiator {
            model: [-1].concat(p.screens.map((s, i) => i))
            delegate: MenuItem {
                id: mi
                implicitHeight: 34
                contentItem: Txt { text: mi.text; leftPadding: 8; verticalAlignment: Text.AlignVCenter }
                background: Rectangle { anchors.fill: parent; anchors.margins: 3; radius: 4; color: mi.highlighted ? theme.navHover : "transparent" }
                text: modelData === -1 ? "Set for all monitors" : "Set for " + p.screenLabel(modelData)
                onTriggered: thumbMenu.action(modelData)
            }
            onObjectAdded: (i, o) => thumbMenu.insertItem(i, o)
            onObjectRemoved: (i, o) => thumbMenu.removeItem(o)
        }
    }

    component Thumb: Rectangle {
        id: th
        property string thumb       // image shown (gif animates on hover)
        property bool selected
        property string tip
        property string badge
        property string caption
        property int w: 112
        property int h: 72
        signal activated(int screenIdx)   // -2 = current target
        readonly property bool hidden: img.status === Image.Error && !caption
        width: hidden ? 0 : w
        height: h + (caption ? 22 : 0)
        visible: !hidden
        color: "transparent"
        // keyboard: Tab to it, Enter/Space sets it, the Menu key (or the ⋯ button) picks a monitor
        activeFocusOnTab: !hidden
        Keys.onReturnPressed: th.activated(-2)
        Keys.onSpacePressed: th.activated(-2)
        Keys.onMenuPressed: th.openMenu()
        Accessible.role: Accessible.Button
        Accessible.name: (caption || tip.split("\n")[0] || "Wallpaper") + (selected ? ", current" : "")
        Accessible.onPressAction: th.activated(-2)
        function openMenu() {
            if (p.screens.length < 2 || p.iiWall) return      // ii: one picture for all screens
            thumbMenu.owner = th
            thumbMenu.action = i => th.activated(i)
            thumbMenu.popup(more, 0, more.height)
        }
        Rectangle {
            id: frame
            width: th.w; height: th.h; radius: 4; color: "#000"; clip: true
            border.width: th.selected ? 2 : 0; border.color: theme.accent
            Preview {
                id: img; anchors.fill: parent; anchors.margins: 2
                path: th.thumb
                playing: ma.containsMouse
                decodeWidth: th.w * 2
            }
            K.Icon { visible: !th.thumb || img.status === Image.Error; anchors.centerIn: parent; width: 28; height: 28; source: "media-playback-start-symbolic"; isMask: true; color: "#aaa" }
            Rectangle {
                visible: th.badge !== ""
                anchors { right: parent.right; bottom: parent.bottom; margins: 5 }
                width: bt.implicitWidth + 10; height: 18; radius: 9; color: Qt.rgba(0, 0, 0, 0.7)
                Txt { id: bt; anchors.centerIn: parent; text: th.badge; color: "white"; font.pixelSize: 10 }
            }
            FocusRing { visible: th.activeFocus }
        }
        Txt { visible: th.caption !== ""; y: th.h + 4; width: th.w; text: th.caption; font.pixelSize: 11; secondary: true; elide: Text.ElideRight }
        MouseArea {
            id: ma
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor; hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: e => {
                if (e.button === Qt.RightButton) th.openMenu()
                else th.activated(-2)
            }
            ToolTip.visible: containsMouse && th.tip !== "" && !moreMa.containsMouse; ToolTip.text: th.tip; ToolTip.delay: 500
        }
        // "⋯" (Set for monitor…): shown on hover/focus, since right-click isn't discoverable
        Rectangle {
            id: more
            visible: p.screens.length > 1 && !p.iiWall && (ma.containsMouse || moreMa.containsMouse || th.activeFocus || thumbMenu.visible && thumbMenu.owner === th)
            anchors { right: frame.right; top: frame.top; margins: 4 }
            width: 26; height: 22; radius: 4
            color: moreMa.containsMouse ? Qt.rgba(0, 0, 0, 0.85) : Qt.rgba(0, 0, 0, 0.6)
            Txt { anchors.centerIn: parent; text: "⋯"; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold }
            Accessible.role: Accessible.Button
            Accessible.name: "Set for monitor…"
            MouseArea {
                id: moreMa
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { thumbMenu.owner = th; th.openMenu() }
                ToolTip.visible: containsMouse; ToolTip.text: "Set for monitor…"; ToolTip.delay: 300
            }
        }
    }

    SettingCard {
        icon: "folder-pictures-symbolic"; title: "Personalize your background"
        description: "Applies to " + (p.target === -1 ? "all monitors" : p.screenLabel(p.target)) + (p.screens.length > 1 && !p.iiWall ? " · use ⋯ on an item to set it for one monitor" : "")
        FCombo {
            readonly property var opts: [["Picture", "image"], ["Video", "video"], ["Wallpaper Engine", "wpe"]]
            model: opts.map(x => x[0])
            currentIndex: opts.findIndex(x => x[1] === p.shownKind)
            onActivated: i => p.kind = opts[i][1]
        }
    }

    // ================= Picture =================
    ColumnLayout {
        visible: p.shownKind === "image"
        Layout.fillWidth: true; spacing: 4
        Rectangle {
            Layout.fillWidth: true; implicitHeight: imgCol.implicitHeight + 36
            radius: theme.radius; color: theme.card; border.color: theme.cardBorder
            ColumnLayout {
                id: imgCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18; leftMargin: 58 }
                spacing: 12
                Txt { text: "Recent images"; secondary: true; visible: p.recent.length > 0 }
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    visible: p.recent.length > 0
                    Repeater {
                        model: p.recent
                        Thumb { thumb: modelData; selected: p.currentImage === modelData; tip: modelData.split("/").pop(); onActivated: i => p.applyImage(modelData, true, i === -2 ? null : i) }
                    }
                }
                Txt { text: "KDE wallpapers"; secondary: true; Layout.topMargin: p.recent.length > 0 ? 6 : 0 }
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    Repeater {
                        model: p.walls
                        Thumb { thumb: modelData.thumb; selected: p.currentImage === modelData.dir; tip: modelData.name; onActivated: i => p.applyImage(modelData.dir, false, i === -2 ? null : i) }
                    }
                }
            }
        }
        SettingCard { icon: "folder-pictures-symbolic"; title: "Choose a photo"; FButton { text: "Browse photos"; onClicked: imgDlg.open() } }
        SettingCard {
            icon: "zoom-fit-best-symbolic"; title: "Choose a fit for your desktop image"
            enabled: !p.iiWall
            description: p.iiWall ? "illogical-impulse always fills the screen" : ""
            FCombo {
                model: p.modes.map(m => m[0])
                currentIndex: p.modes.findIndex(m => m[1] === p.currentFill)
                displayText: currentIndex >= 0 ? currentText : "Mixed"
                onActivated: i => p.setOption(p.imagePlugin, "FillMode", +p.modes[i][1])
            }
        }
        SettingCard { requires: "kde"; icon: "media-playlist-shuffle-symbolic"; title: "Slideshow, colors & plugins"; description: "Picture of the day, slideshow, solid color"; external: true; clickable: true; onClicked: p.plasma(p.targets.length ? "var d = desktopById(" + p.targets[0].id + "); if (d) d.showConfigurationInterface()" : "desktops()[0].showConfigurationInterface()", null) }
    }

    // ================= Video =================
    ColumnLayout {
        visible: p.shownKind === "video"
        Layout.fillWidth: true; spacing: 4
        enabled: desk.supports("kde")       // a Plasma wallpaper plugin
        InfoBar {
            visible: !desk.supports("kde")
            title: "Video backgrounds need KDE Plasma"
            message: "They play through a Plasma wallpaper plugin. On Hyprland, set a picture instead."
        }
        SettingCard {
            visible: !p.videoPluginInstalled
            icon: "data-warning"; title: "The video wallpaper plugin isn't installed"
            description: "Run install.sh from the app's folder again to add it"
        }
        Rectangle {
            Layout.fillWidth: true; implicitHeight: vidCol.implicitHeight + 36
            radius: theme.radius; color: theme.card; border.color: theme.cardBorder
            ColumnLayout {
                id: vidCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18; leftMargin: 58 }
                spacing: 12
                Txt { text: p.recentVideos.length ? "Recent videos" : "Pick a video file to use it as your background. It loops silently and pauses while a maximized window covers it."; secondary: true; Layout.fillWidth: true; wrapMode: Text.Wrap }
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    visible: p.recentVideos.length > 0
                    Repeater {
                        model: p.recentVideos
                        Thumb {
                            w: 160; h: 90
                            thumb: modelData.thumb; caption: modelData.path.split("/").pop(); badge: "▶"
                            selected: p.currentVideo === modelData.path; tip: modelData.path
                            onActivated: i => p.applyVideo(modelData.path, i === -2 ? null : i)
                        }
                    }
                }
            }
        }
        SettingCard { icon: "video-x-generic-symbolic"; title: "Choose a video"; description: "MP4, WebM, MKV, MOV"; FButton { text: "Browse videos"; accent: !p.recentVideos.length; onClicked: vidDlg.open() } }
        InfoBar {
            visible: !p.targetsUseVideo
            Layout.topMargin: 8; Layout.bottomMargin: 4
            severity: "info"
            message: "Pick a video first. These options apply to monitors that are showing a video."
        }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 4
            enabled: p.targetsUseVideo
            opacity: enabled ? 1 : 0.5
        SettingCard {
            icon: "zoom-fit-best-symbolic"; title: "Fit"
            FCombo {
                readonly property var opts: [["Fill", 2], ["Fit", 1], ["Stretch", 0]]
                model: opts.map(x => x[0])
                currentIndex: Math.max(0, opts.findIndex(x => x[1] === p.vs.vfill))
                onActivated: i => p.setOption(p.videoPlugin, "FillMode", opts[i][1])
            }
        }
        SettingCard {
            icon: "audio-volume-high-symbolic"; title: "Play sound"; description: "Videos are muted by default"
            // throttledMoved also fires for keyboard and wheel changes; the save is debounced
            // so dragging doesn't rewrite the desktop config dozens of times
            FSlider {
                id: volSlider
                visible: p.soundOn; implicitWidth: 160; to: 100; value: p.vs.vvol
                Accessible.name: "Video volume"
                onThrottledMoved: volSave.restart()
                Timer { id: volSave; interval: 350; onTriggered: p.setOption(p.videoPlugin, "Volume", Math.round(volSlider.value)) }
            }
            Toggle {
                accessibleName: "Play sound"
                checked: p.soundOn
                onToggled: c => { p.soundOverride = c; p.setOption(p.videoPlugin, "Muted", c ? "false" : "true") }
            }
        }
        SettingCard {
            icon: "media-playback-start-symbolic"; title: "Playback speed"
            FCombo {
                readonly property var opts: [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2]
                model: opts.map(x => x + "×")
                currentIndex: Math.max(0, opts.indexOf(p.vs.vspeed))
                onActivated: i => p.setOption(p.videoPlugin, "Speed", opts[i])
            }
        }
        SettingCard {
            icon: "media-playback-pause-symbolic"; title: "Pause the video"; description: "Saves GPU power and battery while you work or play"
            FCombo {
                model: ["Never", "Maximized or fullscreen windows", "Fullscreen windows only"]
                implicitWidth: 300
                currentIndex: p.vs.vpause
                onActivated: i => p.setOption(p.videoPlugin, "PauseMode", i)
            }
        }
        }
    }

    // ================= Wallpaper Engine =================
    ColumnLayout {
        visible: p.shownKind === "wpe"
        Layout.fillWidth: true; spacing: 4
        enabled: desk.supports("kde")       // a Plasma wallpaper plugin
        InfoBar {
            visible: !desk.supports("kde")
            title: "Wallpaper Engine backgrounds need KDE Plasma"
            message: "They play through a Plasma wallpaper plugin. On Hyprland, set a picture instead."
        }

        ExpanderCard {
            icon: "steam"; title: "Wallpaper Engine"
            description: !p.wpeScanned ? "Looking for your Workshop wallpapers…"
                : p.wpeItems.length ? p.wpeItems.length + " wallpapers from your Steam Workshop"
                : p.wpeInstalled ? "Installed, but no Workshop wallpapers downloaded yet"
                : "Wallpaper Engine for Steam isn't installed"
            expanded: !p.wpeItems.length || !p.wpePluginWorks || p.needsPlasmaRestart
            header: FButton { text: "Rescan"; onClicked: p.loadWpe() }
            SettingCard {
                indent: true
                title: "1. Get Wallpaper Engine on Steam"
                description: p.wpeInstalled ? "Installed ✓" : "Wallpaper Engine is a paid Windows app. Install it in Steam (it runs through Proton) so Steam downloads Workshop wallpapers."
                FButton { visible: !p.wpeInstalled; text: "Store page"; onClicked: sh.launch("steam steam://store/431960") }
                FButton { visible: !p.wpeInstalled; text: "Install"; accent: true; onClicked: sh.launch("steam steam://install/431960") }
            }
            SettingCard {
                indent: true
                title: "2. Subscribe to wallpapers"
                description: p.wpeItems.length ? p.wpeItems.length + " downloaded ✓ · Subscribe to more on the Workshop, then Rescan" : "Subscribe on the Steam Workshop; Steam downloads them automatically"
                FButton { text: "Browse Workshop"; onClicked: sh.launch("steam steam://url/SteamWorkshopPage/431960") }
            }
            SettingCard {
                id: plugCard
                indent: true
                readonly property var tool: ({ name: "Wallpaper Engine plugin", pkgs: "plasma6-wallpapers-wallpaper-engine-git", fp: "" })
                readonly property var st: installer.state[tool.name] || {}
                title: "3. Scene & web wallpapers (optional)"
                readonly property var fix: ({ name: "Wallpaper Engine plugin libraries", pkgs: p.wpeFixPkgs, fp: "" })
                readonly property var fst: installer.state[fix.name] || {}
                description: p.wpePluginWorks ? (p.needsPlasmaRestart ? "Fixed ✓ Restart the desktop once so Plasma loads the plugin again." : "Wallpaper Engine plugin for KDE is installed ✓")
                    : p.wpePluginInstalled ? (fst.busy ? "Installing " + p.wpeFixPkgs + "…"
                        : fst.error ? "Couldn't install " + p.wpeFixPkgs + ": " + fst.error
                        : "Installed, but it can't load: " + p.wpeMissing.join(", ") + " is missing. Scene and web wallpapers show a black screen until " + (p.wpeFixPkgs || "it") + " is installed.")
                    : st.busy ? "Installing from " + st.source + "…"
                    : st.error ? "Couldn't install: " + st.error
                    : "Video wallpapers work right away. Animated scenes and web wallpapers need the community Wallpaper Engine plugin for KDE (AUR)."
                FButton {
                    visible: p.wpePluginInstalled && !p.wpePluginWorks && p.wpeFixPkgs !== ""
                    enabled: !plugCard.fst.busy
                    accent: true
                    text: plugCard.fst.busy ? "Installing…" : "Install " + p.wpeFixPkgs
                    onClicked: installer.install(plugCard.fix, ok => { if (ok) { p.needsPlasmaRestart = true; p.loadWpe() } })
                }
                FButton {
                    visible: p.needsPlasmaRestart && p.wpePluginWorks
                    accent: true
                    text: "Restart desktop"
                    onClicked: { p.needsPlasmaRestart = false; sh.run("systemctl --user restart plasma-plasmashell.service", () => restartReload.start()) }
                    Timer { id: restartReload; interval: 4000; onTriggered: p.load() }
                }
                FButton {
                    visible: !p.wpePluginInstalled
                    enabled: !plugCard.st.busy
                    text: plugCard.st.busy ? "Installing…" : "Install plugin"
                    onClicked: installer.install(plugCard.tool, ok => { if (ok) p.loadWpe() })
                }
            }
        }

        SettingCard {
            visible: p.wpePluginWorks
            enabled: p.targetsUseWpe; opacity: enabled ? 1 : 0.5
            icon: "zoom-fit-best-symbolic"; title: "Fit for scene and web wallpapers"
            description: p.targetsUseWpe ? "Video wallpapers use the Video tab's fit setting" : "Applies once a scene or web wallpaper is set"
            FCombo {
                readonly property var opts: [["Fill", 1], ["Fit", 0], ["Stretch", 2]]
                model: opts.map(x => x[0])
                currentIndex: Math.max(0, opts.findIndex(x => x[1] === p.wpeFillMode))
                onActivated: i => p.setOption(p.wpePlugin, "DisplayMode", opts[i][1])
            }
        }
        SettingCard {
            visible: p.wpeNotice !== ""
            icon: "data-information"; title: p.wpeNotice
        }

        RowLayout {
            visible: p.wpeItems.length > 0
            Layout.fillWidth: true; Layout.topMargin: 12; Layout.bottomMargin: 4; spacing: 12
            FTextField { id: wpeSearch; placeholderText: "Search wallpapers"; Layout.preferredWidth: 280 }
            Item { Layout.fillWidth: true }
            Txt { text: "Type:"; secondary: true }
            FCombo {
                implicitWidth: 170
                readonly property var opts: [["All", "all"], ["Video", "video"], ["Scene", "scene"], ["Web", "web"]]
                model: opts.map(x => x[0] + (x[1] === "all" ? "" : " (" + p.wpeItems.filter(w => w.type === x[1]).length + ")"))
                onActivated: i => p.wpeFilter = opts[i][1]
            }
        }
        Flow {
            visible: p.wpeItems.length > 0
            Layout.fillWidth: true; spacing: 10
            Repeater {
                model: p.wpeShown
                Thumb {
                    w: 176; h: 99
                    thumb: modelData.preview
                    caption: modelData.title
                    badge: modelData.type === "video" ? "▶ Video" : modelData.type === "scene" ? "Scene" : "Web"
                    selected: p.wpeIsCurrent(modelData)
                    tip: modelData.title + (modelData.type !== "video" && !p.wpePluginWorks ? "\nNeeds a working Wallpaper Engine plugin" : "")
                    opacity: modelData.type !== "video" && !p.wpePluginWorks ? 0.6 : 1
                    onActivated: i => p.applyWpe(modelData, i === -2 ? null : i)
                }
            }
        }
        Txt { visible: p.wpeItems.length > 0 && p.wpeShown.length === 0; text: "No wallpapers match"; secondary: true; Layout.topMargin: 8 }
    }

    FileDialog {
        id: imgDlg
        title: "Choose a background"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.avif *.jxl *.svg)"]
        onAccepted: p.applyImage(decodeURIComponent(selectedFile.toString().replace("file://", "")), true)
    }
    FileDialog {
        id: vidDlg
        title: "Choose a video background"
        nameFilters: ["Videos (*.mp4 *.webm *.mkv *.mov *.m4v *.avi)"]
        onAccepted: p.applyVideo(decodeURIComponent(selectedFile.toString().replace("file://", "")))
    }
}
