import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    requires: "kde"         // all of it is KDE Plasma configuration
    property var schemes: []
    property string scheme: ""
    property string accent: ""
    property bool fromWallpaper: false
    // Fluent-style accent palette
    readonly property var accentPalette: ["#ffb900","#ff8c00","#f7630c","#ca5010","#da3b01","#ef6950","#d13438","#ff4343",
                                    "#e74856","#e81123","#ea005e","#c30052","#e3008c","#bf0077","#c239b3","#9a0089",
                                    "#0078d4","#0063b1","#8e8cd8","#6b69d6","#8764b8","#744da9","#b146c2","#881798",
                                    "#0099bc","#2d7d9a","#00b7c3","#038387","#00b294","#018574","#00cc6a","#10893e",
                                    "#7a7574","#5d5a58","#68768a","#515c6b","#567c73","#486860","#498205","#107c10"]
    function load() {
        // The tool's output is translated (" * BreezeDark (nuværende farvetema)"), so ask for
        // the untranslated text and drop any trailing "(…)" note.
        sh.run("LC_ALL=C LANGUAGE=C plasma-apply-colorscheme --list-schemes | sed -n 's/^ \\* //p'", o => {
            schemes = o.trim().split("\n").filter(l => l).map(l => l.replace(/\s+\([^()]*\)$/, ""))
        })
        sh.readConfig("kdeglobals", "General", "ColorScheme", "BreezeLight", v => scheme = v)
        sh.readConfig("kdeglobals", "General", "AccentColor", "", v => {
            const m = v.split(",").map(Number)
            accent = m.length >= 3 ? "#" + m.slice(0, 3).map(x => x.toString(16).padStart(2, "0")).join("") : ""
        })
        sh.readConfig("kdeglobals", "General", "accentColorFromWallpaper", "false", v => fromWallpaper = v === "true")
    }
    Component.onCompleted: load()
    function isDarkScheme(s) { return /dark/i.test(s) }

    SettingCard {
        icon: "lighttable-symbolic"; title: "Choose your mode"
        description: "Change the colors that appear in KDE and your apps"
        FCombo {
            model: ["Light", "Dark", "Custom"]
            currentIndex: p.scheme === "BreezeLight" ? 0 : p.scheme === "BreezeDark" ? 1 : 2
            onActivated: i => {
                if (i === 2) { schemeExp.expanded = true; return }
                const s = i === 0 ? "BreezeLight" : "BreezeDark"
                sh.run("plasma-apply-colorscheme " + s, () => p.load())
                p.scheme = s; theme.dark = i === 1
            }
        }
    }
    ExpanderCard {
        id: schemeExp
        icon: "fill-color-symbolic"; title: "Color scheme"; description: p.scheme
        Repeater {
            model: p.schemes
            SettingCard {
                indent: true; clickable: true; chevron: false
                title: modelData
                Txt { visible: modelData === p.scheme; text: "✓"; color: theme.accent; font.pixelSize: 16 }
                onClicked: { sh.run("plasma-apply-colorscheme " + sh.q(modelData), () => p.load()); p.scheme = modelData; theme.dark = p.isDarkScheme(modelData) }
            }
        }
    }
    SettingCard {
        icon: "folder-pictures-symbolic"; title: "Accent color from wallpaper"
        description: "Pick an accent color automatically from your background"
        Toggle {
            checked: p.fromWallpaper
            onToggled: c => { p.fromWallpaper = c; sh.writeConfig("kdeglobals", "General", "accentColorFromWallpaper", c ? "true" : "false", "bool") }
        }
    }
    ExpanderCard {
        icon: "color-picker-symbolic"; title: "Accent color"; expanded: !p.fromWallpaper; enabled: !p.fromWallpaper; opacity: enabled ? 1 : 0.5
        header: Rectangle { width: 24; height: 24; radius: 4; color: p.accent || theme.systemAccent }
        ColumnLayout {
            Layout.margins: 18; Layout.leftMargin: 58; spacing: 10
            Txt { text: "Recent colors"; secondary: true; visible: false }
            Txt { text: "Accent colors"; secondary: true }
            GridLayout {
                columns: 8; rowSpacing: 4; columnSpacing: 4
                Repeater {
                    model: p.accentPalette
                    Swatch {
                        swatch: modelData
                        selected: p.accent.toLowerCase() === modelData
                        onClicked: {
                            p.accent = modelData
                            theme.accentOverride = modelData
                            sh.run("plasma-apply-colorscheme --accent-color " + sh.q(modelData), null)
                        }
                    }
                }
            }
        }
        SettingCard {
            indent: true; title: "Reset to color scheme's accent"
            FButton { text: "Reset"; onClicked: { sh.run("kwriteconfig6 --file kdeglobals --group General --key AccentColor --delete; plasma-apply-colorscheme " + sh.q(p.scheme === "BreezeDark" ? "BreezeLight" : "BreezeDark") + " && plasma-apply-colorscheme " + sh.q(p.scheme), () => p.load()); theme.accentOverride = "transparent" } }
        }
    }
    SettingCard { requires: "kde"; icon: "window-symbolic"; title: "Show accent color on title bars"; description: "Use the accent color on window title bars and borders"; external: true; clickable: true; onClicked: sh.kcm("kcm_colors") }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "preferences-desktop-theme-global-symbolic"; title: "Themes"; description: "Global theme, icons, mouse cursor"; clickable: true; onClicked: app.go("themes") }
    SettingCard { requires: "kde"; icon: "window-duplicate-symbolic"; title: "Application style"; description: "Widget style and GTK apps"; external: true; clickable: true; onClicked: sh.kcm("kcm_style") }
    SettingCard { icon: "color-mode-invert-text-symbolic"; title: "Contrast & color filters"; description: "Invert colors, colorblindness correction"; clickable: true; onClicked: app.go("accessibility") }
}
