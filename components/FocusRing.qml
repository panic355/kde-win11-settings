import QtQuick

// Win11-style keyboard focus indicator: a 2px outline just outside the parent.
// Show it with `visible: <control>.activeFocus` (custom items) or `.visualFocus` (Qt controls).
Rectangle {
    anchors.fill: parent
    anchors.margins: -3
    radius: (parent && parent.radius !== undefined ? parent.radius : 4) + 3
    color: "transparent"
    border.width: 2
    border.color: theme.text
    z: 10
}
