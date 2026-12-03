import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K

// Win11 expander: header row that reveals nested rows.
Rectangle {
    id: exp
    property string icon
    property string iconFallback: ""
    property int descriptionLines: 3
    property string title
    property string description
    property bool expanded: false
    // see SettingCard.requires: on another desktop it stays shut, dimmed, with a note
    property string requires: ""
    readonly property bool available: typeof desk === "undefined" || desk.supports(requires)
    opacity: available && enabled ? 1 : 0.5
    onAvailableChanged: if (!available) expanded = false
    default property alias body: bodyCol.data
    property alias header: headerTrail.data

    Layout.fillWidth: true
    implicitHeight: headerArea.height + (expanded ? bodyCol.implicitHeight + 1 : 0)
    radius: theme.radius
    color: theme.card
    border.color: theme.cardBorder
    clip: true
    Behavior on implicitHeight { NumberAnimation { id: heightAnim; duration: 160; easing.type: Easing.OutCubic } }

    function toggle() { if (available) expanded = !expanded }

    Rectangle {
        id: headerArea
        width: parent.width
        height: Math.max(68, hRow.implicitHeight + 24)
        radius: theme.radius
        color: hma.pressed ? theme.cardPressed : hma.containsMouse ? theme.cardHover : "transparent"
        // while expanded only the top corners are rounded, so the hover fill isn't notched
        Rectangle {
            visible: exp.expanded && parent.color.a > 0
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: theme.radius; color: parent.color
        }
        activeFocusOnTab: true
        Keys.onReturnPressed: exp.toggle()
        Keys.onSpacePressed: exp.toggle()
        Accessible.role: Accessible.Button
        Accessible.name: exp.title + (exp.expanded ? ", expanded" : ", collapsed")
        Accessible.description: exp.description
        Accessible.onPressAction: exp.toggle()
        FocusRing { visible: headerArea.activeFocus; anchors.margins: 2 }
        MouseArea { id: hma; anchors.fill: parent; hoverEnabled: exp.available; onClicked: exp.toggle(); cursorShape: exp.available ? Qt.PointingHandCursor : Qt.ArrowCursor }
        RowLayout {
            id: hRow
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 18 }
            spacing: 16
            // icon, or — if it isn't installed — the fallback drawn in the text colour
            Item {
                visible: exp.icon !== ""
                implicitWidth: 22; implicitHeight: 22
                K.Icon {
                    id: expIcon
                    anchors.fill: parent
                    source: exp.icon
                    fallback: exp.iconFallback ? "" : "unknown"
                    visible: status !== K.Icon.Error || !exp.iconFallback
                    isMask: exp.icon.endsWith("-symbolic"); color: theme.text
                }
                K.Icon {
                    anchors.fill: parent
                    visible: expIcon.status === K.Icon.Error && exp.iconFallback !== ""
                    source: exp.iconFallback; isMask: true; color: theme.text
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; spacing: 1
                Txt { text: exp.title; Layout.fillWidth: true }
                Txt { text: exp.available ? exp.description : "Only on " + desk.label(exp.requires) + " · you're using " + desk.name; visible: text !== ""; secondary: true; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.Wrap; maximumLineCount: exp.descriptionLines; elide: Text.ElideRight }
            }
            RowLayout { id: headerTrail; spacing: 12; enabled: exp.available }
            K.Icon {
                source: "go-down-symbolic"; implicitWidth: 14; implicitHeight: 14; isMask: true; color: theme.textSecondary
                rotation: exp.expanded ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: 160 } }
            }
        }
    }
    Rectangle { y: headerArea.height; width: parent.width; height: 1; color: theme.cardBorder; visible: exp.expanded }
    ColumnLayout {
        id: bodyCol
        y: headerArea.height + 1
        width: parent.width
        spacing: 0
        opacity: exp.expanded ? 1 : 0
        // hidden rows must not be reachable with Tab or by screen readers
        visible: exp.expanded || heightAnim.running
    }
}
