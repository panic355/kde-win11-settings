#!/usr/bin/env python3
"""Runs the save commands OptiScalerPage really builds (captured from the page with a stub
shell) against a fake GOverlay folder: they must parse, succeed and change only those keys."""
import json, os, shutil, subprocess, sys, tempfile
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
fails = 0
def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name); fails += 0 if cond else 1

env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_LOGGING_RULES="qml.debug=true;js.debug=true", QT_FORCE_STDERR_LOGGING="1")
r = subprocess.run(["qml6", os.path.join(here, "optiscaler_cmds.qml")], capture_output=True, text=True, env=env, timeout=60)
line = next((l for l in (r.stdout + r.stderr).splitlines() if "CMDS " in l), None)
check("page produced save commands", line is not None)
res = json.loads(line.split("CMDS ", 1)[1]) if line else {}
cmds = res.get("saves", [])
check("five saves captured", len(cmds) == 5)

with tempfile.TemporaryDirectory() as home:
    g = os.path.join(home, ".local/share/goverlay")
    os.makedirs(os.path.join(g, "gameconfig/global")); os.makedirs(os.path.join(g, "optiscaler-stable"))
    open(os.path.join(g, "gameconfig/global/bgmod.conf"), "w").write("[Config]\nGOVERLAY_OPTISCALER=0\nDLL=dxgi.dll\n\n[Launchers]\nBaldurs Gate 3 Alt=Launcher\\LariLauncher.exe|bin/bg3_dx11.exe\n")
    open(os.path.join(g, "optiscaler-stable/OptiScaler.ini"), "w").write("[FrameGen]\n; Enables\nEnabled=auto\nFGOutput=auto\n\n[Menu]\nShortcutKey=auto\n")
    open(os.path.join(g, "optiscaler-stable/fakenvapi.ini"), "wb").write(b"[fakenvapi]\r\nforce_reflex=0\r\n")
    e = dict(os.environ, HOME=home, XDG_RUNTIME_DIR=home)
    for c in cmds:
        check("parses: " + c[:50], subprocess.run(["sh", "-n", "-c", c], env=e).returncode == 0)
        p = subprocess.run(["sh", "-c", c], env=e, capture_output=True, text=True)
        check("succeeds: " + c[:50], p.returncode == 0 or print(p.stderr))
    conf = open(os.path.join(g, "gameconfig/global/bgmod.conf")).read()
    check("bgmod.conf saved", "GOVERLAY_OPTISCALER=1\nDLL=winmm.dll\n" in conf and "Baldurs Gate 3 Alt=Launcher\\LariLauncher.exe|bin/bg3_dx11.exe" in conf)
    check("one-time backup made", open(os.path.join(g, "gameconfig/global/bgmod.conf.kde-settings.bak")).read().startswith("[Config]\nGOVERLAY_OPTISCALER=0"))
    opti = open(os.path.join(g, "gameconfig/global/OptiScaler.ini")).read()
    check("OptiScaler.ini made from template and saved", opti == "[FrameGen]\n; Enables\nEnabled=true\nFGOutput=fsrfg\n\n[Menu]\nShortcutKey=0x24\n")
    check("fakenvapi.ini keeps CRLF", open(os.path.join(g, "gameconfig/global/fakenvapi.ini"), "rb").read() == b"[fakenvapi]\r\nforce_reflex=2\r\n")
    os.remove(os.path.join(g, "gameconfig/global/bgmod.conf"))
    p = subprocess.run(["sh", "-c", cmds[0]], env=e, capture_output=True, text=True)
    check("missing bgmod.conf: refused with a message, not created", p.returncode != 0 and "GOverlay" in p.stderr
          and not os.path.exists(os.path.join(g, "gameconfig/global/bgmod.conf")))
    # load: parses, and reads back what was saved (fresh files again)
    open(os.path.join(g, "gameconfig/global/bgmod.conf"), "w").write("[Config]\nGOVERLAY_OPTISCALER=1\n")
    p = subprocess.run(["sh", "-c", res.get("load", "false")], env=e, capture_output=True, text=True)
    parts = __import__("re").split(r"\n?@@\n", p.stdout)
    check("load command runs and has all 8 parts", p.returncode == 0 and len(parts) == 8 and json.loads(parts[7]) == [])
    check("load reads bgmod.conf and OptiScaler.ini", len(parts) == 8 and json.loads(parts[2])["Config"]["GOVERLAY_OPTISCALER"] == "1"
          and json.loads(parts[3])["FrameGen"]["FGOutput"] == "fsrfg")
    # flush on leaving the page: the waiting edits (not the running one) are written
    fl = res.get("flush", "")
    check("leaving the page flushes waiting edits once", fl.count("flock") == 1 and "0.70" in fl and "PRESERVE_INI" in fl and "0.40" not in fl)
    check("flush parses", subprocess.run(["sh", "-n", "-c", fl or "false"], env=e).returncode == 0)
    p = subprocess.run(["sh", "-c", fl or "false"], env=e, capture_output=True, text=True)
    check("flush writes them", p.returncode == 0 and "Sharpness=0.70" in open(os.path.join(g, "gameconfig/global/OptiScaler.ini")).read()
          and "PRESERVE_INI=false" in open(os.path.join(g, "gameconfig/global/bgmod.conf")).read())
print("Totals:", "%d failed" % fails); sys.exit(1 if fails else 0)
