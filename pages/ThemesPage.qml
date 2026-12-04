import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"

Page {
    id: p
    // global themes are Plasma's; icons and the cursor also work on Hyprland (Qt apps read
    // kdeglobals/kcminputrc, GTK apps gsettings, Hyprland its own cursor)
    property var lafs: []        // { id, name, preview }
    property var icons: []       // { id, name }
    property var cursors: []     // { id, name }
    property string curLaf: ""
    property string curIcon: ""
    property string curCursor: ""
    property int cursorSize: 24
    readonly property var cursorSizes: [24, 32, 36, 48, 64, 96]
    readonly property var curLafEntry: lafs.find(l => l.id === curLaf) || null

    function load() {
        // Global themes: display name from metadata.json, preview from contents/previews.
        // Local packages come first so they win over system ones with the same id.
        sh.run("for d in \"$HOME\"/.local/share/plasma/look-and-feel/*/ /usr/share/plasma/look-and-feel/*/; do [ -f \"$d/metadata.json\" ] || continue;"
             + " pv=\"$d/contents/previews/preview.png\"; [ -f \"$pv\" ] || pv=; echo \"@@LAF|$(basename \"$d\")|$pv\"; tr -d '\\n\\r' < \"$d/metadata.json\"; echo; done", o => {
            const out = [], seen = {}
            const lines = o.split("\n")
            for (let i = 0; i < lines.length; i++) {
                if (!lines[i].startsWith("@@LAF|")) continue
                const f = lines[i].split("|"), json = lines[++i] || ""
                if (seen[f[1]]) continue
                seen[f[1]] = true
                let name = f[1]
                try { const m = JSON.parse(json); name = (m.KPlugin && m.KPlugin.Name) || name } catch (e) {}
                out.push({ id: f[1], name: name, preview: f[2] || "" })
            }
            lafs = out.sort((a, b) => a.name.localeCompare(b.name))
        })
        sh.readConfig("kdeglobals", "KDE", "LookAndFeelPackage", "", v => curLaf = v)
        sh.run("for d in \"$HOME\"/.local/share/icons/*/ /usr/share/icons/*/; do [ -f \"$d/index.theme\" ] && grep -q '^Directories' \"$d/index.theme\" || continue;"
             + " b=$(basename \"$d\"); case \"$b\" in hicolor|locolor|default) continue;; esac;"
             + " echo \"$b|$(grep -m1 '^Name=' \"$d/index.theme\" | cut -d= -f2-)\"; done", o => {
            const out = [], seen = {}
            o.trim().split("\n").filter(l => l).forEach(l => {
                const f = l.split("|")
                if (seen[f[0]]) return
                seen[f[0]] = true
                out.push({ id: f[0], name: f[1] || f[0] })
            })
            icons = out.sort((a, b) => a.name.localeCompare(b.name))
        })
        sh.readConfig("kdeglobals", "Icons", "Theme", "breeze", v => curIcon = v)
        // " * Breeze Dark [breeze_cursors] (Current theme …)"; untranslated so the names match the rest of the app
        sh.run("LC_ALL=C LANGUAGE=C plasma-apply-cursortheme --list-themes | sed -n 's/^ \\* //p'", o => {
            cursors = o.trim().split("\n").filter(l => l).map(l => {
                const m = l.match(/^(.*?)\s*\[([^\]]+)\]/)
                return m ? { id: m[2], name: m[1] } : { id: l.replace(/\s+\([^()]*\)$/, ""), name: l.replace(/\s+\([^()]*\)$/, "") }
            })
        })
        sh.readConfig("kcminputrc", "Mouse", "cursorTheme", "breeze_cursors", v => curCursor = v)
        sh.readConfig("kcminputrc", "Mouse", "cursorSize", "24", v => cursorSize = +v || 24)
    }
    // the cursor everywhere: Plasma's config (Qt/KDE apps); on Hyprland also Hyprland itself,
    // which passes it on to GTK apps (gsettings) and to apps started later (XCURSOR_*)
    function applyCursor(id, size) {
        curCursor = id; cursorSize = size
        cursorError = ""
        sh.run("plasma-apply-cursortheme --size " + size + " " + sh.q(id), () => {
            if (desk.isHyprland)
                sh.run(desk.hyprHelper + " cursor " + sh.q(id) + " " + size, (o, code, err) => {
                    if (code !== 0) cursorError = (err || o).trim() || "exit code " + code
                    desk.refreshHypr()
                })
        })
    }
    property string cursorError: ""

    // ---- Hyprland setups (full dotfiles) and snapshots of your own (helpers/setups.py) ----
    readonly property string setupsHelper: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("../helpers/setups.py").toString().replace(/^file:\/\//, "")))
    property var setups: []
    property var snaps: []
    property string setupsBusy: ""        // what's running, shown on the page
    property string setupsError: ""
    property string setupsNote: ""
    property string confirm: ""           // "install:ii" | "restore:<id>" | "delete:<id>"
    function loadSetups() {
        if (!desk.isHyprland) return
        sh.run(setupsHelper + " list", o => { try { const d = JSON.parse(o); setups = d.setups; snaps = d.snapshots } catch (e) {} })
    }
    function setupsRun(what, args, note) {
        setupsError = ""; setupsNote = ""; setupsBusy = what; confirm = ""
        sh.run(setupsHelper + " " + args, (o, code, err) => {
            setupsBusy = ""
            if (code !== 0) setupsError = (err || o).trim() || "exit code " + code
            else if (note) setupsNote = note
            loadSetups(); desk.refreshHypr()
        })
    }
    // the setup's own installer asks questions and for your password: run it in a terminal,
    // after setups.py has saved everything it would replace
    function installSetup(s) {
        confirm = ""; setupsError = ""; setupsNote = ""
        if (!installer.terminal) { setupsError = "No terminal app found to run the installer in"; return }
        setupsBusy = "Installing " + s.name + " in " + (installer.terminalName || "a terminal") + "…"
        // the result goes to a file: the terminal's own exit code says nothing
        const res = "\"${XDG_RUNTIME_DIR:-/tmp}/kde-win11-settings-setup-result\""
        const inner = "rm -f " + res + "; if " + setupsHelper + " prepare " + sh.q(s.id) + " && cd \"$(" + setupsHelper + " repo " + sh.q(s.id) + ")\" && ./setup install; then"
                    + " echo ok > " + res + "; echo; printf 'Finished. Sign out and back in to start " + s.name + ". Press Enter to close.';"
                    + " else echo; printf 'It did not finish (see above). Press Enter to close.'; fi; read _"
        sh.run(installer.terminalAndWait(inner), () => {
            sh.run("cat " + res + " 2>/dev/null; rm -f " + res, o => {
                setupsBusy = ""
                if (o.trim() === "ok") setupsNote = "Installed. Sign out and back in to start " + s.name + ". Your previous setup is saved below."
                else setupsError = s.name + " didn't finish installing. Whatever it changed can be undone with a saved setup below."
                loadSetups(); desk.refreshHypr()
            })
        })
    }
    function when(t) { return Qt.formatDateTime(new Date(t * 1000), "d MMM yyyy, hh:mm") }
    Connections { target: desk; function onKindChanged() { p.loadSetups() } }
    Component.onCompleted: { load(); loadSetups() }

    function applyLaf(l) {
        curLaf = l.id
        sh.run("plasma-apply-lookandfeel -a " + sh.q(l.id), () => p.load())
        theme.dark = /dark/i.test(l.id)
    }

    // ---- current theme + preview grid (Win11 "Themes") ----
    InfoBar {
        visible: !desk.supports("kde") && !desk.isHyprland
        title: "Global themes are part of KDE Plasma"
        message: "You're using " + desk.name + ", so only the icons and the mouse cursor can be changed here."
    }

    // ---- Hyprland setups ----
    SectionLabel { text: "Hyprland setups"; visible: desk.isHyprland; Layout.topMargin: 0 }
    InfoBar { visible: desk.isHyprland && p.setupsBusy !== ""; title: "Working"; message: p.setupsBusy }
    InfoBar { visible: desk.isHyprland && p.setupsError !== ""; severity: "error"; title: "That didn't work"; message: p.setupsError; FButton { text: "Dismiss"; onClicked: p.setupsError = "" } }
    InfoBar { visible: desk.isHyprland && p.setupsNote !== ""; severity: "success"; title: "Done"; message: p.setupsNote; FButton { text: "Dismiss"; onClicked: p.setupsNote = "" } }
    Repeater {
        model: desk.isHyprland ? p.setups : []
        SettingCard {
            id: sc
            required property var modelData
            readonly property bool asking: p.confirm === "install:" + modelData.id
            icon: "preferences-desktop-theme-global-symbolic"
            title: modelData.name + "  ·  by " + modelData.author + (modelData.installed ? "  ·  installed" : "")
            descriptionLines: 6
            description: asking
                ? "Its installer runs in a terminal and asks you questions and for your password. It installs many packages and replaces your Hyprland config"
                  + " and other app settings, including KDE colors (kdeglobals), Dolphin, Konsole and fonts, which also changes how Plasma looks."
                  + " Everything it replaces is saved first, and you can switch back below (its fonts and the scripts it adds to ~/.local/bin stay installed)."
                : modelData.description
            FButton { visible: !sc.asking; text: "Project page"; onClicked: sh.launch("xdg-open " + sh.q(modelData.repo)) }
            FButton {
                visible: !sc.asking; accent: true; enabled: p.setupsBusy === ""
                text: modelData.installed ? "Reinstall / update" : "Install"
                onClicked: p.confirm = "install:" + modelData.id
            }
            FButton { visible: sc.asking; accent: true; text: "Save my setup and install"; onClicked: p.installSetup(modelData) }
            FButton { visible: sc.asking; text: "Cancel"; onClicked: p.confirm = "" }
        }
    }
    SectionLabel { text: "Saved setups"; visible: desk.isHyprland }
    SettingCard {
        visible: desk.isHyprland
        icon: "document-save-symbolic"; title: "Save my current setup"
        description: "Your Hyprland config and the app settings these setups replace, to switch back to later"
        FButton { text: "Save"; enabled: p.setupsBusy === ""; onClicked: p.setupsRun("Saving your setup…", "snapshot " + sh.q("My setup"), "Saved.") }
    }
    Repeater {
        model: desk.isHyprland ? p.snaps : []
        SettingCard {
            id: snc
            required property var modelData
            readonly property string ask: p.confirm.slice(p.confirm.indexOf(":") + 1) === modelData.id ? p.confirm.split(":")[0] : ""
            icon: "document-revert-symbolic"
            title: modelData.label
            description: snc.ask === "restore" ? "Puts these files back and reloads Hyprland. What's there now is saved first. Sign out and back in afterwards."
                       : snc.ask === "delete" ? "Delete this saved setup? This can't be undone."
                       : p.when(modelData.created) + " · " + modelData.paths.length + (modelData.paths.length === 1 ? " folder or file" : " folders and files")
            FButton { visible: snc.ask === ""; text: "Restore"; enabled: p.setupsBusy === ""; onClicked: p.confirm = "restore:" + modelData.id }
            FButton { visible: snc.ask === ""; text: "Delete"; enabled: p.setupsBusy === ""; onClicked: p.confirm = "delete:" + modelData.id }
            FButton {
                visible: snc.ask !== ""; accent: true
                text: snc.ask === "restore" ? "Restore" : "Delete"
                onClicked: snc.ask === "restore"
                    ? p.setupsRun("Restoring " + modelData.label + "…", "restore " + sh.q(modelData.id), "Restored " + modelData.label + ". Sign out and back in to finish switching.")
                    : p.setupsRun("Deleting…", "delete " + sh.q(modelData.id), "")
            }
            FButton { visible: snc.ask !== ""; text: "Cancel"; onClicked: p.confirm = "" }
        }
    }
    SettingCard { visible: desk.isHyprland && p.snaps.length === 0; title: "No saved setups yet"; description: "One is made automatically before a setup is installed" }
    HyprConfigBar {}
    InfoBar { visible: p.cursorError !== ""; severity: "error"; title: "Couldn't change the cursor"; message: p.cursorError }
    HeroCard {
        visible: desk.supports("kde")
        icon: "preferences-desktop-theme-global-symbolic"
        title: p.curLafEntry ? p.curLafEntry.name : (p.curLaf || "Global theme")
        subtitle: "Current theme · a global theme sets colors, Plasma style, icons, cursor and splash screen at once"
    }
    SectionLabel { text: "Change theme"; visible: desk.supports("kde") }
    Rectangle {
        visible: desk.supports("kde")
        Layout.fillWidth: true; implicitHeight: grid.implicitHeight + 36
        radius: theme.radius; color: theme.card; border.color: theme.cardBorder
        Flow {
            id: grid
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
            spacing: 12
            Repeater {
                model: p.lafs
                Item {
                    id: tile
                    readonly property bool selected: modelData.id === p.curLaf
                    width: 200; height: 112 + 28
                    activeFocusOnTab: true
                    Keys.onReturnPressed: p.applyLaf(modelData)
                    Keys.onSpacePressed: p.applyLaf(modelData)
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.name + (selected ? ", current theme" : "")
                    Accessible.onPressAction: p.applyLaf(modelData)
                    Rectangle {
                        id: frame
                        width: parent.width; height: 112; radius: 6; clip: true
                        color: theme.dark ? "#202020" : "#e8e8e8"
                        border.width: tile.selected ? 3 : 1
                        border.color: tile.selected ? theme.accent : (tma.containsMouse ? theme.textSecondary : theme.controlBorder)
                        Image {
                            anchors.fill: parent; anchors.margins: tile.selected ? 3 : 1
                            source: sh.url(modelData.preview)
                            sourceSize.width: 400
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: status === Image.Ready
                        }
                        K.Icon {
                            visible: !modelData.preview
                            anchors.centerIn: parent; width: 32; height: 32
                            source: "preferences-desktop-theme-global-symbolic"; isMask: true; color: theme.textSecondary
                        }
                        Rectangle {
                            visible: tile.selected
                            anchors { right: parent.right; top: parent.top; margins: 8 }
                            width: 22; height: 22; radius: 11; color: theme.accent
                            Txt { anchors.centerIn: parent; text: "✓"; color: theme.accentText; font.pixelSize: 13 }
                        }
                        FocusRing { visible: tile.activeFocus }
                    }
                    Txt { y: 118; width: parent.width; text: modelData.name; elide: Text.ElideRight; font.weight: tile.selected ? Font.DemiBold : Font.Normal }
                    MouseArea {
                        id: tma
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: p.applyLaf(modelData)
                        ToolTip.visible: containsMouse; ToolTip.delay: 500; ToolTip.text: modelData.id
                    }
                }
            }
        }
    }
    SettingCard { visible: desk.supports("kde"); requires: "kde"; icon: "get-hot-new-stuff-symbolic"; title: "Get more themes"; description: "Browse the KDE Store"; external: true; clickable: true; onClicked: sh.launchFirst(["knewstuff-dialog6 lookandfeel.knsrc", "systemsettings kcm_lookandfeel"]) }

    SectionLabel { text: "Theme parts" }
    SettingCard {
        icon: "view-list-icons-symbolic"; title: "Icons"
        FCombo {
            model: p.icons; textRole: "name"
            currentIndex: p.icons.findIndex(x => x.id === p.curIcon)
            onActivated: i => {
                p.curIcon = p.icons[i].id
                sh.run("/usr/lib/plasma-changeicons " + sh.q(p.icons[i].id), null)
                // outside Plasma nothing passes it on to GTK apps
                if (!desk.isKde) sh.run("gsettings set org.gnome.desktop.interface icon-theme " + sh.q(p.icons[i].id), null)
            }
        }
    }
    SettingCard {
        icon: "cursor-arrow-symbolic"; title: "Mouse cursor"
        FCombo {
            model: p.cursors; textRole: "name"
            currentIndex: p.cursors.findIndex(x => x.id === p.curCursor)
            onActivated: i => p.applyCursor(p.cursors[i].id, p.cursorSize)
        }
    }
    SettingCard {
        icon: "zoom-in-symbolic"; title: "Cursor size"
        FCombo {
            model: p.cursorSizes.map(s => s + (s === 24 ? " (default)" : ""))
            currentIndex: Math.max(0, p.cursorSizes.indexOf(p.cursorSize))
            onActivated: i => p.applyCursor(p.curCursor, p.cursorSizes[i])
        }
    }
    SettingCard { requires: "kde"; icon: "plasma-symbolic"; title: "Plasma style"; description: "Panels and widgets appearance"; external: true; clickable: true; onClicked: sh.kcm("kcm_desktoptheme") }
    SettingCard { requires: "kde"; icon: "window-symbolic"; title: "Application style"; description: "Widget style, GTK theme"; external: true; clickable: true; onClicked: sh.kcm("kcm_style") }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "lighttable-symbolic"; title: "Colors"; description: "Light and dark mode, accent color"; clickable: true; onClicked: app.go("colors") }
    SettingCard { icon: "folder-pictures-symbolic"; title: "Background"; description: "Picture, video or Wallpaper Engine"; clickable: true; onClicked: app.go("background") }
    SettingCard { requires: "kde"; icon: "font-symbolic"; title: "Fonts"; description: "Install, manage, font sizes"; external: true; clickable: true; onClicked: sh.kcm("kcm_fonts") }
}
