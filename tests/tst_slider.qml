import QtQuick
import QtTest
import "../components"

// FSlider must not flood the system with commands while dragging.
Item {
    id: root; width: 400; height: 100
    QtObject { id: theme; property color accent: "blue"; property color textTertiary: "gray"; property color control: "white"; property color controlBorder: "gray"; property color popup: "white"; property color text: "black"; property color textSecondary: "gray" }
    property var sent: []
    FSlider { id: sl; width: 300; y: 40; onThrottledMoved: v => root.sent = root.sent.concat([v]) }
    TestCase {
        name: "SliderThrottle"; when: windowShown
        function test_drag_sends_few_and_final_value() {
            mousePress(sl, 10, 10)
            for (let x = 10; x <= 290; x += 4) mouseMove(sl, x, 10)
            mouseRelease(sl, 290, 10)
            verify(root.sent.length >= 1 && root.sent.length <= 6, "sent " + root.sent.length + " commands for ~70 moves")
            compare(Math.round(root.sent[root.sent.length - 1]), Math.round(sl.value))
        }
        function test_tooltip_decimals() { sl.stepSize = 0.05; compare(sl.decimals, 2); sl.stepSize = 1; compare(sl.decimals, 0) }
    }
}
