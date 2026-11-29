import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import org.kde.kirigami as K

Rectangle {
    id: n
    property string icon
    property string title
    property bool selected: false
    property bool compact: false       // icon only (narrow window), name as tooltip
    signal clicked()
    Layout.fillWidth: true
    implicitHeight: 36
    radius: 4
    color: ma.containsMouse || selected ? (selected ? theme.navSelected : theme.navHover) : "transparent"

    activeFocusOnTab: true
    Keys.onReturnPressed: n.clicked()
    Keys.onSpacePressed: n.clicked()
    Accessible.role: Accessible.PageTab
    Accessible.name: title
    Accessible.selected: selected
    Accessible.onPressAction: n.clicked()

    Rectangle {
        width: 3; radius: 2
        height: n.selected ? (ma.pressed ? 10 : 16) : 0
        anchors.verticalCenter: parent.verticalCenter
        color: theme.accent
        Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: n.compact ? (n.width - 18) / 2 : 16
        spacing: 14
        K.Icon { source: n.icon; implicitWidth: 18; implicitHeight: 18; isMask: n.icon.endsWith("-symbolic"); color: theme.text }
        Txt { visible: !n.compact; text: n.title; Layout.fillWidth: true }
    }
    ToolTip.visible: n.compact && ma.containsMouse
    ToolTip.text: title
    ToolTip.delay: 400
    FocusRing { visible: n.activeFocus; anchors.margins: 0 }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: n.clicked() }
}
