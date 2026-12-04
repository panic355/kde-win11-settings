import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"

Page {
    id: p
    property bool powered: false
    property bool available: true
    property bool discoverable: false
    property string alias: ""
    property bool loaded: false
    property var devices: []
    property string busy: ""           // MAC of the device being connected/disconnected/removed
    property string confirmRemove: ""  // MAC whose inline "Remove?" confirmation is showing
    property string error: ""

    function field(o, key) { const m = o.match(new RegExp("^\\s*" + key + ":\\s*(.*)$", "m")); return m ? m[1].trim() : "" }
    function load() {
        sh.run("bluetoothctl show", (o, code) => {
            available = code === 0 && o.includes("Controller")
            powered = field(o, "Powered") === "yes"
            discoverable = field(o, "Discoverable") === "yes"
            alias = field(o, "Alias") || field(o, "Name")
        })
        sh.run("bluetoothctl devices Paired | while read -r _ mac name; do i=$(bluetoothctl info $mac); c=$(echo \"$i\" | grep -q 'Connected: yes' && echo 1 || echo 0); ic=$(echo \"$i\" | awk -F': ' '/Icon:/{print $2}'); b=$(echo \"$i\" | grep -o 'Battery Percentage.*(\\([0-9]*\\))' | grep -o '([0-9]*)' | tr -d '()'); printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$mac\" \"$name\" \"$c\" \"$ic\" \"$b\"; done", o => {
            devices = o.split("\n").filter(l => l.trim()).map(l => { const f = l.split("\t"); return { mac: f[0], name: f[1] || f[0], connected: f[2] === "1", icon: f[3] || "", battery: f[4] || "" } })
            busy = ""; loaded = true
        })
    }
    Component.onCompleted: load()
    function iconFor(i) {
        return ({ "audio-headset": "audio-headset-symbolic", "audio-headphones": "audio-headphones-symbolic", "input-mouse": "input-mouse-symbolic",
                  "input-keyboard": "input-keyboard-symbolic", "input-gaming": "input-gaming-symbolic", "phone": "phone-symbolic", "audio-card": "audio-speakers-symbolic" })[i] || "preferences-system-bluetooth-symbolic"
    }
    function act(d, cmd, what) {
        busy = d.mac; error = ""; confirmRemove = ""
        sh.run("timeout 15 bluetoothctl " + cmd + " " + d.mac, (o, code, err) => {
            if (code !== 0) error = "Couldn't " + what + " " + d.name + ((err || o).trim() ? ": " + (err || o).trim().split("\n").pop() : "")
            p.load()
        })
    }

    HeroCard {
        icon: "preferences-system-bluetooth-symbolic"
        title: "Bluetooth"
        subtitle: !p.available ? "No Bluetooth adapter found"
                : !p.powered ? "Bluetooth is turned off"
                : p.discoverable ? "Discoverable as “" + p.alias + "”" : "Not discoverable"
        FButton { text: "Add device"; visible: p.powered; onClicked: sh.launchFirst(["bluedevil-wizard", "systemsettings kcm_bluetooth"]) }
        Toggle {
            accessibleName: "Bluetooth"
            enabled: p.available; checked: p.powered
            onToggled: c => {
                p.powered = c; p.error = ""
                sh.run("bluetoothctl power " + (c ? "on" : "off"), (o, code) => { if (code !== 0) p.error = "Couldn't turn Bluetooth " + (c ? "on" : "off"); p.load() })
            }
        }
    }
    InfoBar {
        visible: p.error !== ""
        severity: "error"; message: p.error
        FButton { text: "Dismiss"; onClicked: p.error = "" }
    }

    SectionLabel { text: "Devices"; visible: p.available }
    SettingCard {
        visible: p.available && p.loaded && p.devices.length === 0
        icon: "preferences-system-bluetooth-symbolic"
        title: "No paired devices"
        description: p.powered ? "Select Add device to pair headphones, a mouse, a keyboard or a controller" : "Turn on Bluetooth to pair a device"
    }
    Repeater {
        model: p.devices
        SettingCard {
            id: dc
            readonly property bool confirming: p.confirmRemove === modelData.mac
            icon: p.iconFor(modelData.icon)
            title: modelData.name
            description: confirming ? "Remove this device? You'll need to pair it again to use it."
                       : (p.busy === modelData.mac ? "Working…" : modelData.connected ? "Connected" : "Paired")
                         + (modelData.battery ? "  ·  Battery " + modelData.battery + "%" : "")
            K.Icon {
                visible: modelData.battery !== "" && !dc.confirming
                source: +modelData.battery > 60 ? "battery-good-symbolic" : +modelData.battery > 20 ? "battery-low-symbolic" : "battery-caution-symbolic"
                implicitWidth: 16; implicitHeight: 16; isMask: true; color: theme.textSecondary
            }
            FButton {
                visible: !dc.confirming
                enabled: p.powered && p.busy === ""
                text: modelData.connected ? "Disconnect" : "Connect"
                onClicked: p.act(modelData, modelData.connected ? "disconnect" : "connect", modelData.connected ? "disconnect" : "connect to")
            }
            FButton {
                visible: !dc.confirming
                enabled: p.busy === ""
                text: "Remove"
                onClicked: p.confirmRemove = modelData.mac
            }
            FButton { visible: dc.confirming; text: "Remove"; accent: true; enabled: p.busy === ""; onClicked: p.act(modelData, "remove", "remove") }
            FButton { visible: dc.confirming; text: "Cancel"; onClicked: p.confirmRemove = "" }
        }
    }

    SectionLabel { text: "Device settings" }
    SettingCard { icon: "input-mouse-symbolic"; title: "Mouse & touchpad"; description: "Pointer speed, acceleration, scrolling, taps"; clickable: true; onClicked: app.go("mouse") }
    SettingCard { icon: "input-keyboard-symbolic"; title: "Keyboard"; description: "Layouts, switching keys, repeat delay, NumLock"; clickable: true; onClicked: app.go("keyboard") }
    AppCard { icon: "phone-symbolic"; title: "Phone Link"; tool: "KDE Connect"; cmd: "kdeconnect-app"; pkg: "kdeconnect"; what: "Texts, notifications, files and clipboard between your phone and PC" }
    SettingCard { requires: "kde"; icon: "input-tablet-symbolic"; title: "Pen & tablet"; description: "Drawing tablets: buttons, screen area, pressure"; external: true; clickable: true; onClicked: sh.kcm("kcm_tablet") }
    SettingCard { requires: "kde"; icon: "input-touchscreen-symbolic"; iconFallback: "input-tablet-symbolic"; title: "Touchscreen"; description: "Which screen a touchscreen belongs to, gestures"; external: true; clickable: true; onClicked: sh.kcm("kcm_touchscreen") }
    SettingCard { requires: "kde"; icon: "thunderbolt-symbolic"; iconFallback: "drive-removable-media-symbolic"; title: "Thunderbolt"; description: "Allow or block Thunderbolt devices"; external: true; clickable: true; onClicked: sh.kcm("kcm_bolt") }
    SettingCard { icon: "input-gamepad-symbolic"; title: "Game controllers"; external: true; clickable: true; onClicked: sh.kcm("kcm_gamecontroller") }
    SettingCard { icon: "printer-symbolic"; title: "Printers & scanners"; external: true; clickable: true; onClicked: sh.kcm("kcm_printer_manager") }
    SettingCard { requires: "kde"; icon: "drive-removable-media-symbolic"; title: "AutoPlay"; description: "Defaults for removable drives and memory cards"; external: true; clickable: true; onClicked: sh.kcm("kcm_solid_actions") }

    SectionLabel { text: "Related settings" }
    SettingCard { requires: "kde"; icon: "preferences-system-bluetooth-symbolic"; title: "More Bluetooth settings"; description: "Adapter name, discoverability, file transfer"; external: true; clickable: true; onClicked: sh.kcm("kcm_bluetooth") }
}
