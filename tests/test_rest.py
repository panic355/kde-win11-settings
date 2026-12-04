#!/usr/bin/env python3
"""Night light schedule, hypridle, Print Screen, polkit agent and autostart lines in hypr.py;
autostart.py and the KDE shortcut reader, all in scratch folders (no desktop needed)."""
import importlib.util, json, os, subprocess, sys, tempfile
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
    h.ensure_running = lambda name, args=(): calls.append(("start", name) + tuple(args))
    h.running = lambda name: False
    # never signal real processes from a test
    real_run = h.subprocess.run
    def fake_run(cmd, *a, **k):
        if cmd and cmd[0] == "pkill":
            calls.append(tuple(cmd))
            return h.subprocess.CompletedProcess(cmd, 1, "", "")
        return real_run(cmd, *a, **k)
    h.subprocess.run = fake_run

    h.nightlight(True, 3500, "21:30", "7:05")
    conf = open(os.path.join(t, "hypr", "hyprsunset.conf")).read()
    check("schedule profiles", "time = 7:05\n    identity = true" in conf and "time = 21:30\n    temperature = 3500" in conf)
    check("scheduled hyprsunset starts without -t", ("start", "hyprsunset") in calls)
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("autostart without -t when scheduled", "|| hyprsunset\")" in lua)
    open(os.path.join(t, "hypr", "hyprsunset.conf"), "a").write("max-gamma = 150\n")
    calls.clear()
    h.nightlight(True, 4000)
    conf = open(os.path.join(t, "hypr", "hyprsunset.conf")).read()
    check("no schedule: profiles gone, user line kept", "profile" not in conf and "max-gamma = 150" in conf)
    check("leaving a schedule restarts with -t", ("start", "hyprsunset", "-t", "4000") in calls)
    for bad in (("24:00", "7:00"), ("21:00", "7"), ("x", "y")):
        try:
            h.nightlight(True, 4000, *bad); ok = False
        except ValueError:
            ok = True
        check("refused times %s-%s" % bad, ok)

    h.shutil.which = lambda n: "/usr/bin/" + n
    h.set_idle({"lock": 300, "screenOff": 600})
    idle = open(os.path.join(t, "hypr", "hypridle.conf")).read()
    check("hypridle lock listener", "timeout = 300\n    on-timeout = loginctl lock-session" in idle)
    check("lock_cmd only written when locking", "lock_cmd = pidof hyprlock" in idle)
    check("hypridle screen off with the Lua dpms dispatcher",
          "on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = \"off\" })'" in idle and "before_sleep_cmd = loginctl lock-session" in idle)
    check("hyprlock.conf written when missing", "input-field" in open(os.path.join(t, "hypr", "hyprlock.conf")).read())
    open(os.path.join(t, "hypr", "hyprlock.conf"), "w").write("# mine\n")
    h.set_idle({"sleep": 1800})
    check("existing hyprlock.conf kept", open(os.path.join(t, "hypr", "hyprlock.conf")).read() == "# mine\n")
    check("sleep listener added, others kept", "systemctl suspend" in open(os.path.join(t, "hypr", "hypridle.conf")).read()
          and h.load_state()["idle"] == {"lock": 300, "screenOff": 600, "sleep": 1800})
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("hypridle starts with Hyprland", "pgrep -x hypridle >/dev/null || hypridle" in lua)
    check("polkit agent starts with Hyprland (checked by process name)", "pgrep -x 'polkit-kde-auth|" in lua)
    # the check must not find the shell that runs it (its line contains the agent's path)
    agent_line = [l for l in lua.splitlines() if "polkit-kde-auth" in l][0]
    cmd = agent_line.split('hl.exec_cmd("', 1)[1].rsplit('")', 1)[0].replace("/usr/lib/polkit-kde-authentication-agent-1", "echo would-start")
    r = subprocess.run(["sh", "-c", cmd], capture_output=True, text=True)
    running_agent = subprocess.run(["pgrep", "-x", "polkit-kde-auth|hyprpolkitagent|polkit-gnome-au|lxpolkit|polkit-mate-aut"], capture_output=True).returncode == 0
    check("agent check doesn't match itself", running_agent or "would-start" in r.stdout)
    for bad in ({"lock": -1}, {"lock": True}, {"nap": 5}, {"sleep": "60"}):
        try:
            h.set_idle(bad); ok = False
        except ValueError:
            ok = True
        check("idle refuses %r" % bad, ok)
    h.set_idle({"lock": 0, "screenOff": 600, "sleep": 0})
    idle = open(os.path.join(t, "hypr", "hypridle.conf")).read()
    check("screen off only: your own lock_cmd isn't overridden", "lock_cmd" not in idle and "general" not in idle and "dpms" in idle)
    open(os.path.join(t, "hypr", "hypridle.conf"), "a").write("listener {\n    timeout = 99\n    on-timeout = notify-send hi\n}\n")
    calls.clear()
    h.set_idle({"lock": 0, "screenOff": 0, "sleep": 0})
    check("all off: empty block, your listener kept", "dpms" not in open(os.path.join(t, "hypr", "hypridle.conf")).read()
          and "notify-send hi" in open(os.path.join(t, "hypr", "hypridle.conf")).read())
    check("all off but your own listeners: hypridle restarted, not just stopped", ("start", "hypridle") in calls)

    st = h.load_state(); st["printScreen"] = True; h.save_state(st)
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("Print Screen binds", 'hl.bind("Print", hl.dsp.exec_cmd("hyprshot -m region")' in lua and 'hl.unbind("SHIFT + Print")' in lua)

    st = h.load_state(); st["autostart"] = True; h.save_state(st)
    check("startup apps run with Hyprland", "autostart.py' run" in open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
          or "autostart.py run" in open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read())

    calls.clear()
    h.set_look({"general": {"layout": "master"}, "input": {"follow_mouse": 2}})
    check("layout and hover focus via look", calls[0] == ("eval", "hl.config({ general = { layout = \"master\" }, input = { follow_mouse = 2 } })"))
    try:
        h.set_look({"general": {"layout": "spiral"}}); ok = False
    except ValueError:
        ok = True
    check("unknown layout refused", ok)

    h.subprocess.run = real_run

# illogical-impulse: wallpapers go through its switchwall.sh, and hyprpaper isn't started
with tempfile.TemporaryDirectory() as t:
    os.makedirs(os.path.join(t, "hypr"))
    open(os.path.join(t, "hypr", "hyprland.lua"), "w").write('hl.exec_cmd("qs -c $qsConfig")\n')
    sw = os.path.join(t, "quickshell", "ii", "scripts", "colors", "switchwall.sh")
    os.makedirs(os.path.dirname(sw))
    log = os.path.join(t, "args")
    open(sw, "w").write('#!/bin/bash\necho "$@" > %s\n' % log)
    img = os.path.join(t, "pic.png"); open(img, "wb").write(b"x")
    h = load("hypr", t)
    h.ii_running = lambda: True
    h.ensure_running = lambda name, args=(): (_ for _ in ()).throw(AssertionError("must not start " + name))
    h.hyprctl = lambda *a, **k: "[]"
    h.set_wallpaper("DP-1", img, "fill", True)
    check("ii: picture handed to switchwall.sh", open(log).read().strip() == "--image " + img)
    check("ii: kept apart from the hyprpaper wallpapers", h.load_state()["iiWallpaper"]["path"] == img and not h.load_state().get("wallpapers"))
    check("ii in your config: hyprpaper not started at login", "hyprpaper" not in open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read())
    check("ii: state says so", h.shell_wallpaper() == "ii")

# illogical-impulse: night light into its config, its own idle timers edited in place, include order
with tempfile.TemporaryDirectory() as t:
    os.makedirs(os.path.join(t, "hypr", "hyprland"))
    main_lua = '-- ii\nrequire("hyprland.general")\n\n-- Shell overrides --\nrequire("hyprland.shellOverrides.main")\n\n-- Settings (Fluent): monitors, wallpaper and night light set in the app\npcall(require, "kde-win11-settings")\n'
    open(os.path.join(t, "hypr", "hyprland.lua"), "w").write(main_lua)
    open(os.path.join(t, "hypr", "hypridle.conf"), "w").write(
        "$lock_cmd = hyprctl dispatch 'hl.dsp.global(\"quickshell:lock\")'\n\ngeneral {\n    lock_cmd = $lock_cmd\n}\n\n"
        "listener {\n    timeout = 300 # 5mins\n    on-timeout = loginctl lock-session\n}\n\n"
        "listener {\n    timeout = 600 # 10mins\n    on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = \"disable\" })'\n    on-resume = hyprctl dispatch 'hl.dsp.dpms({ action = \"enable\" })'\n}\n")
    os.makedirs(os.path.join(t, "illogical-impulse"))
    open(os.path.join(t, "illogical-impulse", "config.json"), "w").write(json.dumps({"light": {"night": {"automatic": True, "colorTemperature": 5000, "from": "19:00", "to": "06:30"}}, "bar": {"bottom": False}}, indent=4))
    sw = os.path.join(t, "quickshell", "ii", "scripts", "colors", "switchwall.sh")
    os.makedirs(os.path.dirname(sw)); log = os.path.join(t, "args")
    open(sw, "w").write('#!/bin/bash\necho "$@" >> %s\n' % log)
    h = load("hypr", t)
    calls = []
    h.ii_running = lambda: True
    h.hyprctl = lambda *a, **k: calls.append(a) or ""
    h.running = lambda name: name == "hyprsunset"
    h.ensure_running = lambda name, args=(): calls.append(("start", name))
    real_run = h.subprocess.run
    h.subprocess.run = lambda cmd, *a, **k: (calls.append(tuple(cmd)) or h.subprocess.CompletedProcess(cmd, 1, "", "")) if cmd[0] == "pkill" else real_run(cmd, *a, **k)
    h.nightlight(True, 4200, "20:30", "7:05")
    n = json.load(open(os.path.join(t, "illogical-impulse", "config.json")))["light"]["night"]
    check("ii night light: schedule into its config", n == {"automatic": True, "colorTemperature": 4200, "from": "20:30", "to": "07:05"})
    check("ii night light: no hyprsunset.conf of ours", not os.path.exists(os.path.join(t, "hypr", "hyprsunset.conf")))
    calls.clear()
    h.nightlight(True, 3800)
    n = json.load(open(os.path.join(t, "illogical-impulse", "config.json")))["light"]["night"]
    check("ii always on: automatic off, temperature set", n["automatic"] is False and ("hyprsunset", "temperature", "3800") in calls)
    check("ii always on survives login", "sleep 5; hyprctl hyprsunset temperature 3800" in open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read())
    calls.clear()
    h.nightlight(False, 3800)
    check("ii off: identity", ("hyprsunset", "identity") in calls)
    check("other ii settings kept", json.load(open(os.path.join(t, "illogical-impulse", "config.json")))["bar"] == {"bottom": False})
    check("ii idle read", h.ii_idle_state() == {"lock": 300, "screenOff": 600, "sleep": 0})
    h.set_idle({"screenOff": 1200, "sleep": 1800})
    idle = open(os.path.join(t, "hypr", "hypridle.conf")).read()
    check("ii idle: its timer edited in place", "timeout = 1200 # 20 min" in idle and idle.count("listener {") == 3 and "general {" in idle and idle.count("general") == 1)
    check("ii idle: missing sleep timer added", "systemctl suspend" in idle)
    h.set_idle({"lock": 0})
    check("ii idle: never = commented out", h.ii_idle_state()["lock"] == 0 and "#kws-off listener {" in open(os.path.join(t, "hypr", "hypridle.conf")).read())
    h.set_idle({"lock": 600})
    check("ii idle: back on", h.ii_idle_state() == {"lock": 600, "screenOff": 1200, "sleep": 1800} and "#kws-off" not in open(os.path.join(t, "hypr", "hypridle.conf")).read())
    check("ii idle: hypridle restarted", ("start", "hypridle") in calls)
    h.include()
    lua = open(os.path.join(t, "hypr", "hyprland.lua")).read()
    check("include moved above ii's shellOverrides", lua.count('pcall(require, "kde-win11-settings")') == 1
          and lua.index('pcall(require, "kde-win11-settings")') < lua.index('require("hyprland.shellOverrides.main")')
          and lua.index("-- Settings (Fluent)") < lua.index("-- Shell overrides --"))
    h.include()
    check("include stays put the second time", open(os.path.join(t, "hypr", "hyprland.lua")).read() == lua)
    h.ii_colors("light", "#0078d4")
    check("ii colors through its switcher", open(log).read().split("\n")[-2] == "--mode light --color #0078d4 --noswitch")
    try:
        h.ii_colors("pink", None); ok = False
    except ValueError:
        ok = True
    check("ii colors: bad mode refused", ok)
    h.subprocess.run = real_run

# autostart.py in a scratch config/data folder
with tempfile.TemporaryDirectory() as t:
    for d in ("conf/autostart", "sys/autostart", "data/applications"):
        os.makedirs(os.path.join(t, d))
    open(os.path.join(t, "sys/autostart/clock.desktop"), "w").write("[Desktop Entry]\nType=Application\nName=Clock\nExec=clock\n")
    open(os.path.join(t, "sys/autostart/kdeonly.desktop"), "w").write("[Desktop Entry]\nType=Application\nName=K\nExec=k\nOnlyShowIn=KDE;\n")
    open(os.path.join(t, "sys/autostart/hidden.desktop"), "w").write("[Desktop Entry]\nType=Application\nName=Agent\nExec=a\nNoDisplay=true\n")
    open(os.path.join(t, "data/applications/steam.desktop"), "w").write("[Desktop Entry]\nType=Application\nName=Steam\nExec=steam\nIcon=steam\n")
    env = dict(os.environ, XDG_CONFIG_HOME=os.path.join(t, "conf"), XDG_CONFIG_DIRS=os.path.join(t, "sys"),
               XDG_DATA_HOME=os.path.join(t, "data"), XDG_DATA_DIRS=os.path.join(t, "none"), XDG_CURRENT_DESKTOP="Hyprland")
    a = [sys.executable, "-I", os.path.join(here, "..", "helpers", "autostart.py")]
    ls = lambda: json.loads(subprocess.run(a + ["list"], env=env, capture_output=True, text=True).stdout)
    names = [e["name"] for e in ls()]
    check("lists apps for this desktop only, not hidden parts", names == ["Clock"])
    subprocess.run(a + ["set", "clock.desktop", "off"], env=env)
    user = os.path.join(t, "conf/autostart/clock.desktop")
    check("turning a system entry off writes Hidden=true in a user copy", "Hidden=true" in open(user).read() and ls()[0]["enabled"] is False)
    subprocess.run(a + ["set", "clock.desktop", "on"], env=env)
    check("and back on", ls()[0]["enabled"] is True)
    open(os.path.join(t, "sys/autostart/off.desktop"), "w").write("[Desktop Entry]\nType=Application\nName=Off\nExec=o\nX-GNOME-Autostart-enabled=false\n")
    subprocess.run(a + ["set", "off.desktop", "on"], env=env)
    check("turning on a system entry that ships disabled", next(e for e in ls() if e["name"] == "Off")["enabled"] is True)
    os.remove(os.path.join(t, "conf/autostart/off.desktop")); os.remove(os.path.join(t, "sys/autostart/off.desktop"))
    subprocess.run(a + ["add", "steam.desktop"], env=env)
    check("add an app", [e["name"] for e in ls()] == ["Clock", "Steam"])
    subprocess.run(a + ["remove", "steam.desktop"], env=env)
    check("remove an added app", [e["name"] for e in ls()] == ["Clock"])
    r = subprocess.run(a + ["add", "../../etc/passwd"], env=env, capture_output=True, text=True)
    check("refuses paths", r.returncode == 1)
    apps = json.loads(subprocess.run(a + ["apps"], env=env, capture_output=True, text=True).stdout)
    check("installed apps listed", [x["id"] for x in apps] == ["steam.desktop"])

# KDE shortcuts reader
with tempfile.TemporaryDirectory() as t:
    open(os.path.join(t, "kglobalshortcutsrc"), "w").write(
        "[kwin]\n_k_friendly_name=KWin\nWindow Close=Alt+F4,Alt+F4,Close Window\nExpose=none,Ctrl+F9,Toggle Present Windows\n"
        "Overview=Meta+W\\tMeta+Tab,Meta+W,Toggle Overview\n")
    i = load("input", t)
    s = i.kde_shortcuts()
    check("KDE shortcuts: active ones, both keys, friendly group", s == [
        {"group": "KWin", "name": "Close Window", "keys": "Alt+F4"},
        {"group": "KWin", "name": "Toggle Overview", "keys": "Super+W"},
        {"group": "KWin", "name": "Toggle Overview", "keys": "Super+Tab"}])

# Hyprland shortcuts named from ii-style config: variables, multi-line binds, described twins
with tempfile.TemporaryDirectory() as t:
    os.makedirs(os.path.join(t, "hypr", "hyprland"))
    open(os.path.join(t, "hypr", "hyprland", "keybinds.lua"), "w").write(
        'local qsIpcCall = "qs -c $qsConfig ipc call"\n'
        'local searchToggle = hl.dsp.exec_cmd(qsIpcCall .. " search toggle || pkill fuzzel || fuzzel")\n'
        'hl.bind("SUPER + SUPER_L", searchToggle,\n    { release = true, description = "Shell: Toggle search" })\n'
        'hl.bind("SUPER + SUPER_R", searchToggle, { release = true })\n'
        'hl.bind("CTRL + ALT + Delete", hl.dsp.global("quickshell:sessionToggle"), { description = "Shell: Toggle session menu" })\n'
        'hl.bind("CTRL + ALT + Delete", hl.dsp.exec_cmd("qs -c ii ipc call TEST_ALIVE || wlogout"))\n'
        'hl.bind("SUPER + E", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/files.sh --new"))  -- a comment, with (parens)\n')
    i = load("input", t)
    hypr = i.hypr()
    binds = [{"modmask": 64, "key": "SUPER_L", "dispatcher": "HL.Dispatcher(exec_cmd)", "arg": "1", "description": "Shell: Toggle search"},
             {"modmask": 64, "key": "SUPER_R", "dispatcher": "HL.Dispatcher(exec_cmd)", "arg": "2", "description": ""},
             {"modmask": 12, "key": "Delete", "dispatcher": "HL.Dispatcher(global)", "arg": "3", "description": "Shell: Toggle session menu"},
             {"modmask": 12, "key": "Delete", "dispatcher": "HL.Dispatcher(exec_cmd)", "arg": "4", "description": ""},
             {"modmask": 64, "key": "E", "dispatcher": "HL.Dispatcher(exec_cmd)", "arg": "5", "description": ""},
             {"modmask": 64, "key": "code:12", "dispatcher": "function: 0x1", "arg": "6", "description": ""},
             {"modmask": 64, "key": "F4", "dispatcher": "function: 0x2", "arg": "7", "description": ""}]
    hypr.hyprctl = lambda *a, **k: json.dumps(binds)
    i.hypr = lambda: hypr
    rows = {(r["keys"], r["name"]) for r in i.hypr_shortcuts()}
    check("shortcuts: described bind", ("Super (tap)", "Shell: Toggle search") in rows)
    check("shortcuts: undescribed twin of a described key hidden", ("Ctrl + Alt + Delete", "Shell: Toggle session menu") in rows
          and not any(k == "Ctrl + Alt + Delete" and n != "Shell: Toggle session menu" for k, n in rows))
    check("shortcuts: command shown short, comment ignored", ("Super + E", "Run files.sh --new") in rows)
    check("shortcuts: key-code workspace bind", ("Super + 3", "Go to workspace 3") in rows)
    check("shortcuts: Lua function bind", ("Super + F4", "Custom action") in rows)

print("%d failed" % fails)
sys.exit(1 if fails else 0)
