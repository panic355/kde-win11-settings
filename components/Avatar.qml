import QtQuick
import org.kde.kirigami as K

// Round profile picture, or the first letter of the name on an accent-tinted circle.
// (Kirigami's Avatar draws a tiny initial and logs a warning on every page.)
Item {
    id: av
    property string name
    property string source
    property int size: 64
    implicitWidth: size; implicitHeight: size
    Accessible.role: Accessible.Graphic
    Accessible.name: name

    Rectangle {
        anchors.fill: parent; radius: width / 2
        visible: img.status !== Image.Ready
        color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.22)
        border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.55)
        Txt {
            anchors.centerIn: parent
            text: (av.name || "?").charAt(0).toUpperCase()
            font.pixelSize: Math.round(av.size * 0.42); font.weight: Font.DemiBold
            color: theme.text
        }
    }
    K.ShadowedImage {
        id: img
        anchors.fill: parent
        radius: width / 2
        source: av.source
        visible: status === Image.Ready
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: av.size * 2; sourceSize.height: av.size * 2
    }
}
