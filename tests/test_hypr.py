#!/usr/bin/env python3
"""helpers/hypr.py without a running Hyprland: generated config (Lua and .conf), the hyprpaper.conf
block (only ours changes), the include line (added once), and Plasma wallpaper packages."""
import importlib.util, os, sys, tempfile
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
fails = 0
def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name); fails += 0 if cond else 1

def load(conf_home):
    os.environ["XDG_CONFIG_HOME"] = conf_home
    spec = importlib.util.spec_from_file_location("hypr", os.path.join(here, "..", "helpers", "hypr.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m

STATE = {"monitors": {"DP-1": {"mode": "2560x1440@165.00", "position": "0x0", "scale": 1.25, "transform": 1, "vrr": 2}},
         "wallpapers": {"*": {"path": "/w/a.png", "fit": "cover", "source": "/w/a.png"}},
         "nightlight": {"on": True, "temp": 4000}}

with tempfile.TemporaryDirectory() as t:
    os.makedirs(os.path.join(t, "hypr"))
    open(os.path.join(t, "hypr", "hyprland.lua"), "w").write('hl.monitor({ output = "", mode = "preferred" })\n')
    h = load(t)
    check("Lua config detected", h.flavour() == "lua")
    h.write_managed(STATE)
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("Lua monitor rule", 'hl.monitor({ output = "DP-1", mode = "2560x1440@165.00", position = "0x0", scale = 1.25, transform = 1, vrr = 2 })' in lua)
    check("Lua autostart of hyprpaper and hyprsunset", 'hl.on("hyprland.start"' in lua and "hyprsunset -t 4000" in lua and "|| hyprpaper" in lua)
    h.include(); h.include()
    main = open(os.path.join(t, "hypr", "hyprland.lua")).read()
    check("include adds one require line, once", main.count('pcall(require, "kde-win11-settings")') == 1 and main.startswith("hl.monitor"))
    check("state reports it included", h.state()["included"] is True)

    paper = os.path.join(t, "hypr", "hyprpaper.conf")
    open(paper, "w").write("splash = false\n")
    h.write_paper(STATE)
    first = open(paper).read()
    check("hyprpaper block added, user lines kept", first.startswith("splash = false\n") and "path = /w/a.png" in first and "monitor = \n" in first)
    st2 = dict(STATE, wallpapers={"DP-1": {"path": "/w/b.png", "fit": "tile", "source": "/w/b.png"}})
    h.write_paper(st2)
    second = open(paper).read()
    check("block replaced in place, not added twice", second.count(h.BEGIN) == 1 and "/w/a.png" not in second and "fit_mode = tile" in second and second.startswith("splash = false\n"))
    check("no other wallpapers outside our block", h.other_wallpapers() is False)
    open(paper, "a").write("wallpaper {\n    monitor = HDMI-A-1\n    path = /x.png\n}\n")
    check("other wallpapers outside our block noticed", h.other_wallpapers() is True)

    pkg = os.path.join(t, "Next", "contents", "images")
    os.makedirs(pkg)
    open(os.path.join(pkg, "small.png"), "wb").write(b"x" * 10)
    open(os.path.join(pkg, "big.png"), "wb").write(b"x" * 100)
    check("wallpaper package → its largest image", h.image_of(os.path.join(t, "Next")).endswith("big.png"))

    # smart tab: our file unbinds Super-alone, then binds it to super-tap.py
    st3 = dict(STATE, smartTab={"enabled": True, "fallback": {"kind": "none", "value": "", "preset": "none"}})
    h.write_managed(st3)
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("smart tab: unbind before bind", lua.index('hl.unbind("SUPER + Super_L")') < lua.index('hl.bind("SUPER + Super_L"'))
    check("smart tab: binds super-tap.py on release", "super-tap.py" in lua and "release = true" in lua)
    h.write_managed(dict(STATE, smartTab={"enabled": False}))
    check("smart tab off: no Super bind", "Super_L" not in open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read())
    try:
        h.smarttab_fallback("rm -rf", "x", "custom"); bad = False
    except ValueError:
        bad = True
    check("fallback kind is validated", bad)

    # dotfiles setups: hyprland.lua / hyprpaper.conf are symlinks into a repo → the repo file changes
    repo = os.path.join(t, "dots"); os.makedirs(repo)
    for name, body in (("hyprland.lua", "-- mine\n"), ("hyprpaper.conf", "splash = false\n")):
        real = os.path.join(repo, name); open(real, "w").write(body)
        link = os.path.join(t, "hypr", name)
        os.remove(link); os.symlink(real, link)
    h.include(); h.write_paper(STATE)
    check("symlinked configs stay symlinks", os.path.islink(os.path.join(t, "hypr", "hyprland.lua")) and os.path.islink(os.path.join(t, "hypr", "hyprpaper.conf")))
    check("…and the linked files get the change", "kde-win11-settings" in open(os.path.join(repo, "hyprland.lua")).read() and h.BEGIN in open(os.path.join(repo, "hyprpaper.conf")).read())
    h.write_paper({"wallpapers": {"*": {"path": "/w/#1 best.png", "fit": "cover"}}})
    check("'#' in a path is escaped for hyprlang", "path = /w/##1 best.png" in open(os.path.join(repo, "hyprpaper.conf")).read())

    # live wallpaper: Stretch is "fill" in hyprpaper.conf but "stretch" for hyprctl; commas refused
    calls = []
    h.hyprctl = lambda *a, check=False: (calls.append(a), "[]")[1] if a[:1] != ("monitors",) else '[{"name": "DP-1"}]'
    h.ensure_running = lambda *a, **k: None
    img = os.path.join(t, "a pic.png"); open(img, "wb").write(b"x")
    h.set_wallpaper("DP-1", img, "fill", False)
    check("Stretch is sent to hyprctl as 'stretch'", ("hyprpaper", "wallpaper", "DP-1,%s,stretch" % img) in calls)
    comma = os.path.join(t, "a,b.png"); open(comma, "wb").write(b"x")
    try:
        h.set_wallpaper("DP-1", comma, "cover", False); refused = False
    except RuntimeError:
        refused = True
    check("a path with a comma is refused with a message", refused)

with tempfile.TemporaryDirectory() as t:
    os.makedirs(os.path.join(t, "hypr"))
    open(os.path.join(t, "hypr", "hyprland.conf"), "w").write("monitor = ,preferred,auto,1\n")
    h = load(t)
    check("older .conf config detected", h.flavour() == "conf")
    h.write_managed(STATE)
    conf = open(os.path.join(t, "hypr", "kde-win11-settings.conf")).read()
    check(".conf monitor line", "monitor = DP-1,2560x1440@165.00,0x0,1.25,transform,1,vrr,2" in conf)
    check(".conf autostart", "exec-once = pgrep -x hyprsunset >/dev/null || hyprsunset -t 4000" in conf)
    h.include()
    check(".conf include is a source line", "source = " + os.path.join(t, "hypr", "kde-win11-settings.conf") in open(os.path.join(t, "hypr", "hyprland.conf")).read())
with tempfile.TemporaryDirectory() as t:
    import subprocess
    os.makedirs(os.path.join(t, "hypr")); open(os.path.join(t, "hypr", "hyprland.lua"), "w").write("")
    env = dict(os.environ, XDG_CONFIG_HOME=t)
    helper = os.path.join(here, "..", "helpers", "hypr.py")
    code = ("import importlib.util,sys;sys.dont_write_bytecode=True;s=importlib.util.spec_from_file_location('h',%r);h=importlib.util.module_from_spec(s);"
            "s.loader.exec_module(h);n=sys.argv[1]\nwith h.Lock():\n st=h.load_state();st.setdefault('monitors',{})[n]={'mode':'1x1@60','position':'0x0','scale':1,'transform':0,'vrr':0};h.save_state(st)") % helper
    procs = [subprocess.Popen([sys.executable, "-I", "-c", code, "MON-%d" % i], env=env) for i in range(10)]
    for pr in procs: pr.wait()
    import json
    check("parallel saves under the lock keep every monitor", len(json.load(open(os.path.join(t, "kde-win11-settings", "hyprland.json")))["monitors"]) == 10)
print("Totals:", "%d failed" % fails); sys.exit(1 if fails else 0)
