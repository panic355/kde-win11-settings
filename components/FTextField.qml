import QtQuick
import QtQuick.Controls.Basic

TextField {
    id: f
    implicitHeight: 32
    font.pixelSize: 14
    color: theme.text
    placeholderTextColor: theme.textTertiary
    selectionColor: theme.accent
    selectedTextColor: theme.accentText
    leftPadding: 11
    background: Rectangle {
        radius: theme.controlRadius
        color: f.activeFocus ? (theme.dark ? "#1f1f1f" : "#ffffff") : (f.hovered ? theme.controlHover : theme.control)
        border.color: theme.controlBorder
        Rectangle {
            anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 2
            height: f.activeFocus ? 2 : 1
            color: f.activeFocus ? theme.accent : theme.controlBorderBottom
        }
    }
}
