#!/usr/bin/env python3
"""helpers/ini.py must change only the requested keys and keep everything else byte-identical."""
import importlib.util, os, sys, tempfile
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("ini", os.path.join(here, "..", "helpers", "ini.py"))
ini = importlib.util.module_from_spec(spec); spec.loader.exec_module(ini)

SRC = """; comment at top
[FrameGen]
; Enables Frame Generation
Enabled=auto
FGInput=auto

[DLSS]
Enabled=auto
Path = C:\\\\x ; inline

[Config]
DLL=dxgi.dll
Cyberpunk 2077=REDprelauncher.exe|bin/x64/Cyberpunk2077.exe
"""
fails = 0
def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name); fails += 0 if cond else 1

lines = SRC.split("\n")
d = ini.parse(lines)
check("parse sections", d["FrameGen"]["Enabled"] == "auto" and d["DLSS"]["Enabled"] == "auto" and d["Config"]["DLL"] == "dxgi.dll")
check("parse keys with spaces", d["Config"]["Cyberpunk 2077"] == "REDprelauncher.exe|bin/x64/Cyberpunk2077.exe")
out = ini.set_values(lines, [("DLSS", "Enabled", "false")])
check("same key in another section untouched", ini.parse(out)["FrameGen"]["Enabled"] == "auto" and ini.parse(out)["DLSS"]["Enabled"] == "false")
diff = [i for i, (a, b) in enumerate(zip(lines, out)) if a != b]
check("only one line changed", diff == [7] and len(out) == len(lines))
out = ini.set_values(lines, [("FrameGen", "FGOutput", "fsrfg"), ("Menu", "ShortcutKey", "0x24")])
p = ini.parse(out)
check("missing key added inside its section", p["FrameGen"]["FGOutput"] == "fsrfg" and out.index("FGOutput=fsrfg") < out.index("[DLSS]"))
check("missing section appended", p["Menu"]["ShortcutKey"] == "0x24")
out = ini.set_values(lines, [("DLSS", "Path", "D:\\y")])
check("spacing and inline comment kept", "Path = D:\\y ; inline" in out)
with tempfile.TemporaryDirectory() as t:
    f = os.path.join(t, "a.ini"); open(f, "w").write(SRC)
    ini.main(["ini", "set", f, "Config", "DLL", "winmm.dll"])
    check("cli set writes file", ini.parse(open(f).read().split("\n"))["Config"]["DLL"] == "winmm.dll")
    check("rest of file identical", open(f).read() == SRC.replace("DLL=dxgi.dll", "DLL=winmm.dll"))

# ---- review round: byte-exact edits --------------------------------------------------
import subprocess, stat
HELPER = os.path.join(here, "..", "helpers", "ini.py")
def cli(*a): subprocess.run([sys.executable, "-I", HELPER] + list(a), check=True)
def roundtrip(src, changes):
    with tempfile.TemporaryDirectory() as t:
        f = os.path.join(t, "x.ini"); open(f, "wb").write(src.encode())
        args = []
        for c in changes: args += list(c)
        cli("set", f, *args)
        return open(f, "rb").read().decode()
crlf = "[fakenvapi]\r\nenable_logs=1\r\n\r\n; c\r\nforce_reflex=0\r\n"
check("CRLF: unchanged value keeps file identical", roundtrip(crlf, [("fakenvapi", "enable_logs", "1")]) == crlf)
check("CRLF: edit keeps CRLF", roundtrip(crlf, [("fakenvapi", "force_reflex", "2")]) == crlf.replace("force_reflex=0", "force_reflex=2"))
check("CRLF: new key uses CRLF", roundtrip(crlf, [("fakenvapi", "force_latencyflex", "1")]) == crlf.replace("force_reflex=0\r\n", "force_reflex=0\r\nforce_latencyflex=1\r\n"))
check("CRLF: new section uses CRLF", roundtrip(crlf, [("B", "y", "2")]) == crlf + "\r\n[B]\r\ny=2\r\n")
check("lone CR stays inside the value", roundtrip("[A]\nx=1\ry=2\n", [("A", "z", "3")]) == "[A]\nx=1\ry=2\nz=3\n")
check("new section keeps final newline", roundtrip("[A]\nx=1\n", [("B", "y", "2")]) == "[A]\nx=1\n\n[B]\ny=2\n")
check("no final newline stays that way", roundtrip("[A]\nx=1", [("A", "x", "5")]) == "[A]\nx=5")
check("BOM header recognised", roundtrip("\ufeff[Config]\nDLL=dxgi.dll\n", [("Config", "DLL", "winmm.dll")]) == "\ufeff[Config]\nDLL=winmm.dll\n")
check("header with comment recognised", roundtrip("[A] ; c\nx=1\n", [("A", "x", "2")]) == "[A] ; c\nx=2\n")
check("inline comment kept", roundtrip("[A]\nx = 1 ; note\n", [("A", "x", "2")]) == "[A]\nx = 2 ; note\n")
check("semicolon inside value kept", ini.parse(["[Env]", "WINEDLLOVERRIDES=a=n;b=n"])["Env"]["WINEDLLOVERRIDES"] == "a=n;b=n")
check("key in second duplicate section is edited", roundtrip("[A]\nx=1\n[B]\n[A]\ny=1\n", [("A", "y", "2")]) == "[A]\nx=1\n[B]\n[A]\ny=2\n")
check("key case differs: edited in place", roundtrip("[A]\nenabled=1\n", [("A", "Enabled", "0")]) == "[A]\nenabled=0\n")
with tempfile.TemporaryDirectory() as t:
    f = os.path.join(t, "new.conf"); cli("set", f, "Config", "K", "1")
    check("new file: clean content", open(f).read() == "[Config]\nK=1\n")
    m = os.umask(0); os.umask(m)
    check("new file: normal permissions", stat.S_IMODE(os.stat(f).st_mode) == 0o666 & ~m)
    real = os.path.join(t, "real.conf"); open(real, "w").write("[A]\nx=1\n"); os.chmod(real, 0o640)
    link = os.path.join(t, "link.conf"); os.symlink(real, link)
    cli("set", link, "A", "x", "2")
    check("symlink kept, target edited", os.path.islink(link) and open(real).read() == "[A]\nx=2\n" and stat.S_IMODE(os.stat(real).st_mode) == 0o640)
    race = os.path.join(t, "race.conf"); open(race, "w").write("[Config]\n")
    procs = [subprocess.Popen([sys.executable, "-I", HELPER, "set", race, "Config", "K%d" % i, "v"]) for i in range(12)]
    for pr in procs: pr.wait()
    check("parallel writers lose nothing", len(ini.parse(open(race).read().split("\n"))["Config"]) == 12)
    check("no temp or lock files left", sorted(os.listdir(t)) == ["link.conf", "new.conf", "race.conf", "real.conf"])
check("CRLF empty value edits cleanly", roundtrip("[fakenvapi]\r\nforce_reflex=\r\nx=1\r\n", [("fakenvapi", "force_reflex", "1")]) == "[fakenvapi]\r\nforce_reflex=1\r\nx=1\r\n")
check("empty value keeps inline comment", roundtrip("[a]\nK= ; c\n", [("a", "K", "v")]) == "[a]\nK=v ; c\n" and ini.parse(["[a]", "K= ; c"])["a"]["K"] == "")
import time
t0 = time.time(); ini.KEYVAL.match("a=x" + " " * 100000 + "y"); ini.KEYVAL.match("a" + " " * 100000 + "b=1")
check("long space runs match fast", time.time() - t0 < 0.5)
check("keys before any section", roundtrip("", [("", "N", "2")]) == "N=2\n" and roundtrip("\ufeff[a]\nx=1\n", [("", "N", "2")]) == "\ufeffN=2\n[a]\nx=1\n")
with tempfile.TemporaryDirectory() as t:
    f = os.path.join(t, "v.ini"); open(f, "w").write("[A]\nx=1\n")
    r = subprocess.run([sys.executable, "-I", HELPER, "set", f, "A", "x", "1\ny=2"], capture_output=True, text=True)
    check("line breaks in values rejected with one-line error", r.returncode == 1 and open(f).read() == "[A]\nx=1\n" and r.stderr.count("\n") == 1)
check("BOM stays on line 1 when keys exist before any section", roundtrip("\ufeffa=1\r\n[A]\r\nx=1\r\n", [("", "k", "v")]) == "\ufeffa=1\r\nk=v\r\n[A]\r\nx=1\r\n")
with tempfile.TemporaryDirectory() as t:
    tpl = os.path.join(t, "tpl.ini"); open(tpl, "w").write("[A]\n"); os.chmod(tpl, 0o640)
    cli("init", os.path.join(t, "out.ini"), tpl)
    check("init copies the template's permissions", stat.S_IMODE(os.stat(os.path.join(t, "out.ini")).st_mode) == 0o640)
total = 34
print("Totals:", total - fails, "passed,", fails, "failed"); sys.exit(1 if fails else 0)
