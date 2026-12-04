import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    // Plasma's color schemes also color Qt apps on Hyprland (they read kdeglobals); GTK apps follow
    // gsettings, which Plasma keeps in sync by itself but nothing does on Hyprland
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
    property var look: ({})          // Hyprland: hypr.py look-get
    property bool blurKde: true
    property string lookError: ""
    readonly property string accentHex: String(p.accent || theme.systemAccent).slice(0, 7)
    function loadLook() {
        if (desk.isHyprland) sh.run(desk.hyprHelper + " look-get", o => { try { look = JSON.parse(o) } catch (e) {} })
    }
    function hyprLook(args) {
        lookError = ""
        sh.run(desk.hyprHelper + " " + args, (o, code, err) => {
            if (code !== 0) lookError = (err || o).trim() || "exit code " + code
            loadLook(); desk.refreshHypr()
        })
    }
    function borderColor(hex) { return { general: { col: { active_border: "rgb(" + hex.replace("#", "") + ")" } } } }
    function setTransparency(on) {
        if (desk.isHyprland) hyprLook("look " + sh.q(JSON.stringify({ decoration: { blur: { enabled: on } } })))
        else {
            blurKde = on
            sh.run("kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled " + on
                 + "; qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects." + (on ? "loadEffect" : "unloadEffect") + " blur", null)
        }
    }
    // light/dark for GTK apps too when Plasma isn't there to pass it on
    function applyScheme(s) {
        sh.run("plasma-apply-colorscheme " + sh.q(s), () => p.load())
        p.scheme = s; theme.dark = p.isDarkScheme(s)
        if (!desk.isKde && desk.kind !== "") {
            const dark = p.isDarkScheme(s)
            sh.run("gsettings set org.gnome.desktop.interface color-scheme " + (dark ? "prefer-dark" : "default")
                 + "; if [ -d /usr/share/themes/Breeze-Dark ]; then t=Breeze; d=-Dark; else t=Adwaita; d=-dark; fi"
                 + "; gsettings set org.gnome.desktop.interface gtk-theme \"$t" + (dark ? "$d" : "") + "\"", null)
        }
    }
    Connections { target: desk; function onKindChanged() { p.loadLook() } }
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
        sh.readConfig("kwinrc", "Plugins", "blurEnabled", "true", v => blurKde = v === "true")
        loadLook()
    }
    Component.onCompleted: load()

    HyprConfigBar {}
    InfoBar { visible: p.lookError !== ""; severity: "error"; title: "Couldn't change that"; message: p.lookError }
    function isDarkScheme(s) { return /dark/i.test(s) }

    SettingCard {
        icon: "lighttable-symbolic"; title: "Choose your mode"
        description: desk.isKde || desk.kind === "" ? "Change the colors that appear in KDE and your apps" : "Change the colors of your apps"
        FCombo {
            model: ["Light", "Dark", "Custom"]
            currentIndex: p.scheme === "BreezeLight" ? 0 : p.scheme === "BreezeDark" ? 1 : 2
            onActivated: i => {
                if (i === 2) { schemeExp.expanded = true; return }
                p.applyScheme(i === 0 ? "BreezeLight" : "BreezeDark")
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
                onClicked: p.applyScheme(modelData)
            }
        }
    }
    SettingCard {
        requires: "kde"
        icon: "folder-pictures-symbolic"; title: "Accent color from wallpaper"
        description: "Pick an accent color automatically from your background"
        Toggle {
            checked: p.fromWallpaper
            onToggled: c => { p.fromWallpaper = c; sh.writeConfig("kdeglobals", "General", "accentColorFromWallpaper", c ? "true" : "false", "bool") }
        }
    }
    ExpanderCard {
        icon: "color-picker-symbolic"; title: "Accent color"
        readonly property bool fromWp: p.fromWallpaper && desk.supports("kde")
        expanded: !fromWp; enabled: !fromWp; opacity: enabled ? 1 : 0.5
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
                            if (desk.isHyprland && p.look.accentBorder) p.hyprLook("look " + sh.q(JSON.stringify(p.borderColor(modelData))))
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
    SettingCard { visible: !desk.isHyprland; requires: "kde"; icon: "window-symbolic"; title: "Show accent color on title bars"; description: "Use the accent color on window title bars and borders"; external: true; clickable: true; onClicked: sh.kcm("kcm_colors") }
    SettingCard {
        visible: desk.isHyprland
        requires: "hyprland"; icon: "window-symbolic"; title: "Show accent color on window borders"
        description: "The focused window's border uses your accent color instead of the colors in your Hyprland config"
        Toggle {
            accessibleName: "Show accent color on window borders"
            checked: !!p.look.accentBorder
            onToggled: c => p.hyprLook(c ? "look " + sh.q(JSON.stringify(p.borderColor(p.accentHex))) : "look-reset general.col.active_border")
        }
    }
    SettingCard {
        requires: "kde,hyprland"; icon: "blurfx"; iconFallback: "kstars_stars-symbolic"; title: "Transparency effects"
        description: "Blur behind see-through windows and panels"
        Toggle {
            accessibleName: "Transparency effects"
            checked: desk.isHyprland ? p.look.blur !== false : p.blurKde
            onToggled: c => p.setTransparency(c)
        }
    }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "preferences-desktop-theme-global-symbolic"; title: "Themes"; description: "Global theme, icons, mouse cursor"; clickable: true; onClicked: app.go("themes") }
    SettingCard { requires: "kde"; icon: "window-duplicate-symbolic"; title: "Application style"; description: "Widget style and GTK apps"; external: true; clickable: true; onClicked: sh.kcm("kcm_style") }
    SettingCard { icon: "color-mode-invert-text-symbolic"; title: "Contrast & color filters"; description: "Invert colors, colorblindness correction"; clickable: true; onClicked: app.go("accessibility") }
}
