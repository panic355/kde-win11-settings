import QtQuick

// Reads and edits a simple "key=value" / bare-"flag" config file (MangoHud, vkBasalt).
// Unknown lines and comments are kept as they are. Saves are debounced.
QtObject {
    id: cf
    property string path              // may start with ~/
    property string sep: "="
    property var lines: []
    property bool loaded: false
    property bool exists: false
    signal saved()

    function p(x) { return x.startsWith("~/") ? "\"$HOME\"/" + sh.q(x.slice(2)) : sh.q(x) }
    function load() {
        sh.run("cat " + p(path) + " 2>/dev/null", (o, code) => {
            exists = code === 0
            const l = o.split("\n")
            if (l.length && l[l.length - 1] === "") l.pop()
            lines = l
            loaded = true
            // apply edits made before the file finished loading
            const q = pending; pending = []
            q.forEach(e => set(e[0], e[1]))
        })
    }
    property var pending: []
    Component.onCompleted: load()
    function keyOf(l) {
        const t = l.trim()
        if (!t || t.startsWith("#") || t.startsWith("[")) return ""
        const i = t.indexOf("=")
        return (i < 0 ? t : t.slice(0, i)).trim()
    }
    // undefined = not set, "" = bare flag, otherwise the value
    function get(key) {
        for (let i = lines.length - 1; i >= 0; i--) {
            if (keyOf(lines[i]) !== key) continue
            const t = lines[i].trim(), j = t.indexOf("=")
            return j < 0 ? "" : t.slice(j + 1).trim()
        }
        return undefined
    }
    function has(key) { return get(key) !== undefined }
    // value null/undefined removes the key, "" writes a bare flag
    function set(key, value) {
        if (!loaded) { pending = pending.concat([[key, value]]); return }
        const out = lines.filter(l => keyOf(l) !== key)
        if (value !== null && value !== undefined) out.push(value === "" ? key : key + sep + value)
        lines = out
        saveTimer.restart()
    }
    property Timer saveTimer: Timer { interval: 350; onTriggered: cf.save() }
    // leaving the page destroys this object: write a pending change now instead of losing it
    Component.onDestruction: if (saveTimer.running) { saveTimer.stop(); save() }
    function save() {
        const dir = path.slice(0, path.lastIndexOf("/"))
        sh.run("mkdir -p " + p(dir) + " && printf '%s\\n' " + sh.q(lines.join("\n")) + " > " + p(path), (o, code, err) => {
            if (code === 0) { exists = true; saved() }
            else console.warn("couldn't save", path, err)
        })
    }
    // a pending debounced save would otherwise rewrite the old lines right after the delete
    function reset() { saveTimer.stop(); pending = []; loaded = false; sh.run("rm -f " + p(path), () => load()) }
    function open() { sh.launch("xdg-open " + p(path)) }
}
