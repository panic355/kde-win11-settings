import QtQuick
Text {
    property bool secondary: false
    color: secondary ? theme.textSecondary : theme.text
    font.pixelSize: 14
    wrapMode: Text.NoWrap
    elide: Text.ElideRight
    textFormat: Text.PlainText
}
