import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as K

// The status card at the top of a page (Win11's "device / Windows Update / Bluetooth" header):
// icon, title, subtitle, and trailing controls (buttons) on the right. Grows with its text.
Rectangle {
    id: hero
    property string icon
    property bool iconMask: icon.endsWith("-symbolic")
    property string title
    property string subtitle
    property bool busy: false          // spins the icon (e.g. while checking)
    default property alias trailing: trail.data

    Layout.fillWidth: true
    Layout.bottomMargin: 8
    implicitHeight: Math.max(84, row.implicitHeight + 40)
    radius: theme.radius; color: theme.card; border.color: theme.cardBorder
    // straighten the icon again when it stops spinning
    onBusyChanged: if (!busy) heroIcon.rotation = 0
    Accessible.role: Accessible.Grouping
    Accessible.name: title
    Accessible.description: subtitle

    RowLayout {
        id: row
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 20 }
        spacing: 18
        K.Icon {
            id: heroIcon
            visible: hero.icon !== ""
            source: hero.icon; isMask: hero.iconMask; color: theme.accent
            implicitWidth: 44; implicitHeight: 44
            RotationAnimation on rotation { running: hero.busy; from: 0; to: 360; duration: 1200; loops: Animation.Infinite }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Txt { text: hero.title; font.pixelSize: 20; font.weight: Font.DemiBold; Layout.fillWidth: true; wrapMode: Text.Wrap; maximumLineCount: 2 }
            Txt { text: hero.subtitle; visible: text !== ""; secondary: true; Layout.fillWidth: true; wrapMode: Text.Wrap; maximumLineCount: 3 }
        }
        RowLayout { id: trail; spacing: 8 }
    }
}
