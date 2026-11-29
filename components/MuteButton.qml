import QtQuick
import QtQuick.Controls.Basic
import org.kde.kirigami as K

// Win11's mute button left of a volume slider (Sound page, Volume mixer).
Rectangle {
    id: mb
    property bool muted: false
    property string mutedIcon
    property string unmutedIcon
    property string name
    signal toggled()
    implicitWidth: 32; implicitHeight: 32; radius: theme.controlRadius
    color: mma.pressed ? theme.cardPressed : mma.containsMouse ? theme.controlHover : "transparent"
    activeFocusOnTab: true
    Keys.onSpacePressed: toggled()
    Keys.onReturnPressed: toggled()
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: muted
    Accessible.name: name
    Accessible.onToggleAction: toggled()
    K.Icon { anchors.centerIn: parent; implicitWidth: 18; implicitHeight: 18; source: mb.muted ? mb.mutedIcon : mb.unmutedIcon; isMask: true; color: mb.muted ? theme.danger : theme.text }
    MouseArea { id: mma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mb.toggled() }
    FocusRing { visible: mb.activeFocus }
    ToolTip {
        visible: mma.containsMouse; delay: 600; text: mb.muted ? "Unmute" : "Mute"
        background: Rectangle { color: theme.popup; radius: 4; border.color: theme.controlBorder }
        contentItem: Txt { text: mb.muted ? "Unmute" : "Mute" }
    }
}
