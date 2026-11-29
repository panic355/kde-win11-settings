import QtQuick
import QtTest
import ".."
import "../components"

// Search → reveal: finds a setting (also inside a collapsed expander), opens the expander,
// scrolls it into view and flashes it.
Item {
    id: root; width: 600; height: 300
    Theme { id: theme }
    Page {
        id: page; anchors.fill: parent
        SettingCard { title: "First" }
        Repeater { model: 8; SettingCard { title: "Filler " + index } }
        ExpanderCard {
            id: group; title: "Group"; expanded: false
            SettingCard { indent: true; title: "Nested" }
        }
        SettingCard { title: "Last" }
    }
    TestCase {
        name: "SearchReveal"; when: windowShown
        function test_reveal_top_level() {
            page.contentY = 0
            page.reveal("Last", "")
            tryVerify(() => page.contentY > 0, 2000, "scrolled to the card")
        }
        function test_reveal_inside_collapsed_expander() {
            page.contentY = 0
            group.expanded = false
            page.reveal("Nested", "Group")
            tryVerify(() => group.expanded, 2000, "expander opened")
            tryVerify(() => page.contentY > 0, 2000, "scrolled to the nested card")
        }
        function test_missing_title_is_harmless() {
            page.reveal("Does not exist", "")
            wait(400)
            verify(true)
        }
    }
}
