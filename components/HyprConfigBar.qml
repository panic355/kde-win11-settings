import QtQuick

// Hyprland: settings saved from the app live in ~/.config/hypr/kde-win11-settings.lua (or .conf).
// Until the main Hyprland config loads that file they're lost when Hyprland restarts, so say so
// and offer to add the one line that loads it.
InfoBar {
    id: bar
    readonly property var st: typeof desk === "undefined" ? ({}) : desk.hypr
    property string error: ""
    visible: typeof desk !== "undefined" && desk.isHyprland && st.hasSaved === true && st.included === false
    severity: error ? "error" : "warning"
    title: error ? "Couldn't update your Hyprland config" : "Not loaded when Hyprland starts"
    message: error || ("These changes work now, but your Hyprland config doesn't load them yet, so they're gone after a restart. "
                       + "Adds one line to " + String(st.main || "hyprland.lua").split("/").pop() + " that loads " + String(st.managed || "").split("/").pop() + ".")
    FButton {
        text: "Load at startup"; accent: true
        onClicked: sh.run(desk.hyprHelper + " include", (o, code, err) => {
            bar.error = code === 0 ? "" : ((err || o).trim() || "exit code " + code)
            desk.refreshHypr()
        })
    }
}
