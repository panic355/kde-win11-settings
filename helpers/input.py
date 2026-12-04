#!/usr/bin/env python3
"""Keyboard layouts, typing and mouse/touchpad settings on KDE Plasma and Hyprland.

  input.py catalog                  → JSON: keyboard layouts + variants and layout-switch keys (from xkb)
  input.py DESKTOP get              → JSON: the settings below, as they are now
  input.py DESKTOP set JSON         change some of them (same shape as `get`, only the keys given)
  input.py DESKTOP switch N         make layout N (0 = first) the active one
  input.py DESKTOP shortcuts        → JSON: [{ group, name, keys }] (read only)
DESKTOP is kde or hyprland.

  keyboard: layouts [ids], variants [ids, "" = default], options "xkb,options", current N,
            repeatDelay ms, repeatRate per second, numlock "on" | "off" | "unchanged"
  mouse:    present, leftHanded, speed -1…1, precision (pointer acceleration), naturalScroll, scrollFactor
  touchpad: present, tapToClick, naturalScroll, disableWhileTyping, scrollFactor, speed

KDE: layouts in kxkbrc (system default from localectl until changed), repeat/NumLock in
kcminputrc, mouse and touchpad through KWin's InputDevice D-Bus objects (KWin saves those to
kcminputrc itself). Hyprland: hypr.py's saved state → our generated config, applied live.
"""
import glob, importlib.util, json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
RULES = [p for p in ("/usr/share/X11/xkb/rules/evdev.lst", "/usr/share/X11/xkb/rules/base.lst") if os.path.exists(p)]
SAFE = re.compile(r"^[A-Za-z0-9_,:()+.-]*$")      # xkb names: layouts, variants, options


def run(*cmd, check=False):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
    if check and r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip() or cmd[0] + " failed")
    return r.stdout


# ---- catalog ---------------------------------------------------------------------------------
def catalog():
    layouts, variants, switches, sec = [], {}, [], ""
    for line in open(RULES[0], encoding="utf-8", errors="replace") if RULES else []:
        line = line.rstrip("\n")
        if line.startswith("!"):
            sec = line[1:].strip()
            continue
        m = re.match(r"\s+(\S+)\s+(.*)", line)
        if not m:
            continue
        key, desc = m.groups()
        if sec == "layout" and key != "custom":     # "custom": a placeholder for a user's own file
            layouts.append({"id": key, "name": desc, "variants": []})
        elif sec == "variant":
            lay, _, name = desc.partition(": ")
            variants.setdefault(lay, []).append({"id": key, "name": name or desc})
        elif sec == "option" and key.startswith("grp:") and key.endswith("_toggle") and "bidir" not in key:
            switches.append({"id": key, "name": desc})
    for l in layouts:
        l["variants"] = variants.get(l["id"], [])
    layouts.sort(key=lambda l: l["name"].lower())
    return {"layouts": layouts, "switches": switches}


def split(s, n=None):
    out = [x.strip() for x in (s or "").split(",")] if s else []
    if n is not None:
        out = (out + [""] * n)[:n]
    return out


def touchpad_present():
    for f in glob.glob("/run/udev/data/c13:*"):
        try:
            if "E:ID_INPUT_TOUCHPAD=1" in open(f, errors="replace").read():
                return True
        except OSError:
            pass
    return False


def check_keyboard(kb):
    for k in ("layouts", "variants"):
        if k in kb and not (isinstance(kb[k], list) and all(isinstance(x, str) and SAFE.match(x) and "," not in x for x in kb[k])):
            raise ValueError(k + " must be a list of xkb names")
    if "layouts" in kb and not (1 <= len(kb["layouts"]) <= 4 and all(kb["layouts"])):
        raise ValueError("keep between 1 and 4 keyboard layouts")
    if "options" in kb and not (isinstance(kb["options"], str) and SAFE.match(kb["options"])):
        raise ValueError("options must be xkb option names")


def clamp(v, lo, hi):
    return max(lo, min(hi, float(v)))


# ---- KDE -----------------------------------------------------------------------------------
def kread(f, g, k, default=""):
    return run("kreadconfig6", "--file", f, "--group", g, "--key", k, "--default", default).strip()


def kwrite(f, g, k, v):
    run("kwriteconfig6", "--notify", "--file", f, "--group", g, "--key", k, str(v), check=True)


def system_xkb():
    out = {}
    for line in run("localectl", "status").splitlines():
        k, _, v = line.strip().partition(": ")
        out[k] = v.strip()
    return out


def kde_layouts():
    if kread("kxkbrc", "Layout", "Use", "false") == "true" and kread("kxkbrc", "Layout", "LayoutList"):
        lays = split(kread("kxkbrc", "Layout", "LayoutList"))
        return lays, split(kread("kxkbrc", "Layout", "VariantList"), len(lays)), kread("kxkbrc", "Layout", "Options")
    sx = system_xkb()
    lays = split(sx.get("X11 Layout", "")) or ["us"]
    return lays, split(sx.get("X11 Variant", ""), len(lays)), sx.get("X11 Options", "")


DEVICE_PATH = "/org/kde/KWin/InputDevice"
DEVICE_IF = "org.kde.KWin.InputDevice"


def busctl_json(*args):
    out = run("busctl", "--user", "--json=short", *args)
    try:
        return json.loads(out) if out.strip() else None
    except ValueError:
        return None


def kwin_devices():
    names = busctl_json("get-property", "org.kde.KWin", DEVICE_PATH, "org.kde.KWin.InputDeviceManager", "devicesSysNames")
    devs = []
    for sysname in (names or {}).get("data", []):
        r = busctl_json("call", "org.kde.KWin", DEVICE_PATH + "/" + sysname, "org.freedesktop.DBus.Properties", "GetAll", "s", DEVICE_IF)
        if not r:
            continue
        props = {k: v.get("data") for k, v in r["data"][0].items()}
        props["sysName"] = sysname
        devs.append(props)
    return devs


def kde_pointers():
    """(mice, touchpads): real pointer devices. A game controller that also reports a pointer
    (Steam Controller) comes after real mice, so a mouse's values are the ones shown."""
    mice, pads = [], []
    for d in kwin_devices():
        if not d.get("pointer") or d.get("tabletTool") or d.get("isVirtual") or not d.get("enabled", True):
            continue
        (pads if d.get("touchpad") else mice).append(d)
    mice.sort(key=lambda d: (not re.search(r"mouse|trackball|g\d{3}|mx ", d.get("name", ""), re.I),
                             bool(re.search(r"controller|keyboard", d.get("name", ""), re.I))))
    return mice, pads


def kde_get():
    lays, vars_, opts = kde_layouts()
    try:       # no KWin layout service while there's only one layout
        r = busctl_json("call", "org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts", "getLayout")
        cur = int((r or {}).get("data", [0])[0])
    except (OSError, ValueError, TypeError, IndexError, subprocess.SubprocessError):
        cur = 0
    def num(key, default):
        try:
            return float(kread("kcminputrc", "Keyboard", key, str(default)))
        except ValueError:
            return default
    nl = kread("kcminputrc", "Keyboard", "NumLock", "2")
    kb = {"layouts": lays, "variants": vars_, "options": opts, "current": cur,
          "repeatDelay": int(num("RepeatDelay", 600)), "repeatRate": round(num("RepeatRate", 25)),
          "numlock": {"0": "on", "1": "off"}.get(nl, "unchanged")}
    try:
        mice, pads = kde_pointers()
    except (OSError, ValueError, KeyError, TypeError, IndexError, subprocess.SubprocessError):
        mice, pads = [], []
    m = mice[0] if mice else {}
    t = pads[0] if pads else {}
    return {"keyboard": kb,
            "mouse": {"present": bool(mice), "leftHanded": bool(m.get("leftHanded")),
                      "speed": float(m.get("pointerAcceleration") or 0),
                      "precision": not m.get("pointerAccelerationProfileFlat", False),
                      "naturalScroll": bool(m.get("naturalScroll")), "scrollFactor": float(m.get("scrollFactor") or 1)},
            "touchpad": {"present": bool(pads), "tapToClick": bool(t.get("tapToClick")),
                         "naturalScroll": bool(t.get("naturalScroll")), "disableWhileTyping": bool(t.get("disableWhileTyping")),
                         "scrollFactor": float(t.get("scrollFactor") or 1), "speed": float(t.get("pointerAcceleration") or 0)}}


def kde_setprop(dev, prop, sig, value):
    if sig == "b":
        value = "true" if value else "false"
    run("busctl", "--user", "set-property", "--", "org.kde.KWin", DEVICE_PATH + "/" + dev["sysName"], DEVICE_IF, prop, sig, str(value), check=True)


def kde_set(ch):
    kb = ch.get("keyboard", {})
    check_keyboard(kb)
    if any(k in kb for k in ("layouts", "variants", "options")):
        old_l, old_v, old_o = kde_layouts()
        lays = kb.get("layouts", old_l)
        vars_ = split(",".join(kb.get("variants", old_v if "layouts" not in kb else [""] * len(lays))), len(lays))
        # keep custom display names with the layout they belong to
        names = dict(zip(zip(old_l, split(",".join(old_v), len(old_l))),
                         split(kread("kxkbrc", "Layout", "DisplayNames"), len(old_l))))
        kwrite("kxkbrc", "Layout", "Use", "true")
        kwrite("kxkbrc", "Layout", "ResetOldOptions", "true")
        kwrite("kxkbrc", "Layout", "LayoutList", ",".join(lays))
        kwrite("kxkbrc", "Layout", "VariantList", ",".join(vars_))
        kwrite("kxkbrc", "Layout", "DisplayNames", ",".join(names.get((l, v), "") for l, v in zip(lays, vars_)))
        kwrite("kxkbrc", "Layout", "Options", kb.get("options", old_o))
        run("dbus-send", "--session", "--type=signal", "/Layouts", "org.kde.keyboard.reloadConfig")
    if "repeatDelay" in kb:
        kwrite("kcminputrc", "Keyboard", "RepeatDelay", int(clamp(kb["repeatDelay"], 100, 2000)))
        kwrite("kcminputrc", "Keyboard", "KeyRepeat", "repeat")
    if "repeatRate" in kb:
        kwrite("kcminputrc", "Keyboard", "RepeatRate", "%.2f" % clamp(kb["repeatRate"], 1, 100))
        kwrite("kcminputrc", "Keyboard", "KeyRepeat", "repeat")
    if "numlock" in kb:
        kwrite("kcminputrc", "Keyboard", "NumLock", {"on": 0, "off": 1}.get(kb["numlock"], 2))
    mouse, pad = ch.get("mouse", {}), ch.get("touchpad", {})
    if mouse or pad:
        mice, pads = kde_pointers()
        for devs, c in ((mice, mouse), (pads, pad)):
            for d in devs:
                if "leftHanded" in c and d.get("supportsLeftHanded"):
                    kde_setprop(d, "leftHanded", "b", c["leftHanded"])
                if "speed" in c and d.get("supportsPointerAcceleration"):
                    kde_setprop(d, "pointerAcceleration", "d", clamp(c["speed"], -1, 1))
                if "precision" in c and d.get("supportsPointerAccelerationProfileFlat"):
                    kde_setprop(d, "pointerAccelerationProfileFlat", "b", not c["precision"])
                    kde_setprop(d, "pointerAccelerationProfileAdaptive", "b", bool(c["precision"]))
                if "naturalScroll" in c and d.get("supportsNaturalScroll"):
                    kde_setprop(d, "naturalScroll", "b", c["naturalScroll"])
                if "scrollFactor" in c:
                    kde_setprop(d, "scrollFactor", "d", clamp(c["scrollFactor"], 0.1, 10))
                if "tapToClick" in c and d.get("tapFingerCount", 0) > 0:
                    kde_setprop(d, "tapToClick", "b", c["tapToClick"])
                if "disableWhileTyping" in c and d.get("supportsDisableWhileTyping"):
                    kde_setprop(d, "disableWhileTyping", "b", c["disableWhileTyping"])


def kde_switch(n):
    run("busctl", "--user", "call", "org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts", "setLayout", "u", str(int(n)), check=True)


# ---- Hyprland --------------------------------------------------------------------------------
def hypr():
    spec = importlib.util.spec_from_file_location("hypr", os.path.join(HERE, "hypr.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def hyprland_get():
    h = hypr()
    def opt(name):
        try:
            o = json.loads(h.hyprctl("getoption", "input:" + name, "-j"))
        except ValueError:
            return None
        for k in ("str", "int", "float", "bool"):
            if k in o:
                return "" if o[k] == "[[EMPTY]]" else o[k]
        return None
    try:
        devs = json.loads(h.hyprctl("devices", "-j") or "{}")
    except ValueError:
        devs = {}
    kbs = devs.get("keyboards", [])
    main = next((k for k in kbs if k.get("main")), kbs[0] if kbs else {})
    lays = split(opt("kb_layout")) or ["us"]
    accel = opt("accel_profile") or ""
    return {"keyboard": {"layouts": lays, "variants": split(opt("kb_variant"), len(lays)), "options": opt("kb_options") or "",
                         "current": int(main.get("active_layout_index", 0) or 0),
                         "repeatDelay": int(opt("repeat_delay") or 600), "repeatRate": int(opt("repeat_rate") or 25),
                         "numlock": "on" if opt("numlock_by_default") else "off"},
            "mouse": {"present": bool(devs.get("mice")), "leftHanded": bool(opt("left_handed")),
                      "speed": float(opt("sensitivity") or 0), "precision": accel != "flat",
                      "naturalScroll": bool(opt("natural_scroll")), "scrollFactor": float(opt("scroll_factor") or 1)},
            "touchpad": {"present": touchpad_present(), "tapToClick": bool(opt("touchpad:tap_to_click")),
                         "naturalScroll": bool(opt("touchpad:natural_scroll")),
                         "disableWhileTyping": bool(opt("touchpad:disable_while_typing")),
                         "scrollFactor": float(opt("touchpad:scroll_factor") or 1), "speed": 0.0}}


def hyprland_input(ch):
    """Unified changes → Hyprland's `input` options."""
    kb, m, t = ch.get("keyboard", {}), ch.get("mouse", {}), ch.get("touchpad", {})
    check_keyboard(kb)
    out = {}
    if "layouts" in kb:
        out["kb_layout"] = ",".join(kb["layouts"])
        out["kb_variant"] = ",".join(split(",".join(kb.get("variants", [])), len(kb["layouts"])))
    elif "variants" in kb:
        out["kb_variant"] = ",".join(kb["variants"])
    if "options" in kb:
        out["kb_options"] = kb["options"]
    if "repeatDelay" in kb:
        out["repeat_delay"] = int(clamp(kb["repeatDelay"], 100, 2000))
    if "repeatRate" in kb:
        out["repeat_rate"] = int(clamp(kb["repeatRate"], 1, 100))
    if "numlock" in kb:
        out["numlock_by_default"] = kb["numlock"] == "on"
    if "leftHanded" in m:
        out["left_handed"] = bool(m["leftHanded"])
    if "speed" in m:
        out["sensitivity"] = round(clamp(m["speed"], -1, 1), 3)
    if "precision" in m:
        out["accel_profile"] = "adaptive" if m["precision"] else "flat"
    if "naturalScroll" in m:
        out["natural_scroll"] = bool(m["naturalScroll"])
    if "scrollFactor" in m:
        out["scroll_factor"] = round(clamp(m["scrollFactor"], 0.1, 10), 2)
    tp = {}
    for k, hk in (("tapToClick", "tap_to_click"), ("naturalScroll", "natural_scroll"), ("disableWhileTyping", "disable_while_typing")):
        if k in t:
            tp[hk] = bool(t[k])
    if "scrollFactor" in t:
        tp["scroll_factor"] = round(clamp(t["scrollFactor"], 0.1, 10), 2)
    if tp:
        out["touchpad"] = tp
    return out


def hyprland_set(ch):
    h = hypr()
    opts = hyprland_input(ch)
    if not opts:
        return
    with h.Lock():
        h.set_input(opts)


def hyprland_switch(n):
    hypr().hyprctl("switchxkblayout", "all", str(int(n)), check=True)


# ---- keyboard shortcuts (read only) ------------------------------------------------------------
MODS = [(64, "Super"), (4, "Ctrl"), (8, "Alt"), (1, "Shift")]
ACTIONS = {"exec_cmd": "Run a command", "close": "Close the window", "float": "Float or tile the window", "fullscreen": "Fullscreen",
           "pseudo": "Pseudo-tile", "togglesplit": "Change split direction", "layout": "Layout action", "exit": "Exit Hyprland",
           "focus": "Move focus", "move": "Move the window", "workspace": "Go to workspace", "resize": "Resize the window",
           "drag": "Drag the window", "swap": "Swap windows", "global": "Shell action", "pin": "Pin the window"}


KEYNAMES = {"SUPER_L": "", "SUPER_R": "", "XF86AudioRaiseVolume": "Volume up", "XF86AudioLowerVolume": "Volume down",
            "XF86AudioMute": "Mute", "XF86AudioMicMute": "Mic mute", "XF86AudioPlay": "Play", "XF86AudioPause": "Pause",
            "XF86AudioNext": "Next track", "XF86AudioPrev": "Previous track", "XF86MonBrightnessUp": "Brightness up",
            "XF86MonBrightnessDown": "Brightness down", "mouse:272": "Left mouse button", "mouse:273": "Right mouse button",
            "mouse_down": "Scroll down", "mouse_up": "Scroll up", "Print": "Print Screen",
            "mouse:274": "Middle mouse button", "mouse:275": "Back mouse button", "mouse:276": "Forward mouse button",
            "code:82": "Keypad minus", "code:86": "Keypad plus", "code:63": "Keypad times", "code:106": "Keypad slash"}


# keys bound by code (layout-independent), as ii does for workspaces: number row and keypad digits
CODE_DIGITS = dict([("code:%d" % (10 + i), str((i + 1) % 10)) for i in range(10)]
                   + [("code:%d" % c, str(d)) for c, d in ((87, 1), (88, 2), (89, 3), (83, 4), (84, 5), (85, 6), (79, 7), (80, 8), (81, 9), (90, 0))])


def lua_calls(text, name):
    """Each `name(` … `)` call's top-level arguments, as source strings (quotes and nesting aware)."""
    out, i = [], 0
    while True:
        i = text.find(name + "(", i)
        if i < 0:
            return out
        j, depth, args, cur, q = i + len(name) + 1, 1, [], "", None
        while j < len(text) and depth:
            c = text[j]
            if q:
                cur += c
                if c == "\\" and j + 1 < len(text):
                    cur += text[j + 1]; j += 1
                elif c == q:
                    q = None
            elif c in "\"'":
                q = c; cur += c
            elif c in "({[":
                depth += 1; cur += c
            elif c in ")}]":
                depth -= 1
                if depth:
                    cur += c
            elif c == "," and depth == 1:
                args.append(cur.strip()); cur = ""
            elif c == "-" and text.startswith("--", j):      # a comment: skip to the line's end
                j = text.find("\n", j)
                if j < 0:
                    break
                continue
            else:
                cur += c
            j += 1
        args.append(cur.strip())
        out.append(args)
        i = j


def lua_string(expr, var, depth=0):
    """A Lua string expression ("a" .. name .. "b") → text; unknown parts become ''."""
    if depth > 8:
        return ""
    parts = []
    for p in re.split(r"\s*\.\.\s*", expr.strip()):
        m = re.fullmatch(r'"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\'', p)
        if m:
            parts.append(m.group(1) if m.group(1) is not None else m.group(2))
        elif p in var:
            parts.append(lua_string(var[p], var, depth + 1))
    return "".join(parts)


def combo_keys(text):
    keys = [k.strip() for k in text.split("+") if k.strip()]
    return tuple(sorted(k.upper() for k in keys))


def pretty_command(cmd):
    # the first real choice, not its fallbacks nor a "is the shell alive?" check in front of them
    cmd = next((c.strip() for c in cmd.split(" || ") if "TEST_ALIVE" not in c), cmd.split(" || ")[0]).strip()
    m = re.match(r"qs -c \S+ ipc call (\S+)(?: (\S+))?", cmd)
    if m:
        return "Shell: " + " ".join(re.sub(r"(?<=[a-z])(?=[A-Z])", " ", w).lower() for w in m.groups() if w)
    cmd = re.sub(r"(\$HOME|~|/home/[^/\s]+)(/[^\s'\"]+)+/", "", cmd)    # paths → their last part
    cmd = re.sub(r"^(python3|bash|sh)( -I)? ", "", cmd)
    return "Run " + (cmd if len(cmd) <= 60 else cmd[:57] + "…")


def pretty_action(disp, detail):
    if disp == "exec_cmd" and detail:
        return pretty_command(detail)
    if disp == "global" and detail:
        what = detail.split(":", 1)[-1]
        return "Shell: " + re.sub(r"(?<=[a-z])(?=[A-Z])", " ", what).lower()
    name = ACTIONS.get(disp.split(".")[-1], disp.split(".")[-1].replace("_", " ").capitalize())
    d = re.sub(r'\w+\s*=\s*|[{}"]', "", detail or "").strip(" ,")
    return name + (" · " + d if d and len(d) < 30 else "")


def hypr_shortcuts():
    h = hypr()
    try:
        binds = json.loads(h.hyprctl("binds", "-j") or "[]")
    except ValueError:
        binds = []
    # what each bind does, from your config's source: keys → [(dispatcher, detail, description)]
    src = {}
    for f in sorted(glob.glob(os.path.join(h.HYPR, "**", "*.lua"), recursive=True)):
        try:
            text = open(f, errors="replace").read()
        except OSError:
            continue
        var = dict(re.findall(r"^\s*(?:local\s+)?(\w+)\s*=\s*([^\n]+?)\s*$", text, re.M))
        for args in lua_calls(text, "hl.bind"):
            if len(args) < 2:
                continue
            keys = combo_keys(lua_string(args[0], var))
            action = var.get(args[1], args[1]) if re.fullmatch(r"\w+", args[1]) else args[1]
            m = re.match(r"hl\.dsp\.([\w.]+)\((.*)\)\s*$", action, re.S)
            disp, inner = (m.group(1), m.group(2)) if m else ("", "")
            detail = lua_string(inner, var) if inner.strip()[:1] in "\"'" or re.match(r"\w+\s*\.\.", inner.strip()) or inner.strip() in var else inner
            desc = re.search(r'description\s*=\s*"([^"]*)"', args[2]) if len(args) > 2 else None
            src.setdefault(keys, []).append((disp.split(".")[-1], detail, desc.group(1) if desc else ""))
    rows, seen = [], set()
    for b in binds:
        mods = [n for bit, n in MODS if b.get("modmask", 0) & bit]
        key = b.get("key") or ("code:%s" % b.get("keycode"))
        disp = re.sub(r"^HL\.Dispatcher\((.*)\)$", r"\1", b.get("dispatcher", ""))
        keys = combo_keys(" + ".join(mods + [key]))
        cand = [c for c in src.get(keys, []) if c[0] == disp.split(".")[-1]] or src.get(keys, [])
        own = b.get("description") or ""
        if re.match(r"^Function: 0x[0-9a-f]+$", own):       # Hyprland's placeholder for a Lua function
            own = ""
        name = own or next((c[2] for c in cand if c[2]), "")
        digit = key if re.fullmatch(r"\d", key) else CODE_DIGITS.get(key.lower(), "")
        if not name:
            lua_fn = disp.lower().startswith("function:")
            name = "Custom action" if lua_fn else pretty_action(disp, cand[0][1] if cand else "")
            if digit and (disp in ("focus", "move") or lua_fn):      # workspace binds (a loop, or Lua)
                n = "10" if digit == "0" else digit
                name = ("Move the window to workspace " if disp == "move" or "Alt" in mods or "Shift" in mods else "Go to workspace ") + n
        keypad = key.lower() in CODE_DIGITS and int(key.split(":")[1]) >= 79
        label = ("Keypad " + digit if keypad else digit) if key.lower() in CODE_DIGITS else \
                KEYNAMES.get(key, key[:1].upper() + key[1:] if len(key) > 1 and key.islower() else key)
        shown = " + ".join(mods + ([label] if label else [])) + (" (tap)" if key in ("SUPER_L", "SUPER_R") and mods == ["Super"] else "")
        rows.append({"group": b.get("submap") or "Hyprland", "name": name, "keys": shown or key,
                     "described": bool(own or any(c[2] for c in cand))})
    # a key with a described bind: its undescribed twins are fallbacks (ii pairs them) — hide those
    described = {r["keys"] for r in rows if r["described"]}
    out = []
    for r in rows:
        if r["keys"] in described and not r["described"]:
            continue
        k = (r["keys"], r["name"])
        if k in seen:
            continue
        seen.add(k)
        out.append({"group": r["group"], "name": r["name"], "keys": r["keys"]})
    return out


def kde_shortcuts():
    path = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "kglobalshortcutsrc")
    out, group, friendly = [], "", {}
    try:
        lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    except OSError:
        return []
    for line in lines:
        m = re.match(r"^\[(.+)\]$", line)
        if m:
            group = m.group(1)
            continue
        k, sep, v = line.partition("=")
        if not sep or not group:
            continue
        if k == "_k_friendly_name":
            friendly[group] = v
            continue
        parts = v.split(",")
        active, name = parts[0], ",".join(parts[2:]) if len(parts) > 2 else k
        if not active or active == "none":
            continue
        for keys in active.split("\\t"):
            out.append({"group": group, "name": name or k, "keys": keys.replace("Meta", "Super")})
    for s in out:
        s["group"] = friendly.get(s["group"], s["group"])
    return out


def main(argv):
    try:
        if len(argv) == 2 and argv[1] == "catalog":
            print(json.dumps(catalog()))
            return 0
        if len(argv) >= 3 and argv[1] in ("kde", "hyprland"):
            d, cmd = argv[1], argv[2]
            if cmd == "get" and len(argv) == 3:
                print(json.dumps(kde_get() if d == "kde" else hyprland_get()))
                return 0
            if cmd == "set" and len(argv) == 4:
                ch = json.loads(argv[3])
                if not isinstance(ch, dict):
                    raise ValueError("changes must be a JSON object")
                (kde_set if d == "kde" else hyprland_set)(ch)
                return 0
            if cmd == "shortcuts" and len(argv) == 3:
                print(json.dumps(kde_shortcuts() if d == "kde" else hypr_shortcuts()))
                return 0
            if cmd == "switch" and len(argv) == 4:
                (kde_switch if d == "kde" else hyprland_switch)(argv[3])
                return 0
        print(__doc__, file=sys.stderr)
        return 2
    except (OSError, ValueError, RuntimeError, KeyError, TypeError, subprocess.SubprocessError) as e:
        msg = str(e).strip()
        print("input.py: " + (msg.splitlines()[-1] if msg else "failed"), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
