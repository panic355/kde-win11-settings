#!/usr/bin/env python3
"""hypr.py window look / cursor / notification autostart and notify.py's Plasma date check,
without a running desktop (hyprctl is stubbed, kwriteconfig6 writes into a scratch folder)."""
import importlib.util, os, shutil, subprocess, sys, tempfile, time
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
fails = 0
def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name); fails += 0 if cond else 1

def load(name, conf_home):
    os.environ["XDG_CONFIG_HOME"] = conf_home
    spec = importlib.util.spec_from_file_location(name, os.path.join(here, "..", "helpers", name + ".py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m

with tempfile.TemporaryDirectory() as t:
    os.makedirs(os.path.join(t, "hypr"))
    open(os.path.join(t, "hypr", "hyprland.lua"), "w").write("-- user config\n")
    h = load("hypr", t)
    calls = []
    h.hyprctl = lambda *a, **k: calls.append(a) or "ok"
    h.set_look({"general": {"gaps_in": 2, "gaps_out": 6}})
    h.set_look({"general": {"col": {"active_border": "rgb(0078d4)"}}, "decoration": {"rounding": 0}})
    st = h.load_state()
    check("look merges", st["look"] == {"general": {"gaps_in": 2, "gaps_out": 6, "col": {"active_border": "rgb(0078d4)"}}, "decoration": {"rounding": 0}})
    check("look applied live", calls[0] == ("eval", "hl.config({ general = { gaps_in = 2, gaps_out = 6 } })"))
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("look in the generated file", 'hl.config({ decoration = { rounding = 0 }, general = { col = { active_border = "rgb(0078d4)" }, gaps_in = 2, gaps_out = 6 } })' in lua)
    calls.clear()
    h.reset_look("general.col.active_border")
    check("reset drops the option", "col" not in h.load_state()["look"]["general"])
    check("reset without our file loaded sets Hyprland's default", calls and calls[0][0] == "eval" and "rgba(33ccffee)" in calls[0][1] and "angle = 45" in calls[0][1])
    h.include(); calls.clear()
    h.reset_look("decoration.rounding")
    check("reset with our file loaded reloads the config", calls == [("reload", "config-only")])
    for bad, why in (({"decoration": {"rounding": "x"}}, "a string as a number"), ({"decoration": {"rounding": 500}}, "a huge number"),
                     ({"general": {"col": {"active_border": 'red") os.exit("'}}}, "Lua injection in a color"),
                     ({"misc": {"x": 1}}, "an unknown option"), ({"animations": {"enabled": 1}}, "a number as a bool")):
        try:
            h.check_look(bad); ok = False
        except ValueError:
            ok = True
        check("look refuses " + why, ok)
    try:
        h.reset_look("misc.x"); ok = False
    except ValueError:
        ok = True
    check("reset refuses an unknown option", ok)

    h.set_cursor("Adwaita", 32)
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("cursor env lines", 'hl.env("XCURSOR_THEME", "Adwaita")' in lua and 'hl.env("HYPRCURSOR_SIZE", "32")' in lua)
    check("cursor set live", ("setcursor", "Adwaita", "32") in calls)
    for th, sz in (("x;rm", 24), ("Adwaita", 2), ('a"b', 24)):
        try:
            h.set_cursor(th, sz); ok = False
        except ValueError:
            ok = True
        check("cursor refuses %r %r" % (th, sz), ok)

    h.ensure_running = lambda name, args=(): calls.append(("start", name))
    h.notifications_start("swaync")
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("swaync starts with Hyprland", "pgrep -x swaync >/dev/null || swaync" in lua and ("start", "swaync") in calls)
    try:
        h.notifications_start("evil"); ok = False
    except ValueError:
        ok = True
    check("only swaync can be started", ok)

if shutil.which("kwriteconfig6"):
    with tempfile.TemporaryDirectory() as t:
        n = load("notify", t)
        check("no DND date: off", n.plasma_dnd() is False)
        subprocess.run(["kwriteconfig6", "--file", "plasmanotifyrc", "--group", "DoNotDisturb", "--key", "Until", n.FAR], env=dict(os.environ, XDG_CONFIG_HOME=t))
        check("far date: on", n.plasma_dnd() is True)
        past = time.localtime(time.time() - 3600)
        subprocess.run(["kwriteconfig6", "--file", "plasmanotifyrc", "--group", "DoNotDisturb", "--key", "Until",
                        time.strftime("%Y-%m-%dT%H:%M:%S", past)], env=dict(os.environ, XDG_CONFIG_HOME=t))
        check("an hour ago (ISO): off", n.plasma_dnd() is False)
        fut = time.localtime(time.time() + 3600)
        subprocess.run(["kwriteconfig6", "--file", "plasmanotifyrc", "--group", "DoNotDisturb", "--key", "Until",
                        "%d,%d,%d,%d,%d,%d" % fut[:6]], env=dict(os.environ, XDG_CONFIG_HOME=t))
        check("in an hour (list): on", n.plasma_dnd() is True)

print("%d failed" % fails)
sys.exit(1 if fails else 0)
