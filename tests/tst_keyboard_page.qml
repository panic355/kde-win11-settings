import QtQuick
import QtTest
import ".."
import "../components"
import "../pages"

// Keyboard page: adding, moving and removing layouts sends the right changes to input.py,
// keeps the user's other xkb options, and handles the switch key.
Item {
    id: root; width: 800; height: 600
    Theme { id: theme }
    QtObject {
        id: desk
        property string kind: "hyprland"
        readonly property bool isHyprland: kind === "hyprland"
        readonly property bool isKde: kind === "kde"
        readonly property string name: "Hyprland"
        property var hypr: ({})
        function supports(r) { return true }
        function label(r) { return r }
        function refreshHypr() {}
    }
    QtObject { id: app; function go(r) {} }
    QtObject {
        id: sh
        property var sets: []
        property var kb: ({ layouts: ["dk", "us"], variants: ["nodeadkeys", ""], options: "caps:escape,grp:alt_shift_toggle",
                            current: 0, repeatDelay: 600, repeatRate: 25, numlock: "off" })
        function q(s) { return "'" + s + "'" }
        function kcm(m) {}
        function run(cmd, cb) {
            if (cmd.endsWith(" catalog"))
                cb(JSON.stringify({ layouts: [{ id: "dk", name: "Danish", variants: [{ id: "nodeadkeys", name: "Danish (no dead keys)" }] },
                                              { id: "us", name: "English (US)", variants: [] }, { id: "de", name: "German", variants: [] }],
                                    switches: [] }), 0, "")
            else if (cmd.endsWith(" get"))
                cb(JSON.stringify({ keyboard: kb }), 0, "")
            else if (cmd.indexOf(" set '") >= 0) {
                const j = JSON.parse(cmd.slice(cmd.indexOf(" set '") + 6, -1)).keyboard
                sets = sets.concat([j])
                cb("", 0, "")
            } else cb("", 0, "")
        }
    }
    KeyboardPage { id: page; anchors.fill: parent }

    TestCase {
        name: "KeyboardPage"; when: windowShown
        function init() { sh.sets = [] }
        function last() { return sh.sets[sh.sets.length - 1] }
        function test_loaded() {
            tryCompare(page, "layouts", ["dk", "us"])
            compare(page.switchOption, "grp:alt_shift_toggle")
            compare(page.otherOptions, ["caps:escape"])
            compare(page.layoutName("dk", "nodeadkeys"), "Danish (no dead keys)")
            compare(page.layoutName("xx", ""), "xx")
        }
        function test_add_keeps_options() {
            page.add("de", "")
            compare(last().layouts, ["dk", "us", "de"])
            compare(last().variants, ["nodeadkeys", "", ""])
            compare(last().options, "caps:escape,grp:alt_shift_toggle")
        }
        function test_add_duplicate_is_ignored() {
            page.add("us", "")
            compare(sh.sets.length, 0)
        }
        function test_move_up_moves_variant_too() {
            page.move(1, -1)
            compare(last().layouts, ["us", "dk"])
            compare(last().variants, ["", "nodeadkeys"])
        }
        function test_remove_to_one_drops_switch_key() {
            page.remove(0)
            compare(last().layouts, ["us"])
            compare(last().options, "caps:escape")
        }
        function test_switch_key_change() {
            page.set({ options: page.options("grp:win_space_toggle") })
            compare(last().options, "caps:escape,grp:win_space_toggle")
            page.set({ options: page.options("") })
            compare(last().options, "caps:escape")
        }
        function test_second_layout_gets_alt_shift() {
            const keep = sh.kb
            sh.kb = { layouts: ["dk"], variants: [""], options: "", current: 0, repeatDelay: 600, repeatRate: 25, numlock: "off" }
            page.load()
            tryCompare(page, "layouts", ["dk"])
            page.add("us", "")
            compare(last().options, "grp:alt_shift_toggle")
            sh.kb = keep
            page.load()
        }
    }
}
