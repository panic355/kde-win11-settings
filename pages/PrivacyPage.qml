import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property bool autolock: true
    property int timeout: 5
    property bool lockOnResume: true
    property bool history: true
    // standard choices, plus the current value if it was set elsewhere (e.g. 20 minutes)
    readonly property var mins: { const m = [1, 2, 3, 5, 10, 15, 30, 60]; if (timeout > 0 && !m.includes(timeout)) m.push(timeout); return m.sort((a, b) => a - b) }
    property string clearState: ""   // "" | "busy" | "ok" | "error"
    property string flatpakKcm: ""
    property bool kcmChecked: false
    readonly property var fpTool: ({ name: "Flatpak permissions", pkgs: "flatpak-kcm", fp: "" })
    readonly property var fpState: installer.state[fpTool.name] || {}
    function findKcm() {
        sh.run("for k in kcm_app-permissions kcm_flatpak; do for f in /usr/lib/qt6/plugins/plasma/kcms/$k.so /usr/lib/qt6/plugins/plasma/kcms/*/$k.so; do [ -f \"$f\" ] && { echo $k; exit 0; }; done; done", o => {
            flatpakKcm = o.trim(); kcmChecked = true
        })
    }
    function load() {
        sh.readConfig("kscreenlockerrc", "Daemon", "Autolock", "true", v => autolock = v === "true")
        sh.readConfig("kscreenlockerrc", "Daemon", "Timeout", "5", v => timeout = +v)
        sh.readConfig("kscreenlockerrc", "Daemon", "LockOnResume", "true", v => lockOnResume = v === "true")
        sh.readConfig("kactivitymanagerd-pluginsrc", "Plugin-org.kde.ActivityManager.Resources.Scoring", "what-to-remember", "0", v => history = v !== "2")
    }
    Component.onCompleted: { load(); findKcm() }
    // write, then make the screen locker reload: one shell, so it never reads the old value
    function lockerSet(key, val, type) {
        sh.run("kwriteconfig6 --notify --file kscreenlockerrc --group Daemon --key " + sh.q(key) + (type ? " --type " + type : "") + " " + sh.q(val)
             + " && qdbus6 org.freedesktop.ScreenSaver /ScreenSaver configure", null)
    }

    SectionLabel { text: "Security"; Layout.topMargin: 0 }
    SettingCard {
        requires: "kde"
        icon: "system-lock-screen-symbolic"; title: "Lock screen automatically"
        Toggle { accessibleName: "Lock screen automatically"; checked: p.autolock; onToggled: c => { p.autolock = c; p.lockerSet("Autolock", c ? "true" : "false", "bool") } }
    }
    SettingCard {
        visible: p.autolock
        requires: "kde"
        icon: "chronometer-symbolic"; title: "Lock after"
        FCombo {
            model: p.mins.map(m => m + (m === 1 ? " minute" : " minutes"))
            currentIndex: Math.max(0, p.mins.indexOf(p.timeout))
            onActivated: i => { p.timeout = p.mins[i]; p.lockerSet("Timeout", String(p.mins[i]), "int") }
        }
    }
    SettingCard {
        requires: "kde"
        icon: "system-suspend-symbolic"; title: "Lock when waking from sleep"
        Toggle { accessibleName: "Lock when waking from sleep"; checked: p.lockOnResume; onToggled: c => { p.lockOnResume = c; p.lockerSet("LockOnResume", c ? "true" : "false", "bool") } }
    }
    SettingCard { icon: "security-high-symbolic"; title: "Firewall & network protection"; description: "Allow or block network traffic"; external: true; clickable: true; onClicked: sh.kcm("kcm_firewall") }
    SettingCard {
        id: fpCard
        icon: "folder-flatpak-symbolic"; title: "Flatpak & app permissions"
        readonly property bool installed: p.flatpakKcm !== ""
        description: installed || !p.kcmChecked ? "Files, devices and portals Flatpak apps can use"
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

    SectionLabel { text: "Activity history" }
    SettingCard {
        requires: "kde"
        icon: "document-open-recent-symbolic"; title: "Remember recently used files and apps"
        description: "Used for Recent Documents in the launcher and file dialogs"
        Toggle {
            accessibleName: "Remember recently used files and apps"
            checked: p.history
            onToggled: c => { p.history = c; sh.writeConfig("kactivitymanagerd-pluginsrc", "Plugin-org.kde.ActivityManager.Resources.Scoring", "what-to-remember", c ? "0" : "2", "int") }
        }
    }
    SettingCard {
        requires: "kde"
        icon: "edit-clear-history-symbolic"; title: "Clear activity history"
        description: p.clearState === "ok" ? "Cleared ✓" : p.clearState === "error" ? "Couldn't clear the history (is the activity manager running?)" : "Removes the list of recent files and apps"
        FButton {
            text: p.clearState === "busy" ? "Clearing…" : "Clear history"
            enabled: p.clearState !== "busy"
            onClicked: {
                p.clearState = "busy"
                sh.run("qdbus6 org.kde.ActivityManager /ActivityManager/Resources/Scoring org.kde.ActivityManager.ResourcesScoring.DeleteRecentStats '' 0 everything",
                       (o, code) => p.clearState = code === 0 ? "ok" : "error")
            }
        }
    }
    SettingCard { requires: "kde"; icon: "edit-find-symbolic"; title: "File search"; description: "Indexing of files with Baloo"; external: true; clickable: true; onClicked: sh.kcm("kcm_baloofile") }
    SettingCard { requires: "kde"; icon: "help-feedback-symbolic"; title: "Diagnostics & feedback"; description: "KDE user feedback telemetry"; external: true; clickable: true; onClicked: sh.kcm("kcm_feedback") }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "user-identity-symbolic"; title: "Accounts"; description: "Your info, sign-in options, wallet"; clickable: true; onClicked: app.go("accounts") }
    SettingCard { icon: "system-software-update-symbolic"; title: "Updates"; description: "Keep your system and apps up to date"; clickable: true; onClicked: app.go("update") }
}
