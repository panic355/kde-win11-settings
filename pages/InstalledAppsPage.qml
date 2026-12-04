import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"

// Apps › Installed apps (Win11): every app in the menu with where it came from, its size,
// and a ⋯ menu to open or uninstall it. Uninstalling always shows a dry-run preview first.
Page {
    id: p
    property var apps: []            // { name, icon, comment, file, id, kind: pacman|aur|flatpak|shortcut|system, pkg, size }
    property int sortMode: 0         // 0 A→Z, 1 Z→A, 2 size
    property int limit: 60           // rows built at once; "Show more" adds more
    property bool detailsLoaded: false
    readonly property var shown: {
        const q = filter.text.toLowerCase()
        const a = apps.filter(x => !q || x.name.toLowerCase().includes(q) || x.id.toLowerCase().includes(q) || (x.pkg || "").includes(q))
        if (sortMode === 1) return a.slice().reverse()
        if (sortMode === 2) return a.slice().sort((x, y) => (y.size || 0) - (x.size || 0))
        return a
    }

    // Packages that must never be removed from here (the desktop itself / the base system).
    readonly property var protectedPkgs: ["plasma-workspace", "plasma-desktop", "kwin", "systemsettings", "plasma-login-manager",
                                          "sddm", "base", "filesystem", "glibc", "systemd", "pacman", "sudo", "linux", "qt6-base"]
    readonly property var coreGroups: ["plasma", "kf6", "base", "base-devel", "qt6"]

    // A .desktop file's id is its file name; the first one found wins, so user files
    // (~/.local, including NoDisplay/Hidden overrides) take precedence over system ones.
    function load() {
        sh.run("set --; for f in $HOME/.local/share/applications/*.desktop $HOME/.local/share/flatpak/exports/share/applications/*.desktop"
            + " /var/lib/flatpak/exports/share/applications/*.desktop /usr/local/share/applications/*.desktop /usr/share/applications/*.desktop; do [ -f \"$f\" ] && set -- \"$@\" \"$f\"; done;"
            + " [ $# -gt 0 ] && awk 'function val() { return substr($0, index($0, \"=\") + 1) }"
            + " function out() { gsub(/[|]/, \"/\", n); gsub(/[|]/, \"/\", c); print (h?1:0) \"|\" n \"|\" i \"|\" c \"|\" f }"
            + " FNR==1 { if (f) out(); f=FILENAME; s=0; n=\"\"; i=\"\"; c=\"\"; h=0 }"
            + " /^\\[/{s=($0==\"[Desktop Entry]\")} s&&/^Name=/&&n==\"\"{n=val()} s&&/^Icon=/&&i==\"\"{i=val()} s&&/^Comment=/&&c==\"\"{c=val()}"
            + " s&&/^(NoDisplay|Hidden)=true/{h=1} s&&/^Type=/&&!/^Type=Application/{h=1}"
            + " END { if (f) out() }' \"$@\"", o => {
            const seen = {}, out = []
            o.split("\n").filter(l => l).forEach(l => {
                const f = l.split("|")
                const file = f.slice(4).join("|")
                const id = file.split("/").pop().replace(/\.desktop$/, "")
                if (seen[id]) return
                seen[id] = true
                if (f[0] === "1" || !f[1]) return
                out.push({ name: f[1], icon: f[2], comment: f[3], file: file, id: id, kind: "", pkg: "", size: 0 })
            })
            apps = out.sort((x, y) => x.name.localeCompare(y.name))
            loadDetails()
        })
    }
    // Which package owns each app, its installed size, and whether it's from the AUR.
    function loadDetails() {
        const files = apps.filter(a => !/\/flatpak\/exports\//.test(a.file)).map(a => sh.q(a.file)).join(" ")
        sh.run("LC_ALL=C pacman -Qo " + files + " 2>/dev/null | sed -n 's/^\\(.*\\) is owned by \\([^ ]*\\) .*$/own|\\1|\\2/p' > \"${XDG_RUNTIME_DIR:-/tmp}/kws-own.$$\";"
             + " cat \"${XDG_RUNTIME_DIR:-/tmp}/kws-own.$$\";"
             + " pk=$(cut -d'|' -f3 \"${XDG_RUNTIME_DIR:-/tmp}/kws-own.$$\" | sort -u); rm -f \"${XDG_RUNTIME_DIR:-/tmp}/kws-own.$$\";"
             + " [ -n \"$pk\" ] && LC_ALL=C pacman -Qi $pk 2>/dev/null | awk -F' *: ' '/^Name/{n=$2} /^Groups/{g=$2} /^Installed Size/{print \"pkg|\" n \"|\" $2 \"|\" g}';"
             + " pacman -Qqm 2>/dev/null | sed 's/^/aur|/';"
             + " command -v flatpak >/dev/null && LC_ALL=C flatpak list --app --columns=application,size 2>/dev/null | sed 's/\\t/|/; s/^/fp|/'", o => {
            const owner = {}, info = {}, aur = {}, fp = {}
            for (const l of o.split("\n")) {
                const f = l.split("|")
                if (f[0] === "own") owner[f[1]] = f[2]
                else if (f[0] === "pkg") info[f[1]] = { size: toBytes(f[2]), groups: (f[3] || "").split(/\s+/) }
                else if (f[0] === "aur") aur[f[1]] = true
                else if (f[0] === "fp") fp[f[1]] = toBytes(f[2])
            }
            apps = apps.map(a => {
                const b = Object.assign({}, a)
                if (/\/flatpak\/exports\//.test(a.file)) { b.kind = "flatpak"; b.pkg = a.id; b.size = fp[a.id] || 0 }
                else if (owner[a.file]) {
                    b.pkg = owner[a.file]; b.kind = aur[b.pkg] ? "aur" : "pacman"
                    b.size = info[b.pkg] ? info[b.pkg].size : 0
                    b.groups = info[b.pkg] ? info[b.pkg].groups : []
                } else if (a.file.startsWith(homeApps)) b.kind = "shortcut"
                else b.kind = "system"
                return b
            })
            detailsLoaded = true
            // dev: open the uninstall dialog (dry-run preview only) for an app id
            const dev = app.arg("uninstall")
            if (dev) { const a = apps.find(x => x.id === dev); if (a) uninstall.ask(a) }
        })
    }
    property string homeApps: ""
    Component.onCompleted: sh.run("printf %s \"$HOME/.local/share/applications/\"", o => { homeApps = o; load() })

    function toBytes(s) {
        const m = String(s || "").match(/([\d.,]+)\s*([KMGT]?i?B|bytes?)/i)
        if (!m) return 0
        const n = parseFloat(m[1].replace(",", "."))
        const u = m[2].toUpperCase()
        const k = u.includes("I") ? 1024 : 1000
        return n * Math.pow(k, "BKMGT".indexOf(u[0] === "B" ? "B" : u[0]))
    }
    function fmt(b) {
        if (!b) return ""
        const u = ["B", "KB", "MB", "GB", "TB"]; let i = 0
        while (b >= 1000 && i < 4) { b /= 1000; i++ }
        return (b >= 100 || i === 0 ? Math.round(b) : b.toFixed(1)) + " " + u[i]
    }
    function sourceText(a) {
        switch (a.kind) {
        case "pacman": return "Package " + a.pkg
        case "aur": return "AUR · " + a.pkg
        case "flatpak": return "Flatpak · " + a.pkg
        case "shortcut": return "Menu entry in your home folder"
        case "system": return "Not managed by a package"
        default: return a.comment || a.id
        }
    }

    // ---- toolbar -------------------------------------------------------------------
    RowLayout {
        Layout.fillWidth: true; Layout.bottomMargin: 8; spacing: 12
        FTextField { id: filter; placeholderText: "Search apps"; Layout.preferredWidth: 320; onTextChanged: p.limit = 60 }
        Item { Layout.fillWidth: true }
        Txt { text: "Sort by:"; secondary: true }
        FCombo { implicitWidth: 190; model: ["Name (A to Z)", "Name (Z to A)", "Size (large to small)"]; onActivated: i => p.sortMode = i }
    }
    Txt { text: p.shown.length + " apps found"; secondary: true; font.pixelSize: 12; Layout.bottomMargin: 6 }

    InfoBar { id: doneBar; visible: false; severity: "success"; title: ""; message: "" }

    Repeater {
        model: p.shown.slice(0, p.limit)
        SettingCard {
            id: row
            title: modelData.name
            description: p.detailsLoaded ? p.sourceText(modelData) + (modelData.comment ? " · " + modelData.comment : "") : (modelData.comment || modelData.id)
            descriptionLines: 1
            icon: modelData.icon || "application-x-executable"; iconMask: false; iconSize: 22
            iconFallback: "application-x-executable-symbolic"
            Txt { text: p.fmt(modelData.size); secondary: true; visible: text !== "" }
            FButton {
                id: more
                text: "⋯"; implicitWidth: 40; leftPadding: 0; rightPadding: 0
                Accessible.name: "More options for " + modelData.name
                onClicked: appMenu.openFor(modelData, more)
            }
        }
    }
    FButton {
        visible: p.shown.length > p.limit
        Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 8
        text: "Show " + Math.min(60, p.shown.length - p.limit) + " more"
        onClicked: p.limit += 60
    }

    // ---- ⋯ menu ----------------------------------------------------------------------
    Menu {
        id: appMenu
        property var target: null
        function openFor(a, btn) { target = a; popup(btn, 0, btn.height) }
        background: Rectangle { implicitWidth: 200; color: theme.popup; radius: 8; border.color: theme.controlBorder }
        delegate: MenuItem {
            id: mi
            implicitHeight: 34
            contentItem: Txt { text: mi.text; leftPadding: 8; verticalAlignment: Text.AlignVCenter; opacity: mi.enabled ? 1 : 0.45 }
            background: Rectangle { anchors.fill: parent; anchors.margins: 3; radius: 4; color: mi.highlighted ? theme.navHover : "transparent" }
        }
        Action { text: "Open"; onTriggered: sh.launch("gtk-launch " + sh.q(appMenu.target.id) + " || kioclient exec " + sh.q(appMenu.target.file)) }
        Action { text: "Edit menu entry"; onTriggered: sh.launch("kmenuedit") }
        Action {
            text: appMenu.target && appMenu.target.kind === "shortcut" ? "Remove shortcut" : "Uninstall"
            enabled: !!appMenu.target && ["pacman", "aur", "flatpak", "shortcut"].includes(appMenu.target.kind)
            onTriggered: uninstall.ask(appMenu.target)
        }
    }

    // ---- uninstall dialog (Win11-style, with a dry-run preview) ------------------------
    Popup {
        id: uninstall
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 500; padding: 0
        closePolicy: busy ? Popup.NoAutoClose : Popup.CloseOnEscape
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.4) }
        background: Rectangle { color: theme.popup; radius: 8; border.color: theme.controlBorder }

        property var app: null
        property var removes: []         // packages the dry run says would go
        property string blocked: ""      // why it can't be removed
        property string warning: ""      // core desktop/system package
        property string error: ""
        property bool checking: false
        property bool busy: false

        function ask(a) {
            app = a; removes = []; blocked = ""; warning = ""; error = ""; busy = false
            if (a.kind === "pacman" || a.kind === "aur") {
                if (p.protectedPkgs.includes(a.pkg)) blocked = a.pkg + " is part of your desktop or base system and can't be removed here."
                else if ((a.groups || []).some(g => p.coreGroups.includes(g)))
                    warning = a.pkg + " belongs to the " + a.groups.filter(g => p.coreGroups.includes(g)).join(", ") + " group. Removing it can break parts of your desktop."
                checking = true
                // dry run: what would `pacman -Rs` remove? (no root needed, changes nothing)
                sh.run("LC_ALL=C pacman -Rsp " + sh.q(a.pkg) + " 2>&1", (o, code) => {
                    checking = false
                    if (code === 0) removes = o.trim().split("\n").filter(l => l && !/^(warning|::)/.test(l))
                    else {
                        const needed = [...o.matchAll(/required by (\S+)/g)].map(m => m[1])
                        blocked = blocked || (needed.length ? "Other packages need it: " + [...new Set(needed)].join(", ") + "." : (o.trim().split("\n").pop() || "pacman can't remove it."))
                    }
                })
            }
            open()
        }
        function run() {
            busy = true; error = ""
            const a = app
            let cmd
            if (a.kind === "flatpak") cmd = "flatpak uninstall -y --noninteractive " + sh.q(a.pkg)
            else if (a.kind === "shortcut") cmd = "rm -f -- " + sh.q(a.file)
            else cmd = sh.agent + "pkexec pacman -Rs --noconfirm " + sh.q(a.pkg)
            sh.run(cmd + " 2>&1", (o, code) => {
                busy = false
                if (code === 0) {
                    close()
                    doneBar.title = a.kind === "shortcut" ? "Shortcut removed" : "Uninstalled " + a.name
                    doneBar.message = a.kind === "shortcut" ? "" : (removes.length ? "Removed " + removes.length + " package" + (removes.length === 1 ? "" : "s") : "")
                    doneBar.visible = true
                    p.load()
                } else error = code === 126 || code === 127 || /dismissed|Not authorized/i.test(o) ? "Cancelled" : (o.trim().split("\n").pop() || "Uninstall failed")
            })
        }

        contentItem: ColumnLayout {
            spacing: 0
            ColumnLayout {
                Layout.margins: 24; spacing: 12
                Txt {
                    text: !uninstall.app ? "" : uninstall.app.kind === "shortcut" ? "Remove “" + uninstall.app.name + "” from the menu?" : "Uninstall " + (uninstall.app ? uninstall.app.name : "") + "?"
                    font.pixelSize: 20; font.weight: Font.DemiBold; Layout.fillWidth: true; wrapMode: Text.Wrap
                }
                Txt {
                    Layout.fillWidth: true; wrapMode: Text.Wrap; secondary: true
                    text: !uninstall.app ? ""
                        : uninstall.app.kind === "shortcut" ? "Only the menu entry you added is removed (" + uninstall.app.file + "). No program is uninstalled."
                        : uninstall.app.kind === "flatpak" ? "The Flatpak app " + uninstall.app.pkg + (uninstall.app.size ? " (" + p.fmt(uninstall.app.size) + ")" : "") + " and its runtime data in Flatpak are removed. Your files stay."
                        : uninstall.checking ? "Checking what would be removed…"
                        : uninstall.removes.length ? "These packages will be removed (" + uninstall.removes.length + "), including dependencies nothing else needs:"
                        : ""
                }
                Rectangle {
                    visible: uninstall.removes.length > 0
                    Layout.fillWidth: true; implicitHeight: Math.min(pkgList.implicitHeight + 16, 140)
                    radius: theme.controlRadius; color: theme.card; border.color: theme.cardBorder; clip: true
                    Flickable {
                        anchors.fill: parent; anchors.margins: 8; contentHeight: pkgList.implicitHeight; clip: true
                        Txt { id: pkgList; width: parent.width; text: uninstall.removes.join("\n"); font.family: "monospace"; font.pixelSize: 12; wrapMode: Text.WrapAnywhere }
                    }
                }
                InfoBar { visible: uninstall.warning !== "" && uninstall.blocked === ""; severity: "warning"; title: ""; message: uninstall.warning }
                InfoBar { visible: uninstall.blocked !== ""; severity: "error"; title: "Can't uninstall"; message: uninstall.blocked }
                InfoBar { visible: uninstall.error !== ""; severity: "error"; title: "Uninstall failed"; message: uninstall.error }
            }
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 80; color: theme.window; radius: 8
                RowLayout {
                    anchors.fill: parent; anchors.margins: 24; spacing: 8
                    FButton {
                        Layout.fillWidth: true; accent: true
                        text: uninstall.busy ? "Uninstalling…" : uninstall.app && uninstall.app.kind === "shortcut" ? "Remove" : "Uninstall"
                        enabled: !uninstall.busy && !uninstall.checking && uninstall.blocked === ""
                        onClicked: uninstall.run()
                    }
                    FButton { Layout.fillWidth: true; text: "Cancel"; enabled: !uninstall.busy; onClicked: uninstall.close() }
                }
            }
        }
    }
}
