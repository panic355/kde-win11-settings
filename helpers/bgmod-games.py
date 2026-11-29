#!/usr/bin/env python3
"""Lists games set up for GOverlay's bgmod wrapper (which loads OptiScaler), as JSON.

Sources: Steam launch options that mention bgmod (every Steam user's localconfig.vdf, names
from appmanifest files), Lutris "Command prefix" settings (per game, per runner and global),
plus the per-game folders bgmod writes in GOverlay's logs directory.
Read-only.   [{ "name", "appid", "options", "uninstall", "source": steam|lutris|log, "log",
                "dirs": game folders it covers (for bgmod-clean.py: these aren't leftovers) }]
"""
import glob, json, os, re, sqlite3

HOME = os.path.expanduser("~")
GOV = os.path.join(os.environ.get("XDG_DATA_HOME", os.path.join(HOME, ".local/share")), "goverlay")
STEAM_ROOTS = [os.path.join(HOME, p) for p in (".local/share/Steam", ".steam/steam", ".var/app/com.valvesoftware.Steam/.local/share/Steam")]


def unq(s):
    return s.replace('\\"', '"').replace("\\\\", "\\")


def parse_vdf(text):
    """Text VDF → nested dicts (keys lower-cased)."""
    toks = re.findall(r'"((?:[^"\\]|\\.)*)"|([{}])', text)
    root, stack, key = {}, [], None
    cur = root
    for s, brace in toks:
        if brace == "{":
            child = {}
            cur[(key or "").lower()] = child
            stack.append(cur); cur, key = child, None
        elif brace == "}":
            cur = stack.pop() if stack else root; key = None
        elif key is None:
            key = unq(s)
        else:
            cur[key.lower()] = unq(s); key = None
    return root


def launch_options(vdf_text):
    """appid → LaunchOptions from a localconfig.vdf (…/Software/Valve/Steam/apps)."""
    out = {}
    def walk(d):
        for k, v in d.items():
            if isinstance(v, dict):
                if k == "apps":
                    for appid, a in v.items():
                        if isinstance(a, dict) and appid.isdigit() and isinstance(a.get("launchoptions"), str):
                            out[appid] = a["launchoptions"]
                walk(v)
    walk(parse_vdf(vdf_text))
    return out


def names(roots):
    """appid → (name, install folder)."""
    found = {}
    for root in roots:
        libs = [root]
        try:
            libs += [unq(x) for x in re.findall(r'"path"\s*"((?:[^"\\]|\\.)*)"', open(os.path.join(root, "steamapps/libraryfolders.vdf"), encoding="utf-8", errors="replace").read())]
        except OSError:
            pass
        for lib in libs:
            for mf in glob.glob(os.path.join(lib, "steamapps", "appmanifest_*.acf")):
                try:
                    t = open(mf, encoding="utf-8", errors="replace").read()
                except OSError:
                    continue
                a, n = re.search(r'"appid"\s*"(\d+)"', t), re.search(r'"name"\s*"((?:[^"\\]|\\.)*)"', t)
                i = re.search(r'"installdir"\s*"((?:[^"\\]|\\.)*)"', t)
                if a and n:
                    found[a.group(1)] = (unq(n.group(1)), os.path.join(lib, "steamapps", "common", unq(i.group(1))) if i else "")
    return found


LUTRIS_DIRS = [os.path.join(HOME, p) for p in (".local/share/lutris", ".config/lutris", ".var/app/net.lutris.Lutris/data/lutris", ".var/app/net.lutris.Lutris/config/lutris")]
PREFIX = re.compile(r"^\s*prefix_command:\s*(.*?)\s*$", re.M)


def lutris_prefix(path):
    """system.prefix_command of a Lutris yml (PyYAML, which Lutris itself needs, handles the
    quoted values it folds over several lines; the regex is only a fallback)."""
    try:
        text = open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return ""
    try:
        import yaml
        d = yaml.safe_load(text) or {}
        v = (d.get("system") or {}).get("prefix_command") if isinstance(d, dict) else None
        return str(v) if v else ""
    except Exception:
        m = PREFIX.search(text)
        if not m:
            return ""
        v = m.group(1)
        return v[1:-1] if len(v) > 1 and v[0] == v[-1] and v[0] in "'\"" else v


def lutris_dir(path):
    """Folder of the game's .exe from a Lutris game yml (relative exes live in the prefix)."""
    try:
        import yaml
        g = (yaml.safe_load(open(path, encoding="utf-8", errors="replace").read()) or {}).get("game") or {}
    except Exception:
        return ""
    exe = str(g.get("exe") or "")
    if exe and not os.path.isabs(exe) and g.get("prefix"):
        exe = os.path.join(str(g["prefix"]), exe)
    return os.path.dirname(exe) if os.path.isabs(exe) else ""


def lutris_games():
    out, names = [], {}
    for d in LUTRIS_DIRS:
        db = os.path.join(d, "pga.db")
        if os.path.exists(db):
            try:
                con = sqlite3.connect("file:" + db + "?mode=ro", uri=True, timeout=0.2)   # don't wait on Lutris
                names.update({c: n for n, c in con.execute("select name, configpath from games") if c})
                con.close()
            except sqlite3.Error:
                pass
    seen = set()
    every = [x for d in LUTRIS_DIRS for x in (lutris_dir(f) for f in glob.glob(os.path.join(d, "games", "*.yml"))) if x]
    for d in LUTRIS_DIRS:
        for scope, f in [("All Lutris games", os.path.join(d, "system.yml"))] + \
                        [("All Lutris " + os.path.splitext(os.path.basename(r))[0].capitalize() + " games", r) for r in sorted(glob.glob(os.path.join(d, "runners", "*.yml")))]:
            o = lutris_prefix(f)
            if "bgmod" in o and scope not in seen:
                seen.add(scope)
                out.append({"name": scope, "appid": "", "options": o, "uninstall": "bgmod-uninstaller" in o, "source": "lutris", "log": "", "dirs": every})
        for f in sorted(glob.glob(os.path.join(d, "games", "*.yml"))):
            o = lutris_prefix(f)
            key = os.path.splitext(os.path.basename(f))[0]
            if "bgmod" in o and key not in seen:
                seen.add(key)
                out.append({"name": names.get(key, key), "appid": "", "options": o, "uninstall": "bgmod-uninstaller" in o, "source": "lutris", "log": "",
                            "dirs": [x for x in [lutris_dir(f)] if x]})
    return out


def collect():
    roots = [r for r in STEAM_ROOTS if os.path.isdir(os.path.join(r, "userdata"))]
    seen, games = set(), []
    appnames = names([os.path.realpath(r) for r in roots]) if roots else {}
    for root in roots:
        for vdf in glob.glob(os.path.join(root, "userdata", "*", "config", "localconfig.vdf")):
            try:
                opts = launch_options(open(vdf, encoding="utf-8", errors="replace").read())
            except OSError:
                continue
            for appid, o in opts.items():
                if "bgmod" in o and appid not in seen:
                    seen.add(appid)
                    nm, folder = appnames.get(appid, ("App " + appid, ""))
                    games.append({"name": nm, "appid": appid, "options": o, "uninstall": "bgmod-uninstaller" in o,
                                  "source": "steam", "log": "", "dirs": [folder] if folder else []})
    games += lutris_games()
    logs = os.path.join(GOV, "logs")
    for d in sorted(glob.glob(os.path.join(logs, "*", "bgmod.log"))):
        name = os.path.basename(os.path.dirname(d))
        if name == "global":          # logs are per settings profile; "global" is every game on the shared one
            continue
        g = next((x for x in games if x["name"].lower() == name.lower()), None)
        if g:
            g["log"] = d
        else:
            games.append({"name": name, "appid": "", "options": "", "uninstall": False, "source": "log", "log": d, "dirs": []})
    return sorted(games, key=lambda g: g["name"].lower())


def main():
    print(json.dumps(collect()))


if __name__ == "__main__":
    main()
