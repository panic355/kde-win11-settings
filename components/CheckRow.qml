import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K

// A pass/warn line for the "system readiness" list.
SettingCard {
    id: r
    property int level: 0   // 0 ok, 1 warning, 2 info
    property string fix     // shell command offered as a copyable fix
    indent: true
    K.Icon {
        Layout.alignment: Qt.AlignVCenter
        source: r.level === 0 ? "checkmark-symbolic" : r.level === 1 ? "data-warning" : "data-information"
        implicitWidth: 16; implicitHeight: 16
        isMask: r.level === 0      // the warning/info icons are already colored
        color: theme.success
    }
    FButton {
        visible: r.fix !== ""
        text: "Copy fix"
        onClicked: { clipboard.text = r.fix; clipboard.selectAll(); clipboard.copy(); text = "Copied ✓"; copiedReset.restart() }
        Timer { id: copiedReset; interval: 2000; onTriggered: parent.text = "Copy fix" }
    }
    TextEdit { id: clipboard; visible: false }
}
