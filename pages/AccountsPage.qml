import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property string groups: ""
    property string shell: ""
    property string home: ""
    property bool admin: false
    // Login screen settings: Plasma Login Manager's KCM, or SDDM's (package sddm-kcm)
    property string loginKcm: ""
    property bool kcmChecked: false
    readonly property var sddmTool: ({ name: "SDDM settings", pkgs: "sddm-kcm", fp: "" })
    readonly property var sddmState: installer.state[sddmTool.name] || {}
    function findKcm() {
        sh.run("case \"$(readlink /etc/systemd/system/display-manager.service)\" in *sddm*) l='kcm_sddm kcm_plasmalogin';; *) l='kcm_plasmalogin kcm_sddm';; esac;"
             + " for k in $l; do for f in /usr/lib/qt6/plugins/plasma/kcms/$k.so /usr/lib/qt6/plugins/plasma/kcms/*/$k.so; do [ -f \"$f\" ] && { echo $k; exit 0; }; done; done", o => {
            loginKcm = o.trim(); kcmChecked = true
        })
    }
    Component.onCompleted: { findKcm(); sh.run("id -Gn; getent passwd $(id -un) | cut -d: -f6,7", o => {
        const l = o.trim().split("\n")
        groups = l[0]; admin = /\b(wheel|sudo|admin)\b/.test(l[0])
        const f = (l[1] || "").split(":"); home = f[0]; shell = f[1]
    }) }

    RowLayout {
        Layout.fillWidth: true; Layout.bottomMargin: 16; spacing: 20
        Avatar { size: 96; name: app.fullName || app.userName; source: app.avatar }
        ColumnLayout {
            spacing: 2
            Txt { text: app.fullName || app.userName; font.pixelSize: 20; font.weight: Font.DemiBold }
            Txt { text: app.userName; secondary: true; visible: !!app.fullName && app.userName !== app.fullName }
            Txt { text: p.admin ? "Administrator" : "Standard user"; secondary: true }
        }
    }
    SettingCard { icon: "user-identity-symbolic"; title: "Your info"; description: "Name, picture, email, password"; external: true; clickable: true; onClicked: sh.kcm("kcm_users") }
    SettingCard { icon: "system-users-symbolic"; title: "Other users"; description: "Add, remove, change account type"; external: true; clickable: true; onClicked: sh.kcm("kcm_users") }
    SettingCard { requires: "kde"; icon: "online-symbolic"; title: "Online accounts"; description: "Nextcloud, Google, Microsoft accounts for calendar and files"; external: true; clickable: true; onClicked: sh.kcm("kcm_kaccounts") }
    SettingCard { icon: "lock-symbolic"; title: "Wallet"; description: "Saved passwords for Wi‑Fi and apps (KWallet)"; external: true; clickable: true; onClicked: sh.launchFirst(["kwalletmanager5", "kwalletmanager"]) }
    SettingCard { requires: "kde";
        id: signIn
        icon: "system-log-out-symbolic"; title: "Sign-in options"
        readonly property bool installed: p.loginKcm !== ""
        description: installed || !p.kcmChecked ? "Login screen" + (p.loginKcm === "kcm_sddm" ? " (SDDM)" : "") + ", automatic login"
                   : p.sddmState.busy ? "Installing sddm-kcm…"
                   : p.sddmState.error ? "Couldn't install: " + p.sddmState.error
                   : "Login screen settings aren't installed · needs the sddm-kcm package"
        external: installed; clickable: installed
        onClicked: sh.kcm(p.loginKcm)
        FButton {
            visible: p.kcmChecked && !signIn.installed
            text: p.sddmState.busy ? "Installing…" : "Install"
            enabled: !p.sddmState.busy
            onClicked: installer.install(p.sddmTool, ok => p.findKcm())
        }
    }

    SectionLabel { text: "Account details" }
    SettingCard { icon: "user-home-symbolic"; title: "Home folder"; description: p.home; FButton { text: "Open"; onClicked: sh.launch("xdg-open " + sh.q(p.home)) } }
    SettingCard { icon: "utilities-terminal-symbolic"; title: "Login shell"; description: p.shell }
    SettingCard { icon: "system-users-symbolic"; title: "Groups"; description: p.groups }
}
