import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    // Flatpak permissions moved from kcm_flatpak to kcm_app-permissions (both from flatpak-kcm)
    property string flatpakKcm: ""
    property bool kcmChecked: false
    readonly property var fpTool: ({ name: "Flatpak permissions", pkgs: "flatpak-kcm", fp: "" })
    readonly property var fpState: installer.state[fpTool.name] || {}
    function findKcm() {
        sh.run("for k in kcm_app-permissions kcm_flatpak; do for f in /usr/lib/qt6/plugins/plasma/kcms/$k.so /usr/lib/qt6/plugins/plasma/kcms/*/$k.so; do [ -f \"$f\" ] && { echo $k; exit 0; }; done; done", o => {
            flatpakKcm = o.trim(); kcmChecked = true
        })
    }
    Component.onCompleted: findKcm()

    SettingCard { icon: "view-list-icons-symbolic"; title: "Installed apps"; description: "Search and launch your apps"; clickable: true; onClicked: app.go("installed") }
    SettingCard { icon: "applications-all-symbolic"; title: "Default apps"; description: "Defaults for web browser, email, file manager, terminal"; external: true; clickable: true; onClicked: sh.kcm("kcm_componentchooser") }
    SettingCard { icon: "document-open-symbolic"; title: "File associations"; description: "Which app opens each file type"; external: true; clickable: true; onClicked: sh.kcm("kcm_filetypes") }
    SettingCard { requires: "kde"; icon: "system-run-symbolic"; title: "Startup"; description: "Apps that start automatically when you sign in"; external: true; clickable: true; onClicked: sh.kcm("kcm_autostart") }
    SettingCard { requires: "kde";
        id: fpCard
        icon: "folder-flatpak-symbolic"; title: "Flatpak permissions"
        readonly property bool installed: p.flatpakKcm !== ""
        description: installed || !p.kcmChecked ? "Sandbox permissions for Flatpak apps"
                   : p.fpState.busy ? "Installing flatpak-kcm…"
                   : p.fpState.error ? "Couldn't install: " + p.fpState.error
                   : "Not installed · needs the flatpak-kcm package"
        external: installed; clickable: installed
        onClicked: sh.kcm(p.flatpakKcm)
        FButton {
            visible: p.kcmChecked && !fpCard.installed
            text: p.fpState.busy ? "Installing…" : "Install"
            enabled: !p.fpState.busy
            onClicked: installer.install(p.fpTool, ok => p.findKcm())
        }
    }
    SettingCard { icon: "system-software-update-symbolic"; title: "Get apps"; description: "Open Discover"; external: true; clickable: true; onClicked: sh.launch("plasma-discover") }
}
