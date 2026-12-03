import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K
import "../components"

Page {
    id: p
    property var disks: []
    property bool hasPartitionManager: true
    Component.onCompleted: {
        // target last: it is the rest of the line, so mount points with spaces survive
        sh.run("LC_ALL=C df -B1 --output=size,used,avail,fstype,target -x tmpfs -x devtmpfs -x efivarfs -x overlay -x squashfs | tail -n +2", o => {
            const seen = {}
            disks = o.split("\n").map(l => l.match(/^\s*(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\/.*)$/)).filter(m => m && !m[5].startsWith("/boot"))
                .map(m => ({ size: +m[1], used: +m[2], avail: +m[3], fs: m[4], mount: m[5] }))
                .filter(d => { const k = d.size + ":" + d.used; if (seen[k]) return false; seen[k] = 1; return true })
        })
        sh.run("command -v partitionmanager", (o, code) => hasPartitionManager = code === 0)
    }
    function fmt(b) { const u = ["B", "KB", "MB", "GB", "TB"]; let i = 0; while (b >= 1024 && i < 4) { b /= 1024; i++ } return b.toFixed(i > 2 ? 1 : 0) + " " + u[i] }
    function label(m) {
        if (m === "/") return "System (/)"
        if (m === "/home") return "Home"
        // removable drives: /run/media/<user>/<label>, /media/<user>/<label>, /mnt/<label>
        if (/^\/(run\/media|media|mnt)\//.test(m)) return m.slice(m.lastIndexOf("/") + 1)
        return m
    }

    SectionLabel { text: "Drives"; Layout.topMargin: 0 }
    Repeater {
        model: p.disks
        Rectangle {
            id: drive
            Layout.fillWidth: true; implicitHeight: col.implicitHeight + 36
            radius: theme.radius; border.color: theme.cardBorder
            color: ma.pressed ? theme.cardPressed : ma.containsMouse ? theme.cardHover : theme.card
            Behavior on color { ColorAnimation { duration: 80 } }
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: p.label(modelData.mount)
            Accessible.description: p.fmt(modelData.used) + " used of " + p.fmt(modelData.size)
            Accessible.onPressAction: open()
            Keys.onReturnPressed: open()
            Keys.onSpacePressed: open()
            function open() { sh.launchFirst(["filelight " + sh.q(modelData.mount), "xdg-open " + sh.q(modelData.mount)]) }
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: drive.open() }
            RowLayout {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 18 }
                spacing: 16
                K.Icon {
                    source: /^\/(run\/media|media)\//.test(modelData.mount) ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic"
                    implicitWidth: 22; implicitHeight: 22; isMask: true; color: theme.text
                }
                ColumnLayout {
                    id: col
                    Layout.fillWidth: true; spacing: 8
                    RowLayout {
                        Txt { text: p.label(modelData.mount); font.weight: Font.DemiBold; Layout.fillWidth: true }
                        Txt { text: p.fmt(modelData.used) + " used of " + p.fmt(modelData.size); secondary: true }
                    }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 8; radius: 4; color: theme.controlBorder
                        Rectangle { width: parent.width * modelData.used / Math.max(1, modelData.size); height: 8; radius: 4; color: modelData.avail / modelData.size < 0.1 ? theme.danger : theme.accent }
                    }
                    Txt {
                        text: p.fmt(modelData.avail) + " free · " + modelData.fs + (p.label(modelData.mount) !== modelData.mount && modelData.mount !== "/" ? " · " + modelData.mount : "")
                        secondary: true; font.pixelSize: 12; Layout.fillWidth: true
                    }
                }
                K.Icon { source: "go-next-symbolic"; implicitWidth: 14; implicitHeight: 14; isMask: true; color: theme.textSecondary }
            }
            FocusRing { visible: drive.activeFocus; anchors.margins: -3 }
        }
    }
    SectionLabel { text: "Storage management" }
    SettingCard { requires: "kde";
        icon: "partitionmanager"; iconMask: false; title: "Disk & partitions"
        description: p.hasPartitionManager ? "Manage drives with KDE Partition Manager"
                                           : "KDE Partition Manager isn't installed · Get it from Discover"
        external: true; clickable: true
        onClicked: sh.launchFirst(["partitionmanager", "plasma-discover --search partitionmanager"])
    }
    SettingCard { requires: "kde"; icon: "drive-removable-media-symbolic"; title: "Removable storage"; description: "Automount and device actions"; external: true; clickable: true; onClicked: sh.kcm("kcm_device_automounter") }

    SectionLabel { text: "Related settings" }
    SettingCard { requires: "kde"; icon: "drive-harddisk-symbolic"; title: "Disk health"; description: "S.M.A.R.T. status of your drives"; external: true; clickable: true; onClicked: sh.kcm("kcm_disks") }
    SettingCard { requires: "kde"; icon: "folder-symbolic"; title: "File search"; description: "Indexing of files and folders"; external: true; clickable: true; onClicked: sh.kcm("kcm_baloofile") }
}
