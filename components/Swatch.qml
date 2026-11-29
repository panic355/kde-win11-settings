import QtQuick
import org.kde.kirigami as K

Rectangle {
    id: sw
    property color swatch
    property bool selected: false
    signal clicked()
    width: 40; height: 40; radius: 4
    color: swatch
    border.width: selected ? 2 : (ma.containsMouse ? 1 : 0)
    border.color: theme.text

    activeFocusOnTab: true
    Keys.onReturnPressed: sw.clicked()
    Keys.onSpacePressed: sw.clicked()
    Accessible.role: Accessible.RadioButton
    Accessible.name: "Accent color " + swatch
    Accessible.checked: selected
    Accessible.onPressAction: sw.clicked()

    K.Icon {
        visible: sw.selected
        anchors.centerIn: parent
        width: 16; height: 16
        // readable on light and dark swatches
        source: "checkmark-symbolic"; isMask: true
        color: (0.299 * sw.swatch.r + 0.587 * sw.swatch.g + 0.114 * sw.swatch.b) > 0.6 ? "black" : "white"
    }
    FocusRing { visible: sw.activeFocus }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sw.clicked() }
}
