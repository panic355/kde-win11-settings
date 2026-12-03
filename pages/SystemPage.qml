import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property string hostname: ""
    property string deviceModel: ""
    Component.onCompleted: {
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
    SettingCard { requires: "kde"; icon: "notifications-symbolic"; title: "Notifications"; description: "Alerts from apps and system, do not disturb"; external: true; clickable: true; onClicked: sh.kcm("kcm_notifications") }
    SettingCard { icon: "battery-full-symbolic"; title: "Power & battery"; description: "Sleep, battery usage, energy saver"; clickable: true; onClicked: app.go("power") }
    SettingCard { icon: "drive-harddisk-symbolic"; title: "Storage"; description: "Storage space, drives"; clickable: true; onClicked: app.go("storage") }
    SettingCard { requires: "kde"; icon: "window-duplicate-symbolic"; title: "Multitasking"; description: "Virtual desktops, window switching, screen edges"; external: true; clickable: true; onClicked: sh.kcm("kcm_kwin_virtualdesktops") }
    SettingCard { requires: "kde"; icon: "edit-paste-symbolic"; title: "Clipboard"; description: "Clipboard history and actions"; external: true; clickable: true; onClicked: sh.launch("plasmawindowed org.kde.plasma.clipboard") }
    SettingCard { requires: "kde"; icon: "system-run-symbolic"; title: "Autostart"; description: "Apps and scripts that start when you sign in"; external: true; clickable: true; onClicked: sh.kcm("kcm_autostart") }
    SettingCard { icon: "help-about-symbolic"; title: "About"; description: "Device specifications, rename PC, KDE Plasma specifications"; clickable: true; onClicked: app.go("about") }
}
