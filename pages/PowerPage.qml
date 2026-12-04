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
    // ---- Hyprland: screen off / lock / sleep through hypridle (+ hyprlock) ----
    property string idleError: ""
    readonly property var idle: desk.hypr.idle || ({})
    // illogical-impulse brings its own lock screen and hypridle timers; the app edits those
    readonly property bool iiLock: !!desk.hypr.ii && desk.hypr.ii.active === true
    readonly property var idleTimes: [["Never", 0], ["1 minute", 60], ["2 minutes", 120], ["3 minutes", 180], ["5 minutes", 300], ["10 minutes", 600],
                                      ["15 minutes", 900], ["20 minutes", 1200], ["30 minutes", 1800], ["45 minutes", 2700], ["1 hour", 3600], ["2 hours", 7200]]
    function idleIndex(v) { const i = idleTimes.findIndex(t => t[1] === v); return i >= 0 ? i : 0 }
    function setIdle(key, secs) {
        idleError = ""
        const o = {}; o[key] = secs
        sh.run(desk.hyprHelper + " idle " + sh.q(JSON.stringify(o)), (out, code, err) => {
            if (code !== 0) idleError = (err || out).trim() || "exit code " + code
            desk.refreshHypr()
        })
    }
    SectionLabel { text: "Screen and sleep"; visible: desk.isHyprland }
    HyprConfigBar { visible: desk.isHyprland && desk.hypr.hasSaved === true && desk.hypr.included === false }
    InfoBar { visible: desk.isHyprland && p.idleError !== ""; severity: "error"; title: "Couldn't change that"; message: p.idleError }
    SettingCard {
        id: idleInstall
        readonly property bool needIdle: !!desk.hypr.hypridle && !desk.hypr.hypridle.installed
        readonly property bool needLock: !p.iiLock && !!desk.hypr.hyprlock && !desk.hypr.hyprlock.installed
        readonly property var inst: installer.state["hypridle"] || {}
        visible: desk.isHyprland && (needIdle || needLock)
        icon: "data-warning"; title: needIdle ? "Needs hypridle" : "Locking needs hyprlock"
        description: inst.busy ? "Installing…" : inst.error ? "Couldn't install: " + inst.error
                   : needIdle ? "Hyprland's idle daemon turns the screen off, locks and sleeps after a while" : "Hyprland's lock screen"
        FButton {
            accent: true; enabled: !idleInstall.inst.busy
            text: idleInstall.needIdle && idleInstall.needLock ? "Install hypridle and hyprlock" : idleInstall.needIdle ? "Install hypridle" : "Install hyprlock"
            onClicked: installer.install({ name: "hypridle", pkgs: [idleInstall.needIdle ? "hypridle" : "", idleInstall.needLock ? "hyprlock" : ""].filter(x => x).join(" "), fp: "" }, ok => desk.refreshHypr())
        }
    }
    Repeater {
        model: desk.isHyprland ? [["screenOff", "Turn my screen off after", "video-display-symbolic", false],
                                  ["lock", "Lock after", "system-lock-screen-symbolic", true],
                                  ["sleep", "Put my device to sleep after", "system-suspend-symbolic", false]] : []
        SettingCard {
            required property var modelData
            icon: modelData[2]; title: modelData[1]
            readonly property bool blocked: !desk.hypr.hypridle || !desk.hypr.hypridle.installed || (modelData[3] && !p.iiLock && !(desk.hypr.hyprlock && desk.hypr.hyprlock.installed))
            enabled: !blocked
            description: modelData[0] === "lock" ? (p.iiLock ? "illogical-impulse's lock screen · also locks before sleep" : "Also locks before the computer sleeps")
                       : p.iiLock && modelData[0] === "screenOff" ? "illogical-impulse's timers, changed in its hypridle.conf" : ""
            FCombo {
                model: p.idleTimes.map(t => t[0])
                currentIndex: p.idleIndex(p.idle[modelData[0]] || 0)
                onActivated: i => p.setIdle(modelData[0], p.idleTimes[i][1])
            }
        }
    }
    SettingCard { requires: "kde"; visible: !desk.isHyprland; icon: "system-suspend-symbolic"; title: "Screen, sleep & hibernate timeouts"; description: "Turn off screen, suspend session, lid & power button actions"; external: true; clickable: true; onClicked: sh.kcm("kcm_powerdevilprofilesconfig") }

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
    SettingCard { requires: "kde"; visible: !desk.isHyprland; icon: "system-lock-screen-symbolic"; title: "Screen locking"; description: "Lock the screen after a period of inactivity"; external: true; clickable: true; onClicked: sh.kcm("kcm_screenlocker") }
}
