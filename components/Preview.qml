import QtQuick

// Thumbnail that animates GIFs (Wallpaper Engine previews) but loads everything else as a
// normal, downscaled Image. AnimatedImage can't read some large PNGs and never downscales,
// so it isn't used for still images.
Item {
    id: pv
    property string path            // local file path
    property bool playing: true     // for GIFs
    property int decodeWidth: 400
    readonly property bool isGif: path.toLowerCase().endsWith(".gif")
    readonly property int status: isGif ? anim.status : still.status

    Image {
        id: still
        anchors.fill: parent
        visible: !pv.isGif
        source: !pv.isGif && pv.path ? sh.url(pv.path) : ""
        sourceSize.width: pv.decodeWidth
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    AnimatedImage {
        id: anim
        anchors.fill: parent
        visible: pv.isGif
        source: pv.isGif && pv.path ? sh.url(pv.path) : ""
        playing: pv.isGif && pv.playing
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
}
