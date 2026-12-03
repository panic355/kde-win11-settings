#!/usr/bin/env python3
"""Smart tab for Hyprland (0.55+, Lua config): tap Super to hide a fullscreen game, tap again
to bring it back. Bound to Super by Settings (Fluent) → Gaming → Smart tab.

  - a game is parked              → move it back to its workspace, focused, fullscreen again
  - the focused window is fullscreen → park it on special:parked (it keeps running)
  - otherwise                     → the fallback chosen in the app (launcher, search, nothing)

  super-tap.py            the tap
  super-tap.py status     → JSON: the parked window, if any { title, class, workspace }
  super-tap.py restore    bring a parked window back (the app's Restore button)
"""
import json, os, re, subprocess, sys

RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
PARKED = os.path.join(RUNTIME, "kde-win11-settings-parked.json")
CONF = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
SETTINGS = os.path.join(CONF, "kde-win11-settings", "hyprland.json")


def hypr(*args):
    return subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=5).stdout


def dispatch(lua):
    hypr("dispatch", lua)


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def clients():
    try:
        return json.loads(hypr("clients", "-j") or "[]")
    except ValueError:
        return []


def parked():
    """The parked window's record, if that window still exists."""
    try:
        st = json.load(open(PARKED))
    except (OSError, ValueError):
        return None
    c = next((c for c in clients() if c.get("address") == st.get("address")), None)
    if not c:
        try:
            os.remove(PARKED)
        except OSError:
            pass
        return None
    st["title"], st["class"] = c.get("title", ""), c.get("class", "")
    return st


def workspace_ref(name):
    """Numbered workspaces by number, named ones as name:… (a bare name could be read as something else)."""
    return name if re.fullmatch(r"-?\d+", str(name)) or str(name).startswith(("special:", "name:")) else "name:" + str(name)


def restore(st):
    a = "address:" + st["address"]
    dispatch("hl.dsp.window.move({ workspace = %s, window = %s })" % (lua_str(workspace_ref(st["workspace"])), lua_str(a)))
    dispatch("hl.dsp.focus({ window = %s })" % lua_str(a))
    mode = {1: "maximized", 2: "fullscreen"}.get(int(st.get("fullscreen") or 0))
    if mode:
        dispatch('hl.dsp.window.fullscreen({ action = "set", mode = %s, window = %s })' % (lua_str(mode), lua_str(a)))
    os.remove(PARKED)


def fallback():
    try:
        fb = json.load(open(SETTINGS)).get("smartTab", {}).get("fallback", {})
    except (OSError, ValueError):
        fb = {}
    kind, value = fb.get("kind", "none"), fb.get("value", "")
    if kind == "exec" and value:
        subprocess.Popen(["sh", "-c", value], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif kind == "dispatch" and value:
        dispatch(value)


def tap():
    st = parked()
    if st:
        restore(st)
        return
    try:
        w = json.loads(hypr("activewindow", "-j") or "{}")
    except ValueError:
        w = {}
    # 2 = fullscreen (games); 1 = maximized, which isn't hidden: Super opens the launcher as usual
    if w.get("address") and w.get("fullscreen", 0) == 2:
        json.dump({"address": w["address"], "workspace": w["workspace"]["name"], "fullscreen": w["fullscreen"]},
                  open(PARKED, "w"))
        dispatch('hl.dsp.window.move({ workspace = "special:parked", follow = false, window = %s })'
                 % lua_str("address:" + w["address"]))
        return
    fallback()


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "status":
        st = parked()
        print(json.dumps({k: st[k] for k in ("title", "class", "workspace")} if st else {}))
    elif cmd == "restore":
        st = parked()
        if st:
            restore(st)
    elif cmd == "":
        tap()
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
