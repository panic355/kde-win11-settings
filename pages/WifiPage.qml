import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"
import "../components/nmcli.js" as Nmcli

Page {
    id: p
    property bool wifi: false
    property var networks: []
    property var saved: ({})          // SSID (exact, never trimmed) -> saved connection UUID
    property string activeUuid: ""     // UUID of the active Wi-Fi connection
    property string connecting: ""
    property string error: ""
    property string pwFor: ""
    property string selected: ""       // the network the user last acted on (gets the accent button)

    function isSaved(ssid) { return Object.prototype.hasOwnProperty.call(saved, ssid) }
    function lines(o) { return o.split("\n").filter(l => l !== "") }   // no trim: SSIDs may end in spaces

    function load(rescan) {
        sh.run("nmcli -t -f WIFI g", o => wifi = o.trim() === "enabled")
        // Saved profiles by their real SSID (the connection name can differ from it).
        sh.run("nmcli -t -f UUID,TYPE c show | while IFS=: read -r u t; do [ \"$t\" = 802-11-wireless ] || continue; printf '%s:' \"$u\"; nmcli -t -e yes -f 802-11-wireless.ssid c show \"$u\"; done", o => {
            const s = {}
            lines(o).forEach(l => { const f = Nmcli.splitTerse(l); if (f.length >= 3 && f[2] !== "" && !(f[2] in s)) s[f[2]] = f[0] })
            saved = s
        })
        sh.run("nmcli -t -f UUID,TYPE c show --active | grep ':802-11-wireless$' | cut -d: -f1 | head -1", o => activeUuid = o.trim())
        sh.run("nmcli -t -e yes -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list" + (rescan ? " --rescan yes" : ""), o => {
            const seen = {}
            const all = lines(o).map(l => {
                const f = Nmcli.splitTerse(l)
                return { inUse: f[0] === "*", ssid: f[1], signal: +f[2], security: f[3] || "" }
            })
            // the connected network first, then the rest by signal (nmcli's order); one row per SSID
            const next = all.filter(n => n.inUse).concat(all.filter(n => !n.inUse))
                            .filter(n => n.ssid && !seen[n.ssid] && (seen[n.ssid] = 1))
            // only rebuild the rows when something changed (keeps keyboard focus and hover)
            // signal strength jitters on every scan; only the bars (quarters) matter for the rows
            const key = l => JSON.stringify(l.map(n => [n.ssid, n.inUse, n.security, Math.round(n.signal / 25)]))
            if (key(next) !== key(networks)) networks = next
        })
    }
    Component.onCompleted: load(false)
    // Refresh the list now and then, but not while a password is being typed (it would wipe the field).
    Timer { interval: 15000; running: p.wifi && p.pwFor === "" && p.connecting === ""; repeat: true; onTriggered: p.load(false) }

    property string errorTitle: "Couldn't connect"
    function connect(n, pw) {
        connecting = n.ssid; error = ""; errorTitle = "Couldn't connect"; selected = n.ssid
        const uuid = saved[n.ssid]
        // a saved network with a newly typed key: update its stored key instead of making a duplicate
        // only WPA/SAE keys live in wifi-sec.psk (WEP and enterprise profiles store them elsewhere)
        const psk = pw && /WPA|SAE/i.test(n.security) && !/802\.1X/i.test(n.security)
        const cmd = isSaved(n.ssid) && (!pw || psk) ? (psk ? "nmcli c modify uuid " + sh.q(uuid) + " wifi-sec.psk " + sh.q(pw) + " && " : "") + "nmcli -w 45 c up uuid " + sh.q(uuid)
                  : "nmcli -w 45 dev wifi connect " + sh.q(n.ssid) + (pw ? " password " + sh.q(pw) : "")
        sh.run(cmd, (o, code, err) => {
            connecting = ""
            if (code !== 0) {
                error = (err || o).trim() || "Couldn't connect to " + n.ssid
                // the stored key is wrong or missing (e.g. the password changed): ask for it
                if (n.security && /secret|password|psk|key/i.test(error) && !/802\.1X/i.test(n.security)) pwFor = n.ssid
            } else pwFor = ""
            p.load(false)
        })
    }
    function disconnect(n) {
        selected = n.ssid; error = ""
        const cmd = activeUuid ? "nmcli c down uuid " + sh.q(activeUuid) : "nmcli c down id " + sh.q(n.ssid)
        sh.run(cmd, (o, code, err) => { if (code !== 0) { errorTitle = "Couldn't disconnect"; error = (err || o).trim() } p.load(false) })
    }
    function forget(n) {
        selected = n.ssid; error = ""
        sh.run("nmcli c delete uuid " + sh.q(saved[n.ssid]), (o, code, err) => { if (code !== 0) error = (err || o).trim(); p.load(false) })
    }
    function bars(s) { return s > 75 ? "network-wireless-signal-excellent-symbolic" : s > 50 ? "network-wireless-signal-good-symbolic" : s > 25 ? "network-wireless-signal-ok-symbolic" : "network-wireless-signal-weak-symbolic" }

    SettingCard {
        icon: "network-wireless-symbolic"; title: "Wi‑Fi"
        FButton { text: "Refresh"; visible: p.wifi; enabled: p.pwFor === "" && p.connecting === ""; onClicked: p.load(true) }
        Toggle {
            accessibleName: "Wi‑Fi"
            checked: p.wifi
            onToggled: c => { p.wifi = c; sh.run("nmcli radio wifi " + (c ? "on" : "off"), () => p.load(true)) }
        }
    }
    InfoBar {
        visible: p.error !== ""
        severity: "error"; title: p.errorTitle; message: p.error
        FButton { text: "Dismiss"; onClicked: p.error = "" }
    }

    SectionLabel { text: "Available networks"; visible: p.wifi }
    Txt { visible: p.wifi && p.networks.length === 0; text: "No networks found"; secondary: true }
    Repeater {
        model: p.wifi ? p.networks : []
        Rectangle {
            id: row
            Layout.fillWidth: true
            readonly property bool askPw: p.pwFor === modelData.ssid
            readonly property bool known: p.isSaved(modelData.ssid)
            readonly property bool wpa: /WPA|SAE|OWE/.test(modelData.security)
            implicitHeight: col.implicitHeight + 28
            radius: theme.radius; color: ma.containsMouse ? theme.cardHover : theme.card; border.color: theme.cardBorder
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: p.selected = modelData.ssid }
            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 14 }
                spacing: 10
                RowLayout {
                    spacing: 16
                    K.Icon { source: p.bars(modelData.signal); implicitWidth: 22; implicitHeight: 22; isMask: true; color: theme.text }
                    ColumnLayout {
                        spacing: 0; Layout.fillWidth: true
                        Txt { text: modelData.ssid; Layout.fillWidth: true; font.weight: modelData.inUse ? Font.DemiBold : Font.Normal }
                        Txt {
                            secondary: true; font.pixelSize: 12; Layout.fillWidth: true
                            text: (p.connecting === modelData.ssid ? "Connecting…" : modelData.inUse ? (modelData.security ? "Connected, secured" : "Connected")
                                   : modelData.security ? "Secured · " + modelData.security : "Open")
                                  + (row.known && !modelData.inUse ? " · Saved" : "")
                        }
                    }
                    FButton {
                        visible: !row.askPw
                        enabled: p.connecting === ""
                        text: modelData.inUse ? "Disconnect" : "Connect"
                        accent: !modelData.inUse && p.selected === modelData.ssid
                        onClicked: {
                            if (modelData.inUse) p.disconnect(modelData)
                            else if (modelData.security && !row.known) { p.selected = modelData.ssid; p.pwFor = modelData.ssid }
                            else p.connect(modelData, "")
                        }
                    }
                    FButton { visible: row.known && !row.askPw; enabled: p.connecting === ""; text: "Forget"; onClicked: p.forget(modelData) }
                }
                RowLayout {
                    visible: row.askPw; spacing: 8; Layout.leftMargin: 38
                    FTextField {
                        id: pw; placeholderText: "Enter the network security key"; echoMode: TextInput.Password
                        Layout.preferredWidth: 300; enabled: p.connecting === ""
                        onAccepted: if (nextBtn.enabled) nextBtn.clicked()
                        onVisibleChanged: if (visible) forceActiveFocus()
                    }
                    // WPA keys are 8–63 characters; WEP keys can be 5 or 13 (or 10/26 hex)
                    FButton { id: nextBtn; text: "Next"; accent: true; enabled: p.connecting === "" && pw.text.length >= (row.wpa ? 8 : 5); onClicked: p.connect(modelData, pw.text) }
                    FButton { text: "Cancel"; enabled: p.connecting === ""; onClicked: { p.pwFor = ""; pw.text = "" } }
                }
            }
        }
    }
}
