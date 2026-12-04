import QtQuick
import QtTest
import ".."

// Text/knob colour on accent fills must follow the theme. (A property named "onAccent" never
// re-evaluated: QML treats on<Capital>… names as signal handlers.)
TestCase {
    name: "ThemeContrast"
    Theme { id: theme; accentOverride: "#3daee9" }
    function lum(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
    function test_accent_text_follows_theme() {
        theme.dark = true
        compare(String(theme.accentText), lum(theme.accent) > 0.5 ? "#000000" : "#ffffff")
        theme.dark = false
        compare(String(theme.accentText), lum(theme.accent) > 0.5 ? "#000000" : "#ffffff")
        // with Windows' default blue (the system accent may be anything, e.g. Material You's)
        theme.accentOverride = "#0078d4"
        verify(lum(theme.accent) < 0.5, "light-mode accent is dark enough for white text")
        compare(String(theme.accentText), "#ffffff")
        theme.accentOverride = "transparent"
    }
}
