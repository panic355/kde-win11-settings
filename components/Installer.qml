import QtQuick

// Installs a tool from the best available source:
//   1. official repos   → pkexec pacman (KDE password dialog, runs inside the app)
//   2. Flathub          → flatpak install
//   3. AUR              → opens a terminal running paru/yay so the build can be reviewed
//   4. otherwise        → Discover search
// tool = { name, pkgs: "main lib32-companion …", fp: "flatpak.app.id" }
QtObject {
    id: ins
    property var state: ({})      // tool name -> { busy, source } | { done } | { error }
    property string helper: ""     // AUR helper
    property string terminal: ""       // command that starts it (may be "flatpak run …")
    property string terminalKind: ""   // which terminal it is, for its command-line flags
    property string terminalName: ""   // display name, e.g. "Konsole"
    signal finished(string name, bool ok)

    // The terminal the way KDE picks it: $TERMINAL, then the default terminal app chosen in
    // System Settings › Default Applications (kdeglobals), then Konsole, then whatever is installed.
    Component.onCompleted: detect()
    function detect() {
        sh.run("for h in paru yay; do command -v $h >/dev/null && { echo h=$h; break; }; done;"
             + " cmd=; name=;"
             + " if [ -n \"$TERMINAL\" ] && command -v \"${TERMINAL%% *}\" >/dev/null; then cmd=$TERMINAL; fi;"
             + " if [ -z \"$cmd\" ]; then svc=$(kreadconfig6 --file kdeglobals --group General --key TerminalService 2>/dev/null);"
             + "   if [ -n \"$svc\" ]; then for d in \"${XDG_DATA_HOME:-$HOME/.local/share}/applications\" \"$HOME/.local/share/flatpak/exports/share/applications\" /var/lib/flatpak/exports/share/applications /usr/local/share/applications /usr/share/applications; do"
             + "     f=\"$d/$svc\"; [ -f \"$f\" ] || continue;"
             + "     cmd=$(sed -n 's/^Exec=//p' \"$f\" | head -1 | sed 's/ *%[a-zA-Z]//g'); name=$(sed -n 's/^Name=//p' \"$f\" | head -1); break; done; fi;"
             + "   if [ -z \"$cmd\" ]; then app=$(kreadconfig6 --file kdeglobals --group General --key TerminalApplication 2>/dev/null); [ -n \"$app\" ] && command -v \"${app%% *}\" >/dev/null && cmd=$app; fi;"
             + " fi;"
             + " if [ -z \"$cmd\" ]; then for t in konsole ghostty kitty alacritty foot wezterm ptyxis gnome-terminal kgx xfce4-terminal xterm; do command -v $t >/dev/null && { cmd=$t; break; }; done; fi;"
             + " echo \"t=$cmd\"; echo \"n=$name\"", o => {
            let t = "", n = ""
            o.trim().split("\n").forEach(l => {
                if (l.startsWith("h=")) helper = l.slice(2)
                if (l.startsWith("t=")) t = l.slice(2).trim()
                if (l.startsWith("n=")) n = l.slice(2).trim()
            })
            terminal = t
            terminalKind = kindOf(t)
            terminalName = n || names[terminalKind] || (t ? t.split(" ")[0].split("/").pop() : "")
        })
    }
    readonly property var names: ({ konsole: "Konsole", ghostty: "Ghostty", kitty: "kitty", alacritty: "Alacritty", foot: "foot", wezterm: "WezTerm",
                                    ptyxis: "Ptyxis", "gnome-terminal": "GNOME Terminal", kgx: "Console", "xfce4-terminal": "Xfce Terminal", xterm: "XTerm" })
    // "flatpak run com.mitchellh.ghostty" → ghostty, "/usr/bin/konsole" → konsole
    function kindOf(cmd) {
        const c = cmd.toLowerCase()
        for (const k of Object.keys(names)) if (new RegExp("(^|[/. ])" + k.replace("-", "\\-") + "($|[ .])").test(c)) return k
        return ""
    }

    function setState(name, v) { const s = Object.assign({}, state); s[name] = v; state = s }

    // cb({ kind: "pacman" | "flatpak" | "aur" | "discover", pkgs, label })
    function resolve(t, cb) {
        const pk = (t.pkgs || "").split(" ").filter(x => x)
        sh.run("command -v pacman >/dev/null || exit 3; for p in " + (pk.map(sh.q).join(" ") || "''") + "; do [ -n \"$p\" ] && pacman -Si \"$p\" >/dev/null 2>&1 && printf '%s ' \"$p\"; done", (o, code) => {
            const repo = o.trim().split(" ").filter(x => x)
            if (pk.length && repo.includes(pk[0])) cb({ kind: "pacman", pkgs: repo, label: "official repositories" })
            else if (t.fp) cb({ kind: "flatpak", label: "Flathub" })
            else if (code !== 3 && helper && terminal && pk.length) cb({ kind: "aur", pkgs: pk, label: "AUR (" + helper + ")" })
            else cb({ kind: "discover", label: "Discover" })
        })
    }

    // `args` (already shell-quoted) become $1, $2… of `inner` — the only reliable way to hand
    // values to the terminal's shell (it doesn't inherit our shell's variables)
    function termCmd(inner, args) {
        const q = sh.q(inner) + " sh" + (args ? " " + args : "")
        const t = terminal
        switch (terminalKind) {
        // its launcher entry asks for single-instance mode; we need our own window to wait on
        case "ghostty": return t.replace(/\s+--gtk-single-instance=\S+/g, "") + " --gtk-single-instance=false -e sh -c " + q
        case "konsole": return t + " --nofork -e sh -c " + q
        case "kitty": case "foot": return t + " sh -c " + q
        case "wezterm": return t + " start --always-new-process -- sh -c " + q
        case "ptyxis": case "gnome-terminal": case "kgx": return t + " -- sh -c " + q
        case "xfce4-terminal": return t + " -x sh -c " + q
        default: return t + " -e sh -c " + q
        }
    }
    // Shell snippet that runs `inner` in a terminal window and only finishes when `inner` has
    // finished. Some terminals return immediately (they hand the window to a running
    // instance), so `inner` also drops a marker file and we wait for that (max 2 h).
    function terminalAndWait(inner) {
        // the marker path goes in as $1; the snippet keeps the terminal's exit status
        return "m=\"${XDG_RUNTIME_DIR:-/tmp}/kws-term.$$\"; rm -f \"$m\"; start=$(date +%s); "
             + termCmd(inner + "; touch \"$1\"", "\"$m\"") + "; tcode=$?; "
             + "if [ $tcode -eq 0 ] && [ $(( $(date +%s) - start )) -lt 3 ]; then i=0; while [ ! -e \"$m\" ] && [ $i -lt 7200 ]; do sleep 1; i=$((i+1)); done; fi; "
             + "rm -f \"$m\"; (exit $tcode)"
    }

    function install(t, cb) {
        // mark busy right away: resolving takes a moment and a double-click must not start
        // two installs (and two password prompts)
        if ((state[t.name] || {}).busy) return
        setState(t.name, { busy: true, source: "…" })
        resolve(t, m => {
            if (m.kind === "discover") {
                setState(t.name, {})
                sh.launch("plasma-discover --search " + sh.q(t.name))
                if (cb) cb(false)
                return
            }
            setState(t.name, { busy: true, source: m.label })
            let run, check
            if (m.kind === "pacman") {
                run = sh.agent + "pkexec pacman -S --needed --noconfirm " + m.pkgs.map(sh.q).join(" ")
                check = "pacman -Q " + sh.q(m.pkgs[0])
            } else if (m.kind === "flatpak") {
                run = "flatpak install -y --noninteractive flathub " + sh.q(t.fp)
                check = "flatpak info " + sh.q(t.fp)
            } else {
                run = terminalAndWait(helper + " -S --needed " + m.pkgs.map(sh.q).join(" ") + "; echo; printf 'Done. Press Enter to close.'; read _")
                check = "pacman -Q " + sh.q(m.pkgs[0])
            }
            // success = the package is actually there afterwards (terminal exit codes say nothing)
            // the package must really be there afterwards; a failed check is never a success,
            // even when the command itself exited 0 (e.g. a terminal window)
            sh.run("out=$( { " + run + " ; } 2>&1); code=$?; " + check + " >/dev/null 2>&1 && exit 0; echo \"$out\" | tail -2; [ $code -eq 0 ] && exit 1; exit $code", (o, code) => {
                const ok = code === 0
                const msg = code === 126 || code === 127 || /dismissed|Not authorized/i.test(o) ? "Cancelled" : (o.trim().split("\n").pop() || "Install failed")
                setState(t.name, ok ? { done: true } : { error: msg })
                finished(t.name, ok)
                if (cb) cb(ok)
            })
        })
    }
}
