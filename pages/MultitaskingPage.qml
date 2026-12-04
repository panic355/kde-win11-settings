import QtQuick
import QtQuick.Layouts
import "../components"

// Windows 11's Multitasking: snapping, focus on hover, Alt+Tab, desktops.
// KDE: kwinrc, then KWin reconfigures; Hyprland: hypr.py look (applied live, kept in our config).
Page {
    id: p
    requires: "kde,hyprland"
    property var kw: ({})          // KDE: kwinrc values
    property var look: ({})        // Hyprland: hypr.py look-get
    property string error: ""
    readonly property var tabStyles: [["Thumbnail grid", "thumbnail_grid"], ["Large icons", "big_icons"], ["Compact list", "compact"],
                                      ["Sidebar", "sidebar"], ["Cover switch", "coverswitch"], ["Flip switch", "flipswitch"]]
    readonly property var layouts: [["Split (dwindle)", "dwindle"], ["Main and stack (master)", "master"], ["Scrolling columns", "scrolling"]]

    function load() {
        if (desk.isHyprland) {
            sh.run(desk.hyprHelper + " look-get", o => { try { look = JSON.parse(o) } catch (e) {} })
            return
        }
        if (!desk.isKde) return
        const keys = [["Windows", "ElectricBorderTiling", "true"], ["Windows", "ElectricBorderMaximize", "true"], ["Windows", "FocusPolicy", "ClickToFocus"],
                      ["TabBox", "LayoutName", "thumbnail_grid"], ["TabBox", "DesktopMode", "1"], ["Desktops", "Number", "1"]]
        sh.run(keys.map(k => "kreadconfig6 --file kwinrc --group " + k[0] + " --key " + k[1] + " --default " + sh.q(k[2]) + "; echo").join("; "), o => {
            const l = o.split("\n").filter((x, i) => i % 2 === 0)
            kw = { tiling: l[0] === "true", maximize: l[1] === "true", focus: l[2], tab: l[3], tabDesktop: l[4], desktops: +l[5] || 1 }
        })
    }
    function kwrite(pairs) {
        error = ""
        sh.run(pairs.map(x => "kwriteconfig6 --file kwinrc --group " + x[0] + " --key " + x[1] + " " + sh.q(x[2])).join(" && ")
               + " && qdbus6 org.kde.KWin /KWin reconfigure", (o, code, err) => {
            if (code !== 0) error = (err || o).trim() || "exit code " + code
            load()
        })
    }
    function hypr(o) {
        error = ""
        sh.run(desk.hyprHelper + " look " + sh.q(JSON.stringify(o)), (out, code, err) => {
            if (code !== 0) error = (err || out).trim() || "exit code " + code
            load(); desk.refreshHypr()
        })
    }
    Component.onCompleted: load()
    Connections { target: desk; function onKindChanged() { p.load() } }

    HyprConfigBar {}
    InfoBar { visible: p.error !== ""; severity: "error"; title: "Couldn't change that"; message: p.error }

    SettingCard {
        requires: "kde"; visible: !desk.isHyprland
        icon: "view-split-left-right-symbolic"; title: "Snap windows"
        description: "Drag a window to a screen edge to fill half the screen, or to the top to maximize it"
        Toggle {
            accessibleName: "Snap windows"
            checked: p.kw.tiling !== false || p.kw.maximize !== false
            onToggled: c => p.kwrite([["Windows", "ElectricBorderTiling", String(c)], ["Windows", "ElectricBorderMaximize", String(c)]])
        }
    }
    SettingCard {
        requires: "hyprland"; visible: desk.isHyprland
        icon: "view-split-left-right-symbolic"; title: "Window layout"
        description: "How Hyprland arranges windows next to each other"
        FCombo {
            implicitWidth: 260
            model: p.layouts.map(l => l[0])
            currentIndex: Math.max(0, p.layouts.findIndex(l => l[1] === p.look.layout))
            onActivated: i => p.hypr({ general: { layout: p.layouts[i][1] } })
        }
    }
    SettingCard {
        icon: "input-mouse-click-left"; iconFallback: "input-mouse-symbolic"; title: "Activate a window by hovering over it with the mouse"
        description: desk.isHyprland ? "Otherwise click to switch windows; scrolling still goes to the window under the mouse" : "Otherwise click to switch windows"
        Toggle {
            accessibleName: "Activate a window by hovering over it"
            checked: desk.isHyprland ? p.look.followMouse === 1 : (p.kw.focus || "").indexOf("FocusFollowsMouse") === 0
            onToggled: c => desk.isHyprland ? p.hypr({ input: { follow_mouse: c ? 1 : 2 } })
                                            : p.kwrite([["Windows", "FocusPolicy", c ? "FocusFollowsMouse" : "ClickToFocus"]])
        }
    }

    SectionLabel { text: "Alt + Tab"; visible: !desk.isHyprland }
    SettingCard {
        requires: "kde"; visible: !desk.isHyprland
        icon: "preferences-system-windows-effect-flipswitch"; iconFallback: "window-duplicate-symbolic"; title: "Window switcher style"
        FCombo {
            model: p.tabStyles.map(s => s[0])
            currentIndex: Math.max(0, p.tabStyles.findIndex(s => s[1] === p.kw.tab))
            onActivated: i => p.kwrite([["TabBox", "LayoutName", p.tabStyles[i][1]]])
        }
    }
    SettingCard {
        requires: "kde"; visible: !desk.isHyprland
        icon: "virtual-desktops"; iconFallback: "window-duplicate-symbolic"; title: "Show windows from"
        description: "Which windows Alt + Tab cycles through"
        FCombo {
            implicitWidth: 240
            model: ["Only the desktop I'm using", "All desktops"]
            currentIndex: p.kw.tabDesktop === "0" ? 1 : 0
            onActivated: i => p.kwrite([["TabBox", "DesktopMode", i === 1 ? "0" : "1"]])
        }
    }

    SectionLabel { text: "Desktops" }
    SettingCard {
        requires: "kde"; visible: !desk.isHyprland
        icon: "virtual-desktops"; iconFallback: "window-duplicate-symbolic"; title: "Virtual desktops"
        description: (p.kw.desktops || 1) + (p.kw.desktops === 1 ? " desktop" : " desktops") + " · add, rename, switching animation"
        external: true; clickable: true; onClicked: sh.kcm("kcm_kwin_virtualdesktops")
    }
    SettingCard {
        requires: "hyprland"; visible: desk.isHyprland
        icon: "virtual-desktops"; iconFallback: "window-duplicate-symbolic"; title: "Workspaces"
        description: "Hyprland makes workspaces as you need them: Super + 1…9 switches, Super + Shift + 1…9 moves a window"
    }
    SettingCard { requires: "kde"; visible: !desk.isHyprland; icon: "preferences-desktop-screen-edges"; iconFallback: "transform-move-symbolic"; title: "Screen edges"; description: "Actions when the mouse hits a screen edge or corner"; external: true; clickable: true; onClicked: sh.kcm("kcm_kwinscreenedges") }
    SettingCard { requires: "kde"; visible: !desk.isHyprland; icon: "preferences-system-windows-actions"; iconFallback: "window-symbolic"; title: "Window rules"; description: "Special settings for particular apps' windows"; external: true; clickable: true; onClicked: sh.kcm("kcm_kwinrules") }
    SettingCard { icon: "input-keyboard-symbolic"; title: "Keyboard shortcuts"; description: "See every shortcut for windows and desktops"; clickable: true; onClicked: app.go("shortcuts") }
}
