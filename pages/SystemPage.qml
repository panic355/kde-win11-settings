import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property string hostname: ""
    property string deviceModel: ""
    // Do not disturb, through whichever notification app runs (helpers/notify.py)
    readonly property string notify: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("../helpers/notify.py").toString().replace(/^file:\/\//, "")))
    property var notif: null
    property string notifError: ""
    property bool notifBusy: false
    function loadNotif() { sh.run(notify + " get", o => { try { notif = JSON.parse(o) } catch (e) {} }) }
    function notifRun(cmd) {
        notifError = ""; notifBusy = true
        sh.run(cmd, (o, code, err) => {
            notifBusy = false
            if (code !== 0) notifError = (err || o).trim() || "exit code " + code
            loadNotif(); desk.refreshHypr()
        })
    }
    Component.onCompleted: {
        loadNotif()
        sh.run("hostnamectl hostname", o => hostname = o.trim())
        // the board's name when the vendor left the product fields at their placeholders
        sh.run("cd /sys/devices/virtual/dmi/id 2>/dev/null && cat sys_vendor product_name board_vendor board_name", o => {
            const l = o.split("\n").map(x => x.trim())
            const junk = x => !x || /system (manufacturer|product name)|to be filled|default string|not applicable|o\.e\.m/i.test(x)
            deviceModel = !junk(l[1]) ? (junk(l[0]) ? "" : l[0] + " ") + l[1]
                  : !junk(l[3]) ? (junk(l[2]) ? "" : l[2] + " ") + l[3] : ""
        })
    }

    HeroCard {
        icon: "computer-symbolic"
        title: p.hostname
        subtitle: p.deviceModel
        FButton { text: "Rename"; onClicked: app.go("about") }
    }

    SettingCard { icon: "monitor-symbolic"; title: "Display"; description: "Monitors, brightness, night light, display profile"; clickable: true; onClicked: app.go("display") }
    SettingCard { icon: "audio-volume-high-symbolic"; title: "Sound"; description: "Volume levels, output, input, sound devices"; clickable: true; onClicked: app.go("sound") }
    SettingCard {
        id: dnd
        icon: "notifications-disabled-symbolic"; title: "Do not disturb"
        readonly property string appName: !p.notif ? "" : ({ plasma: "Plasma", ii: "illogical-impulse", swaync: "SwayNC", dunst: "dunst", mako: "mako" })[p.notif.app] || ""
        readonly property bool hasSwaync: !!p.notif && p.notif.installed.indexOf("swaync") >= 0
        readonly property var inst: installer.state["SwayNC"] || {}
        description: p.notifError ? "Couldn't change it: " + p.notifError
                   : !p.notif ? ""
                   : p.notif.app === "ii" ? "illogical-impulse shows your notifications. Its Do not disturb is in its sidebar (the bell in quick settings)."
                   : dnd.appName ? "Hide notification pop-ups. They still go to " + (p.notif.app === "plasma" ? "the notification history" : dnd.appName) + "."
                   : dnd.inst.busy ? "Installing SwayNC…"
                   : dnd.inst.error ? "Couldn't install SwayNC: " + dnd.inst.error
                   : desk.isHyprland ? "No notification app is running, so notifications from apps aren't shown at all. "
                                       + (dnd.hasSwaync ? "SwayNC is installed: start it here and it starts with Hyprland from now on."
                                                         : "Install SwayNC to see them, with do not disturb.")
                   : "No notification app is running"
        FButton {
            visible: !!p.notif && p.notif.app === "ii"
            text: "Open the sidebar"
            onClicked: sh.run("qs -c ii ipc call sidebarRight open", null)
        }
        Toggle {
            visible: !!p.notif && p.notif.app !== "" && p.notif.settable !== false
            accessibleName: "Do not disturb"
            enabled: !p.notifBusy
            checked: !!p.notif && p.notif.dnd
            onToggled: c => p.notifRun(p.notify + " set " + (c ? "on" : "off"))
        }
        FButton {
            visible: !!p.notif && p.notif.app === "" && desk.isHyprland
            accent: true
            enabled: !p.notifBusy && !dnd.inst.busy
            text: dnd.hasSwaync ? "Start SwayNC" : dnd.inst.busy ? "Installing…" : "Install SwayNC"
            onClicked: {
                if (dnd.hasSwaync) p.notifRun(desk.hyprHelper + " notifications-start swaync")
                else installer.install({ name: "SwayNC", pkgs: "swaync", fp: "" }, ok => { if (ok) p.notifRun(desk.hyprHelper + " notifications-start swaync") })
            }
        }
    }
    SettingCard { requires: "kde"; icon: "notifications-symbolic"; title: "Notifications"; description: "Alerts from apps and system, per-app settings"; external: true; clickable: true; onClicked: sh.kcm("kcm_notifications") }
    SettingCard { icon: "battery-full-symbolic"; title: "Power & battery"; description: "Sleep, battery usage, energy saver"; clickable: true; onClicked: app.go("power") }
    SettingCard { icon: "drive-harddisk-symbolic"; title: "Storage"; description: "Storage space, drives"; clickable: true; onClicked: app.go("storage") }
    SettingCard { icon: "window-duplicate-symbolic"; title: "Multitasking"; description: "Snap windows, focus on hover, Alt + Tab, desktops"; clickable: true; onClicked: app.go("multitasking") }
    SettingCard { requires: "kde"; icon: "edit-paste-symbolic"; title: "Clipboard"; description: "Clipboard history and actions"; external: true; clickable: true; onClicked: sh.launch("plasmawindowed org.kde.plasma.clipboard") }
    SettingCard { requires: "kde"; icon: "krdc"; iconFallback: "preferences-desktop-remote-desktop"; title: "Remote Desktop"; description: "Let other computers connect to this one (KRdp)"; external: true; clickable: true; onClicked: sh.kcm("kcm_krdpserver") }
    SettingCard { icon: "system-run-symbolic"; title: "Startup apps"; description: "Apps that start when you sign in"; clickable: true; onClicked: app.go("startup") }
    SettingCard { icon: "help-about-symbolic"; title: "About"; description: "Device specifications, rename PC, KDE Plasma specifications"; clickable: true; onClicked: app.go("about") }
}
