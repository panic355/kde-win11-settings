import QtQuick
import QtQuick.Window
import org.kde.layershell 1.0 as LayerShell

// Windows' "Identify": a big number in the bottom-left corner of each screen for a few seconds.
// A layer-shell overlay, so the compositor (KWin, Hyprland…) neither tiles nor focuses it.
Item {
    id: root
    // [{ screen: "DP-1", label: "1" }]
    property var marks: []
    function show(m) { marks = m; hide.restart() }
    Timer { id: hide; interval: 3000; onTriggered: root.marks = [] }
    Instantiator {
        model: root.marks
        delegate: Window {
            id: w
            required property var modelData
            readonly property var target: Qt.application.screens.find(s => s.name === modelData.screen) || null
            screen: target
            // Qt (6.x, Wayland) picks a new window's screen from its position, not from `screen`
            // alone, and layer-shell-qt uses that screen's output: put it inside the target screen
            transientParent: null
            x: target ? target.virtualX + 20 : 0
            y: target ? target.virtualY + 20 : 0
            LayerShell.Window.scope: "kde-win11-settings-identify"
            LayerShell.Window.layer: LayerShell.Window.LayerOverlay
            LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft
            LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
            LayerShell.Window.exclusionZone: -1
            LayerShell.Window.wantsToBeOnActiveScreen: false
            width: 200; height: 220
            color: "transparent"
            // shown only once the screen is set: a layer surface is tied to its output when created
            Component.onCompleted: visible = true
            Rectangle {
                anchors.fill: parent; anchors.margins: 24
                radius: 10
                color: Qt.rgba(0.1, 0.1, 0.1, 0.85)
                border.color: Qt.rgba(1, 1, 1, 0.25)
                Text { anchors.centerIn: parent; text: modelData.label; color: "white"; font.pixelSize: 120; font.weight: Font.DemiBold }
            }
        }
    }
}
