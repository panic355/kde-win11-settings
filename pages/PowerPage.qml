import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property var batteries: []
    property string profile: ""
    property var profiles: []
    property string error: ""
    readonly property string pp: "qdbus6 --system net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles"
    function readProfile() { sh.run(pp + ".ActiveProfile", o => profile = o.trim()) }
    function setProfile(name) {
        error = ""
        profile = name            // optimistic; re-read below shows what the daemon actually chose
        sh.run("busctl --system set-property net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles ActiveProfile s " + sh.q(name), (o, code, err) => {
            if (code !== 0) error = (err || o).trim() || "power-profiles-daemon refused the change"
            readProfile()
        })
    }
    Component.onCompleted: {
        sh.run("for b in /sys/class/power_supply/*; do [ \"$(cat $b/type 2>/dev/null)\" = Battery ] || continue; echo \"$(cat $b/model_name 2>/dev/null || basename $b)|$(cat $b/capacity 2>/dev/null)|$(cat $b/status 2>/dev/null)|$(cat $b/scope 2>/dev/null)\"; done", o => {
            batteries = o.trim().split("\n").filter(l => l).map(l => { const f = l.split("|"); return { name: f[0], cap: +f[1], status: f[2], device: f[3] === "Device" } })
        })
        readProfile()
        sh.run("busctl --system get-property net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles Profiles 2>/dev/null | grep -o '\"Profile\" s \"[a-z-]*\"' | cut -d'\"' -f4", o => profiles = o.trim().split("\n").filter(x => x))
    }
    readonly property var labels: ({ "power-saver": "Best power efficiency", "balanced": "Balanced", "performance": "Best performance" })

    SectionLabel { text: "Power"; Layout.topMargin: 0 }
    SettingCard {
        icon: "speedometer-symbolic"; title: "Power mode"
        description: p.profiles.length ? "Optimize your device based on power use and performance" : "power-profiles-daemon is not running"
        FCombo {
            enabled: p.profiles.length > 0
            model: p.profiles.map(x => p.labels[x] || x)
            currentIndex: p.profiles.indexOf(p.profile)
            onActivated: i => p.setProfile(p.profiles[i])
        }
    }
    InfoBar {
        visible: p.error !== ""
        severity: "error"; title: "Couldn't change the power mode"; message: p.error
        FButton { text: "Dismiss"; onClicked: p.error = "" }
    }
    SettingCard { requires: "kde"; icon: "system-suspend-symbolic"; title: "Screen, sleep & hibernate timeouts"; description: "Turn off screen, suspend session, lid & power button actions"; external: true; clickable: true; onClicked: sh.kcm("kcm_powerdevilprofilesconfig") }

    SectionLabel { text: "Batteries"; visible: p.batteries.length > 0 }
    Repeater {
        model: p.batteries
        SettingCard {
            icon: modelData.device ? "input-mouse-symbolic" : "battery-good-symbolic"
            title: modelData.name
            description: modelData.status
            Rectangle {
                implicitWidth: 120; implicitHeight: 8; radius: 4; color: theme.controlBorder
                Rectangle { width: parent.width * modelData.cap / 100; height: parent.height; radius: 4; color: modelData.cap < 20 ? theme.danger : theme.success }
            }
            Txt { text: modelData.cap + "%"; Layout.preferredWidth: 40 }
        }
    }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "battery-full-symbolic"; title: "Energy usage"; description: "Battery history and power consumption"; external: true; clickable: true; onClicked: sh.launchFirst(["kinfocenter kcm_energyinfo", "systemsettings kcm_energyinfo"]) }
    SettingCard { requires: "kde"; icon: "system-lock-screen-symbolic"; title: "Screen locking"; description: "Lock the screen after a period of inactivity"; external: true; clickable: true; onClicked: sh.kcm("kcm_screenlocker") }
}
