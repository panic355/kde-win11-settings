import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window

// Scrollable page body; content is centered with Win11's max width.
Flickable {
    id: page
    default property alias content: col.data
    property alias spacing: col.spacing
    // a page that only works on one desktop ("kde" / "hyprland"): elsewhere it says so at the
    // top and everything on it is shown dimmed and can't be changed
    property string requires: ""
    readonly property bool requiresMet: typeof desk === "undefined" || desk.supports(requires)
    contentHeight: col.implicitHeight + 40
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar {
        contentItem: Rectangle { implicitWidth: 4; radius: 2; color: theme.textTertiary; opacity: parent.active ? 0.9 : 0.4 }
    }
    // Qt Quick's default wheel scrolling moves only a few pixels per notch. Scroll by
    // KDE's "lines per wheel step" setting (default 3 → 120 px) with a short ease instead.
    readonly property real maxY: Math.max(0, contentHeight - height)
    NumberAnimation { id: wheelAnim; target: page; property: "contentY"; duration: 160; easing.type: Easing.OutCubic }
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: e => {
            if (e.pixelDelta.y !== 0) {          // touchpad: follow the fingers 1:1
                wheelAnim.stop()
                page.contentY = Math.max(0, Math.min(page.maxY, page.contentY - e.pixelDelta.y))
            } else {                             // mouse wheel: fixed step per notch
                const step = e.angleDelta.y / 120 * Qt.styleHints.wheelScrollLines * 40
                const from = wheelAnim.running ? wheelAnim.to : page.contentY
                wheelAnim.stop()
                wheelAnim.to = Math.max(0, Math.min(page.maxY, from - step))
                wheelAnim.start()
            }
            e.accepted = true
        }
    }
    // Tab moves focus between cards; keep the focused one in view
    Connections {
        id: focusWatch
        target: page.Window.window
        property Item last: null
        function onActiveFocusItemChanged() {
            const w = page.Window.window
            const it = w ? w.activeFocusItem : null
            // ignore the window losing/regaining focus (null, then the same item again)
            if (!it || !page.visible || !w.active || it === focusWatch.last) { if (it) focusWatch.last = it; return }
            focusWatch.last = it
            let a = it
            while (a && a !== col) a = a.parent
            if (!a) return
            wheelAnim.stop()
            const y = it.mapToItem(col, 0, 0).y
            if (y < page.contentY + 8) page.contentY = Math.max(0, y - 16)
            else if (y + it.height > page.contentY + page.height - 8) page.contentY = Math.min(page.maxY, y + it.height - page.height + 16)
        }
    }
    // ---- search: reveal one setting ---------------------------------------------------
    // Finds the card titled `title` (inside the expander titled `parent`, if given), opens
    // collapsed expanders around it, scrolls it into view and flashes it, like Win11 does.
    // Cards that come from shell commands appear a moment after the page, so keep looking
    // for a few seconds.
    property string revealTitle: ""
    property string revealParent: ""
    property int revealTries: 0
    function reveal(title, parent) {
        revealTitle = title; revealParent = parent || ""; revealTries = 0
        revealTimer.restart()
    }
    function findCard(item, title, parent, insideParent) {
        for (const c of item.children) {
            const isCard = c.title !== undefined && typeof c.title === "string"
            const nowInside = insideParent || (isCard && c.expanded !== undefined && c.title === parent)
            if (isCard && c.title === title && (!parent || insideParent)) return c
            const hit = findCard(c, title, parent, nowInside)
            if (hit) return hit
        }
        return null
    }
    Timer {
        id: revealTimer
        interval: 150
        onTriggered: {
            let card = page.findCard(col, page.revealTitle, page.revealParent, false)
                    || (page.revealParent ? page.findCard(col, page.revealTitle, "", false) : null)
            if (!card) { if (++page.revealTries < 20) restart(); return }
            // open any collapsed expanders around it
            let opened = false
            for (let a = card.parent; a && a !== col; a = a.parent)
                if (a.expanded === false) { a.expanded = true; opened = true }
            revealScroll.card = card
            revealScroll.interval = opened ? 230 : 0     // let the expand animation finish
            revealScroll.restart()
        }
    }
    Timer {
        id: revealScroll
        property Item card: null
        onTriggered: {
            if (!card || !card.visible) return         // hidden by a page condition: just show the page
            wheelAnim.stop()
            const y = card.mapToItem(col, 0, 0).y + col.y
            page.contentY = Math.max(0, Math.min(page.maxY, y - page.height * 0.25))
            const p = card.mapToItem(page.contentItem, 0, 0)
            flash.x = p.x - 3; flash.y = p.y - 3
            flash.width = card.width + 6; flash.height = card.height + 6
            flashAnim.restart()
        }
    }
    Rectangle {
        id: flash
        z: 50
        opacity: 0
        radius: theme.radius + 3
        color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.12)
        border.width: 2; border.color: theme.accent
        SequentialAnimation {
            id: flashAnim
            NumberAnimation { target: flash; property: "opacity"; to: 1; duration: 160 }
            PauseAnimation { duration: 260 }
            NumberAnimation { target: flash; property: "opacity"; to: 0.35; duration: 220 }
            NumberAnimation { target: flash; property: "opacity"; to: 1; duration: 220 }
            PauseAnimation { duration: 900 }
            NumberAnimation { target: flash; property: "opacity"; to: 0; duration: 500 }
        }
    }

    ColumnLayout {
        id: col
        // the content column is centred once the window is wider than its max width
        // ≥ 4 px inset so the keyboard focus ring isn't clipped at the left edge
        x: Math.max(4, (page.width - 40 - width) / 2)
        width: Math.min(page.width - 40, 1000)
        spacing: 4
        enabled: page.requiresMet
        InfoBar {
            visible: !page.requiresMet
            Layout.bottomMargin: 8
            title: "These are " + (typeof desk === "undefined" ? "" : desk.label(page.requires)) + " settings"
            message: "You're using " + (typeof desk === "undefined" ? "" : desk.name) + ", so they're shown for reference but can't be changed here."
        }
    }
}
