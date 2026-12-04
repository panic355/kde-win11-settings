#!/usr/bin/env python3
"""Do not disturb, for whichever notification app is running.

  notify.py get            → JSON { app, dnd, settable, installed: [..] }   app: plasma | ii | swaync | dunst | mako | ""
  notify.py set on|off

Plasma keeps it in plasmanotifyrc [DoNotDisturb] Until (a date; Plasma's notifications watch
that file). SwayNC, dunst and mako are asked through their own command-line tools. mako only
hides notifications while on if its config has a [mode=do-not-disturb] section with invisible=1.
"""
import json, os, re, shutil, subprocess, sys, time

FAR = "2099,12,31,0,0,0"            # KConfig's QDateTime format: "until you turn it off"
APPS = ("swaync", "dunst", "mako")
CLIENT = {"swaync": "swaync-client", "dunst": "dunstctl", "mako": "makoctl"}


def run(*cmd, check=False):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
    if check and r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip() or cmd[0] + " failed")
    return r.stdout.strip()


def running(name):
    return subprocess.run(["pgrep", "-x", name], capture_output=True).returncode == 0


def owner():
    """Name of the process that shows notifications (owns org.freedesktop.Notifications)."""
    r = subprocess.run(["busctl", "--user", "--json=short", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
                        "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", "org.freedesktop.Notifications"],
                       capture_output=True, text=True, timeout=5)
    try:
        pid = json.loads(r.stdout)["data"][0]
        return open("/proc/%d/cmdline" % pid, "rb").read().replace(b"\0", b" ").decode(errors="replace").strip()
    except (ValueError, KeyError, IndexError, OSError, TypeError):
        return ""


def app():
    # illogical-impulse's shell shows them itself (its Do not disturb lives in its sidebar)
    if re.match(r"^(\S*/)?(qs|quickshell) (-c|--config) ii( |$)", owner()):
        return "ii"
    for a in APPS:
        if running(a):
            return a
    if running("plasmashell"):
        return "plasma"
    return ""


def plasma_dnd():
    v = run("kreadconfig6", "--file", "plasmanotifyrc", "--group", "DoNotDisturb", "--key", "Until")
    if not v:
        return False
    try:
        if "," in v:
            parts = [int(float(x)) for x in v.split(",")[:6]]
        else:                                           # ISO 8601
            parts = [int(x) for x in re.findall(r"\d+", v)[:6]]
        parts += [0] * (6 - len(parts))
        return time.mktime(tuple(parts) + (0, 0, -1)) > time.time()
    except (ValueError, OverflowError):
        return False


def get():
    a = app()
    dnd = False
    if a == "plasma":
        dnd = plasma_dnd()
    elif a == "swaync":
        dnd = run("swaync-client", "-D").lower() == "true"
    elif a == "dunst":
        dnd = run("dunstctl", "is-paused").lower() == "true"
    elif a == "mako":
        dnd = "do-not-disturb" in run("makoctl", "mode").split()
    return {"app": a, "dnd": dnd, "settable": a != "ii", "installed": [x for x in APPS if shutil.which(x)]}


def set_dnd(on):
    a = app()
    if a == "plasma":
        args = ["kwriteconfig6", "--notify", "--file", "plasmanotifyrc", "--group", "DoNotDisturb", "--key", "Until"]
        run(*(args + [FAR] if on else args + ["--delete"]), check=True)
    elif a == "swaync":
        run("swaync-client", "-dn" if on else "-df", check=True)
    elif a == "dunst":
        run("dunstctl", "set-paused", "true" if on else "false", check=True)
    elif a == "mako":
        run("makoctl", "mode", "-a" if on else "-r", "do-not-disturb", check=True)
    elif a == "ii":
        raise RuntimeError("illogical-impulse's Do not disturb is in its sidebar (no outside switch)")
    else:
        raise RuntimeError("no notification app is running")


def main(argv):
    try:
        if argv[1:] == ["get"]:
            print(json.dumps(get()))
        elif len(argv) == 3 and argv[1] == "set" and argv[2] in ("on", "off"):
            set_dnd(argv[2] == "on")
        else:
            print(__doc__, file=sys.stderr)
            return 2
        return 0
    except (OSError, RuntimeError, subprocess.SubprocessError) as e:
        print("notify.py: " + (str(e).strip().splitlines() or ["failed"])[-1], file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
