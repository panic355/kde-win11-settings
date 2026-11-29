import QtQuick
import QtQuick.Window
import QtMultimedia
import org.kde.plasma.plasmoid
import org.kde.taskmanager as TaskManager

// Looping video wallpaper. Pauses while a maximized/fullscreen window covers this
// screen so it doesn't cost GPU time while you work or play.
WallpaperItem {
    id: root

    readonly property string path: {
        const p = root.configuration.VideoPath || ""
        // encode each path segment so names with # ? % or spaces still form a valid URL
        return p.startsWith("/") ? "file://" + p.split("/").map(encodeURIComponent).join("/") : p
    }
    readonly property int pauseMode: root.configuration.PauseMode

    Rectangle { anchors.fill: parent; color: "black" }

    MediaPlayer {
        id: player
        source: root.path
        loops: MediaPlayer.Infinite
        playbackRate: root.configuration.Speed > 0 ? root.configuration.Speed : 1.0
        videoOutput: output
        audioOutput: AudioOutput {
            muted: root.configuration.Muted
            volume: root.configuration.Volume / 100
        }
        onSourceChanged: root.start()
        onErrorOccurred: (error, msg) => console.warn("video wallpaper:", msg)
    }
    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: [VideoOutput.Stretch, VideoOutput.PreserveAspectFit, VideoOutput.PreserveAspectCrop][root.configuration.FillMode] ?? VideoOutput.PreserveAspectCrop
    }

    // ---- pause when covered -------------------------------------------------
    TaskManager.VirtualDesktopInfo { id: desktops }
    TaskManager.ActivityInfo { id: activities }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByVirtualDesktop: true
        virtualDesktop: desktops.currentDesktop
        filterByActivity: true
        activity: activities.currentActivity
        filterByScreen: true
        screenGeometry: Qt.rect(Screen.virtualX, Screen.virtualY, Screen.width, Screen.height)
        filterMinimized: true
        onDataChanged: root.updateCovered()
        onCountChanged: root.updateCovered()
    }
    property bool covered: false
    function updateCovered() {
        let c = false
        if (pauseMode !== 0) {
            for (let i = 0; i < tasks.count; i++) {
                const idx = tasks.index(i, 0)
                const full = tasks.data(idx, TaskManager.AbstractTasksModel.IsFullScreen)
                const max = tasks.data(idx, TaskManager.AbstractTasksModel.IsMaximized)
                if (full || (pauseMode === 1 && max)) { c = true; break }
            }
        }
        covered = c
    }
    onPauseModeChanged: updateCovered()
    onCoveredChanged: covered ? player.pause() : player.play()

    // Always decode a little first, even when covered: otherwise the desktop stays black
    // until the covering window goes away (visible in Overview, or while minimizing).
    function start() {
        player.play()
        if (covered) firstFrame.restart()
    }
    Timer { id: firstFrame; interval: 600; onTriggered: if (root.covered) player.pause() }

    Component.onCompleted: { updateCovered(); start() }
}
