import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"
import "../components/nmcli.js" as Nmcli

Page {
    id: p
    property string hostname: ""
    property string wallpaper: ""
    property string net: ""
    property string netType: ""
    property string btState: ""
    property string scheme: ""         // colour scheme id, e.g. "BreezeDark"
    property string schemeName: ""     // its display name, e.g. "Breeze Dark"
    property int updCount: -1          // from the Updates page's last check; -1 = never checked
    property real updChecked: 0
    // a check older than a day says nothing about now: don't claim "Up to date" from it
    readonly property bool updStale: !updChecked || Date.now() - updChecked > 24 * 3600 * 1000
    readonly property string updTitle: updCount < 0 || (updStale && updCount === 0) ? "Updates"
                                     : updCount === 0 ? "Up to date" : updCount + " update" + (updCount === 1 ? "" : "s") + " available"
    readonly property string updSub: {
        if (updCount < 0 || !updChecked) return "Check for updates"
        if (updStale && updCount === 0) return "Last checked " + Qt.formatDate(new Date(updChecked), "d MMM") + " · check again"
        const d = new Date(updChecked), now = new Date()
        return "Checked " + (d.toDateString() === now.toDateString() ? "today, " + Qt.formatTime(d, "hh:mm") : Qt.formatDate(d, "d MMM"))
    }

    Component.onCompleted: {
        sh.run("hostnamectl hostname 2>/dev/null || cat /etc/hostname", o => hostname = o.trim())
        loadWallpaper()
        sh.run("nmcli -t -e yes -f NAME,TYPE c show --active", o => {
            const c = o.split("\n").filter(l => l).map(l => Nmcli.splitTerse(l))
                       .find(f => !/^(loopback|bridge|tun|wireguard|vpn)$/.test(f[1] || ""))
            net = c ? c[0] : "Not connected"
            netType = c ? c[1] : ""
        })
        sh.run("bluetoothctl show 2>/dev/null | grep -q 'Powered: yes' && echo On || echo Off", o => btState = o.trim())
        sh.run("s=$(kreadconfig6 --file kdeglobals --group General --key ColorScheme --default BreezeLight); echo \"$s\"; for d in ${XDG_DATA_HOME:-$HOME/.local/share} /usr/share; do [ -r \"$d/color-schemes/$s.colors\" ] && grep -m1 '^Name=' \"$d/color-schemes/$s.colors\" | cut -d= -f2- && break; done", o => {
            const l = o.split("\n")
            scheme = l[0].trim()
            schemeName = (l[1] || "").trim() || scheme
        })
        sh.run("kreadconfig6 --file kde-win11-settingsrc --group Updates --key LastCount; kreadconfig6 --file kde-win11-settingsrc --group Updates --key LastChecked", o => {
            const l = o.split("\n")
            updCount = l[0] === "" ? -1 : +l[0]
            updChecked = +l[1] || 0
        })
    }
    // Hyprland: hyprpaper's wallpaper (the first monitor that has one); otherwise Plasma's
    function loadWallpaper() {
        if (desk.isHyprland)
            sh.run(desk.hyprHelper + " wallpapers", o => {
                let w = ""
                try { w = (JSON.parse(o).find(m => m.path) || {}).path || "" } catch (e) {}
                wallpaper = w ? "file://" + w : ""
            })
        else if (desk.kind !== "")
            sh.run(shellWallpaper, o => wallpaper = o.trim() ? "file://" + o.trim() : "")
    }
    Connections { target: desk; function onKindChanged() { p.loadWallpaper() } }
    readonly property string shellWallpaper: "w=$(grep -m1 '^Image=' ~/.config/plasma-org.kde.plasma.desktop-appletsrc | cut -d= -f2-); w=${w#file://}; if [ -d \"$w\" ]; then f=$(ls -S \"$w\"/contents/images/* 2>/dev/null | head -1); [ -n \"$f\" ] && w=$f; fi; echo \"$w\""

    // hero
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 180
        radius: theme.radius + 2
        color: theme.card
        border.color: theme.cardBorder
        RowLayout {
            anchors.fill: parent; anchors.margins: 20
            spacing: 20
            Rectangle {
                Layout.preferredWidth: 220; Layout.fillHeight: true
                radius: 6; color: "#000"; clip: true
                Image { anchors.fill: parent; anchors.margins: 4; source: p.wallpaper; fillMode: Image.PreserveAspectCrop; sourceSize.width: 440; asynchronous: true }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Txt { text: p.hostname; font.pixelSize: 20; font.weight: Font.DemiBold }
                Txt { text: desk.name; secondary: true }
                Txt {
                    id: renameLink
                    text: "Rename"; color: theme.accent; Layout.topMargin: 4
                    font.underline: renameMa.containsMouse || activeFocus
                    activeFocusOnTab: true
                    Keys.onReturnPressed: app.go("about")
                    Keys.onSpacePressed: app.go("about")
                    Accessible.role: Accessible.Link
                    Accessible.name: "Rename this PC"
                    Accessible.onPressAction: app.go("about")
                    FocusRing { visible: renameLink.activeFocus }
                    MouseArea { id: renameMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.go("about") }
                }
            }
            GridLayout {
                columns: 1; rowSpacing: 14
                Repeater {
                    model: [
                        { icon: p.netType === "802-11-wireless" ? "network-wireless-symbolic" : p.netType ? "network-wired-activated-symbolic" : "network-offline-symbolic",   // (Breeze's 16 px network-wired-symbolic is a VPN shield)
                          title: p.net, sub: "Network", route: "network" },
                        { icon: "preferences-system-bluetooth-symbolic", title: "Bluetooth " + p.btState, sub: "Devices", route: "bluetooth" },
                        { icon: "system-software-update-symbolic", title: p.updTitle, sub: p.updSub, route: "update" }
                    ]
                    RowLayout {
                        spacing: 12
                        K.Icon { source: modelData.icon; implicitWidth: 20; implicitHeight: 20; isMask: true; color: theme.accent }
                        ColumnLayout {
                            spacing: 0
                            Txt { text: modelData.title; Layout.maximumWidth: 200 }
                            Txt { text: modelData.sub; secondary: true; font.pixelSize: 12 }
                        }
                        MouseArea { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; cursorShape: Qt.PointingHandCursor; onClicked: app.go(modelData.route) }
                    }
                }
            }
        }
    }

    SectionLabel { text: "Recommended settings" }
    SettingCard { icon: "monitor-symbolic"; title: "Display"; description: "Brightness, night light, resolution"; clickable: true; onClicked: app.go("display") }
    SettingCard { icon: "audio-volume-high-symbolic"; title: "Sound"; description: "Volume levels, output, input"; clickable: true; onClicked: app.go("sound") }
    SettingCard { icon: "folder-pictures-symbolic"; title: "Background"; description: "Wallpaper"; clickable: true; onClicked: app.go("background") }
    SettingCard {
        visible: desk.supports("kde")
        icon: "palette-symbolic"; title: "Colors"; description: "Currently " + p.schemeName
        clickable: true; onClicked: app.go("colors")
    }
    SettingCard {
        visible: !desk.supports("kde")
        icon: "applications-games-symbolic"; title: "Gaming"; description: "Smart tab, MangoHud, OptiScaler"
        clickable: true; onClicked: app.go("gaming")
    }

    SectionLabel { text: "Personalize your device"; visible: desk.supports("kde") }
    // Plasma color schemes: only on KDE
    Rectangle {
        visible: desk.supports("kde")
        Layout.fillWidth: true
        implicitHeight: themeRow.implicitHeight + 40
        radius: theme.radius; color: theme.card; border.color: theme.cardBorder
        RowLayout {
            id: themeRow
            anchors.fill: parent; anchors.margins: 20
            spacing: 16
            Repeater {
                model: [
                    { name: "Breeze Light", scheme: "BreezeLight", bg: "#eff0f1", fg: "#3daee9" },
                    { name: "Breeze Dark", scheme: "BreezeDark", bg: "#232629", fg: "#3daee9" },
                    { name: "Breeze Classic", scheme: "BreezeClassic", bg: "#d6d2d0", fg: "#3daee9" }
                ]
                ColumnLayout {
                    spacing: 6
                    Rectangle {
                        implicitWidth: 150; implicitHeight: 90; radius: 6
                        color: modelData.bg
                        border.width: p.scheme === modelData.scheme ? 2 : 1
                        border.color: p.scheme === modelData.scheme ? theme.accent : theme.controlBorder
                        Rectangle { x: 14; y: 14; width: 80; height: 50; radius: 4; color: Qt.lighter(modelData.bg, modelData.scheme === "BreezeDark" ? 1.5 : 1.04); border.color: Qt.darker(modelData.bg, 1.1) }
                        Rectangle { x: 22; y: 50; width: 40; height: 8; radius: 4; color: modelData.fg }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { sh.run("plasma-apply-colorscheme " + modelData.scheme, () => {}); p.scheme = modelData.scheme; p.schemeName = modelData.name; theme.dark = modelData.scheme === "BreezeDark" }
                        }
                    }
                    Txt { text: modelData.name; font.pixelSize: 12 }
                }
            }
            Item { Layout.fillWidth: true }
        }
    }
}
