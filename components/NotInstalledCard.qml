import QtQuick

// Shown on a tool's page when the tool isn't installed; installs it via the shared Installer.
SettingCard {
    id: c
    property string tool
    property string pkg            // "main lib32-companion …"
    property string fp: ""         // Flatpak app id, if there is one
    property string source: ""
    readonly property var t: ({ name: tool, pkgs: pkg, fp: fp })
    readonly property var st: installer.state[tool] || {}
    // only look up where it would install from when the card is actually shown
    property bool resolved: false
    function resolveIfShown() { if (visible && !resolved) { resolved = true; installer.resolve(t, m => source = m.label) } }
    onVisibleChanged: resolveIfShown()
    Component.onCompleted: resolveIfShown()

    icon: "data-warning"
    title: tool + " isn't installed"
    description: st.busy ? "Installing from " + st.source + "…"
               : st.error ? "Couldn't install: " + st.error
               : "Settings are saved but have no effect until it's installed" + (source ? " · installs from " + source : "")
    FButton {
        text: c.st.busy ? "Installing…" : "Install " + c.tool
        enabled: !c.st.busy
        accent: true
        onClicked: installer.install(c.t, ok => { if (ok) app.reload() })
    }
}
