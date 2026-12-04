import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property date now: new Date()
    property string tz: ""
    property bool ntp: false
    property var zones: []
    readonly property var shownZones: {
        const q = tzFilter.text.trim().toLowerCase().replace(/ /g, "_")
        return q ? zones.filter(z => z.toLowerCase().includes(q)) : zones
    }
    property string locale: ""
    Timer { interval: 1000; running: true; repeat: true; onTriggered: p.now = new Date() }
    function load() {
        sh.run("timedatectl show -p Timezone -p NTP", o => { tz = (o.match(/Timezone=(.*)/) || [])[1] || ""; ntp = /NTP=yes/.test(o) })
        sh.run("timedatectl list-timezones", o => zones = o.trim().split("\n"))
        sh.run("echo ${LANG:-C}", o => locale = o.trim())
    }
    Component.onCompleted: load()

    // big clock like Win11's Date & time header
    ColumnLayout {
        Layout.bottomMargin: 16; spacing: 0
        // both in the region format's language (Qt.formatDate with a format string mixes
        // English day names into a Danish pattern)
        Txt { text: p.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat); font.pixelSize: 40; font.weight: Font.DemiBold }
        Txt { text: p.now.toLocaleDateString(Qt.locale(), Locale.LongFormat); secondary: true }
    }

    SectionLabel { text: "Date & time"; Layout.topMargin: 0 }
    SettingCard {
        icon: "chronometer-symbolic"; title: "Set time automatically"
        description: "Synchronize with an internet time server (NTP)"
        Toggle { accessibleName: "Set time automatically"; checked: p.ntp; onToggled: c => { p.ntp = c; sh.run("timedatectl set-ntp " + c, () => p.load()) } }
    }
    SettingCard {
        icon: "globe-symbolic"; title: "Time zone"
        description: p.tz
        FTextField {
            id: tzFilter
            implicitWidth: 180
            Layout.fillWidth: true; Layout.minimumWidth: 90; Layout.maximumWidth: 180     // shrink in a narrow window
            placeholderText: "Search time zones"
            Accessible.name: "Search time zones"
            // Enter picks the only match
            onAccepted: if (p.shownZones.length === 1) tzCombo.pick(p.shownZones[0]); else tzCombo.popup.open()
        }
        FCombo {
            id: tzCombo
            implicitWidth: 280
            Layout.fillWidth: true; Layout.minimumWidth: 140; Layout.maximumWidth: 280
            model: p.shownZones
            currentIndex: p.shownZones.indexOf(p.tz)
            displayText: currentIndex >= 0 ? currentText : (tzFilter.text ? p.shownZones.length + " matches" : p.tz)
            function pick(z) { p.tz = z; sh.run("timedatectl set-timezone " + sh.q(z), () => p.load()) }
            onActivated: i => pick(p.shownZones[i])
        }
    }
    SettingCard { icon: "view-calendar-symbolic"; title: "Set the date and time manually"; external: true; clickable: true; onClicked: sh.kcm("kcm_clock") }

    SectionLabel { text: "Language & region" }
    SettingCard { requires: "kde"; icon: "preferences-desktop-locale-symbolic"; title: "Region & formats"; description: "Language " + p.locale + " · numbers, currency, dates, measurement"; external: true; clickable: true; onClicked: sh.kcm("kcm_regionandlang") }
    SettingCard { icon: "input-keyboard-symbolic"; title: "Typing & keyboard layouts"; description: "Layouts, switching shortcut, repeat delay"; clickable: true; onClicked: app.go("keyboard") }
    SettingCard { requires: "kde"; icon: "tools-check-spelling-symbolic"; title: "Spell checking"; external: true; clickable: true; onClicked: sh.kcm("kcm_spellchecking") }
}
