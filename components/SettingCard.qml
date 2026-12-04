import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K

// A Windows 11 settings row: icon, title, description, trailing control, optional chevron.
Rectangle {
    id: card
    property string icon
    property string title
    property string description
    property bool clickable: false
    property bool chevron: clickable
    property bool external: false     // shows an "open externally" glyph instead of chevron
    property bool indent: false        // nested row inside an expander
    property bool iconMask: true       // false for full-color app icons
    property int iconSize: 22
    property string iconFallback: ""
    property int descriptionLines: 3
    // the desktop this setting works on ("kde" / "hyprland"); elsewhere it's shown dimmed and
    // can't be changed, with a note saying where it works
    property string requires: ""
    readonly property bool available: typeof desk === "undefined" || desk.supports(requires)
    readonly property string unavailableNote: available ? "" : "Only on " + desk.label(requires) + " · you're using " + desk.name
    opacity: available && enabled ? 1 : 0.5
    signal clicked()
    default property alias trailing: trail.data

    // keyboard + screen readers: clickable cards behave like buttons
    activeFocusOnTab: clickable && available
    Keys.onReturnPressed: if (clickable && available) card.clicked()
    Keys.onSpacePressed: if (clickable && available) card.clicked()
    Accessible.role: clickable ? Accessible.Button : Accessible.Grouping
    Accessible.name: title
    Accessible.description: available ? description : unavailableNote
    Accessible.onPressAction: if (clickable) card.clicked()

    Layout.fillWidth: true
    implicitHeight: Math.max(indent ? 52 : 68, row.implicitHeight + 24)
    radius: indent ? 0 : theme.radius
    color: indent ? "transparent"
         : ma.pressed ? theme.cardPressed
         : (ma.containsMouse && clickable ? theme.cardHover : theme.card)
    border.color: indent ? "transparent" : theme.cardBorder
    Behavior on color { ColorAnimation { duration: 80 } }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        enabled: card.clickable && card.available
        cursorShape: card.clickable && card.available ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: card.clicked()
    }

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: card.indent ? 58 : 18
        anchors.rightMargin: 18
        spacing: 16

        // The icon itself, or — when it isn't installed — the fallback drawn as a mask in the
        // text colour (Kirigami doesn't recolour fallbacks, so they'd be white-on-white in light mode)
        Item {
            visible: card.icon !== ""
            implicitWidth: card.iconSize; implicitHeight: card.iconSize
            K.Icon {
                id: mainIcon
                anchors.fill: parent
                source: card.icon
                fallback: card.iconFallback ? "" : "unknown"   // no placeholder: we draw the fallback ourselves
                // (`valid` is true even for missing icons; status tells the truth)
                visible: status !== K.Icon.Error || !card.iconFallback
                isMask: card.iconMask && card.icon.endsWith("-symbolic")
                color: theme.text
            }
            K.Icon {
                anchors.fill: parent
                visible: mainIcon.status === K.Icon.Error && card.iconFallback !== ""
                source: card.iconFallback
                isMask: true
                color: theme.text
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Txt { text: card.title; Layout.fillWidth: true; Layout.minimumWidth: Math.min(implicitWidth, 120); visible: text !== ""; wrapMode: Text.Wrap }
            Txt {
                text: card.available ? card.description : card.unavailableNote
                visible: text !== ""
                secondary: true
                font.pixelSize: 12
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                maximumLineCount: card.descriptionLines
            }
        }
        RowLayout {
            id: trail; spacing: 12; enabled: card.available
            Layout.maximumWidth: Math.max(0, row.width - 200)     // the title always keeps some room
        }
        K.Icon {
            visible: card.chevron || card.external
            source: card.external ? "window-new-symbolic" : "go-next-symbolic"
            implicitWidth: 14; implicitHeight: 14
            isMask: true
            color: theme.textSecondary
        }
    }
    FocusRing { visible: card.activeFocus && card.clickable; anchors.margins: card.indent ? 2 : -3 }
    // controls without their own screen-reader name (combos, sliders, fields) take the card's title
    function nameControls() {
        for (let i = 0; i < trail.children.length; i++) {
            const c = trail.children[i]
            if (c.Accessible && !c.Accessible.name && card.title) c.Accessible.name = card.title
        }
    }
    Component.onCompleted: nameControls()
}
