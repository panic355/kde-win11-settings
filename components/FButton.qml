import QtQuick
import QtQuick.Controls.Basic

Button {
    id: b
    property bool accent: false
    implicitHeight: 32
    leftPadding: 16; rightPadding: 16
    font.pixelSize: 14
    contentItem: Txt {
        text: b.text
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: b.accent ? theme.accentText : theme.text
        opacity: b.enabled ? 1 : 0.5
    }
    background: Rectangle {
        radius: theme.controlRadius
        color: b.accent ? (b.down ? Qt.darker(theme.accent, 1.15) : b.hovered ? theme.accentHover : theme.accent)
                        : (b.down ? theme.cardPressed : b.hovered ? theme.controlHover : theme.control)
        border.color: b.accent ? "transparent" : theme.controlBorder
        opacity: b.enabled ? 1 : 0.6
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    Accessible.name: text
    FocusRing { visible: b.visualFocus }
}
