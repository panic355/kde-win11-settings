import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5

// Plasma's own wallpaper dialog: the video and its options are chosen in the Settings app.
ColumnLayout {
    id: root
    // Plasma assigns these on wallpaper config pages; declared so it doesn't warn.
    property var configDialog
    property var wallpaperConfiguration
    property var parentLayout
    property string cfg_VideoPath

    spacing: Kirigami.Units.largeSpacing

    P5.DataSource {
        id: exec
        engine: "executable"
        onNewData: source => disconnectSource(source)
    }

    Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: root.cfg_VideoPath ? "Playing: " + root.cfg_VideoPath.split("/").pop() : "No video chosen yet."
        font.bold: true
    }
    Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: "Choose the video, how it fits, sound, speed and when it pauses in Settings (Fluent) → Personalization → Background → Video."
    }
    Button {
        text: "Open Background settings"
        icon.name: "preferences-desktop-wallpaper"
        onClicked: exec.connectSource("setsid -f sh -c 'kde-win11-settings --page=background:video || \"$HOME/.local/share/kde-win11-settings/kde-win11-settings\" --page=background:video || gtk-launch org.qt-project.kde-win11-settings' >/dev/null 2>&1")
    }
    Item { Layout.fillHeight: true }
}
