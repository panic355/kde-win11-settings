import QtQuick
import QtQuick.Layouts
import "../components"

Page {
    id: p
    property string root: ""
    property var libs: []
    property var protons: []
    property string shader: ""
    property bool flatpak: false
    property bool installed: true

    function load() {
        sh.run("command -v steam >/dev/null && echo native; flatpak info com.valvesoftware.Steam >/dev/null 2>&1 && echo flatpak;"
             + " root=; for d in \"$HOME/.local/share/Steam\" \"$HOME/.steam/steam\" \"$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam\"; do [ -d \"$d/steamapps\" ] && root=$(readlink -f \"$d\") && break; done; echo \"root|$root\";"
             + " [ -n \"$root\" ] || exit 0;"
             + " grep -E '^\\s*\"path\"' \"$root/steamapps/libraryfolders.vdf\" 2>/dev/null | cut -d'\"' -f4 | while read -r l; do"
             + "  echo \"lib|$l|$(ls \"$l\"/steamapps/appmanifest_*.acf 2>/dev/null | wc -l)|$(df -h --output=avail \"$l\" 2>/dev/null | tail -1 | xargs)\";"
             + "  for pr in \"$l\"/steamapps/common/Proton*; do [ -d \"$pr\" ] && echo \"proton|$(basename \"$pr\")|Valve\"; done; done;"
             + " for pr in \"$root\"/compatibilitytools.d/*; do [ -d \"$pr\" ] && echo \"proton|$(basename \"$pr\")|Custom\"; done;"
             + " echo \"shader|$(du -sh \"$root/steamapps/shadercache\" 2>/dev/null | cut -f1)\"", o => {
            installed = /^(native|flatpak)$/m.test(o); flatpak = /^flatpak$/m.test(o) && !/^native$/m.test(o)
            const L = [], P = []
            o.trim().split("\n").forEach(l => {
                const f = l.split("|")
                if (f[0] === "root") root = f[1]
                else if (f[0] === "lib") L.push({ path: f[1], games: +f[2], free: f[3] })
                else if (f[0] === "proton") P.push({ name: f[1], kind: f[2] })
                else if (f[0] === "shader") shader = f[1]
            })
            libs = L; protons = P
        })
    }
    Component.onCompleted: load()
    function steam(args) { sh.launch((flatpak ? "flatpak run com.valvesoftware.Steam" : "steam") + (args ? " " + args : "")) }

    NotInstalledCard { visible: !p.installed; tool: "Steam"; fp: "com.valvesoftware.Steam"; pkg: "steam" }

    HeroCard {
        visible: p.installed
        icon: "applications-games-symbolic"
        title: "Steam" + (p.flatpak ? " (Flatpak)" : "")
        subtitle: p.root || "Not set up yet: sign in to Steam once"
        FButton { text: "Open Steam"; accent: true; onClicked: p.steam("") }
        FButton { text: "Big Picture"; onClicked: p.steam("steam://open/bigpicture") }
    }

    SectionLabel { text: "Libraries"; visible: p.libs.length > 0 }
    Repeater {
        model: p.libs
        SettingCard {
            icon: "folder-symbolic"
            title: modelData.path
            description: modelData.games + " game" + (modelData.games === 1 ? "" : "s") + " · " + modelData.free + " free"
            FButton { text: "Open"; onClicked: sh.launch("xdg-open " + sh.q(modelData.path + "/steamapps/common")) }
        }
    }

    SectionLabel { text: "Compatibility tools (Proton)"; visible: p.root !== "" }
    ExpanderCard {
        visible: p.root !== ""
        icon: "package-symbolic"; title: p.protons.length + " Proton version" + (p.protons.length === 1 ? "" : "s") + " installed"
        description: p.protons.map(x => x.name).join(", ") || "Install Proton from Steam's Tools library, or Proton-GE with ProtonUp-Qt"
        expanded: true
        Repeater {
            model: p.protons
            SettingCard { indent: true; title: modelData.name; description: modelData.kind === "Custom" ? "Custom (compatibilitytools.d)" : "Installed by Steam" }
        }
        SettingCard {
            indent: true; title: "Get Proton-GE and other versions"
            FButton { text: "ProtonUp-Qt"; onClicked: sh.launch(
                // native, else the Flatpak (only if it is actually installed), else find it in Discover
                "if command -v protonup-qt >/dev/null; then exec protonup-qt;"
                + " elif flatpak info net.davidotek.pupgui2 >/dev/null 2>&1; then exec flatpak run net.davidotek.pupgui2;"
                + " else exec plasma-discover --search ProtonUp-Qt; fi") }
            FButton { text: "Open folder"; onClicked: {
                // one shell command, so the folder exists before xdg-open runs
                const d = sh.q(p.root + "/compatibilitytools.d")
                sh.launch("mkdir -p " + d + " && exec xdg-open " + d)
            } }
        }
    }

    SectionLabel { text: "Tools"; visible: p.root !== "" }
    SettingCard {
        visible: p.root !== ""
        icon: "edit-clear-history-symbolic"; title: "Shader cache"; description: (p.shader && p.shader !== "0" ? p.shader : "Empty") + " · Steam rebuilds it automatically when games start"
        FButton { text: "Open folder"; onClicked: sh.launch("xdg-open " + sh.q(p.root + "/steamapps/shadercache")) }
    }
    SettingCard {
        icon: "utilities-terminal-symbolic"; title: "Launch options builder"; description: "Build the text for Properties → Launch options"
        clickable: true; onClicked: app.go("launchopts")
    }
    SettingCard { icon: "input-gamepad-symbolic"; title: "Controller settings"; description: "Steam Input configuration"; external: true; clickable: true; onClicked: p.steam("steam://open/settings/controller") }
}
