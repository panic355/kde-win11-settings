import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import QtCore
import org.kde.kirigami as K
import "components"
import "components/searchindex.js" as SearchIndex

ApplicationWindow {
    id: app
    width: 1180; height: 800
    minimumWidth: 760; minimumHeight: 520
    visible: true
    title: "Settings"
    color: theme.window
    font.pixelSize: 14

    // remember the window size between runs (not for dev renders: --shot / --width / --theme
    // must not overwrite the user's saved size, and renders should use the default size)
    readonly property bool devRun: Qt.application.arguments.some(a => /^--(shot|width|theme)=/.test(a))
    Settings {
        id: winSettings
        location: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/kde-win11-settings-window.conf"
        category: "Window"
        property int width: 1180
        property int height: 800
        property bool maximized: false
    }
    property bool sizeRestored: false
    readonly property bool windowed: visibility === Window.Windowed
    // Saved after a short pause: some window managers report the maximized size before the
    // maximized state, which would otherwise be stored as the normal window size.
    Timer { id: saveSize; interval: 400; onTriggered: if (app.windowed) { winSettings.width = app.width; winSettings.height = app.height } }
    onWidthChanged: if (sizeRestored && !devRun) saveSize.restart()
    onHeightChanged: if (sizeRestored && !devRun) saveSize.restart()
    onVisibilityChanged: if (sizeRestored && !devRun && (visibility === Window.Maximized || visibility === Window.Windowed)) winSettings.maximized = visibility === Window.Maximized

    Theme { id: theme }
    Shell { id: sh }
    // KDE Plasma or Hyprland: settings that only work on one of them say so (--desktop=… to test)
    Desktop { id: desk; Component.onCompleted: detect(app.arg("desktop")) }
    Installer { id: installer }

    // ---- routing -------------------------------------------------------
    readonly property var nav: [
        { id: "home",           title: "Home",                  icon: "go-home" },
        { id: "system",         title: "System",                icon: "computer" },
        { id: "bluetooth",      title: "Bluetooth & devices",   icon: "preferences-system-bluetooth" },
        { id: "network",        title: "Network & internet",    icon: "preferences-system-network" },
        { id: "personalization",title: "Personalization",       icon: "preferences-desktop-color" },
        { id: "apps",           title: "Apps",                  icon: "preferences-desktop-default-applications" },
        { id: "accounts",       title: "Accounts",              icon: "system-users" },
        { id: "time",           title: "Time & language",       icon: "chronometer-symbolic" },
        { id: "gaming",         title: "Gaming",                icon: "applications-games-symbolic" },
        { id: "accessibility",  title: "Accessibility",         icon: "preferences-desktop-accessibility" },
        { id: "privacy",        title: "Privacy & security",    icon: "security-medium-symbolic" },
        { id: "update",         title: "Updates",               icon: "system-software-update" }
    ]
    readonly property var routes: ({
        home:            { file: "HomePage",            title: "Home" },
        system:          { file: "SystemPage",          title: "System" },
        display:         { file: "DisplayPage",         title: "Display",              parent: "system" },
        sound:           { file: "SoundPage",           title: "Sound",                parent: "system" },
        mixer:           { file: "VolumeMixerPage",     title: "Volume mixer",         parent: "sound" },
        power:           { file: "PowerPage",           title: "Power & battery",      parent: "system" },
        storage:         { file: "StoragePage",         title: "Storage",              parent: "system" },
        about:           { file: "AboutPage",           title: "About",                parent: "system" },
        bluetooth:       { file: "BluetoothPage",       title: "Bluetooth & devices" },
        mouse:           { file: "MousePage",           title: "Mouse & touchpad",     parent: "bluetooth" },
        keyboard:        { file: "KeyboardPage",        title: "Keyboard",             parent: "bluetooth" },
        shortcuts:       { file: "ShortcutsPage",       title: "Keyboard shortcuts",   parent: "keyboard" },
        multitasking:    { file: "MultitaskingPage",    title: "Multitasking",         parent: "system" },
        startup:         { file: "StartupPage",         title: "Startup",              parent: "apps" },
        network:         { file: "NetworkPage",         title: "Network & internet" },
        wifi:            { file: "WifiPage",            title: "Wi‑Fi",                parent: "network" },
        personalization: { file: "PersonalizationPage", title: "Personalization" },
        background:      { file: "BackgroundPage",      title: "Background",           parent: "personalization" },
        colors:          { file: "ColorsPage",          title: "Colors",               parent: "personalization" },
        themes:          { file: "ThemesPage",          title: "Themes",               parent: "personalization" },
        apps:            { file: "AppsPage",            title: "Apps" },
        installed:       { file: "InstalledAppsPage",   title: "Installed apps",       parent: "apps" },
        accounts:        { file: "AccountsPage",        title: "Accounts" },
        time:            { file: "TimePage",            title: "Time & language" },
        gaming:          { file: "GamingPage",          title: "Gaming" },
        mangohud:        { file: "MangoHudPage",        title: "MangoHud",             parent: "gaming" },
        gamemode:        { file: "GameModePage",        title: "GameMode",             parent: "gaming" },
        vkbasalt:        { file: "VkBasaltPage",        title: "vkBasalt",             parent: "gaming" },
        steam:           { file: "SteamPage",           title: "Steam",                parent: "gaming" },
        launchopts:      { file: "LaunchOptionsPage",   title: "Launch options",       parent: "gaming" },
        controllers:     { file: "ControllersPage",     title: "Controllers",          parent: "gaming" },
        optiscaler:      { file: "OptiScalerPage",      title: "OptiScaler",           parent: "gaming" },
        accessibility:   { file: "AccessibilityPage",   title: "Accessibility" },
        privacy:         { file: "PrivacyPage",         title: "Privacy & security" },
        update:          { file: "UpdatePage",          title: "Updates" }
    })
    property string current: "home"
    // Win11 shrinks the sidebar to an icon rail in narrow windows
    readonly property bool compact: width < 1000
    // in compact mode the rail can be opened (search button / Ctrl+F) to show the full sidebar
    property bool railOpen: false
    readonly property bool railCollapsed: compact && !railOpen
    // Reassign (never push/pop in place) so bindings like the back arrow notice the change.
    property var history: []
    property var forwardHistory: []
    property string routeArg: ""     // optional extra for the page, e.g. "background:video"

    // id may carry an argument for the page: "background:video"
    function go(id) {
        const parts = id.split(":")
        if (!routes[parts[0]]) return
        const arg = parts[1] || ""
        id = parts[0]
        railOpen = false
        // same page again: only reload when it should open on a different tab (Background → Video)
        // (a tab argument always reloads: the page may have switched tabs since)
        if (id === current) { if (arg !== "" || arg !== routeArg) { routeArg = arg; reload() } return }
        routeArg = arg
        history = history.concat([current])
        forwardHistory = []
        current = id
    }
    // re-create the current page (e.g. after installing a tool it depends on)
    function reload() { pageLoader.active = false; pageLoader.active = true }
    onCompactChanged: railOpen = false
    function back() {
        railOpen = false
        if (!history.length) return
        forwardHistory = forwardHistory.concat([current])
        routeArg = ""
        current = history[history.length - 1]
        history = history.slice(0, -1)
    }
    function forward() {
        railOpen = false
        if (!forwardHistory.length) return
        history = history.concat([current])
        routeArg = ""
        current = forwardHistory[forwardHistory.length - 1]
        forwardHistory = forwardHistory.slice(0, -1)
    }
    function topLevel(id) {
        let r = id
        while (routes[r] && routes[r].parent) r = routes[r].parent
        return r
    }
    function crumbs(id) {
        const out = []
        let r = id
        while (r) { out.unshift(r); r = routes[r].parent }
        return out
    }

    // ---- search index ------------------------------------------------------
    readonly property var searchIndex: [
        ["Display", "display", "brightness resolution scale night light monitor"],
        ["Brightness", "display", "screen"],
        ["Night light", "display", "blue light warm"],
        ["Display resolution", "display", "mode refresh"],
        ["Scale", "display", "dpi zoom size"],
        ["Sound", "sound", "volume audio speaker microphone output input"],
        ["Volume", "sound", "audio"],
        ["Microphone", "sound", "input"],
        ["Volume mixer", "mixer", "app volume per-app mixer applications"],
        ["Power & battery", "power", "battery sleep energy"],
        ["Storage", "storage", "disk space"],
        ["About", "about", "device specifications hostname cpu ram"],
        ["Bluetooth", "bluetooth", "devices pair headphones"],
        ["Mouse & touchpad", "mouse", "pointer speed acceleration precision scroll natural left handed tap"],
        ["Keyboard", "keyboard", "keyboard layout language input switch alt shift repeat numlock typing"],
        ["Keyboard shortcuts", "shortcuts", "hotkeys keybindings binds keys"],
        ["Multitasking", "multitasking", "snap windows alt tab focus hover layout virtual desktops workspaces"],
        ["Startup apps", "startup", "autostart login sign in start automatically"],
        ["Screen and sleep timers", "power", "turn off screen lock after sleep idle hypridle timeout display off"],
        ["Window look", "personalization", "gaps spacing corners rounding blur transparency animations borders"],
        ["Gaming mouse", "mouse", "dpi polling rate buttons rgb lighting piper openrgb"],
        ["Rearrange your displays", "display", "arrange monitors position identify left right main primary multiple displays"],
        ["Hyprland setups", "themes", "illogical-impulse end-4 dots dotfiles rice quickshell snapshot backup restore"],
        ["Wi‑Fi", "wifi", "wireless network wlan"],
        ["Airplane mode", "network", "flight"],
        ["Network & internet", "network", "ethernet vpn"],
        ["Background", "background", "wallpaper desktop picture"],
        ["Video background", "background:video", "live wallpaper animated mp4"],
        ["Wallpaper Engine", "background:wpe", "workshop steam animated live scene"],
        ["Colors", "colors", "dark mode light mode accent"],
        ["Dark mode", "colors", "theme"],
        ["Accent color", "colors", "highlight"],
        ["Themes", "themes", "icons cursor global theme"],
        ["Installed apps", "installed", "programs applications size"],
        ["Uninstall an app", "installed", "remove delete program application package"],
        ["Default apps", "apps", "browser email"],
        ["Your info", "accounts", "user name avatar"],
        ["Date & time", "time", "clock timezone ntp"],
        ["Language & region", "time", "locale format"],
        ["Gaming", "gaming", "games tools vulkan readiness"],
        ["MangoHud", "mangohud", "overlay fps counter hud frametime"],
        ["FPS limit", "mangohud", "frame rate cap limiter"],
        ["GameMode", "gamemode", "feral governor performance"],
        ["vkBasalt", "vkbasalt", "sharpening cas smaa fxaa"],
        ["Steam", "steam", "library proton shader cache"],
        ["Proton versions", "steam", "proton-ge compatibility wine"],
        ["Launch options", "launchopts", "gamescope command steam wayland hdr fsr"],
        ["Gamescope", "launchopts", "upscaling fsr nis"],
        ["Controllers", "controllers", "gamepad joystick test"],
        ["Smart tab", "gaming", "super key hide park fullscreen game hyprland"],
        ["OptiScaler", "optiscaler", "fsr4 fsr 4 xess dlss upscaler frame generation goverlay bgmod fakenvapi"],
        ["FSR 4", "optiscaler", "fsr4 upgrade amd rdna upscaling optiscaler"],
        ["Steam Controller", "controllers", "valve puck without steam lutris xbox bridge"],
        ["Animation effects", "accessibility", "motion"],
        ["Magnifier", "accessibility", "zoom"],
        ["Color filters", "accessibility", "invert"],
        ["Screen lock", "privacy", "lock timeout"],
        ["Updates", "update", "upgrade packages discover"]
    ]
    // Everything search can find: the hand-written page entries above (with synonyms) plus one
    // entry per individual setting, generated from the pages (components/searchindex.js).
    readonly property var searchItems: {
        const out = searchIndex.map(e => ({ title: e[0], route: e[1], words: e[2], desc: "", section: "", parent: "", reveal: "" }))
        for (const e of SearchIndex.entries)
            out.push({ title: e.t, route: e.r, words: "", desc: e.d, section: e.s, parent: e.p, reveal: e.t, req: e.q || "", only: e.o || "" })
        for (const it of out) {
            const r = it.route.split(":")[0]
            it.page = routes[r] ? routes[r].title : ""
            it.crumb = crumbs(r).map(x => routes[x].title).join(" › ") + (it.parent || it.section ? " · " + (it.parent || it.section) : "")
            it.hay = [it.title, it.words, it.desc, it.section, it.parent, it.page].join(" ").toLowerCase()
            it.lowTitle = it.title.toLowerCase()
        }
        return out
    }
    // Every word must appear somewhere (title, keywords, description, section, page);
    // exact and title matches rank first, then settings over pages with the same score.
    function search(q) {
        const query = q.trim().toLowerCase()
        const words = query.split(/\s+/).filter(w => w)
        if (!words.length) return []
        const seen = {}
        return searchItems
            .filter(it => words.every(w => it.hay.includes(w)))
            // cards this desktop doesn't show at all aren't results
            .filter(it => !it.only || (it.only === "hyprland") === desk.isHyprland)
            .map(it => {
                const t = it.lowTitle
                // a word matching the start of a title word ("lock" in "Screen lock") beats one
                // matching inside a word ("lock" in "Block")
                const atStart = w => (" " + t).includes(" " + w)
                const rank = t === query ? 0 : t.startsWith(query) ? 1 : words.every(atStart) ? 2
                           : words.every(w => t.includes(w)) ? 3 : t.includes(words[0]) ? 4 : 5
                // settings that only work on another desktop go after the ones that work here
                return { it, rank: (desk.supports(it.req || "") ? 0 : 100) + rank * 2 + (it.reveal ? 0 : 1) }
            })
            .sort((a, b) => a.rank - b.rank || a.it.title.length - b.it.title.length)
            .map(x => x.it)
            .filter(it => { const k = it.lowTitle + "|" + it.route; if (seen[k]) return false; seen[k] = true; return true })
            .slice(0, 10)
    }
    // Open a search result: the page, then (for a single setting) scroll to it and flash it.
    Timer { id: devSearch; interval: 300; onTriggered: { const r = app.search(app.arg("search")); console.log("search:", r.map(x => x.title + " [" + x.crumb + "]").join(" | ")); if (r.length) app.openResult(r[0]) } }
    property var pendingReveal: null
    function openResult(it) {
        const sameRoute = it.route.split(":")[0] === current && (it.route.split(":")[1] || "") === routeArg
        pendingReveal = it.reveal ? { title: it.reveal, parent: it.parent } : null
        go(it.route)
        if (sameRoute && pendingReveal && pageLoader.item && pageLoader.item.reveal) {
            pageLoader.item.reveal(pendingReveal.title, pendingReveal.parent)
            pendingReveal = null
        }
    }

    // ---- user info -----------------------------------------------------
    property string userName: ""
    property string fullName: ""
    property string avatar: ""
    // dev helper: qml6 main.qml -- --page=display --shot=/path.png
    function arg(name) { const a = Qt.application.arguments.find(x => x.startsWith("--" + name + "=")); return a ? a.slice(a.indexOf("=") + 1) : "" }
    Timer {
        id: shotTimer; interval: +(app.arg("delay") || 4000)
        onTriggered: { if (app.arg("scroll") && pageLoader.item) pageLoader.item.contentY = +app.arg("scroll"); grabDelay.start() }
    }
    Timer {
        id: grabDelay; interval: 300
        onTriggered: rootLayout.grabToImage(r => { r.saveToFile(app.arg("shot")); Qt.quit() })
    }
    Component.onCompleted: {
        if (!devRun) {
            width = Math.max(minimumWidth, winSettings.width); height = Math.max(minimumHeight, winSettings.height)
            if (winSettings.maximized) showMaximized()
        }
        sizeRestored = true
        if (arg("page")) go(arg("page")); history = []
        if (arg("width")) width = +arg("width")        // dev: test narrow layouts
        if (arg("theme")) theme.dark = arg("theme") === "dark"   // dev: render light/dark
        if (arg("search")) devSearch.start()                     // dev: open the top search result
        if (arg("typesearch")) { searchField.forceActiveFocus(); searchField.text = arg("typesearch") }   // dev: show the results list
        if (arg("shot")) shotTimer.start()
        sh.run("u=$(id -un); getent passwd $u | cut -d: -f1,5; for f in /var/lib/AccountsService/icons/$u $HOME/.face.icon $HOME/.face; do [ -r \"$f\" ] && echo \"$f\" && break; done", out => {
            const lines = out.trim().split("\n")
            const p = lines[0].split(":")
            userName = p[0]
            fullName = (p[1] || "").split(",")[0] || p[0]
            avatar = lines[1] ? "file://" + lines[1] : ""
        })
    }

    Shortcut { sequences: [StandardKey.Back, "Alt+Left", "Backspace"]; onActivated: if (!searchField.activeFocus) app.back() }
    Shortcut { sequences: [StandardKey.Forward, "Alt+Right"]; onActivated: app.forward() }
    Shortcut { sequence: StandardKey.Find; onActivated: { app.railOpen = true; searchField.forceActiveFocus() } }

    Rectangle {
    id: rootLayout
    anchors.fill: parent
    color: theme.window
    // Monochrome Breeze icons are recoloured from Kirigami's palette. Feed it the app's own
    // theme so they follow light/dark here even when the system icon theme is Breeze Dark.
    K.Theme.inherit: false
    K.Theme.colorSet: K.Theme.Window
    K.Theme.textColor: theme.text
    K.Theme.disabledTextColor: theme.textTertiary
    K.Theme.backgroundColor: theme.window
    K.Theme.highlightColor: theme.accent
    K.Theme.highlightedTextColor: theme.accentText
    TapHandler { acceptedButtons: Qt.BackButton; onTapped: app.back() }
    TapHandler { acceptedButtons: Qt.ForwardButton; onTapped: app.forward() }
    // Close, in the top-right corner like Windows: Hyprland (and other desktops without title
    // bars) draws none for us; KWin's title bar already has one
    Rectangle {
        id: closeBtn
        visible: desk.isHyprland             // other desktops (GNOME, Xfce…) draw a title bar with one
        anchors { top: parent.top; right: parent.right }
        width: 46; height: 32
        z: 101                    // above the drag strip
        color: cma.pressed ? "#a52314" : cma.containsMouse ? "#c42b1c" : "transparent"
        activeFocusOnTab: visible
        Keys.onReturnPressed: app.close()
        Keys.onSpacePressed: app.close()
        Accessible.role: Accessible.Button
        Accessible.name: "Close"
        Accessible.onPressAction: app.close()
        K.Icon { anchors.centerIn: parent; width: 14; height: 14; source: "window-close-symbolic"; isMask: true; color: cma.containsMouse ? "#ffffff" : theme.text }
        FocusRing { visible: closeBtn.activeFocus }
        MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; onClicked: app.close() }
    }
    // The top strip moves the window, like a title bar (Hyprland draws none). Clicks still
    // reach the back button: the handler only takes over once the mouse is dragged.
    Item {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 48; z: 100
        DragHandler {
            target: null; acceptedButtons: Qt.LeftButton
            onActiveChanged: if (active) app.startSystemMove()
        }
    }
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ================= Sidebar =================
        ColumnLayout {
            readonly property int sideWidth: app.railCollapsed ? 64 : 300
            Layout.preferredWidth: sideWidth
            Layout.maximumWidth: sideWidth
            Layout.fillWidth: false
            Layout.fillHeight: true
            Layout.leftMargin: 8
            spacing: 2

            // back + app title, like Win11's titlebar area
            RowLayout {
                Layout.topMargin: 10; Layout.leftMargin: 6
                spacing: 10
                Rectangle {
                    id: backBtn
                    implicitWidth: 38; implicitHeight: 30; radius: 4
                    color: bma.containsMouse && app.history.length ? theme.navHover : "transparent"
                    opacity: app.history.length ? 1 : 0.35
                    activeFocusOnTab: app.history.length > 0
                    Keys.onReturnPressed: app.back()
                    Keys.onSpacePressed: app.back()
                    Accessible.role: Accessible.Button
                    Accessible.name: "Back"
                    Accessible.onPressAction: app.back()
                    K.Icon { anchors.centerIn: parent; width: 14; height: 14; source: "go-previous-symbolic"; isMask: true; color: theme.text }
                    FocusRing { visible: backBtn.activeFocus }
                    MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true; onClicked: app.back() }
                }
                Image { visible: !app.railCollapsed; source: "icons/org.qt-project.kde-win11-settings.svg"; sourceSize.width: 16; sourceSize.height: 16; Layout.leftMargin: -4 }
                Txt { visible: !app.railCollapsed; text: "Settings"; font.pixelSize: 12 }
            }

            // profile
            RowLayout {
                Layout.topMargin: 14; Layout.leftMargin: 10; Layout.bottomMargin: 14
                spacing: 14
                Avatar {
                    size: app.railCollapsed ? 40 : 64
                    name: app.fullName
                    source: app.avatar
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.go("accounts") }
                }
                ColumnLayout {
                    visible: !app.railCollapsed
                    spacing: 0
                    Txt { text: app.fullName; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.maximumWidth: 180 }
                    Txt { text: "Local account"; secondary: true; font.pixelSize: 12 }
                }
            }

            // collapsed rail: a search button opens the full sidebar with the search field focused
            NavItem {
                visible: app.railCollapsed
                compact: true
                Layout.leftMargin: 4; Layout.rightMargin: 4; Layout.bottomMargin: 8
                icon: "search"; title: "Find a setting"
                onClicked: { app.railOpen = true; searchField.forceActiveFocus() }
            }
            // search
            FTextField {
                id: searchField
                visible: !app.railCollapsed
                Layout.fillWidth: true
                Layout.leftMargin: 6; Layout.rightMargin: 10; Layout.bottomMargin: 8
                placeholderText: "Find a setting"
                rightPadding: 34
                K.Icon { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; width: 14; height: 14; source: "search-symbolic"; isMask: true; color: theme.textSecondary }
                property var results: app.search(text)
                Keys.onDownPressed: resultList.incrementCurrentIndex()
                Keys.onUpPressed: resultList.decrementCurrentIndex()
                Keys.onEscapePressed: { text = ""; app.railOpen = false }
                onActiveFocusChanged: if (!activeFocus && text === "") app.railOpen = false
                onAccepted: if (results.length) { app.openResult(results[Math.max(0, resultList.currentIndex)]); text = ""; focus = false }

                Popup {
                    y: parent.height + 4
                    width: Math.max(parent.width, 380)
                    visible: searchField.activeFocus && searchField.text.length > 0
                    padding: 4
                    closePolicy: Popup.NoAutoClose
                    background: Rectangle { color: theme.popup; radius: 8; border.color: theme.controlBorder }
                    contentItem: ListView {
                        id: resultList
                        clip: true
                        implicitHeight: Math.min(Math.max(contentHeight, 36), 440)
                        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                        model: searchField.results
                        currentIndex: 0
                        delegate: Rectangle {
                            width: ListView.view.width; height: 46; radius: 4
                            color: rma.containsMouse || ListView.isCurrentItem ? theme.navHover : "transparent"
                            Accessible.role: Accessible.ListItem
                            Accessible.name: modelData.title + ", " + modelData.crumb
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                spacing: 10
                                K.Icon {
                                    // a page result vs. a single setting
                                    source: modelData.reveal ? "configure-symbolic" : "go-next-symbolic"
                                    implicitWidth: 14; implicitHeight: 14; isMask: true; color: theme.textSecondary
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 0
                                    Txt { text: modelData.title; Layout.fillWidth: true }
                                    Txt { text: modelData.crumb; secondary: true; font.pixelSize: 11; Layout.fillWidth: true }
                                }
                            }
                            MouseArea { id: rma; anchors.fill: parent; hoverEnabled: true; onClicked: { app.openResult(modelData); searchField.text = ""; searchField.focus = false } }
                        }
                        footer: Txt { visible: resultList.count === 0; width: ListView.view ? ListView.view.width : 0; height: 36; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "No results"; secondary: true }
                    }
                }
            }

            Repeater {
                model: app.nav
                NavItem {
                    compact: app.railCollapsed
                    Layout.leftMargin: 4; Layout.rightMargin: app.railCollapsed ? 4 : 8
                    icon: modelData.icon
                    title: modelData.title
                    selected: app.topLevel(app.current) === modelData.id
                    onClicked: app.go(modelData.id)
                }
            }
            Item { Layout.fillHeight: true }
        }

        // ================= Content =================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // breadcrumb header
            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: 36; Layout.rightMargin: 36
                Layout.topMargin: 44; Layout.bottomMargin: 20
                spacing: 12
                Repeater {
                    model: app.crumbs(app.current)
                    Row {
                        spacing: 12
                        readonly property bool last: index === app.crumbs(app.current).length - 1
                        Txt {
                            text: app.routes[modelData].title
                            font.pixelSize: 28
                            font.weight: Font.DemiBold
                            secondary: !parent.last
                            MouseArea {
                                anchors.fill: parent; enabled: !parent.parent.last
                                cursorShape: Qt.PointingHandCursor
                                onClicked: app.go(modelData)
                            }
                        }
                        K.Icon {
                            visible: !parent.last
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16; height: 16
                            source: "go-next-symbolic"; isMask: true; color: theme.textSecondary
                        }
                    }
                }
            }

            Loader {
                id: pageLoader
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 36
                source: "pages/" + app.routes[app.current].file + ".qml"
                onLoaded: {
                    enterAnim.restart()
                    // opened from a search result: point at the setting
                    if (app.pendingReveal && item && item.reveal) {
                        item.reveal(app.pendingReveal.title, app.pendingReveal.parent)
                        app.pendingReveal = null
                    }
                }
                ParallelAnimation {
                    id: enterAnim
                    NumberAnimation { target: pageLoader.item; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
                    NumberAnimation { target: pageLoader.item; property: "topMargin"; from: 30; to: 0; duration: 260; easing.type: Easing.OutCubic }
                }
            }
        }
    }
}
}
