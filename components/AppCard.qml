import QtQuick

// A card for an outside app: "Open" when it's installed, "Install" (shared Installer) when not.
SettingCard {
    id: c
    property string tool                 // display name, e.g. "Piper"
    property string cmd                  // command to look for and to start
    property string pkg                  // package(s) to install, "main extra"
    property string fp: ""               // Flatpak app id, if there is one
    property string what: ""             // description when installed
    property bool installed: false
    readonly property var st: installer.state[tool] || {}
    function check() {
        sh.run("command -v " + sh.q(cmd) + " >/dev/null" + (fp ? " || flatpak info " + sh.q(fp) + " >/dev/null 2>&1" : ""), (o, code) => installed = code === 0)
    }
    Component.onCompleted: check()
    description: st.busy ? "Installing " + tool + "…" : st.error ? "Couldn't install: " + st.error
               : installed ? what : what + (what ? " · " : "") + tool + " isn't installed"
    FButton {
        text: c.installed ? "Open" : c.st.busy ? "Installing…" : "Install " + c.tool
        accent: !c.installed
        enabled: !c.st.busy
        onClicked: {
            if (c.installed) sh.launchFirst([c.cmd].concat(c.fp ? ["flatpak run " + c.fp] : []))
            else installer.install({ name: c.tool, pkgs: c.pkg, fp: c.fp }, ok => c.check())
        }
    }
}
