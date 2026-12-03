import QtQuick
import "../components"
import "../components/fwupd.js" as Fw

// Updates for official repos (pacman), the AUR (paru/yay) and Flatpak.
// Checking never touches the real pacman database; installing happens in a terminal
// so you can see what pacman does and answer its prompts.
Page {
    id: p
    property var repo: []        // { name, from, to }
    property var aur: []
    property var flat: []        // { name, to }
    property bool checking: false
    property bool checked: false
    property string last: ""
    property string error: ""        // problem while checking (cleared by every check)
    property string actionError: ""  // problem while installing (kept until the next install)
    property string busy: ""     // "repo" | "aur" | "flatpak" | "all" while installing
    property bool hasFlatpak: false
    property bool rebootNeeded: false
    property bool reloginNeeded: false
    readonly property int total: repo.length + aur.length + flat.length
    property string aurHelper: ""
    readonly property string helper: aurHelper || installer.helper

    // Packages that only take effect after a reboot / signing out again
    readonly property var rebootPkgs: /^(linux(-[a-z]+)?|linux-firmware.*|amd-ucode|intel-ucode|nvidia.*|mesa|lib32-mesa|vulkan-radeon|systemd|glibc)$/
    readonly property var reloginPkgs: /^(plasma-workspace|kwin|plasma-desktop|plasma-integration|qt6-base|qt6-declarative|qt6-wayland|frameworkintegration)$/
    // KDE Frameworks packages have plain names on Arch (kio, kconfig, kcoreaddons…), so ask
    // pacman which installed packages belong to the kf6 group.
    property var kf6: ({})
    function needsReboot(n) { return rebootPkgs.test(n) || fwUpdates.some(u => u.reboot && u.name === n) }
    function needsRelogin(n) { return reloginPkgs.test(n) || kf6[n] === true }
    readonly property bool updatesNeedReboot: repo.concat(aur).some(u => needsReboot(u.name))
    readonly property bool updatesNeedRelogin: repo.concat(aur).some(u => needsRelogin(u.name))

    function parseArrow(o) {
        // "name old -> new [age]" (checkupdates / pacman -Qu / yay -Qua)
        return o.trim().split("\n").filter(l => /->/.test(l)).map(l => {
            const f = l.trim().split(/\s+/)
            return { name: f[0], from: f[1], to: f[3] }
        })
    }

    function check() {
        checking = true; error = ""
        let pending = 3
        const done = () => {
            if (--pending !== 0) return
            checking = false; checked = true; last = Qt.formatTime(new Date(), "hh:mm"); checkReboot()
            // remembered for the Home page's Updates tile
            sh.writeConfig("kde-win11-settingsrc", "Updates", "LastCount", String(total), null)
            sh.writeConfig("kde-win11-settingsrc", "Updates", "LastChecked", String(Date.now()), null)
        }
        // Official repos: sync fresh package lists into a private temp database (what checkupdates
        // does), so the real database stays untouched and no root is needed.
        sh.run("command -v pacman >/dev/null || exit 0;"
             + " if command -v checkupdates >/dev/null; then checkupdates; s=$?; [ $s = 2 ] && exit 0; exit $s; fi;"
             + " if [ -n \"$XDG_RUNTIME_DIR\" ] && [ -w \"$XDG_RUNTIME_DIR\" ]; then db=\"$XDG_RUNTIME_DIR/kde-win11-settings-db\"; else db=\"${TMPDIR:-/tmp}/kde-win11-settings-db-$(id -u)\"; fi;"
             + " mkdir -p \"$db\"; ln -sfn /var/lib/pacman/local \"$db/local\";"
             + " if ! command -v fakeroot >/dev/null; then echo NOFAKEROOT; pacman -Qu;"
             + " elif fakeroot -- pacman -Sy --disable-sandbox --dbpath \"$db\" --logfile /dev/null >/dev/null 2>&1 || fakeroot -- pacman -Sy --dbpath \"$db\" --logfile /dev/null >/dev/null 2>&1; then pacman -Qu --dbpath \"$db\";"
             + " else echo SYNCFAILED; pacman -Qu; fi; exit 0", (o, code) => {
            if (code && code !== 0) error = "Couldn't reach the package mirrors"
            repo = parseArrow(o)
            if (/^NOFAKEROOT$/m.test(o)) error = "Showing updates from the last sync. Install fakeroot or pacman-contrib for fresh results."
            else if (/^SYNCFAILED$/m.test(o)) error = "Couldn't reach the package mirrors. Showing updates from the last sync."
            done()
        })
        sh.run("for h in paru yay; do command -v $h >/dev/null && { echo \"@@$h\"; $h -Qua 2>/dev/null; break; }; done; exit 0", o => {
            const m = o.match(/^@@(\w+)$/m)
            aurHelper = m ? m[1] : ""
            aur = parseArrow(o)
            done()
        })
        sh.run("command -v flatpak >/dev/null || exit 3; flatpak remote-ls --updates --columns=application,version 2>/dev/null", (o, code) => {
            hasFlatpak = code !== 3
            flat = o.trim().split("\n").filter(l => l).map(l => { const f = l.split("\t"); return { name: f[0], to: f[1] || "" } })
            done()
        })
    }
    // A new kernel is installed but the running one's modules are gone → reboot needed.
    function checkReboot() {
        sh.run("[ -d /usr/lib/modules/$(uname -r) ] || echo kernel", o => rebootNeeded = o.includes("kernel"))
    }
    Component.onCompleted: {
        installer.detect()      // pick up a default terminal changed in System Settings
        check()
        checkFirmware()
        sh.run("command -v pacman >/dev/null && pacman -Qgq kf6 2>/dev/null", o => {
            const m = {}
            o.trim().split("\n").filter(x => x).forEach(n => m[n] = true)
            kf6 = m
        })
    }

    function runInTerminal(kind, cmd) {
        if (!installer.terminal) { actionError = "No terminal app found to run the update in"; return }
        busy = kind; actionError = ""
        const needRelogin = updatesNeedRelogin
        // terminalAndWait only returns once the command in the window has finished, even with
        // terminals that hand the window to an already running instance and return at once
        sh.run(installer.terminalAndWait(cmd + "; echo; printf 'Done. Press Enter to close.'; read _"), () => {
            busy = ""
            if (needRelogin) reloginNeeded = true
            check()
        })
    }
    // ---- firmware (fwupd) ------------------------------------------------------------
    // fwupdmgr talks to the fwupd daemon directly: no Discover, which only lists firmware
    // when its fwupd backend happens to be installed.
    property string fwState: ""      // "" checking · "missing" · "ok" · "error"
    property var fwDevices: []
    property var fwUpdates: []
    property string fwError: ""
    property string secureBoot: ""   // "1" on, "0" off, "" unknown (no EFI)
    readonly property bool fwOnlySecureBoot: fwUpdates.length > 0 && fwUpdates.every(u => u.secureBoot)
    function checkFirmware() {
        fwState = ""; fwError = ""
        // refresh pulls the latest metadata from LVFS (allowed without a password); its
        // failure (offline) still lets us list what's known
        sh.run("command -v fwupdmgr >/dev/null || { echo MISSING; exit 0; };"
             + " fwupdmgr refresh -y --no-unreported-check >/dev/null 2>&1;"
             + " echo @@; fwupdmgr get-devices --json --no-unreported-check 2>/dev/null;"
             + " echo @@; fwupdmgr get-updates --json --no-unreported-check 2>/dev/null; echo;"
             + " echo @@; od -An -t u1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | awk '{print $NF}'",
               (o, code, err) => {
            if (o.trim() === "MISSING") { fwState = "missing"; return }
            const part = o.split(/\n?@@\n/)
            if (part.length < 3) { fwState = "error"; fwError = (err || o).trim() || "fwupd didn't answer"; return }
            fwDevices = Fw.devices(part[1]); fwUpdates = Fw.updates(part[2]); fwState = "ok"
            secureBoot = (part[3] || "").trim()
        })
    }
    function updateFirmware() {
        if (!installer.terminal) { actionError = "No terminal app found to run the update in"; return }
        busy = "firmware"; actionError = ""
        sh.run(installer.terminalAndWait("fwupdmgr update --no-unreported-check; echo; printf 'Done. Press Enter to close.'; read _"), () => { busy = ""; checkFirmware() })
    }
    function updateRepo() { runInTerminal("repo", "sudo pacman -Syu") }
    function updateAur() { runInTerminal("aur", helper + " -Sua") }
    function updateAll() {
        const parts = [helper ? helper + " -Syu" : "sudo pacman -Syu"]
        if (hasFlatpak && flat.length) parts.push("flatpak update -y")
        runInTerminal("all", parts.join(" && "))
    }
    function updateFlatpak() {
        busy = "flatpak"; actionError = ""
        // keep flatpak's own exit status (a pipe into tail would report tail's)
        sh.run("out=$(flatpak update -y --noninteractive 2>&1); s=$?; printf '%s\\n' \"$out\" | tail -3; exit $s", (o, code, err) => {
            busy = ""
            if (code !== 0) actionError = "Flatpak update failed: " + ((o + "\n" + err).trim().split("\n").pop() || "exit code " + code)
            check()
        })
    }

    // ---- status hero -------------------------------------------------------
    HeroCard {
        icon: p.checking || p.busy ? "view-refresh-symbolic" : p.total ? "update-low-symbolic" : "checkmark-symbolic"
        busy: p.checking || p.busy !== ""
        title: p.busy ? "Installing updates…" : p.checking ? "Checking for updates…" : p.total ? p.total + " update" + (p.total === 1 ? "" : "s") + " available" : "You're up to date"
        subtitle: p.busy ? "Follow along in the terminal window" : p.checked ? "Last checked: today, " + p.last : ""
        FButton { text: "Check for updates"; enabled: !p.checking && !p.busy; onClicked: p.check() }
        FButton { text: "Update all"; accent: true; enabled: !p.busy; visible: p.total > 0 && !p.checking; onClicked: p.updateAll() }
    }

    // ---- notices -----------------------------------------------------------
    SettingCard {
        visible: p.rebootNeeded
        icon: "data-warning"; title: "Restart required"
        description: "A new kernel was installed. Restart to start using it; some drivers may not load until you do."
        FButton { text: "Restart now"; accent: true; onClicked: sh.run("qdbus6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptReboot", null) }
    }
    SettingCard {
        visible: p.reloginNeeded && !p.rebootNeeded
        icon: "data-information"; title: "Sign out to finish updating"
        description: "Plasma or Qt was updated. Sign out and back in so everything uses the new version."
        FButton { text: "Sign out"; onClicked: sh.run("qdbus6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptLogout", null) }
    }
    InfoBar {
        visible: p.actionError !== ""
        severity: "error"; title: "Update failed"; message: p.actionError
        FButton { text: "Dismiss"; onClicked: p.actionError = "" }
    }
    InfoBar {
        visible: p.error !== ""
        severity: "warning"; message: p.error
    }
    SettingCard {
        visible: p.total > 0 && !p.checking && (p.updatesNeedReboot || p.updatesNeedRelogin)
        icon: "data-information"
        title: p.updatesNeedReboot ? "These updates include the kernel or graphics drivers" : "These updates include Plasma or Qt"
        description: p.updatesNeedReboot ? "You'll need to restart afterwards" : "You'll need to sign out and back in afterwards"
    }

    // ---- update groups -------------------------------------------------------
    component UpdateGroup: ExpanderCard {
        id: g
        property var items: []
        property string kind
        property string actionText
        signal install()
        visible: items.length > 0
        description: items.length + " update" + (items.length === 1 ? "" : "s") + " · " + items.slice(0, 4).map(u => u.name).join(", ") + (items.length > 4 ? "…" : "")
        header: FButton {
            text: p.busy === g.kind ? "Installing…" : g.actionText
            enabled: !p.busy
            onClicked: g.install()
        }
        Repeater {
            model: g.items
            SettingCard {
                indent: true; title: modelData.name
                description: modelData.from ? modelData.from + "  →  " + modelData.to : modelData.to
                Txt {
                    visible: p.needsReboot(modelData.name) || p.needsRelogin(modelData.name)
                    text: p.needsReboot(modelData.name) ? "Needs restart" : "Needs sign out"
                    secondary: true; font.pixelSize: 12
                }
            }
        }
    }

    SectionLabel { text: "Available updates"; visible: p.total > 0 }
    UpdateGroup {
        icon: "system-software-update-symbolic"; title: "Official repositories"
        items: p.repo; kind: "repo"; actionText: "Update"
        onInstall: p.updateRepo()
    }
    UpdateGroup {
        icon: "package-symbolic"; title: "AUR (" + p.helper + ")"
        items: p.aur; kind: "aur"; actionText: "Update"
        onInstall: p.updateAur()
    }
    UpdateGroup {
        icon: "folder-flatpak-symbolic"; title: "Flatpak apps"
        items: p.flat; kind: "flatpak"; actionText: "Update"
        onInstall: p.updateFlatpak()
    }

    SectionLabel { text: "Firmware" }
    SettingCard {
        id: fwCard
        visible: p.fwState !== "ok" || p.fwUpdates.length === 0
        readonly property var t: ({ name: "fwupd", pkgs: "fwupd", fp: "" })
        readonly property var st: installer.state["fwupd"] || {}
        icon: "drive-harddisk-symbolic"; title: "Firmware updates"
        description: p.fwState === "" ? "Checking BIOS and device firmware…"
                   : p.fwState === "missing" ? (fwCard.st.busy ? "Installing fwupd…" : fwCard.st.error ? "Couldn't install fwupd: " + fwCard.st.error
                                               : "Install fwupd to check BIOS, SSD, dock and other device firmware (from LVFS)")
                   : p.fwState === "error" ? "Couldn't check: " + p.fwError
                   : p.fwDevices.length === 0 ? "No devices here can be updated through fwupd"
                   : "Up to date · " + p.fwDevices.length + " device" + (p.fwDevices.length === 1 ? "" : "s") + " checked: " + p.fwDevices.slice(0, 3).map(d => d.name).join(", ") + (p.fwDevices.length > 3 ? "…" : "")
        descriptionLines: 2
        FButton {
            visible: p.fwState === "missing"
            text: fwCard.st.busy ? "Installing…" : "Install fwupd"; accent: true; enabled: !fwCard.st.busy
            onClicked: installer.install(fwCard.t, ok => { if (ok) p.checkFirmware() })
        }
        FButton { visible: p.fwState === "ok" || p.fwState === "error"; text: "Check again"; enabled: !p.busy; onClicked: p.checkFirmware() }
    }
    UpdateGroup {
        icon: "drive-harddisk-symbolic"; title: "Firmware updates"
        items: p.fwState === "ok" ? p.fwUpdates.map(u => ({ name: u.name, from: u.from, to: u.to + (u.summary ? "  ·  " + u.summary : "") })) : []
        kind: "firmware"; actionText: "Update"
        onInstall: p.updateFirmware()
    }
    InfoBar {
        visible: p.fwState === "ok" && p.fwOnlySecureBoot && p.secureBoot === "0"
        title: "These are Secure Boot key updates"
        message: "Secure Boot is off on this PC, so they only matter if you turn it on later. You can install them now or skip them."
    }

    SectionLabel { text: "More options" }
    SettingCard {
        icon: "utilities-terminal-symbolic"; title: "How updates are installed"
        description: "Repo and AUR updates open " + (installer.terminalName || "a terminal") + " running " + (p.helper ? p.helper + " -Syu" : "sudo pacman -Syu")
                     + ", so you can see the progress and answer prompts. Flatpak apps update in the background. The terminal is your default terminal app."
        FButton { text: "Change terminal"; onClicked: sh.kcm("kcm_componentchooser") }
    }
    SettingCard { requires: "kde"; icon: "configure-symbolic"; title: "Update notifications"; description: "How often Plasma checks and notifies you"; external: true; clickable: true; onClicked: sh.kcm("kcm_updates") }
}
