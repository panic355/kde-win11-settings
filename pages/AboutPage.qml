import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property var specs: []
    property var sw: []
    property string hostname: ""
    property string error: ""
    readonly property int labelWidth: 180     // same label column in both spec tables
    function load() {
        sh.run("hostnamectl hostname", o => { hostname = o.trim(); nameField.text = hostname })
        sh.run("echo \"Processor|$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //') ($(nproc) threads)\"; echo \"Installed RAM|$(awk '/^MemTotal:/{print $2}' /proc/meminfo)\"; echo \"Graphics|$(lspci 2>/dev/null | grep -E 'VGA|3D' | sed 's/.*: //' | head -2 | paste -sd ';' | sed 's/;/; /g')\"; echo \"Device ID|$(systemd-id128 machine-id --app-specific=3a1f6c9e2d7b4b0e8c5f1a2b3c4d5e6f 2>/dev/null | cut -c1-16)\"; echo \"System type|$(uname -m)\"", o => specs = parse(o).map(r => r[0] === "Installed RAM" ? [r[0], ram(+r[1])] : r))
        sh.run(". /etc/os-release; echo \"Edition|$PRETTY_NAME\"; v=$(plasmashell --version 2>/dev/null | cut -d' ' -f2); [ -n \"$v\" ] && echo \"KDE Plasma|$v\"; echo \"KDE Frameworks|$(pacman -Q kcoreaddons 2>/dev/null | cut -d' ' -f2 | cut -d- -f1)\"; echo \"Qt|$(qmake6 -query QT_VERSION 2>/dev/null || qtpaths6 --qt-version 2>/dev/null)\"; echo \"Kernel|$(uname -r)\"; echo \"Graphics platform|${XDG_SESSION_TYPE^}\"", o => {
            const rows = parse(o)
            // the desktop's own version, from the detection (Hyprland: hyprctl version)
            if (desk.isHyprland) rows.splice(1, 0, ["Hyprland", desk.version.replace(/^v/, "")])
            sw = rows
        })
    }
    // MemTotal (kB) is what's usable; round up to the module size it was sold as, Win11-style
    function ram(kb) {
        if (!kb) return ""
        const gb = kb / 1048576
        const sizes = [1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 384, 512, 768, 1024, 1536, 2048]
        const sold = sizes.find(s => s >= gb - 0.01) || Math.ceil(gb)
        return sold + " GB (" + gb.toFixed(1) + " GB usable)"
    }
    function parse(o) { return o.trim().split("\n").map(l => { const i = l.indexOf("|"); return [l.slice(0, i), l.slice(i + 1)] }) }
    Component.onCompleted: load()
    Connections { target: desk; function onKindChanged() { p.load() } }

    TextEdit { id: clipboard; visible: false }
    function copy(rows) { clipboard.text = rows.map(r => r[0] + "\t" + r[1]).join("\n"); clipboard.selectAll(); clipboard.copy() }

    SettingCard {
        title: p.hostname; description: "Device name"
        FTextField { id: nameField; implicitWidth: 200 }
        FButton { text: "Rename this PC"; enabled: nameField.text !== p.hostname && /^[A-Za-z0-9-]{1,63}$/.test(nameField.text); onClicked: rename(nameField.text) }
    }
    function rename(name) {
        error = ""
        sh.run("hostnamectl set-hostname " + sh.q(name), (o, code, err) => {
            if (code !== 0) error = (err || o).trim() || "hostnamectl exited with code " + code
            p.load()
        })
    }
    InfoBar {
        visible: p.error !== ""
        severity: "error"; title: "Couldn't rename this PC"; message: p.error
        FButton { text: "Dismiss"; onClicked: p.error = "" }
    }

    ExpanderCard {
        icon: "computer-symbolic"; title: "Device specifications"; expanded: true
        header: FButton { text: "Copy"; onClicked: p.copy(p.specs) }
        GridLayout {
            Layout.margins: 18; Layout.leftMargin: 58; columns: 2; columnSpacing: 40; rowSpacing: 8
            Repeater { model: p.specs.reduce((a, r) => a.concat(r), []); Txt { text: modelData; secondary: index % 2 === 0; Layout.fillWidth: index % 2 === 1; Layout.preferredWidth: index % 2 === 0 ? p.labelWidth : -1; Layout.alignment: Qt.AlignTop; wrapMode: Text.Wrap } }
        }
    }
    ExpanderCard {
        icon: "kde-symbolic"; title: "Software specifications"; expanded: true
        header: FButton { text: "Copy"; onClicked: p.copy(p.sw) }
        GridLayout {
            Layout.margins: 18; Layout.leftMargin: 58; columns: 2; columnSpacing: 40; rowSpacing: 8
            Repeater { model: p.sw.reduce((a, r) => a.concat(r), []); Txt { text: modelData; secondary: index % 2 === 0; Layout.fillWidth: index % 2 === 1; Layout.preferredWidth: index % 2 === 0 ? p.labelWidth : -1; Layout.alignment: Qt.AlignTop; wrapMode: Text.Wrap } }
        }
    }
    SectionLabel { text: "Related" }
    SettingCard { icon: "help-about-symbolic"; title: "Info Center"; description: "Detailed hardware and system information"; external: true; clickable: true; onClicked: sh.launch("kinfocenter") }
}
