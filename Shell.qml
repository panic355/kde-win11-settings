import QtQuick
import org.kde.plasma.plasma5support as P5

// Runs shell commands asynchronously via Plasma's "executable" data engine.
// usage: sh.run("cmd", (stdout, exitCode, stderr) => { ... })
P5.DataSource {
    id: root
    engine: "executable"
    property var callbacks: ({})
    property int counter: 0

    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }

    function run(cmd, cb) {
        counter++
        const key = cmd + " #" + counter
        callbacks[key] = cb
        connectSource(key)
    }
    // pkexec / NetworkManager ask for your password through a polkit agent. Plasma runs one;
    // Hyprland and other desktops often don't, and then every such prompt fails. Start KDE's.
    // (by process name: a full-command-line match would find this very shell, whose line
    // contains the agent's path)
    readonly property string agent: "pgrep -x 'polkit-kde-auth|hyprpolkitagent|polkit-gnome-au|lxpolkit|polkit-mate-aut' >/dev/null"
        + " || { [ -x /usr/lib/polkit-kde-authentication-agent-1 ] && setsid -f /usr/lib/polkit-kde-authentication-agent-1 >/dev/null 2>&1 && sleep 1; }; "
    // Fire and forget, detached so long-running GUIs don't block the engine. The whole
    // command runs in its own shell, so fallbacks like "a || b" work (setsid alone always
    // reports success, which hid them).
    function launch(cmd) { run("setsid -f sh -c " + q(cmd) + " >/dev/null 2>&1", null) }
    // Start the first program in `progs` that is installed (each entry is a full command line).
    function launchFirst(progs) {
        launch(progs.map(c => "command -v " + c.split(" ")[0] + " >/dev/null && exec " + c).join(" || ") + " || exit 127")
    }
    // Shell function `dec` that undoes %XX URL encoding (paths Plasma stores as file:// URLs).
    // Prefix a command with sh.decFn to use it.
    readonly property string decFn: "dec(){ case \"$1\" in *%[0-9A-Fa-f][0-9A-Fa-f]*) printf '%b' \"$(printf '%s' \"$1\" | sed -e 's/\\\\/\\\\\\\\/g' -e 's/%\\([0-9A-Fa-f][0-9A-Fa-f]\\)/\\\\x\\1/g')\";; *) printf '%s' \"$1\";; esac; };"
    // file:// URL for a local path; encodes characters like # ? % that would break a URL
    function url(path) {
        if (!path) return ""
        return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
    }
    function kcm(name) { launch("systemsettings " + name) }
    function writeConfig(file, group, key, value, type) {
        let c = "kwriteconfig6 --notify --file " + q(file) + " --group " + q(group) + " --key " + q(key)
        if (type) c += " --type " + type
        run(c + " " + q(value), null)
    }
    function readConfig(file, group, key, def, cb) {
        run("kreadconfig6 --file " + q(file) + " --group " + q(group) + " --key " + q(key) + " --default " + q(def),
            out => cb(out.trim()))
    }

    onNewData: (source, data) => {
        const cb = callbacks[source]
        delete callbacks[source]
        disconnectSource(source)
        // The page that issued the command may already be gone; its callback then fails
        // harmlessly. Log failures anyway so real bugs in callbacks don't vanish.
        if (cb) {
            try { cb(data["stdout"] || "", data["exit code"], data["stderr"] || "") }
            catch (e) { if (!/Invalid write to global property|of null/.test(String(e))) console.warn("sh callback failed for", source.slice(0, 80), ":", e) }
        }
    }
}
