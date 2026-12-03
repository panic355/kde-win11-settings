import QtQuick
import QtTest
import ".."

// Desktop: telling KDE Plasma and Hyprland apart, and which settings work where.
TestCase {
    name: "Desktop"
    Desktop { id: d }
    function test_classify() {
        compare(d.classify("KDE||plasma"), "kde")
        compare(d.classify("Hyprland|abc_123|hyprland"), "hyprland")
        compare(d.classify("||hyprland"), "hyprland")
        compare(d.classify("|abc|"), "hyprland")              // the instance signature alone is enough
        compare(d.classify("GNOME||gnome"), "other")
        compare(d.classify("ubuntu:GNOME||"), "other")
        compare(d.classify("KDE|abc_123|plasma"), "kde")        // nested Hyprland started from KDE
    }
    function test_supports() {
        d.kind = ""
        verify(d.supports("kde"))                            // not detected yet: don't grey anything out
        d.kind = "hyprland"
        verify(!d.supports("kde")); verify(d.supports("hyprland")); verify(d.supports("kde,hyprland")); verify(d.supports(""))
        d.kind = "other"
        verify(!d.supports("kde,hyprland"))
        compare(d.label("kde,hyprland"), "KDE Plasma or Hyprland")
    }
}
