import QtQuick

// Sets VAR=value for the whole session via ~/.config/environment.d (takes effect at next sign-in).
SettingCard {
    id: c
    property string varName
    property string value: "1"
    property string fileName: varName.toLowerCase()
    property bool on: false
    readonly property string file: "\"$HOME\"/.config/environment.d/" + fileName + ".conf"
    icon: "globe-symbolic"
    description: error || "Applies to every Vulkan game. Takes effect after you sign out and back in."
    property bool touched: false       // user changed it before the initial read returned
    property string error: ""
    // -F: the line is literal text, not a regex
    Component.onCompleted: sh.run("grep -qxF " + sh.q(varName + "=" + value) + " " + file, (o, code) => { if (!touched) on = code === 0 })
    Toggle {
        checked: c.on
        accessibleName: c.title
        onToggled: v => {
            c.touched = true
            c.on = v
            sh.run(v ? "mkdir -p \"$HOME\"/.config/environment.d && printf '%s\\n' " + sh.q(c.varName + "=" + c.value) + " > " + c.file
                     : "rm -f " + c.file, (o, code, err) => {
                if (code !== 0) { c.on = !v; c.error = (err || o).trim() || "Couldn't save the setting" }
                else c.error = ""
            })
        }
    }
}
