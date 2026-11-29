import QtQuick

// Windows 11 "Fluent" palette, light + dark.
QtObject {
    id: t
    property bool dark: Qt.styleHints.colorScheme === Qt.ColorScheme.Dark
    property color systemAccent: sysPal.highlight
    property color accentOverride: "transparent"
    readonly property color accentBase: accentOverride.a > 0 ? accentOverride : systemAccent
    // Win11 uses a lighter accent tint on dark backgrounds and a darker one ("AccentDark1")
    // on light ones, so filled buttons and switches keep readable contrast.
    readonly property color accent: dark ? Qt.lighter(accentBase, 1.35) : Qt.darker(accentBase, 1.4)
    readonly property color accentHover: dark ? Qt.darker(accent, 1.1) : Qt.lighter(accent, 1.12)
    // text/knob colour on accent fills: black or white, whichever contrasts more
    function luminance(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
    // Reads `dark` and `accentBase` directly: a binding that only reads accent.r/g/b is not
    // re-evaluated when `accent` changes (verified), so the knob/text colour would go stale.
    readonly property color accentText: {
        const a = dark ? Qt.lighter(accentBase, 1.35) : Qt.darker(accentBase, 1.4)
        return luminance(a) > 0.5 ? "#000000" : "#ffffff"
    }

    readonly property color window: dark ? "#202020" : "#f3f3f3"
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color cardHover: dark ? "#323232" : "#f6f6f6"
    readonly property color cardPressed: dark ? "#272727" : "#f0f0f0"
    readonly property color cardBorder: dark ? "#1c1c1c" : "#dedede"
    readonly property color divider: dark ? "#1f1f1f" : "#eaeaea"
    readonly property color control: dark ? "#2d2d2d" : "#ffffff"
    readonly property color controlHover: dark ? "#323232" : "#f9f9f9"
    readonly property color controlBorder: dark ? "#3a3a3a" : "#e0e0e0"
    readonly property color controlBorderBottom: dark ? "#454545" : "#c4c4c4"
    readonly property color navHover: dark ? Qt.rgba(1,1,1,0.06) : Qt.rgba(0,0,0,0.04)
    readonly property color navSelected: dark ? Qt.rgba(1,1,1,0.08) : Qt.rgba(0,0,0,0.055)
    readonly property color text: dark ? "#ffffff" : "#1b1b1b"
    readonly property color textSecondary: dark ? "#c8c8c8" : "#5f5f5f"
    readonly property color textTertiary: dark ? "#9a9a9a" : "#8a8a8a"
    readonly property color popup: dark ? "#2c2c2c" : "#f9f9f9"
    readonly property color danger: dark ? "#ff99a4" : "#c42b1c"
    readonly property color success: dark ? "#6ccb5f" : "#0f7b0f"

    readonly property int radius: 6
    readonly property int controlRadius: 4

    property SystemPalette sysPal: SystemPalette { colorGroup: SystemPalette.Active }

    // Pages set `dark` / `accentOverride` right away when you change them here, for instant
    // feedback. That replaces the bindings, so keep listening to the system afterwards too —
    // otherwise changes made in System Settings or by another tool wouldn't show up.
    property Connections _scheme: Connections {
        target: Qt.styleHints
        function onColorSchemeChanged() { t.dark = Qt.styleHints.colorScheme === Qt.ColorScheme.Dark }
    }
    // once Plasma has applied the new accent, the system palette has it; drop the override
    onSystemAccentChanged: accentOverride = "transparent"
}
