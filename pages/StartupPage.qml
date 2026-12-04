import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"

// Windows 11's Apps › Startup: apps that start when you sign in (XDG autostart entries).
// Plasma starts them itself; Hyprland only when "Start these apps with Hyprland" is on.
Page {
    id: p
    readonly property string helper: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("../helpers/autostart.py").toString().replace(/^file:\/\//, "")))
    property var entries: []
    property var apps: []
    property string error: ""
    property bool busy: false
    function load() {
        sh.run(helper + " list", o => { try { entries = JSON.parse(o) } catch (e) {} })
    }
    function act(args) {
        error = ""; busy = true
        sh.run(helper + " " + args, (o, code, err) => {
            busy = false
            if (code !== 0) error = (err || o).trim() || "exit code " + code
            load()
        })
    }
    Component.onCompleted: {
        load()
        sh.run(helper + " apps", o => { try { apps = JSON.parse(o) } catch (e) {} })
    }

    InfoBar { visible: p.error !== ""; severity: "error"; title: "Couldn't change that"; message: p.error }
    HyprConfigBar {}
    SettingCard {
        visible: desk.isHyprland
        icon: "system-run-symbolic"; title: "Start these apps with Hyprland"
        description: "Hyprland doesn't start them by itself. Leave this off if your setup already does (uwsm, dex, a shell)."
        Toggle {
            accessibleName: "Start these apps with Hyprland"
            checked: !!desk.hypr.autostart
            onToggled: c => sh.run(desk.hyprHelper + " autostart " + (c ? "on" : "off"), (o, code, err) => {
                if (code !== 0) p.error = (err || o).trim() || "exit code " + code
                desk.refreshHypr()
            })
        }
    }

    SectionLabel { text: "Startup apps"; Layout.topMargin: desk.isHyprland ? 12 : 0 }
    Repeater {
        model: p.entries
        SettingCard {
            required property var modelData
            icon: modelData.icon || "application-x-executable"; iconMask: false; iconFallback: "application-x-executable"
            title: modelData.name
            description: modelData.comment
            FButton {
                visible: modelData.user && !modelData.system
                text: "Remove"; enabled: !p.busy
                onClicked: p.act("remove " + sh.q(modelData.id))
            }
            Toggle {
                accessibleName: modelData.name
                enabled: !p.busy
                checked: modelData.enabled
                onToggled: c => p.act("set " + sh.q(modelData.id) + " " + (c ? "on" : "off"))
            }
        }
    }
    SettingCard { visible: p.entries.length === 0; title: "No startup apps"; description: "Add one below" }
    SettingCard {
        icon: "list-add-symbolic"; title: "Add a startup app"
        FCombo {
            id: appCombo
            implicitWidth: 260
            model: p.apps.map(a => a.name)
            currentIndex: -1
            onModelChanged: currentIndex = -1
            displayText: currentIndex >= 0 ? currentText : "Choose an app"
        }
        FButton {
            text: "Add"; accent: true
            enabled: appCombo.currentIndex >= 0 && !p.busy
            onClicked: { p.act("add " + sh.q(p.apps[appCombo.currentIndex].id)); appCombo.currentIndex = -1 }
        }
    }
    SettingCard { requires: "kde"; visible: !desk.isHyprland; icon: "system-run-symbolic"; title: "Login scripts"; description: "Scripts that run when you sign in or out"; external: true; clickable: true; onClicked: sh.kcm("kcm_autostart") }
}
