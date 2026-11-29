import QtQuick
import QtQuick.Controls.Basic

Slider {
    id: s
    implicitWidth: 200
    from: 0; to: 100; stepSize: 1
    // Like `moved`, but at most every 80 ms while dragging, plus once on release, so pages
    // that run a command per change don't start dozens of processes per second.
    signal throttledMoved(real value)
    property real _pending: NaN
    onMoved: { _pending = value; if (!throttle.running) { throttledMoved(value); _pending = NaN; throttle.start() } }
    onPressedChanged: if (!pressed && !isNaN(_pending)) { throttle.stop(); throttledMoved(_pending); _pending = NaN }
    Timer { id: throttle; interval: 80; onTriggered: if (!isNaN(s._pending)) { s.throttledMoved(s._pending); s._pending = NaN; restart() } }
    readonly property int decimals: stepSize > 0 && stepSize < 1 ? 2 : 0
    background: Rectangle {
        x: s.leftPadding; y: s.topPadding + s.availableHeight / 2 - height / 2
        width: s.availableWidth; height: 4; radius: 2
        color: theme.textTertiary
        Rectangle { width: s.visualPosition * parent.width; height: parent.height; radius: 2; color: theme.accent }
    }
    handle: Rectangle {
        x: s.leftPadding + s.visualPosition * (s.availableWidth - width)
        y: s.topPadding + s.availableHeight / 2 - height / 2
        width: 20; height: 20; radius: 10
        color: theme.control
        border.color: theme.controlBorder
        FocusRing { visible: s.visualFocus }
        Rectangle {
            anchors.centerIn: parent
            readonly property int sz: s.pressed ? 10 : (s.hovered ? 14 : 12)
            width: sz; height: sz; radius: sz / 2
            color: theme.accent
            Behavior on width { NumberAnimation { duration: 100 } }
            Behavior on height { NumberAnimation { duration: 100 } }
        }
    }
    ToolTip {
        parent: s.handle
        visible: s.pressed
        text: s.value.toFixed(s.decimals)
        y: -height - 8
        background: Rectangle { color: theme.popup; radius: 4; border.color: theme.controlBorder }
        contentItem: Txt { text: s.value.toFixed(s.decimals) }
    }
}
