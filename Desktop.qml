import QtQuick

// Which desktop the app is running on, so settings that only exist on one of them can say so.
//   kind: "kde" | "hyprland" | "other"   ("" until detected: everything counts as available)
// Detected from the session's environment; `--desktop=kde|hyprland|other` overrides it (testing).
QtObject {
    id: desk
    property string kind: ""
    property string version: ""
    readonly property bool isKde: kind === "kde"
    readonly property bool isHyprland: kind === "hyprland"
    readonly property string name: isKde ? "KDE Plasma" : isHyprland ? "Hyprland" : kind === "other" ? "this desktop" : ""

    // Hyprland: helpers/hypr.py does monitors, wallpaper and night light; `hypr` is its state
    // (config flavour, whether the main config loads our file, daemons, night light)
    readonly property string hyprHelper: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("helpers/hypr.py").toString().replace(/^file:\/\//, "")))
    readonly property string superTap: "python3 -I " + sh.q(decodeURIComponent(Qt.resolvedUrl("helpers/super-tap.py").toString().replace(/^file:\/\//, "")))
    property var hypr: ({})
    function refreshHypr(cb) {
        if (!isHyprland) return
        sh.run(hyprHelper + " state", o => { try { hypr = JSON.parse(o) } catch (e) {} if (cb) cb() })
    }

    // a setting tagged `requires: "kde"` / `"hyprland"` / `"kde,hyprland"` works only there
    function supports(req) { return !req || kind === "" || String(req).split(",").indexOf(kind) >= 0 }
    function label(req) {
        return String(req).split(",").map(r => r === "kde" ? "KDE Plasma" : r === "hyprland" ? "Hyprland" : r).join(" or ")
    }

    // from an environment line "XDG_CURRENT_DESKTOP|HYPRLAND_INSTANCE_SIGNATURE|DESKTOP_SESSION"
    function classify(line) {
        const f = String(line).split("|")
        const cur = (f[0] || "").toLowerCase(), sig = f[1] || "", ses = (f[2] || "").toLowerCase()
        // XDG_CURRENT_DESKTOP first: a terminal in a nested Hyprland on KDE has a signature too
        if (/(^|:)hyprland(:|$)/.test(cur)) return "hyprland"
        if (/(^|:)kde(:|$)/.test(cur)) return "kde"
        if (sig || ses.indexOf("hyprland") >= 0) return "hyprland"
        if (ses.indexOf("plasma") >= 0) return "kde"
        return "other"
    }

    function detect(override) {
        if (override === "kde" || override === "hyprland" || override === "other") { kind = override; return }
        sh.run("echo \"$XDG_CURRENT_DESKTOP|$HYPRLAND_INSTANCE_SIGNATURE|$DESKTOP_SESSION\";"
             + " if [ -n \"$HYPRLAND_INSTANCE_SIGNATURE\" ]; then hyprctl version -j 2>/dev/null | sed -n 's/.*\"tag\": *\"\\([^\"]*\\)\".*/\\1/p' | head -1;"
             + " else plasmashell --version 2>/dev/null | awk '{print $2}'; fi", o => {
            const l = o.split("\n")
            kind = classify(l[0])
            version = (l[1] || "").trim()
            refreshHypr()
        })
    }
}
