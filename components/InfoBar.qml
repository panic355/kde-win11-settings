import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K

// Win11 InfoBar: a tinted message strip with an icon, for warnings and notes
// (severity: "info" | "warning" | "error" | "success"). Optional trailing buttons.
Rectangle {
    id: bar
    property string severity: "info"
    property string title
    property string message
    default property alias trailing: trail.data
    readonly property color tint: severity === "error" ? "#c42b1c" : severity === "warning" ? "#9d5d00"
                                : severity === "success" ? "#0f7b0f" : theme.accentBase
    Layout.fillWidth: true
    implicitHeight: Math.max(52, row.implicitHeight + 24)
    radius: theme.radius
    color: Qt.tint(theme.card, Qt.rgba(tint.r, tint.g, tint.b, theme.dark ? 0.16 : 0.10))
    border.color: Qt.tint(theme.cardBorder, Qt.rgba(tint.r, tint.g, tint.b, 0.25))
    Accessible.role: Accessible.AlertMessage
    Accessible.name: title + (message ? ". " + message : "")

    RowLayout {
        id: row
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
        spacing: 12
        K.Icon {
            implicitWidth: 18; implicitHeight: 18
            source: bar.severity === "error" ? "dialog-error" : bar.severity === "warning" ? "data-warning"
                  : bar.severity === "success" ? "checkmark-symbolic" : "data-information"
            isMask: bar.severity === "success"; color: theme.success
        }
        Txt { text: bar.title; font.weight: Font.DemiBold; visible: text !== "" }
        Txt { text: bar.message; Layout.fillWidth: true; wrapMode: Text.Wrap; visible: text !== "" }
        Item { Layout.fillWidth: true; visible: bar.message === "" }
        RowLayout { id: trail; spacing: 8 }
    }
}
