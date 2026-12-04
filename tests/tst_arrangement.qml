import QtQuick
import QtTest
import ".."
import "../components"
import "../pages"

// Display arrangement: dropped monitors snap to an edge of another, line up when close,
// never overlap, and the layout is shifted to start at 0,0.
Item {
    id: root; width: 900; height: 700
    Theme { id: theme }
    QtObject { id: desk; property string kind: ""; readonly property bool isHyprland: false; readonly property bool isKde: false
               property var hypr: ({}); function supports(r) { return true } function label(r) { return r } function refreshHypr(cb) {} }
    QtObject { id: app; function go(r) {} }
    QtObject { id: installer; property var state: ({}); function install(t, cb) {} }
    QtObject { id: sh; function q(s) { return "'" + s + "'" } function run(c, cb) {} function readConfig(f, g, k, d, cb) {} function kcm(m) {} }
    DisplayPage { id: page; anchors.fill: parent }

    TestCase {
        name: "Arrangement"; when: windowShown
        readonly property var two: [{ name: "A", x: 0, y: 0, w: 3440, h: 1440 }, { name: "B", x: 3440, y: 0, w: 1920, h: 1080 }]
        function test_drop_left_of_other() {
            // drag B to the far left, roughly level with A's top
            const r = page.snap(two, 1, -2000, 40)
            compare(r[1].x, 0); compare(r[1].y, 0)          // B now at the left, top-aligned (snapped from 40)
            compare(r[0].x, 1920); compare(r[0].y, 0)       // A shifted right; layout starts at 0,0
        }
        function test_drop_below() {
            const r = page.snap(two, 1, 700, 1500)
            compare(r[1].y - r[0].y, 1440)                  // touching A's bottom edge
            verify(!page.overlaps(r[0], r[1]))
        }
        function test_bottom_aligned_when_close() {
            const r = page.snap(two, 1, 3440, 330)          // 330 + 1080 = 1410, close to A's bottom (1440)
            compare(r[1].y + r[1].h, r[0].y + r[0].h)
        }
        function test_never_overlaps_or_floats() {
            for (const [x, y] of [[100, 100], [5000, 5000], [-5000, -300], [1700, 700]]) {
                const r = page.snap(two, 1, x, y)
                verify(!page.overlaps(r[0], r[1]), "no overlap for " + x + "," + y)
                const touch = r[1].x === r[0].x + r[0].w || r[1].x + r[1].w === r[0].x || r[1].y === r[0].y + r[0].h || r[1].y + r[1].h === r[0].y
                verify(touch, "touches an edge for " + x + "," + y)
                compare(Math.min(r[0].x, r[1].x), 0); compare(Math.min(r[0].y, r[1].y), 0)
            }
        }
        function test_three_monitors() {
            const three = two.concat([{ name: "C", x: 5360, y: 0, w: 1080, h: 1920 }])
            const r = page.snap(three, 2, -1500, 0)          // C to the far left
            verify(!page.overlaps(r[2], r[0]) && !page.overlaps(r[2], r[1]))
            compare(r[2].x, 0)
        }
        function test_keeps_all_displays_connected() {
            // A|B|C in a row; dragging B below A must not strand C
            const row = [{ name: "A", x: 0, y: 0, w: 1920, h: 1080 }, { name: "B", x: 1920, y: 0, w: 1920, h: 1080 }, { name: "C", x: 3840, y: 0, w: 1920, h: 1080 }]
            const r = page.snap(row, 1, 0, 1080)
            verify(page.connected(r), "all displays still reachable")
        }
        function test_flipped_portrait_size() {
            const o = { modes: [{ id: "m", size: { width: 1920, height: 1080 } }], currentModeId: "m", scale: 1, rotation: 32 }
            compare(page.logicalOf(o).w, 1080)
        }
        function test_logical_size() {
            const o = { modes: [{ id: "m", size: { width: 2560, height: 1440 } }], currentModeId: "m", scale: 1.25, rotation: 2 }
            const s = page.logicalOf(o)
            compare(s.w, 1152); compare(s.h, 2048)          // 1440/1.25 wide, 2560/1.25 tall: portrait
        }
    }
}
