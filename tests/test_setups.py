#!/usr/bin/env python3
"""helpers/setups.py offline: a fake setup repo in a scratch home, snapshot, a fake install,
restore (with the automatic save first), path checks and a tampered snapshot."""
import json, os, subprocess, sys, tarfile, tempfile
here = os.path.dirname(os.path.abspath(__file__))
fails = 0
def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name); fails += 0 if cond else 1

with tempfile.TemporaryDirectory() as home:
    env = {k: v for k, v in os.environ.items() if k not in ("XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "HYPRLAND_INSTANCE_SIGNATURE")}
    env["HOME"] = home
    S = [sys.executable, "-I", os.path.join(here, "..", "helpers", "setups.py")]
    run = lambda *a: subprocess.run(S + list(a), env=env, capture_output=True, text=True)
    j = lambda *a: json.loads(run(*a).stdout)
    w = lambda p, t: (os.makedirs(os.path.dirname(os.path.join(home, p)), exist_ok=True), open(os.path.join(home, p), "w").write(t))
    # your setup: a Hyprland config, a fish config, a symlinked kitty config
    w(".config/hypr/hyprland.lua", "mine\n"); w(".config/fish/config.fish", "set x 1\n"); w("dotfiles/kitty.conf", "font 12\n")
    os.makedirs(os.path.join(home, ".config/kitty")); os.symlink(os.path.join(home, "dotfiles/kitty.conf"), os.path.join(home, ".config/kitty/kitty.conf"))
    # a fake downloaded repo for "ii"
    repo = os.path.join(home, ".cache/kde-win11-settings/setups/ii")
    for p, t in (("dots/.config/hypr/hyprland.lua", "ii\n"), ("dots/.config/quickshell/ii/shell.qml", "qs\n"),
                 ("dots/.config/fish/config.fish", "ii fish\n"), ("dots/.local/share/konsole/ii.profile", "p\n")):
        os.makedirs(os.path.dirname(os.path.join(repo, p)), exist_ok=True); open(os.path.join(repo, p), "w").write(t)
    man = j("snapshot", "My setup")
    check("snapshot keeps existing paths", man["paths"] == [".config/fish", ".config/hypr"] and ".config/quickshell" in man["missing"])
    w(".config/kitty/kitty.conf", "")  # no-op write through the symlink
    man2 = j("snapshot", "With kitty")
    check("snapshot list newest first", [s["label"] for s in j("list")["snapshots"]][0] == "With kitty")
    # fake install
    for p, t in (("hypr/hyprland.lua", "ii\n"), ("quickshell/ii/shell.qml", "qs\n"), ("fish/config.fish", "ii fish\n")):
        w(".config/" + p, t)
    w(".local/share/konsole/ii.profile", "p\n")
    check("installed detected", j("list")["setups"][0]["installed"] is True)
    r = run("restore", man["id"])
    check("restore ok", r.returncode == 0)
    check("files back", open(os.path.join(home, ".config/hypr/hyprland.lua")).read() == "mine\n"
          and open(os.path.join(home, ".config/fish/config.fish")).read() == "set x 1\n")
    check("setup's added files removed", not os.path.exists(os.path.join(home, ".config/quickshell"))
          and not os.path.exists(os.path.join(home, ".local/share/konsole")))
    check("files outside the snapshot untouched", os.path.islink(os.path.join(home, ".config/kitty/kitty.conf")))
    snaps = j("list")["snapshots"]
    check("current state saved first, named after the setup", snaps[0]["label"] == "illogical-impulse"
          and ".config/quickshell" in snaps[0]["paths"])
    r = run("restore", snaps[0]["id"])
    check("and that save restores too", open(os.path.join(home, ".config/hypr/hyprland.lua")).read() == "ii\n"
          and os.path.exists(os.path.join(home, ".config/quickshell/ii/shell.qml")))
    check("restore refuses unknown ids", run("restore", "../../etc").returncode == 1 and run("delete", "x").returncode == 1)
    # a snapshot whose archive has something outside its listed paths is refused
    d = os.path.join(home, ".local/share/kde-win11-settings/setups", man2["id"])
    with tarfile.open(os.path.join(d, "files.tar.gz"), "w:gz") as t:
        evil = os.path.join(home, "evil"); open(evil, "w").write("x")
        t.add(evil, arcname=".bashrc")
    r = run("restore", man2["id"])
    check("tampered snapshot refused", r.returncode == 1 and "unexpected file" in r.stderr)
    check("delete", run("delete", man2["id"]).returncode == 0 and man2["id"] not in [s["id"] for s in j("list")["snapshots"]])
    # before the repo is downloaded, snapshots still cover what the setup replaces
    import shutil; shutil.rmtree(repo)
    m3 = j("snapshot", "No repo")
    check("snapshot without the repo uses the known list", ".config/kdeglobals" in m3["missing"] and ".config/quickshell" in m3["paths"])

# a linked config folder (stow…): installing is refused (it would write through the link);
# a restore works through a linked ~/.local/share and nothing is removed before it's all unpacked
with tempfile.TemporaryDirectory() as home:
    env = {k: v for k, v in os.environ.items() if k not in ("XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "HYPRLAND_INSTANCE_SIGNATURE")}
    env["HOME"] = home
    S = [sys.executable, "-I", os.path.join(here, "..", "helpers", "setups.py")]
    run = lambda *a: subprocess.run(S + list(a), env=env, capture_output=True, text=True)
    os.makedirs(os.path.join(home, "dotfiles/hypr")); open(os.path.join(home, "dotfiles/hypr/hyprland.lua"), "w").write("mine\n")
    os.makedirs(os.path.join(home, ".config")); os.symlink(os.path.join(home, "dotfiles/hypr"), os.path.join(home, ".config/hypr"))
    repo = os.path.join(home, ".cache/kde-win11-settings/setups/ii")
    os.makedirs(os.path.join(repo, "dots/.config/hypr")); os.makedirs(os.path.join(repo, "dots/.local/share/konsole")); os.makedirs(os.path.join(repo, ".git"))
    import importlib.util
    os.environ["HOME"] = home
    spec = importlib.util.spec_from_file_location("setups", os.path.join(here, "..", "helpers", "setups.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    check("linked ~/.config/hypr is found", m.linked([".config/hypr", ".config/fish"]) == [".config/hypr"])
    # a linked ~/.local/share (another disk): restore goes through it
    other = tempfile.mkdtemp(dir=home); os.makedirs(os.path.join(home, ".local")); os.symlink(other, os.path.join(home, ".local/share"))
    os.makedirs(os.path.join(home, ".local/share/konsole")); open(os.path.join(home, ".local/share/konsole/p.profile"), "w").write("orig\n")
    snap = json.loads(run("snapshot", "Mine").stdout)
    open(os.path.join(home, ".local/share/konsole/p.profile"), "w").write("changed\n")
    r = run("restore", snap["id"])
    check("restore through a linked ~/.local/share", r.returncode == 0 and open(os.path.join(other, "konsole/p.profile")).read() == "orig\n")
    check("no leftover temp folders", not [n for n in os.listdir(home) if n.startswith(".kws-restore-")])

print("%d failed" % fails)
sys.exit(1 if fails else 0)
