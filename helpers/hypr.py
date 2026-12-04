#!/usr/bin/env python3
"""Hyprland support: monitors, wallpaper (hyprpaper) and night light (hyprsunset).

Changes apply live through hyprctl. Saved changes go to files the app owns:
  ~/.config/kde-win11-settings/hyprland.json        what the app has set (source of truth)
  ~/.config/hypr/kde-win11-settings.lua | .conf     generated from it: monitor rules, autostart
  ~/.config/hypr/hyprpaper.conf                     only the block between our markers
Your own hyprland.lua/.conf is never edited, except by `include`, which adds one line that
loads our file (the app only runs that when you press the button for it).

  hypr.py state                                   → JSON: config flavour, files, daemons, night light
  hypr.py monitors                                → JSON: monitors in the Display page's shape
  hypr.py monitor NAME MODE POS SCALE TRANSFORM VRR [save]
  hypr.py wallpapers                              → JSON: per monitor { name, x, y, w, h, path, fit }
  hypr.py wallpaper MONITORS PATH FIT [save]      MONITORS: comma separated, or * for all
  hypr.py nightlight on|off TEMP [START END]      START/END like 21:00 07:00: on a schedule (hyprsunset.conf)
  hypr.py smarttab on|off                         Super taps hide/restore a fullscreen game (super-tap.py)
  hypr.py smarttab-fallback KIND VALUE            what Super does otherwise: exec CMD | dispatch LUA | none -
  hypr.py include
  hypr.py look-get | look JSON | look-reset general.col.active_border   window look (gaps, corners, blur…)
  hypr.py cursor THEME SIZE
  hypr.py notifications-start swaync              start it now and at login (for Do not disturb)
  hypr.py printscreen on|off                      Print Screen → hyprshot (region; Shift: screen; Alt: window)
  hypr.py ii-colors MODE|- ACCENT|clear|-             illogical-impulse: light/dark, accent (its switcher)
  hypr.py autostart on|off                        run the XDG startup apps when Hyprland starts
  hypr.py idle '{"lock":300,"screenOff":600,"sleep":0}'   seconds, 0 = never (hypridle.conf, hyprlock)
Keyboard and mouse options (input.py uses set_input) are kept in the same state and file.
"""
import fcntl, glob, json, os, re, shlex, shutil, subprocess, sys, tempfile, time

CONF = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
HYPR = os.path.join(CONF, "hypr")
STATE = os.path.join(CONF, "kde-win11-settings", "hyprland.json")
PAPER = os.path.join(HYPR, "hyprpaper.conf")
BEGIN, END = "# >>> kde-win11-settings: written by Settings (Fluent), edits here are replaced", "# <<< kde-win11-settings"
FITS = ("cover", "contain", "fill", "tile")


def hyprctl(*args, check=False):
    r = subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=10)
    out = (r.stdout + r.stderr).strip()
    if check and (r.returncode != 0 or out.lower().startswith(("unknown request", "error", "invalid", "couldn't"))):
        raise RuntimeError(out or "hyprctl failed")
    return out


def running(name):
    return subprocess.run(["pgrep", "-x", name], capture_output=True).returncode == 0


def flavour():
    """'lua' for Hyprland's Lua config (0.55+), 'conf' for the older hyprland.conf."""
    if os.path.exists(os.path.join(HYPR, "hyprland.lua")):
        return "lua"
    if os.path.exists(os.path.join(HYPR, "hyprland.conf")):
        return "conf"
    return "lua" if " eval " in hyprctl("--help") else "conf"


def main_config():
    f = flavour()
    return os.path.join(HYPR, "hyprland." + f)


def managed():
    return os.path.join(HYPR, "kde-win11-settings." + flavour())


def include_line():
    return 'pcall(require, "kde-win11-settings")' if flavour() == "lua" else "source = " + managed()


def load_state():
    try:
        return json.load(open(STATE))
    except (OSError, ValueError):
        return {"monitors": {}, "wallpapers": {}, "nightlight": {"on": False, "temp": 4500}}


def atomic_write(path, text):
    path = os.path.realpath(path)          # dotfiles symlinks (stow…): edit the target, keep the link
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".kws-")
    try:
        with os.fdopen(fd, "w") as f:
            f.write(text)
        if os.path.exists(path):
            shutil.copymode(path, tmp)
        else:
            mask = os.umask(0); os.umask(mask); os.chmod(tmp, 0o666 & ~mask)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


SUPER_TAP = os.path.join(os.path.dirname(os.path.abspath(__file__)), "super-tap.py")
AUTOSTART = os.path.join(os.path.dirname(os.path.abspath(__file__)), "autostart.py")
SMART_KEY = "SUPER + Super_L"


def to_lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, dict):
        return "{ " + ", ".join("%s = %s" % (k, to_lua(x)) for k, x in sorted(v.items())) + " }"
    if isinstance(v, (list, tuple)):
        return "{ " + ", ".join(to_lua(x) for x in v) + " }"
    return lua_str(v)


INPUT_KEYS = {"kb_layout": str, "kb_variant": str, "kb_options": str, "repeat_rate": int, "repeat_delay": int,
              "numlock_by_default": bool, "sensitivity": float, "accel_profile": str, "natural_scroll": bool,
              "scroll_factor": float, "left_handed": bool}
TOUCHPAD_KEYS = {"tap_to_click": bool, "natural_scroll": bool, "disable_while_typing": bool, "scroll_factor": float}
CONF_NAMES = {"tap_to_click": "tap-to-click"}         # hyprlang's spelling


def check_input(opts):
    for k, v in opts.items():
        if k == "touchpad" and isinstance(v, dict):
            check_input_keys(v, TOUCHPAD_KEYS)
        else:
            check_input_keys({k: v}, INPUT_KEYS)


def check_input_keys(d, allowed):
    for k, v in d.items():
        t = allowed.get(k)
        if t is None:
            raise ValueError("unknown input option: " + k)
        if t is bool and not isinstance(v, bool) or t is not bool and (isinstance(v, bool) or not isinstance(v, (int, float) if t is not str else str)):
            raise ValueError("wrong value for input option " + k)
        if t is str and not re.fullmatch(r"[A-Za-z0-9_,:()+.-]*", v):
            raise ValueError("input option %s can only hold xkb names" % k)


def input_conf_lines(inp, prefix="input:"):
    out = []
    for k, v in sorted(inp.items()):
        if isinstance(v, dict):
            out += input_conf_lines(v, prefix + k + ":")
        else:
            out.append("%s%s = %s" % (prefix, CONF_NAMES.get(k, k), ("true" if v else "false") if isinstance(v, bool) else v))
    return out


def set_input(opts):
    """Apply Hyprland `input` options now and keep them in our config (later ones win over the
    same options in your own config, which loads our file at the end)."""
    check_input(opts)
    if flavour() == "lua":
        hyprctl("eval", "hl.config({ input = %s })" % to_lua(opts), check=True)
    else:
        for line in input_conf_lines(opts):
            k, v = line.split(" = ", 1)
            hyprctl("keyword", k, v, check=True)
    st = load_state()
    inp = st.setdefault("input", {})
    for k, v in opts.items():
        if isinstance(v, dict):
            inp.setdefault(k, {}).update(v)
        else:
            inp[k] = v
    save_state(st)


# ---- window look (Personalization) ---------------------------------------------------------------
COLOR = r"rgba?\([0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?\)"
LOOK_KEYS = {("general", "gaps_in"): int, ("general", "gaps_out"): int, ("general", "col", "active_border"): "color",
             ("decoration", "rounding"): int, ("decoration", "blur", "enabled"): bool, ("animations", "enabled"): bool,
             ("general", "layout"): ("dwindle", "master", "scrolling"), ("input", "follow_mouse"): int,
             ("cursor", "zoom_factor"): float}
# Hyprland's own defaults, for turning one of ours off when your config doesn't load our file
LOOK_DEFAULTS = {("general", "col", "active_border"): {"colors": ["rgba(33ccffee)", "rgba(00ff99ee)"], "angle": 45}}


def flatten(d, path=()):
    for k, v in d.items():
        if isinstance(v, dict):
            yield from flatten(v, path + (k,))
        else:
            yield path + (k,), v


def nest(pairs):
    out = {}
    for path, v in pairs:
        d = out
        for k in path[:-1]:
            d = d.setdefault(k, {})
        d[path[-1]] = v
    return out


def check_look(opts):
    for path, v in flatten(opts):
        t = LOOK_KEYS.get(path)
        if t is None:
            raise ValueError("unknown option: " + ".".join(path))
        if t is float:
            if isinstance(v, bool) or not isinstance(v, (int, float)) or not 1 <= v <= 10:
                raise ValueError("wrong value for " + ".".join(path))
        elif isinstance(t, tuple):
            if v not in t:
                raise ValueError(".".join(path) + " must be one of " + ", ".join(t))
        elif t == "color":
            if not (isinstance(v, str) and re.fullmatch(COLOR, v)):
                raise ValueError("colors look like rgb(0078d4)")
        elif t is bool and not isinstance(v, bool) or t is int and (isinstance(v, bool) or not isinstance(v, int) or not 0 <= v <= 100):
            raise ValueError("wrong value for " + ".".join(path))


def set_look(opts):
    check_look(opts)
    if flavour() != "lua":
        raise RuntimeError("needs Hyprland 0.55 or newer (Lua config)")
    hyprctl("eval", "hl.config(%s)" % to_lua(opts), check=True)
    st = load_state()
    st["look"] = nest(list(flatten(st.get("look", {}))) + list(flatten(opts)))
    save_state(st)


def reset_look(dotted):
    """Stop setting one option: your config's value comes back (Hyprland's default if your config
    doesn't load our file, since then we can't reload it)."""
    path = tuple(dotted.split("."))
    if path not in LOOK_KEYS:
        raise ValueError("unknown option: " + dotted)
    st = load_state()
    st["look"] = nest([(p, v) for p, v in flatten(st.get("look", {})) if p != path])
    save_state(st)
    if included():
        hyprctl("reload", "config-only", check=True)
    elif path in LOOK_DEFAULTS:
        hyprctl("eval", "hl.config(%s)" % to_lua(nest([(path, LOOK_DEFAULTS[path])])), check=True)


def look():
    def opt(name):
        try:
            o = json.loads(hyprctl("getoption", name, "-j"))
        except ValueError:
            return None
        return next((o[k] for k in ("int", "bool", "float", "css", "gradient", "str") if k in o), None)
    first = lambda css: int(str(css or "0").split()[0])
    saved = dict(flatten(load_state().get("look", {})))
    return {"gapsIn": first(opt("general:gaps_in")), "gapsOut": first(opt("general:gaps_out")),
            "rounding": opt("decoration:rounding") or 0, "blur": bool(opt("decoration:blur:enabled")),
            "animations": bool(opt("animations:enabled")), "activeBorder": opt("general:col.active_border") or "",
            "accentBorder": saved.get(("general", "col", "active_border"), ""),
            "layout": opt("general:layout") or "dwindle", "followMouse": opt("input:follow_mouse"),
            "zoom": float(opt("cursor:zoom_factor") or 1)}


# ---- cursor ----------------------------------------------------------------------------------------
def set_cursor(theme, size):
    size = int(size)
    if not (8 <= size <= 256) or not re.fullmatch(r"[A-Za-z0-9_.+ -]+", theme):
        raise ValueError("bad cursor theme or size")
    hyprctl("setcursor", theme, str(size), check=True)     # also syncs gsettings (cursor:sync_gsettings_theme)
    st = load_state()
    st["cursor"] = {"theme": theme, "size": size}
    save_state(st)


def cursor_lines(st):
    c = st.get("cursor")
    if not c:
        return []
    return ["hl.env(%s, %s)" % (lua_str(k), lua_str(v)) for k, v in
            (("XCURSOR_THEME", c["theme"]), ("XCURSOR_SIZE", c["size"]), ("HYPRCURSOR_THEME", c["theme"]), ("HYPRCURSOR_SIZE", c["size"]))]


# ---- screen off, lock and sleep (hypridle) ----------------------------------------------------------
IDLE = os.path.join(HYPR, "hypridle.conf")
LOCK_CONF = os.path.join(HYPR, "hyprlock.conf")
HYPRLOCK_DEFAULT = """# Written by Settings (Fluent) because there was no hyprlock.conf; edit it as you like.
background {
    monitor =
    color = rgba(20, 20, 24, 1.0)
}
label {
    monitor =
    text = $TIME
    font_size = 72
    color = rgba(255, 255, 255, 1.0)
    position = 0, 120
    halign = center
    valign = center
}
input-field {
    monitor =
    size = 320, 52
    outline_thickness = 2
    placeholder_text = Password
    fade_on_empty = false
    position = 0, -40
    halign = center
    valign = center
}
"""


def dpms_cmd(action):
    if flavour() == "lua":
        return "hyprctl dispatch 'hl.dsp.dpms({ action = \"%s\" })'" % action
    return "hyprctl dispatch dpms " + action


def idle_lines(idle):
    lock, off, sleep = (int(idle.get(k) or 0) for k in ("lock", "screenOff", "sleep"))
    if not (lock or off or sleep):
        return []
    lines = []
    if lock:          # only then: otherwise your own lock_cmd (swaylock, a shell's lock…) stays
        lines += ["general {", "    lock_cmd = pidof hyprlock || hyprlock", "    before_sleep_cmd = loginctl lock-session",
                  "    after_sleep_cmd = " + dpms_cmd("on"), "}"]
    if lock:
        lines += ["listener {", "    timeout = %d" % lock, "    on-timeout = loginctl lock-session", "}"]
    if off:
        lines += ["listener {", "    timeout = %d" % off, "    on-timeout = " + dpms_cmd("off"), "    on-resume = " + dpms_cmd("on"), "}"]
    if sleep:
        lines += ["listener {", "    timeout = %d" % sleep, "    on-timeout = systemctl suspend", "}"]
    return lines


II_IDLE_CMDS = {"lock": ("loginctl lock-session", None),
                "screenOff": ("hyprctl dispatch 'hl.dsp.dpms({ action = \"disable\" })'", "hyprctl dispatch 'hl.dsp.dpms({ action = \"enable\" })'"),
                "sleep": ("systemctl suspend || loginctl suspend", None)}
OFF = "#kws-off "        # how a timer turned to "Never" is kept (commented out, to come back later)


def idle_kind(block):
    t = "\n".join(block)
    return "screenOff" if "dpms" in t else "sleep" if "suspend" in t else "lock" if "lock-session" in t or "lock" in t else None


def idle_blocks(lines):
    """[(start, end, kind)] for each listener { … } (also ones commented out by us)."""
    out, i = [], 0
    while i < len(lines):
        if re.match(r"^\s*(%s)?\s*listener\s*\{" % re.escape(OFF), lines[i]):
            j = i
            while j < len(lines) and not re.match(r"^\s*(%s)?\s*\}" % re.escape(OFF), lines[j]):
                j += 1
            out.append((i, j, idle_kind(lines[i:j + 1])))
            i = j
        i += 1
    return out


def ii_idle_state():
    lines = open(IDLE).read().splitlines() if os.path.exists(IDLE) else []
    out = {"lock": 0, "screenOff": 0, "sleep": 0}
    for a, b, kind in idle_blocks(lines):
        if kind and not lines[a].lstrip().startswith(OFF.strip()):
            m = next((re.search(r"timeout\s*=\s*(\d+)", l) for l in lines[a:b + 1] if re.search(r"^\s*timeout\s*=", l)), None)
            if m:
                out[kind] = int(m.group(1))
    return out


def set_idle_ii(idle):
    """Edit ii's own hypridle.conf timers in place (its lock is its own Quickshell lock)."""
    text = open(IDLE).read() if os.path.exists(IDLE) else ""
    if BEGIN in text and END in text:          # an earlier block of ours: not wanted next to ii's
        text = (text[:text.index(BEGIN)] + text[text.index(END) + len(END):]).rstrip("\n") + "\n"
    lines = text.splitlines()
    done = set()
    for a, b, kind in reversed(idle_blocks(lines)):
        if kind not in idle or kind in done:
            continue
        done.add(kind)
        v = idle[kind]
        block = [l[len(OFF):] if l.startswith(OFF) else l for l in lines[a:b + 1]]
        if v:
            block = [re.sub(r"^(\s*timeout\s*=\s*)\d+.*$", r"\g<1>%d # %s" % (v, "%d min" % (v // 60) if v % 60 == 0 else "%d s" % v), l) for l in block]
        else:
            block = [OFF + l for l in block]
        lines[a:b + 1] = block
    for kind, v in idle.items():              # a timer ii's file doesn't have yet
        if v and kind not in done:
            on, back = II_IDLE_CMDS[kind]
            lines += ["", "listener {", "    timeout = %d" % v, "    on-timeout = " + on] + (["    on-resume = " + back] if back else []) + ["}"]
    atomic_write(IDLE, "\n".join(lines) + "\n")


def set_idle(changes):
    if ii_active() and os.path.exists(IDLE):
        idle = ii_idle_state()
        for k, v in changes.items():
            if k not in idle or not isinstance(v, int) or isinstance(v, bool) or not 0 <= v <= 86400:
                raise ValueError("bad idle setting " + str(k))
            idle[k] = v
        set_idle_ii(idle)
        subprocess.run(["pkill", "-x", "hypridle"], capture_output=True)
        for _ in range(20):
            if not running("hypridle"):
                break
            time.sleep(0.1)
        ensure_running("hypridle")
        return
    st = load_state()
    idle = dict(st.get("idle", {}))
    for k, v in changes.items():
        if k not in ("lock", "screenOff", "sleep") or not isinstance(v, int) or isinstance(v, bool) or not 0 <= v <= 86400:
            raise ValueError("bad idle setting " + str(k))
        idle[k] = v
    if idle.get("lock") and not shutil.which("hyprlock"):
        raise RuntimeError("locking needs hyprlock")
    if any(idle.values()) and not shutil.which("hypridle"):
        raise RuntimeError("needs hypridle")
    if idle.get("lock") and not os.path.exists(LOCK_CONF):
        atomic_write(LOCK_CONF, HYPRLOCK_DEFAULT)
    write_block(IDLE, idle_lines(idle))
    # hypridle reads its config only when it starts
    subprocess.run(["pkill", "-x", "hypridle"], capture_output=True)
    for _ in range(20):
        if not running("hypridle"):
            break
        time.sleep(0.1)
    # start it again if anything is left for it to do: ours, or your own listeners in the file
    rest = open(IDLE).read() if os.path.exists(IDLE) else ""
    if BEGIN in rest and END in rest:
        rest = rest[:rest.index(BEGIN)] + rest[rest.index(END) + len(END):]
    if any(idle.values()) or re.search(r"^\s*listener\s*\{", rest, re.M):
        ensure_running("hypridle")
    st["idle"] = idle
    save_state(st)


# ---- notification app (for Do not disturb) ------------------------------------------------------------
def notifications_start(name):
    if name != "swaync":
        raise ValueError("only swaync can be started from here")
    ensure_running("swaync")
    st = load_state()
    st["notifications"] = {"daemon": name}
    save_state(st)


def smart_lines(st):
    """Lua lines binding Super (alone, on release) to super-tap.py, replacing any other such bind."""
    if not st.get("smartTab", {}).get("enabled"):
        return []
    return ["-- Smart tab: tap Super to hide or bring back a fullscreen game (replaces other Super-alone binds)",
            "hl.unbind(%s)" % lua_str(SMART_KEY),
            'hl.bind(%s, hl.dsp.exec_cmd(%s), { release = true, description = "Smart tab: hide or bring back a fullscreen game" })'
            % (lua_str(SMART_KEY), lua_str("python3 -I " + shlex.quote(SUPER_TAP)))]


def print_lines(st):
    """Print Screen → hyprshot: region, Shift+Print the whole screen (saved to Pictures and copied)."""
    if not st.get("printScreen"):
        return []
    out = ["-- Print Screen opens screen capture (hyprshot)"]
    for key, mode in (("Print", "region"), ("SHIFT + Print", "output"), ("ALT + Print", "window")):
        out += ["hl.unbind(%s)" % lua_str(key),
                'hl.bind(%s, hl.dsp.exec_cmd(%s), { description = "Screenshot (%s)" })' % (lua_str(key), lua_str("hyprshot -m " + mode), mode)]
    return out


def write_managed(st):
    """Regenerate our Hyprland config file from the saved state."""
    starts = []
    if st.get("wallpapers") and not ii_in_config():
        starts.append("pgrep -x hyprpaper >/dev/null || hyprpaper")
    # a polkit agent, so password prompts (installs, network changes) work; Plasma runs its own
    if os.path.exists("/usr/lib/polkit-kde-authentication-agent-1"):
        starts.append("pgrep -x 'polkit-kde-auth|hyprpolkitagent|polkit-gnome-au|lxpolkit|polkit-mate-aut' >/dev/null || /usr/lib/polkit-kde-authentication-agent-1")
    if any(st.get("idle", {}).values()):
        starts.append("pgrep -x hypridle >/dev/null || hypridle")
    if st.get("autostart"):
        starts.append("python3 -I " + shlex.quote(AUTOSTART) + " run")
    if st.get("notifications", {}).get("daemon") == "swaync":
        starts.append("pgrep -x swaync >/dev/null || swaync")
    nl = st.get("nightlight", {})
    if nl.get("ii"):        # ii starts hyprsunset and runs the schedule; "always on" is set after it
        if nl.get("on") and not nl.get("schedule"):
            starts.append("sleep 5; hyprctl hyprsunset temperature %d" % int(nl.get("temp", 4500)))
    elif nl.get("on"):
        starts.append("pgrep -x hyprsunset >/dev/null || hyprsunset" + ("" if nl.get("schedule") else " -t %d" % int(nl.get("temp", 4500))))
    if st.get("cursor"):    # Hyprland's own cursor too (ii's startup sets its Bibata otherwise)
        starts.append("hyprctl setcursor %s %d" % (shlex.quote(st["cursor"]["theme"]), int(st["cursor"]["size"])))
    lines = []
    if flavour() == "lua":
        lines.append("-- Written by Settings (Fluent): changes made in the app replace this file.")
        for name, m in sorted(st.get("monitors", {}).items()):
            lines.append("hl.monitor({ output = %s, mode = %s, position = %s, scale = %s, transform = %d, vrr = %d })"
                         % (lua_str(name), lua_str(m["mode"]), lua_str(m["position"]), m["scale"], int(m["transform"]), int(m["vrr"])))
        if starts:
            lines.append('hl.on("hyprland.start", function ()')
            lines += ["    hl.exec_cmd(%s)" % lua_str(c) for c in starts]
            lines.append("end)")
        lines += cursor_lines(st)
        if st.get("input"):
            lines.append("hl.config({ input = %s })" % to_lua(st["input"]))
        if st.get("look"):
            lines.append("hl.config(%s)" % to_lua(st["look"]))
        lines += smart_lines(st)
        lines += print_lines(st)
    else:
        lines.append("# Written by Settings (Fluent): changes made in the app replace this file.")
        for name, m in sorted(st.get("monitors", {}).items()):
            lines.append("monitor = %s,%s,%s,%s,transform,%d,vrr,%d" % (name, m["mode"], m["position"], m["scale"], int(m["transform"]), int(m["vrr"])))
        lines += ["exec-once = " + c for c in starts]
        lines += input_conf_lines(st.get("input", {}))
    atomic_write(managed(), "\n".join(lines) + "\n")


def save_state(st):
    atomic_write(STATE, json.dumps(st, indent=1) + "\n")
    write_managed(st)


# ---- monitors -------------------------------------------------------------------------
TRANSFORM_TO_ROTATION = {0: 1, 1: 2, 2: 4, 3: 8}       # Hyprland transform → KDE rotation flag


def monitors():
    st = load_state()
    out = []
    for m in json.loads(hyprctl("monitors", "all", "-j") or "[]"):
        if m.get("disabled"):
            continue
        modes, seen = [], set()
        for s in m.get("availableModes", []):
            r = re.match(r"(\d+)x(\d+)@([\d.]+)", s)
            if r:
                mid = "%sx%s@%s" % r.groups()
                if mid not in seen:
                    seen.add(mid)
                    modes.append({"id": mid, "size": {"width": int(r.group(1)), "height": int(r.group(2))}, "refreshRate": float(r.group(3))})
        w, h, rate = m["width"], m["height"], float(m.get("refreshRate", 60))
        cur = next((x for x in modes if x["size"]["width"] == w and x["size"]["height"] == h and abs(x["refreshRate"] - rate) < 0.5), None)
        if not cur:
            cur = {"id": "%dx%d@%.2f" % (w, h, rate), "size": {"width": w, "height": h}, "refreshRate": rate}
            modes.append(cur)
        saved = st.get("monitors", {}).get(m["name"], {})
        out.append({
            "name": m["name"], "description": m.get("description", ""),
            "modes": modes, "currentModeId": cur["id"],
            "scale": round(float(m.get("scale", 1)), 4),
            "rotation": TRANSFORM_TO_ROTATION.get(int(m.get("transform", 0)) % 4, 1),
            "transform": int(m.get("transform", 0)),
            "vrrPolicy": int(saved.get("vrr", 1 if m.get("vrr") else 0)),
            "pos": {"x": m.get("x", 0), "y": m.get("y", 0)},
            "priority": 0, "x": m.get("x", 0), "y": m.get("y", 0),
        })
    return out


def apply_monitor(name, mode, pos, scale, transform, vrr):
    if flavour() == "lua":
        hyprctl("eval", "hl.monitor({ output = %s, mode = %s, position = %s, scale = %s, transform = %d, vrr = %d })"
                % (lua_str(name), lua_str(mode), lua_str(pos), float(scale), int(transform), int(vrr)), check=True)
    else:
        hyprctl("keyword", "monitor", "%s,%s,%s,%s,transform,%d,vrr,%d" % (name, mode, pos, scale, int(transform), int(vrr)), check=True)


# ---- wallpaper (hyprpaper) ------------------------------------------------------------------
def image_of(path):
    """A Plasma wallpaper package (folder) → its largest image; a file → itself."""
    if os.path.isdir(path):
        imgs = glob.glob(os.path.join(path, "contents", "images", "*"))
        if imgs:
            return max(imgs, key=lambda p: os.path.getsize(p))
    return path


def ensure_running(name, args=()):
    if running(name):
        return
    if not shutil.which(name):
        raise RuntimeError(name + " isn't installed")
    subprocess.Popen(["setsid", "-f", name, *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(30):                     # wait for it to start, then a moment for its IPC socket
        time.sleep(0.1)
        if running(name):
            time.sleep(0.5)
            return
    raise RuntimeError(name + " didn't start")


def paper_text(st):
    blocks = [BEGIN]
    for name, w in sorted(st.get("wallpapers", {}).items()):
        # hyprlang: '#' starts a comment unless written as '##'
        blocks += ["wallpaper {", "    monitor = " + ("" if name == "*" else name), "    path = " + w["path"].replace("#", "##"), "    fit_mode = " + w["fit"], "}"]
    blocks.append(END)
    return "\n".join(blocks)


def write_paper(st):
    old = open(PAPER).read() if os.path.exists(PAPER) else ""
    ours = paper_text(st)
    if BEGIN in old and END in old:
        a = old.index(BEGIN); b = old.index(END) + len(END)
        new = old[:a] + ours + old[b:]
    else:
        new = (old.rstrip("\n") + "\n\n" if old.strip() else "") + ours + "\n"
    atomic_write(PAPER, new)


def other_wallpapers():
    """hyprpaper.conf sets wallpapers outside our block too (those may win over ours)."""
    if not os.path.exists(PAPER):
        return False
    t = open(PAPER).read()
    if BEGIN in t and END in t:
        t = t[:t.index(BEGIN)] + t[t.index(END) + len(END):]
    return bool(re.search(r"^\s*wallpaper\s*[{=]", t, re.M))


def active_wallpapers():
    out = {}
    if running("hyprpaper"):
        for line in hyprctl("hyprpaper", "listactive").splitlines():
            if ": " in line:
                k, v = line.split(": ", 1)
                out[k.strip()] = v.strip()
    return out


def wallpapers():
    st, act = load_state(), active_wallpapers()
    if shell_wallpaper() == "ii":           # what's really on screen: ii's picture, on every screen
        w = ii_wallpaper()
        act = {m["name"]: w for m in json.loads(hyprctl("monitors", "-j") or "[]")} if w else {}
    out = []
    for m in json.loads(hyprctl("monitors", "-j") or "[]"):
        saved = st.get("wallpapers", {}).get(m["name"]) or st.get("wallpapers", {}).get("*") or {}
        scale = float(m.get("scale", 1)) or 1
        out.append({"name": m["name"], "x": m.get("x", 0), "y": m.get("y", 0),
                    "w": round(m["width"] / scale), "h": round(m["height"] / scale),
                    "path": act.get(m["name"]) or saved.get("path", ""), "source": saved.get("source", ""),
                    "fit": saved.get("fit", "cover")})
    return out


# illogical-impulse (end-4) draws its own wallpaper above hyprpaper's; set it through its own switcher
SWITCHWALL = os.path.join(CONF, "quickshell", "ii", "scripts", "colors", "switchwall.sh")
II_CONFIG = os.path.join(CONF, "illogical-impulse", "config.json")


def ii_running():
    return subprocess.run(["pgrep", "-f", "^(qs|quickshell) (-c|--config) ii( |$)"], capture_output=True).returncode == 0


def shell_wallpaper():
    """'ii' when illogical-impulse's shell is running and draws the wallpaper, else ''."""
    return "ii" if os.path.isfile(SWITCHWALL) and ii_running() else ""


def ii_in_config():
    """Your Hyprland config starts illogical-impulse (then hyprpaper would only draw underneath)."""
    if not os.path.isfile(SWITCHWALL):
        return False
    for f in glob.glob(os.path.join(HYPR, "**", "*.lua"), recursive=True) + glob.glob(os.path.join(HYPR, "*.conf")):
        if os.path.basename(f).startswith("kde-win11-settings"):
            continue
        try:
            if re.search(r"\bqs -c (ii|\$qsConfig)\b", open(f, errors="replace").read()):
                return True
        except OSError:
            pass
    return False


def ii_wallpaper():
    try:
        return json.load(open(II_CONFIG)).get("background", {}).get("wallpaperPath", "")
    except (OSError, ValueError, AttributeError):
        return ""


def switchwall(*args):
    """Run ii's switchwall.sh. Its background jobs (an "upscale?" notification that waits for
    you…) keep running after it exits: wait only for the script. → (exit code or None, stderr)"""
    with tempfile.TemporaryFile() as err:
        pr = subprocess.Popen(["bash", SWITCHWALL, *args], stdin=subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=err, start_new_session=True)
        try:
            code = pr.wait(timeout=60)
        except subprocess.TimeoutExpired:
            code = None
        err.seek(0)
        return code, err.read().decode(errors="replace").strip()


# ---- illogical-impulse: settings it owns go through its own config / tools ----------------------
def ii_active():
    """ii's shell runs (and has its tools): it, not the app, manages colors, night light, idle."""
    return os.path.isfile(SWITCHWALL) and ii_running()


def ii_config():
    try:
        c = json.load(open(II_CONFIG))
        return c if isinstance(c, dict) else {}
    except (OSError, ValueError):
        return {}


def ii_set(changes):
    """Write dotted keys into ii's config.json (it watches the file and applies them live)."""
    c = ii_config()
    if not c:
        raise RuntimeError("can't read illogical-impulse's config.json")
    for dotted, v in changes.items():
        d = c
        keys = dotted.split(".")
        for k in keys[:-1]:
            d = d.setdefault(k, {})
            if not isinstance(d, dict):
                raise RuntimeError("unexpected value at " + dotted)
        d[keys[-1]] = v
    atomic_write(II_CONFIG, json.dumps(c, indent=4, ensure_ascii=False) + "\n")


def ii_mode():
    r = subprocess.run(["gsettings", "get", "org.gnome.desktop.interface", "color-scheme"], capture_output=True, text=True)
    return "dark" if "dark" in r.stdout else "light"


def ii_colors(mode=None, accent=None):
    """Light/dark and accent through ii's switcher (it regenerates its Material You colors)."""
    args = []
    if mode:
        if mode not in ("dark", "light"):
            raise ValueError("mode is dark or light")
        args += ["--mode", mode]
    if accent is not None:
        if accent != "clear" and not re.fullmatch(r"#?[0-9A-Fa-f]{6}", accent):
            raise ValueError("accent looks like #0078d4")
        args += ["--color", accent]
    code, msg = switchwall(*(args + ["--noswitch"]))
    if code not in (0, None):
        raise RuntimeError("illogical-impulse couldn't change it" + (": " + msg.splitlines()[-1] if msg else ""))


def set_wallpaper(mons, path, fit, save):
    if fit not in FITS:
        raise ValueError("fit must be one of " + ", ".join(FITS))
    img = image_of(path)
    if not os.path.isfile(img):
        raise RuntimeError("not an image file: " + path)
    if shell_wallpaper() == "ii":
        # one picture for every screen; ii also makes its colors from it
        # its background jobs (an "upscale?" notification that waits for you…) keep running after
        # it exits: don't wait on them, only on the script, then check what ii now uses
        code, msg = switchwall("--image", img)
        if ii_wallpaper() != img and code != 0:
            raise RuntimeError("illogical-impulse couldn't set it" + (": " + msg.splitlines()[-1] if msg else ""))
        if save:   # its own entry: the hyprpaper wallpapers stay for when ii isn't there
            st = load_state()
            st["iiWallpaper"] = {"path": img, "source": path}
            save_state(st)
        return
    if "," in img or "\n" in img:
        raise RuntimeError("hyprpaper can't use a picture whose path contains a comma: rename or move " + os.path.basename(img))
    ensure_running("hyprpaper")
    names = [m["name"] for m in json.loads(hyprctl("monitors", "-j") or "[]")] if mons == "*" else mons.split(",")
    live_fit = {"fill": "stretch"}.get(fit, fit)     # hyprctl's word for it; anything unknown means cover
    for n in names:
        hyprctl("hyprpaper", "wallpaper", "%s,%s,%s" % (n, img, live_fit), check=True)
    if save:
        st = load_state()
        ws = st.setdefault("wallpapers", {})
        if mons == "*":
            ws.clear()
            ws["*"] = {"path": img, "fit": fit, "source": path}
        else:
            for n in names:
                ws[n] = {"path": img, "fit": fit, "source": path}
        save_state(st)
        write_paper(st)


# ---- night light (hyprsunset) ---------------------------------------------------------------
SUNSET = os.path.join(HYPR, "hyprsunset.conf")


def write_block(path, body):
    """Replace only our marked block in a hyprlang file (added at the end if missing)."""
    old = open(path).read() if os.path.exists(path) else ""
    ours = "\n".join([BEGIN] + body + [END])
    if BEGIN in old and END in old:
        a = old.index(BEGIN); b = old.index(END) + len(END)
        new = old[:a] + ours + old[b:]
    else:
        new = (old.rstrip("\n") + "\n\n" if old.strip() else "") + ours + "\n"
    atomic_write(path, new)


def hhmm(t):
    m = re.fullmatch(r"(\d{1,2}):(\d{2})", t or "")
    if not m or int(m.group(1)) > 23 or int(m.group(2)) > 59:
        raise ValueError("times look like 21:00")
    return "%d:%s" % (int(m.group(1)), m.group(2))


def sunset_lines(nl):
    """hyprsunset profiles: filter on from `start`, off from `end` (hyprsunset picks the right one
    when it starts, and switches at those times)."""
    sch = nl.get("schedule")
    if not (nl.get("on") and sch):
        return []
    return ["profile {", "    time = " + sch["end"], "    identity = true", "}",
            "profile {", "    time = " + sch["start"], "    temperature = %d" % int(nl["temp"]), "}"]


def hhmm2(t):
    h, m = hhmm(t).split(":")
    return "%02d:%s" % (int(h), m)


def hyprsunset_temp():
    """The temperature hyprsunset applies now (6000 = no filter), or None."""
    out = hyprctl("hyprsunset", "temperature") if running("hyprsunset") else ""
    m = re.search(r"\d+", out or "")
    return int(m.group()) if m else None


def nightlight_ii(on, temp, sch):
    """ii runs its own night light (automatic between two times); it only acts in automatic
    mode, so "always on" is ours: automatic off, and the temperature set directly."""
    night = {"light.night.colorTemperature": temp, "light.night.automatic": bool(on and sch)}
    if sch:
        night.update({"light.night.from": hhmm2(sch["start"]), "light.night.to": hhmm2(sch["end"])})
    ii_set(night)
    if on and not sch:
        if not running("hyprsunset"):
            ensure_running("hyprsunset")
        hyprctl("hyprsunset", "temperature", str(temp), check=True)
    elif not on and running("hyprsunset"):
        hyprctl("hyprsunset", "identity", check=True)


def ii_night_state():
    n = ii_config().get("light", {}).get("night", {})
    temp = int(n.get("colorTemperature") or 5000)
    if n.get("automatic"):
        return {"on": True, "temp": temp, "schedule": {"start": n.get("from", "19:00"), "end": n.get("to", "06:30")}, "ii": True}
    t = hyprsunset_temp()
    return {"on": bool(t and t < 6000), "temp": temp, "ii": True}


def nightlight(on, temp, start=None, end=None):
    temp = max(1000, min(20000, int(temp)))
    sch = {"start": hhmm(start), "end": hhmm(end)} if start and end else None
    if ii_active():
        nightlight_ii(on, temp, sch)
        st = load_state()
        st["nightlight"] = dict({"on": bool(on), "temp": temp, "ii": True}, **({"schedule": sch} if sch else {}))
        save_state(st)
        return
    st = load_state()
    was = st.get("nightlight", {}).get("schedule") if st.get("nightlight", {}).get("on") else None
    nl = {"on": bool(on), "temp": temp}
    if sch:
        nl["schedule"] = sch
    write_block(SUNSET, sunset_lines(nl))
    if on and (sch or was):
        # the schedule lives in hyprsunset.conf, which it only reads when it starts
        subprocess.run(["pkill", "-x", "hyprsunset"], capture_output=True)
        for _ in range(20):
            if not running("hyprsunset"):
                break
            time.sleep(0.1)
        ensure_running("hyprsunset", () if sch else ("-t", str(temp)))
    elif on:
        if running("hyprsunset"):
            hyprctl("hyprsunset", "temperature", str(temp), check=True)
        else:
            ensure_running("hyprsunset", ("-t", str(temp)))
    elif running("hyprsunset"):
        if was:
            subprocess.run(["pkill", "-x", "hyprsunset"], capture_output=True)
        else:
            hyprctl("hyprsunset", "identity", check=True)
    st["nightlight"] = nl
    save_state(st)


# ---- smart tab (super-tap.py) ----------------------------------------------------------------
FALLBACKS = [   # what Super does when no game is fullscreen, in order of preference when guessing
    ("noctalia", "exec", "noctalia msg panel-toggle launcher"),
    ("ii", "exec", "qs -c ii ipc call search toggle"),        # illogical-impulse's own Super action
    ("fuzzel", "exec", "pkill fuzzel || fuzzel"),
    ("rofi", "exec", "pkill rofi || rofi -show drun"),
    ("wofi", "exec", "pkill wofi || wofi --show drun"),
]


def shells():
    """Launchers/shells present: name → running (True) / installed (False)."""
    out = {}
    if running("noctalia") or subprocess.run(["pgrep", "-f", "noctalia"], capture_output=True).returncode == 0:
        out["noctalia"] = True
    elif shutil.which("noctalia"):
        out["noctalia"] = False
    qs = subprocess.run(["pgrep", "-af", "(^|/)(qs|quickshell)( |$)"], capture_output=True, text=True).stdout
    if qs.strip():
        out["ii"] = True
    elif shutil.which("qs") or shutil.which("quickshell"):
        out["ii"] = False
    for n in ("fuzzel", "rofi", "wofi"):
        if shutil.which(n):
            out[n] = running(n)
    return out


def guess_fallback():
    sh = shells()
    for want_running in (True, False):
        for name, kind, value in FALLBACKS:
            if name in sh and sh[name] == want_running:
                return {"kind": kind, "value": value, "preset": name}
    return {"kind": "none", "value": "", "preset": "none"}


def included():
    main = main_config()
    return os.path.exists(main) and "kde-win11-settings" in open(main, errors="replace").read()


def live_reload(lines_if_not_included):
    """Apply our file now: reload the config if it loads our file, else run the lines directly."""
    main = main_config()
    if os.path.exists(main) and "kde-win11-settings" in open(main, errors="replace").read():
        hyprctl("reload", "config-only", check=True)
    else:
        for l in lines_if_not_included:
            if not l.startswith("--"):
                hyprctl("eval", l, check=True)


def smarttab(on):
    if flavour() != "lua":
        raise RuntimeError("smart tab needs Hyprland 0.55 or newer (Lua config)")
    st = load_state()
    tab = st.setdefault("smartTab", {})
    tab["enabled"] = bool(on)
    if on and not tab.get("fallback"):
        tab["fallback"] = guess_fallback()
    save_state(st)
    if on:
        live_reload(smart_lines(st))
    else:
        # binds added live survive a reload, so drop ours first; the reload then brings back
        # whatever your own config binds to Super
        hyprctl("eval", "hl.unbind(%s)" % lua_str(SMART_KEY), check=True)
        main = main_config()
        if os.path.exists(main) and "kde-win11-settings" in open(main, errors="replace").read():
            hyprctl("reload", "config-only", check=True)


def smarttab_fallback(kind, value, preset):
    if kind not in ("exec", "dispatch", "none"):
        raise ValueError("kind must be exec, dispatch or none")
    st = load_state()
    st.setdefault("smartTab", {})["fallback"] = {"kind": kind, "value": "" if kind == "none" else value, "preset": preset}
    save_state(st)


# ---- state / include ------------------------------------------------------------------------
def state():
    main = main_config()
    inc = os.path.exists(main) and "kde-win11-settings" in open(main, errors="replace").read()
    st = load_state()
    ii = ii_active()
    return {"flavour": flavour(), "main": main, "managed": managed(), "included": inc,
            "hasSaved": bool(st.get("monitors") or st.get("wallpapers") or st.get("nightlight", {}).get("on")
                             or st.get("smartTab", {}).get("enabled") or st.get("input") or st.get("look")
                             or st.get("cursor") or st.get("notifications") or st.get("autostart")
                             or any(st.get("idle", {}).values()) or st.get("printScreen")),
            "hyprpaper": {"installed": bool(shutil.which("hyprpaper")), "running": running("hyprpaper")},
            "hyprsunset": {"installed": bool(shutil.which("hyprsunset")), "running": running("hyprsunset")},
            "nightlight": ii_night_state() if ii else st.get("nightlight", {"on": False, "temp": 4500}),
            "ii": {"active": ii, "mode": ii_mode() if ii else "", "accent": ii_config().get("appearance", {}).get("palette", {}).get("accentColor", "") if ii else "",
                   "inConfig": ii_in_config()},
            "smartTab": dict(st.get("smartTab", {}), shells=shells(), parked=parked_info()),
            "otherWallpapers": other_wallpapers(), "autostart": bool(st.get("autostart")),
            "shellWallpaper": shell_wallpaper(),
            "idle": ii_idle_state() if ii and os.path.exists(IDLE) else dict({"lock": 0, "screenOff": 0, "sleep": 0}, **st.get("idle", {})),
            "hypridle": {"installed": bool(shutil.which("hypridle")), "running": running("hypridle")},
            "hyprlock": {"installed": bool(shutil.which("hyprlock"))},
            "printScreen": bool(st.get("printScreen")), "hyprshot": bool(shutil.which("hyprshot"))}


def parked_info():
    try:
        r = subprocess.run([sys.executable, "-I", SUPER_TAP, "status"], capture_output=True, text=True, timeout=5)
        return json.loads(r.stdout or "{}")
    except (OSError, ValueError, subprocess.SubprocessError):
        return {}


def include():
    """Add (or move) the line that loads our file. With illogical-impulse it goes before ii's
    shellOverrides, so ii's own settings (Game mode…) still win over ours."""
    main = main_config()
    text = open(main).read() if os.path.exists(main) else ""
    lines = text.split("\n")
    over = next((i for i, l in enumerate(lines) if "shellOverrides" in l and "require" in l and not l.lstrip().startswith("--")), None)
    ours = [i for i, l in enumerate(lines) if l.strip() == include_line()]
    if ours and (over is None or ours[0] < over):
        return
    if ours and over is not None:              # loaded after ii's overrides: move it above them
        i = ours[0]
        drop = {i} | ({i - 1} if i > 0 and "Settings (Fluent)" in lines[i - 1] else set())
        lines = [l for k, l in enumerate(lines) if k not in drop]
        while lines and lines[-1] == "" and len(lines) > 1 and lines[-2] == "":
            lines.pop()
        over = next(i for i, l in enumerate(lines) if "shellOverrides" in l and "require" in l and not l.lstrip().startswith("--"))
        while over > 0 and lines[over - 1].lstrip().startswith("--"):
            over -= 1                          # above its "-- Shell overrides --" heading
        lines[over:over] = ["-- Settings (Fluent): monitors, wallpaper and night light set in the app", include_line(), ""]
        atomic_write(main, "\n".join(lines))
        return
    if "kde-win11-settings" in text:
        return
    if not os.path.exists(managed()):
        write_managed(load_state())
    comment = "--" if flavour() == "lua" else "#"
    atomic_write(main, text.rstrip("\n") + ("\n\n" if text.strip() else "")
                 + comment + " Settings (Fluent): monitors, wallpaper and night light set in the app\n" + include_line() + "\n")


class Lock:
    """One change at a time: several calls at once (a fit change on every monitor) would each
    read the saved state, change it and write it back, losing the others' changes."""
    def __enter__(self):
        os.makedirs(os.path.dirname(STATE), exist_ok=True)
        self.fd = os.open(STATE + ".lock", os.O_CREAT | os.O_RDWR, 0o600)
        fcntl.flock(self.fd, fcntl.LOCK_EX)
    def __exit__(self, *a):
        fcntl.flock(self.fd, fcntl.LOCK_UN); os.close(self.fd)


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd in ("state", "monitors", "wallpapers", "look-get"):
        return run(argv)
    with Lock():
        return run(argv)


def run(argv):
    try:
        cmd = argv[1] if len(argv) > 1 else ""
        if cmd == "state":
            print(json.dumps(state()))
        elif cmd == "monitors":
            print(json.dumps(monitors()))
        elif cmd == "monitor" and len(argv) in (8, 9):
            name, mode, pos, scale, transform, vrr = argv[2:8]
            apply_monitor(name, mode, pos, scale, transform, vrr)
            if len(argv) == 9 and argv[8] == "save":
                st = load_state()
                st.setdefault("monitors", {})[name] = {"mode": mode, "position": pos, "scale": float(scale), "transform": int(transform), "vrr": int(vrr)}
                save_state(st)
        elif cmd == "wallpapers":
            print(json.dumps(wallpapers()))
        elif cmd == "wallpaper" and len(argv) in (5, 6):
            set_wallpaper(argv[2], argv[3], argv[4], len(argv) == 6 and argv[5] == "save")
        elif cmd == "nightlight" and len(argv) in (4, 6) and argv[2] in ("on", "off"):
            nightlight(argv[2] == "on", argv[3], *argv[4:6])
        elif cmd == "smarttab" and len(argv) == 3 and argv[2] in ("on", "off"):
            smarttab(argv[2] == "on")
        elif cmd == "smarttab-fallback" and len(argv) in (4, 5):
            smarttab_fallback(argv[2], argv[3], argv[4] if len(argv) == 5 else "custom")
        elif cmd == "include":
            include()
        elif cmd == "look-get":
            print(json.dumps(look()))
        elif cmd == "look" and len(argv) == 3:
            o = json.loads(argv[2])
            if not isinstance(o, dict):
                raise ValueError("options must be a JSON object")
            set_look(o)
        elif cmd == "look-reset" and len(argv) == 3:
            reset_look(argv[2])
        elif cmd == "cursor" and len(argv) == 4:
            set_cursor(argv[2], argv[3])
        elif cmd == "idle" and len(argv) == 3:
            o = json.loads(argv[2])
            if not isinstance(o, dict):
                raise ValueError("idle settings must be a JSON object")
            set_idle(o)
        elif cmd == "printscreen" and len(argv) == 3 and argv[2] in ("on", "off"):
            if flavour() != "lua":
                raise RuntimeError("needs Hyprland 0.55 or newer (Lua config)")
            if argv[2] == "on" and not shutil.which("hyprshot"):
                raise RuntimeError("needs hyprshot")
            st = load_state()
            st["printScreen"] = argv[2] == "on"
            save_state(st)
            if st["printScreen"]:
                live_reload(print_lines(st))
            else:
                for k in ("Print", "SHIFT + Print", "ALT + Print"):
                    hyprctl("eval", "hl.unbind(%s)" % lua_str(k), check=True)
                if included():
                    hyprctl("reload", "config-only", check=True)
        elif cmd == "ii-colors" and len(argv) == 4:
            ii_colors(argv[2] if argv[2] != "-" else None, argv[3] if argv[3] != "-" else None)
        elif cmd == "autostart" and len(argv) == 3 and argv[2] in ("on", "off"):
            st = load_state()
            st["autostart"] = argv[2] == "on"
            save_state(st)
        elif cmd == "notifications-start" and len(argv) == 3:
            notifications_start(argv[2])
        else:
            print(__doc__, file=sys.stderr)
            return 2
        return 0
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as e:
        print("hypr.py: " + str(e).strip().splitlines()[-1] if str(e).strip() else "hypr.py: failed", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
