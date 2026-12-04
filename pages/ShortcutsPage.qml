import QtQuick
import QtQuick.Layouts
import "../components"

// Every global keyboard shortcut, searchable (read only). KDE: kglobalshortcutsrc;
// Hyprland: hyprctl binds, named from your config where it can.
Page {
    id: p
    requires: "kde,hyprland"
    readonly property string helper: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("../helpers/input.py").toString().replace(/^file:\/\//, "")))
    property var all: []
    property bool loaded: false
    readonly property var shown: {
        const q = filter.text.trim().toLowerCase()
        return q ? all.filter(s => (s.name + " " + s.keys + " " + s.group).toLowerCase().indexOf(q) >= 0) : all
    }
    readonly property var groups: {
        const g = []
        shown.forEach(s => { if (g.indexOf(s.group) < 0) g.push(s.group) })
        return g
    }
    function load() {
        if (desk.kind === "" || !requiresMet) return
        sh.run(helper + " " + (desk.isHyprland ? "hyprland" : "kde") + " shortcuts", o => {
            try { all = JSON.parse(o) } catch (e) { all = [] }
            loaded = true
        })
    }
    Component.onCompleted: load()
    Connections { target: desk; function onKindChanged() { p.load() } }

    SettingCard {
        icon: "search-symbolic"; title: "Find a shortcut"
        description: p.loaded ? p.shown.length + " of " + p.all.length + " shortcuts" : "Loading…"
        FTextField { id: filter; implicitWidth: 260; placeholderText: "Name or keys, e.g. Super + Q" }
    }
    SettingCard {
        visible: desk.isKde
        icon: "preferences-desktop-keyboard-shortcut-symbolic"; title: "Change shortcuts"
        description: "Add, remove or change shortcuts in KDE's own settings"
        external: true; clickable: true; onClicked: sh.kcm("kcm_keys")
    }
    InfoBar {
        visible: desk.isHyprland
        title: "Hyprland's shortcuts are in your config"
        message: "Change them in " + String(desk.hypr.main || "hyprland.lua").split("/").pop() + (desk.hypr.flavour === "conf" ? " (bind = lines)" : " (hl.bind lines)") + ". This list is what Hyprland is using now."
    }

    Repeater {
        model: p.groups
        ColumnLayout {
            required property string modelData
            Layout.fillWidth: true
            spacing: 2
            SectionLabel { text: modelData }
            Repeater {
                model: p.shown.filter(s => s.group === modelData)
                SettingCard {
                    required property var modelData
                    title: modelData.name
                    descriptionLines: 1
                    Rectangle {
                        implicitWidth: keysTxt.implicitWidth + 16; implicitHeight: 26; radius: 4
                        color: theme.control; border.color: theme.controlBorder
                        Txt { id: keysTxt; anchors.centerIn: parent; text: modelData.keys; font.family: "monospace"; font.pixelSize: 12 }
                    }
                }
            }
        }
    }
    SettingCard { visible: p.loaded && p.shown.length === 0; title: p.all.length ? "No shortcut matches" : "No shortcuts found" }
}
