#!/usr/bin/env python3
"""Finds and removes OptiScaler files GOverlay's launcher (bgmod) left in game folders.

bgmod copies OptiScaler into a game folder on every start and removes it again only on a
start with OptiScaler turned off (or with bgmod-uninstaller). Take the launcher out of a
game's launch options and the files stay - and keep loading, since the game picks up
dxgi.dll etc. from its own folder.

  bgmod-clean.py scan [IN_USE_DIR ...]  → JSON [{dir, name, remove: [...], restore: [...]}]
  bgmod-clean.py clean DIR              → moves the files to the Trash, restores *.b backups

Only folders with bgmod's marker (goverlay.vars) count, and only files that are identical
to a file in GOverlay's downloads, or that bgmod writes itself, are removed.
"""
import filecmp, glob, json, os, re, subprocess, sys
sys.dont_write_bytecode = True

HOME = os.path.expanduser("~")
GOV = os.path.join(os.environ.get("XDG_DATA_HOME", os.path.join(HOME, ".local/share")), "goverlay")
MARKER = "goverlay.vars"
GENERATED = {"goverlay.vars", "optiscaler.ini", "optiscaler.log", "fakenvapi.ini", "fakenvapi.log", "mangohud.conf"}
BUNDLE_DIRS = {"d3d12_optiscaler", "plugins"}
STEAM_ROOTS = [os.path.join(HOME, p) for p in (".local/share/Steam", ".steam/steam", ".var/app/com.valvesoftware.Steam/.local/share/Steam")]


def bundle_files():
    """size → [paths] of every file GOverlay downloaded (OptiScaler builds, DLSS Enabler, FSR 4)."""
    out = {}
    for d in glob.glob(os.path.join(GOV, "optiscaler-*")) + glob.glob(os.path.join(GOV, "dlssenabler-*")) + glob.glob(os.path.join(GOV, "FSR4")):
        for root, _, files in os.walk(d):
            for f in files:
                p = os.path.join(root, f)
                try:
                    out.setdefault(os.path.getsize(p), []).append(p)
                except OSError:
                    pass
    return out


def from_bundle(path, bundle):
    try:
        return any(filecmp.cmp(path, b, shallow=False) for b in bundle.get(os.path.getsize(path), []))
    except OSError:
        return False


def plan(d, bundle):
    """What to remove and restore in game folder d (empty if it isn't one bgmod touched)."""
    if not os.path.isfile(os.path.join(d, MARKER)):
        return None
    remove, restore = [], []
    for e in sorted(os.listdir(d)):
        p = os.path.join(d, e)
        low = e.lower()
        if e.endswith(".b") and os.path.isfile(p):
            restore.append(e)
        elif os.path.isfile(p) and (low in GENERATED or from_bundle(p, bundle)):
            remove.append(e)
        elif os.path.isdir(p) and low in BUNDLE_DIRS:
            files = [os.path.join(r, f) for r, _, fs in os.walk(p) for f in fs]
            if all(from_bundle(f, bundle) for f in files):
                remove.append(e)
    return {"dir": d, "remove": remove, "restore": restore}


def candidates():
    """Game folders bgmod has worked on: from its logs, plus a shallow look through Steam
    libraries and Lutris games for its marker file."""
    dirs = set()
    for log in glob.glob(os.path.join(GOV, "logs", "*", "bgmod.log")) + ["/tmp/bgmod.log"]:
        try:
            for m in re.finditer(r"Game directory: (.+?)/?\s*$", open(log, errors="replace").read(), re.M):
                dirs.add(m.group(1).rstrip("/"))
        except OSError:
            pass
    for root in STEAM_ROOTS:
        libs = [root]
        try:
            libs += re.findall(r'"path"\s*"([^"]+)"', open(os.path.join(root, "steamapps/libraryfolders.vdf"), errors="replace").read())
        except OSError:
            pass
        for lib in libs:
            for top in glob.glob(os.path.join(lib, "steamapps", "common", "*")):
                for depth in range(4):            # the .exe can sit a few folders down
                    for m in glob.glob(os.path.join(top, *(["*"] * depth), MARKER)):
                        dirs.add(os.path.dirname(m))
    for yml in glob.glob(os.path.join(HOME, ".local/share/lutris/games/*.yml")) + glob.glob(os.path.join(HOME, ".config/lutris/games/*.yml")):
        try:
            m = re.search(r"^\s*exe:\s*(.+?)\s*$", open(yml, errors="replace").read(), re.M)
        except OSError:
            continue
        if m and os.path.isabs(m.group(1).strip("'\"")):
            dirs.add(os.path.dirname(m.group(1).strip("'\"")))
    return {os.path.realpath(d) for d in dirs if os.path.isdir(d)}


def name_of(d):
    parts = d.split(os.sep)
    if "common" in parts:                         # Steam: the library folder name
        i = len(parts) - 1 - parts[::-1].index("common")
        if i + 1 < len(parts):
            return parts[i + 1]
    return os.path.basename(d)


def scan(in_use):
    bundle, out = bundle_files(), []
    in_use = {os.path.realpath(x) for x in in_use}
    for d in sorted(candidates()):
        if any(d == u or d.startswith(u + os.sep) for u in in_use):
            continue                              # still set up: bgmod manages it on each start
        p = plan(d, bundle)
        if p and (p["remove"] or p["restore"]):
            p["name"] = name_of(d)
            out.append(p)
    return out


def in_use():
    """Folders of games still set up for the launcher (and the uninstaller): bgmod itself
    manages those on every start, so their files aren't leftovers."""
    import importlib.util
    try:
        spec = importlib.util.spec_from_file_location("bgmod_games", os.path.join(os.path.dirname(os.path.abspath(__file__)), "bgmod-games.py"))
        mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
        return [d for g in mod.collect() if not g["uninstall"] for d in g.get("dirs", [])]
    except Exception:
        return []


def trash(path):
    if subprocess.run(["gio", "trash", "--", path], capture_output=True).returncode != 0:
        raise OSError("couldn't move " + path + " to the Trash")


def clean(d):
    d = os.path.realpath(d)
    p = plan(d, bundle_files())
    if not p:
        raise OSError(d + " has no GOverlay marker, so nothing there was touched")
    for e in p["remove"]:
        trash(os.path.join(d, e))
    for e in p["restore"]:
        orig = os.path.join(d, e[:-2])
        if os.path.exists(orig):
            trash(orig)
        os.rename(os.path.join(d, e), orig)
    return p


def main(argv):
    try:
        if len(argv) >= 2 and argv[1] == "scan":
            print(json.dumps(scan(argv[2:] + in_use())))
            return 0
        if len(argv) == 3 and argv[1] == "clean":
            p = clean(argv[2])
            print("removed %d, restored %d" % (len(p["remove"]), len(p["restore"])))
            return 0
    except OSError as e:
        print("bgmod-clean.py: " + (e.strerror + ": " + str(e.filename) if e.strerror else str(e)), file=sys.stderr)
        return 1
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
