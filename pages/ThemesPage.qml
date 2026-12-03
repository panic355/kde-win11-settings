import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"

Page {
    id: p
    requires: "kde"         // all of it is KDE Plasma configuration
    property var lafs: []        // { id, name, preview }
    property var icons: []       // { id, name }
    property var cursors: []     // { id, name }
    property string curLaf: ""
    property string curIcon: ""
    property string curCursor: ""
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
    }
    Component.onCompleted: load()

    function applyLaf(l) {
        curLaf = l.id
        sh.run("plasma-apply-lookandfeel -a " + sh.q(l.id), () => p.load())
        theme.dark = /dark/i.test(l.id)
    }

    // ---- current theme + preview grid (Win11 "Themes") ----
    HeroCard {
        icon: "preferences-desktop-theme-global-symbolic"
        title: p.curLafEntry ? p.curLafEntry.name : (p.curLaf || "Global theme")
        subtitle: "Current theme · a global theme sets colors, Plasma style, icons, cursor and splash screen at once"
    }
    SectionLabel { text: "Change theme" }
    Rectangle {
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
    SettingCard { requires: "kde"; icon: "get-hot-new-stuff-symbolic"; title: "Get more themes"; description: "Browse the KDE Store"; external: true; clickable: true; onClicked: sh.launchFirst(["knewstuff-dialog6 lookandfeel.knsrc", "systemsettings kcm_lookandfeel"]) }

    SectionLabel { text: "Theme parts" }
    SettingCard {
        icon: "view-list-icons-symbolic"; title: "Icons"
        FCombo {
            model: p.icons; textRole: "name"
            currentIndex: p.icons.findIndex(x => x.id === p.curIcon)
            onActivated: i => { p.curIcon = p.icons[i].id; sh.run("/usr/lib/plasma-changeicons " + sh.q(p.icons[i].id), null) }
        }
    }
    SettingCard {
        icon: "cursor-arrow-symbolic"; title: "Mouse cursor"
        FCombo {
            model: p.cursors; textRole: "name"
            currentIndex: p.cursors.findIndex(x => x.id === p.curCursor)
            onActivated: i => { p.curCursor = p.cursors[i].id; sh.run("plasma-apply-cursortheme " + sh.q(p.cursors[i].id), null) }
        }
    }
    SettingCard { requires: "kde"; icon: "plasma-symbolic"; title: "Plasma style"; description: "Panels and widgets appearance"; external: true; clickable: true; onClicked: sh.kcm("kcm_desktoptheme") }
    SettingCard { requires: "kde"; icon: "window-symbolic"; title: "Application style"; description: "Widget style, GTK theme"; external: true; clickable: true; onClicked: sh.kcm("kcm_style") }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "lighttable-symbolic"; title: "Colors"; description: "Light and dark mode, accent color"; clickable: true; onClicked: app.go("colors") }
    SettingCard { icon: "folder-pictures-symbolic"; title: "Background"; description: "Picture, video or Wallpaper Engine"; clickable: true; onClicked: app.go("background") }
    SettingCard { requires: "kde"; icon: "font-symbolic"; title: "Fonts"; description: "Install, manage, font sizes"; external: true; clickable: true; onClicked: sh.kcm("kcm_fonts") }
}
