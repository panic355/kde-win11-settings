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
  hypr.py nightlight on|off TEMP
  hypr.py smarttab on|off                         Super taps hide/restore a fullscreen game (super-tap.py)
  hypr.py smarttab-fallback KIND VALUE            what Super does otherwise: exec CMD | dispatch LUA | none -
  hypr.py include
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
SMART_KEY = "SUPER + Super_L"


def to_lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, dict):
        return "{ " + ", ".join("%s = %s" % (k, to_lua(x)) for k, x in sorted(v.items())) + " }"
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


def smart_lines(st):
    """Lua lines binding Super (alone, on release) to super-tap.py, replacing any other such bind."""
    if not st.get("smartTab", {}).get("enabled"):
        return []
    return ["-- Smart tab: tap Super to hide or bring back a fullscreen game (replaces other Super-alone binds)",
            "hl.unbind(%s)" % lua_str(SMART_KEY),
            'hl.bind(%s, hl.dsp.exec_cmd(%s), { release = true, description = "Smart tab: hide or bring back a fullscreen game" })'
            % (lua_str(SMART_KEY), lua_str("python3 -I " + shlex.quote(SUPER_TAP)))]


def write_managed(st):
    """Regenerate our Hyprland config file from the saved state."""
    starts = []
    if st.get("wallpapers"):
        starts.append("pgrep -x hyprpaper >/dev/null || hyprpaper")
    nl = st.get("nightlight", {})
    if nl.get("on"):
        starts.append("pgrep -x hyprsunset >/dev/null || hyprsunset -t %d" % int(nl.get("temp", 4500)))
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
        if st.get("input"):
            lines.append("hl.config({ input = %s })" % to_lua(st["input"]))
        lines += smart_lines(st)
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
    out = []
    for m in json.loads(hyprctl("monitors", "-j") or "[]"):
        saved = st.get("wallpapers", {}).get(m["name"]) or st.get("wallpapers", {}).get("*") or {}
        scale = float(m.get("scale", 1)) or 1
        out.append({"name": m["name"], "x": m.get("x", 0), "y": m.get("y", 0),
                    "w": round(m["width"] / scale), "h": round(m["height"] / scale),
                    "path": act.get(m["name"]) or saved.get("path", ""), "source": saved.get("source", ""),
                    "fit": saved.get("fit", "cover")})
    return out


def set_wallpaper(mons, path, fit, save):
    if fit not in FITS:
        raise ValueError("fit must be one of " + ", ".join(FITS))
    img = image_of(path)
    if not os.path.isfile(img):
        raise RuntimeError("not an image file: " + path)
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
def nightlight(on, temp):
    temp = max(1000, min(20000, int(temp)))
    if on:
        if running("hyprsunset"):
            hyprctl("hyprsunset", "temperature", str(temp), check=True)
        else:
            ensure_running("hyprsunset", ("-t", str(temp)))
    elif running("hyprsunset"):
        hyprctl("hyprsunset", "identity", check=True)
    st = load_state()
    st["nightlight"] = {"on": bool(on), "temp": temp}
    save_state(st)


# ---- smart tab (super-tap.py) ----------------------------------------------------------------
FALLBACKS = [   # what Super does when no game is fullscreen, in order of preference when guessing
    ("noctalia", "exec", "noctalia msg panel-toggle launcher"),
    ("ii", "dispatch", 'hl.dsp.global("quickshell:searchToggleRelease")'),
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
    return {"flavour": flavour(), "main": main, "managed": managed(), "included": inc,
            "hasSaved": bool(st.get("monitors") or st.get("wallpapers") or st.get("nightlight", {}).get("on")
                             or st.get("smartTab", {}).get("enabled") or st.get("input")),
            "hyprpaper": {"installed": bool(shutil.which("hyprpaper")), "running": running("hyprpaper")},
            "hyprsunset": {"installed": bool(shutil.which("hyprsunset")), "running": running("hyprsunset")},
            "nightlight": st.get("nightlight", {"on": False, "temp": 4500}),
            "smartTab": dict(st.get("smartTab", {}), shells=shells(), parked=parked_info()),
            "otherWallpapers": other_wallpapers()}


def parked_info():
    try:
        r = subprocess.run([sys.executable, "-I", SUPER_TAP, "status"], capture_output=True, text=True, timeout=5)
        return json.loads(r.stdout or "{}")
    except (OSError, ValueError, subprocess.SubprocessError):
        return {}


def include():
    main = main_config()
    text = open(main).read() if os.path.exists(main) else ""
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
    if cmd in ("state", "monitors", "wallpapers"):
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
        elif cmd == "nightlight" and len(argv) == 4 and argv[2] in ("on", "off"):
            nightlight(argv[2] == "on", argv[3])
        elif cmd == "smarttab" and len(argv) == 3 and argv[2] in ("on", "off"):
            smarttab(argv[2] == "on")
        elif cmd == "smarttab-fallback" and len(argv) in (4, 5):
            smarttab_fallback(argv[2], argv[3], argv[4] if len(argv) == 5 else "custom")
        elif cmd == "include":
            include()
        else:
            print(__doc__, file=sys.stderr)
            return 2
        return 0
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as e:
        print("hypr.py: " + str(e).strip().splitlines()[-1] if str(e).strip() else "hypr.py: failed", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
