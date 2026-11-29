import QtQuick
import QtTest
import "../components"

// Sound page pattern: a volume above 100 % must show as-is (range grows with it), and the
// range must not change while the slider is being dragged.
Item {
    id: root; width: 400; height: 100
    QtObject { id: theme; property color accent: "blue"; property color textTertiary: "gray"; property color control: "white"; property color controlBorder: "gray"; property color popup: "white"; property color text: "black"; property color textSecondary: "gray" }
    property real outVol: 50
    FSlider {
        id: vs; width: 300
        // reads `to` too, so it is re-applied after the range grows (otherwise 130 is clamped to 100)
        value: to > 0 ? root.outVol : 0
        property real frozenTo: 100
        to: pressed ? frozenTo : Math.max(100, Math.round(root.outVol))
        onPressedChanged: if (pressed) frozenTo = to
    }
    TestCase {
        name: "VolumeRange"; when: windowShown
        function test_boost_is_shown() {
            root.outVol = 130; compare(vs.to, 130); compare(vs.value, 130)
            root.outVol = 150; compare(vs.to, 150); compare(vs.value, 150)
            root.outVol = 40;  compare(vs.to, 100); compare(vs.value, 40)
        }
        function test_range_frozen_while_dragging() {
            root.outVol = 130
            mousePress(vs, vs.width * 0.9, 10)
            compare(vs.to, 130)
            root.outVol = 90                 // e.g. the drag lowered it
            compare(vs.to, 130, "range stays put mid-drag")
            mouseRelease(vs, vs.width * 0.9, 10)
        }
    }
}
