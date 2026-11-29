#!/usr/bin/env python3
"""helpers/bgmod-clean.py: finds OptiScaler leftovers in a game folder (fake HOME), removes
only GOverlay's files (to the Trash), restores .b backups, and leaves the game's own alone."""
import json, os, subprocess, sys, tempfile
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
HELPER = os.path.join(here, "..", "helpers", "bgmod-clean.py")
fails = 0
def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name); fails += 0 if cond else 1
def w(p, data):
    os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "wb").write(data)

with tempfile.TemporaryDirectory() as home:
    e = dict(os.environ, HOME=home, XDG_DATA_HOME=os.path.join(home, ".local/share"))
    gov = os.path.join(home, ".local/share/goverlay/optiscaler-stable")
    w(os.path.join(gov, "OptiScaler.dll"), b"OPTI" * 100)
    w(os.path.join(gov, "libxess.dll"), b"XESS" * 50)
    w(os.path.join(gov, "plugins/OptiPatcher.asi"), b"ASI")
    game = os.path.join(home, ".local/share/Steam/steamapps/common/Some Game")
    w(os.path.join(game, "Game.exe"), b"game")
    w(os.path.join(game, "libxess.dll"), b"the game's own, different xess")   # same name, not ours
    w(os.path.join(game, "dxgi.dll"), b"OPTI" * 100)                          # OptiScaler as dxgi
    w(os.path.join(game, "version.dll"), b"OPTI" * 100)
    w(os.path.join(game, "version.dll.b"), b"original version.dll")           # backed-up original
    w(os.path.join(game, "goverlay.vars"), b"x=1\n")
    w(os.path.join(game, "OptiScaler.ini"), b"[Menu]\n")
    w(os.path.join(game, "plugins/OptiPatcher.asi"), b"ASI")
    w(os.path.join(home, ".local/share/Steam/steamapps/common/Clean Game/Game.exe"), b"g")

    r = subprocess.run([sys.executable, "-I", HELPER, "scan"], env=e, capture_output=True, text=True)
    res = json.loads(r.stdout or "[]")
    check("finds the one game with leftovers", len(res) == 1 and res[0]["name"] == "Some Game")
    if res:
        check("plans only GOverlay's files", sorted(res[0]["remove"]) == ["OptiScaler.ini", "dxgi.dll", "goverlay.vars", "plugins", "version.dll"])
        check("plans to restore the backup", res[0]["restore"] == ["version.dll.b"])
    r = subprocess.run([sys.executable, "-I", HELPER, "scan", game], env=e, capture_output=True, text=True)
    check("skips folders passed as in use", json.loads(r.stdout or "[]") == [])
    # a Steam game whose launch options still use the launcher is skipped on its own
    steam = os.path.join(home, ".local/share/Steam")
    w(os.path.join(steam, "steamapps/appmanifest_42.acf"), b'"AppState"\n{\n\t"appid"\t\t"42"\n\t"name"\t\t"Some Game"\n\t"installdir"\t\t"Some Game"\n}\n')
    vdf = os.path.join(steam, "userdata/1/config/localconfig.vdf")
    w(vdf, b'"UserLocalConfigStore"\n{\n"Software"{"Valve"{"Steam"{"apps"{"42"{"LaunchOptions" "\\"/x/bgmod\\" %command%"}}}}}\n}\n')
    r = subprocess.run([sys.executable, "-I", HELPER, "scan"], env=e, capture_output=True, text=True)
    check("skips games whose launch options still use the launcher", json.loads(r.stdout or "[]") == [])
    os.remove(vdf)

    r = subprocess.run([sys.executable, "-I", HELPER, "clean", game], env=e, capture_output=True, text=True)
    check("clean succeeds", r.returncode == 0)
    check("game folder back to the game's own files", sorted(os.listdir(game)) == ["Game.exe", "libxess.dll", "version.dll"])
    check("original restored, game's own xess kept", open(os.path.join(game, "version.dll"), "rb").read() == b"original version.dll"
          and open(os.path.join(game, "libxess.dll"), "rb").read() == b"the game's own, different xess")
    trash = os.path.join(home, ".local/share/Trash/files")
    check("removed files are in the Trash", os.path.isdir(trash) and {"dxgi.dll", "plugins", "goverlay.vars"} <= set(os.listdir(trash)))
    r = subprocess.run([sys.executable, "-I", HELPER, "clean", os.path.join(home, ".local/share/Steam/steamapps/common/Clean Game")], env=e, capture_output=True, text=True)
    check("refuses a folder without the marker", r.returncode == 1 and "marker" in r.stderr and os.path.exists(os.path.join(home, ".local/share/Steam/steamapps/common/Clean Game/Game.exe")))
print("Totals:", "%d failed" % fails); sys.exit(1 if fails else 0)
