import QtQuick
import QtQuick.Layouts

// Win11 toggle switch with On/Off label on the left.
//
// The page owns the state: bind `checked` to it and update it in `onToggled`. The switch
// never overwrites `checked` itself (that would break the page's binding, so a failed action
// could leave it showing the wrong state). For instant feedback it shows the requested state
// for a moment, then falls back to `checked` if the page didn't confirm the change.
RowLayout {
    id: tg
    property bool checked: false
    property bool showLabel: true
    property string textOn: "On"
    property string textOff: "Off"
    property string accessibleName: ""
    signal toggled(bool checked)
    spacing: 12
    opacity: enabled ? 1 : 0.4

    property var pending: undefined        // requested state, until `checked` catches up
    readonly property bool shown: pending !== undefined ? pending : checked
    onCheckedChanged: pending = undefined
    Timer { id: settle; interval: 3000; onTriggered: tg.pending = undefined }

    function flip() {
        if (!enabled) return
        pending = !shown
        settle.restart()
        toggled(pending)
    }

    activeFocusOnTab: true
    Keys.onSpacePressed: flip()
    Keys.onReturnPressed: flip()
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: shown
    Accessible.name: accessibleName || (shown ? textOn : textOff)
    Accessible.onToggleAction: flip()

    Txt { visible: tg.showLabel; text: tg.shown ? tg.textOn : tg.textOff }
    Rectangle {
        id: track
        implicitWidth: 40; implicitHeight: 20
        radius: 10
        color: tg.shown ? (ma.containsMouse ? theme.accentHover : theme.accent)
                        : (ma.containsMouse ? theme.controlHover : "transparent")
        border.width: tg.shown ? 0 : 1
        border.color: theme.textSecondary
        Rectangle {
            id: knob
            readonly property int size: ma.pressed ? 14 : (ma.containsMouse ? 14 : 12)
            width: ma.pressed ? 17 : size; height: size; radius: height / 2
            anchors.verticalCenter: parent.verticalCenter
            x: tg.shown ? parent.width - width - 4 : 4
            color: tg.shown ? theme.accentText : theme.textSecondary
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 100 } }
        }
        FocusRing { visible: tg.activeFocus; radius: 13 }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tg.flip()
        }
    }
}
