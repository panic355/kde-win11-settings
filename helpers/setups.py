#!/usr/bin/env python3
"""Hyprland setups (full dotfiles like illogical-impulse), with snapshots of your own config.

  setups.py list                     → JSON { setups: [...catalog, installed, cloned], snapshots: [...] }
  setups.py prepare ID               clone/update the setup's repo, then snapshot every file it
                                     would replace (plus ~/.config/hypr); prints the repo folder
  setups.py repo ID                  → the repo folder (for running its installer)
  setups.py snapshot LABEL           save the files all known setups touch, as they are now
  setups.py restore SNAPSHOT         put a snapshot back (the current files are snapshotted first)
  setups.py delete SNAPSHOT

Snapshots: ~/.local/share/kde-win11-settings/setups/<id>/{files.tar.gz, manifest.json}.
A restore also removes files the snapshot didn't have (the setup added them); they're in the
snapshot made automatically just before the restore, so nothing is lost.
"""
import json, os, re, shutil, subprocess, sys, tarfile, tempfile, time

HOME = os.path.expanduser("~")
DATA = os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local", "share")
CACHE = os.environ.get("XDG_CACHE_HOME") or os.path.join(HOME, ".cache")
STORE = os.path.join(DATA, "kde-win11-settings", "setups")
REPOS = os.path.join(CACHE, "kde-win11-settings", "setups")
MAX_BYTES = 2 * 1024 ** 3

CATALOG = [{
    "id": "ii", "name": "illogical-impulse", "author": "end-4",
    "repo": "https://github.com/end-4/dots-hyprland", "branch": "main",
    "description": "A Quickshell desktop: bar, sidebars with AI chat and notifications, overview, "
                   "Material You colors from your wallpaper",
    "detect": [".config/quickshell/ii"],
    "dots": ["dots/.config", "dots/.local/share"],       # what its installer copies into your home
    "install": "./setup install", "uninstall": "./setup uninstall",
    # what it replaced last time we looked, for snapshots before its repo has been downloaded
    "touches": [".config/" + n for n in ("Kvantum chrome-flags.conf code-flags.conf darklyrc dolphinrc fish fontconfig foot fuzzel hypr "
                                         "kde-material-you-colors kdeglobals kitty konsolerc matugen mpv quickshell starship.toml "
                                         "thorium-flags.conf wlogout xdg-desktop-portal zshrc.d").split()]
               + [".local/share/" + n for n in ("icons", "konsole", "kxmlgui5")],
}]
ALWAYS = [".config/hypr"]


def setup(i):
    s = next((c for c in CATALOG if c["id"] == i), None)
    if not s:
        raise ValueError("unknown setup " + i)
    return s


def repo_dir(s):
    return os.path.join(REPOS, s["id"])


def safe_rel(p):
    """A path inside your home's .config / .local (no absolute paths, no ..)."""
    p = os.path.normpath(p)
    if os.path.isabs(p) or p.startswith("..") or not re.match(r"^\.(config|local)/[^/]", p):
        raise ValueError("refusing path " + p)
    return p


def touched(s):
    """Home-relative paths the setup's installer writes: each entry under its dots folders."""
    out, root = [], repo_dir(s)
    for d in s["dots"]:
        base = os.path.join(root, d)
        rel = os.path.relpath(base, os.path.join(root, d.split("/")[0]))   # ".config" / ".local/share"
        if os.path.isdir(base):
            out += [safe_rel(os.path.join(rel, n)) for n in sorted(os.listdir(base))]
    return out


def known_paths():
    paths = list(ALWAYS)
    for s in CATALOG:
        paths += touched(s) if os.path.isdir(repo_dir(s)) else s.get("touches", [])
    return sorted(set(paths))


def size_of(path):
    if os.path.islink(path) or os.path.isfile(path):
        return os.lstat(path).st_size
    total = 0
    for dp, dn, fn in os.walk(path):
        for f in fn:
            try:
                total += os.lstat(os.path.join(dp, f)).st_size
            except OSError:
                pass
    return total


def snapshot(label, paths=None):
    paths = sorted(set(safe_rel(p) for p in (paths or known_paths())))
    present = [p for p in paths if os.path.lexists(os.path.join(HOME, p))]
    if sum(size_of(os.path.join(HOME, p)) for p in present) > MAX_BYTES:
        raise RuntimeError("those folders are over 2 GB, too big to snapshot")
    base = time.strftime("%Y%m%d-%H%M%S") + "-" + (re.sub(r"[^a-z0-9]+", "-", label.lower()).strip("-")[:40].strip("-") or "setup")
    os.makedirs(STORE, exist_ok=True)
    for n in range(1, 100):           # two in the same second (a restore saves first) get -2, -3…
        sid = base if n == 1 else "%s-%d" % (base, n)
        d = os.path.join(STORE, sid)
        try:
            os.mkdir(d)
            break
        except FileExistsError:
            continue
    try:
        with tarfile.open(os.path.join(d, "files.tar.gz"), "w:gz") as t:
            for p in present:
                t.add(os.path.join(HOME, p), arcname=p)          # symlinks stay symlinks
        man = {"id": sid, "label": label, "created": time.time(), "paths": present,
               "missing": [p for p in paths if p not in present]}
        with open(os.path.join(d, "manifest.json"), "w") as f:
            json.dump(man, f, indent=1)
    except BaseException:
        shutil.rmtree(d, ignore_errors=True)
        raise
    return man


def snapshots():
    out = []
    for n in os.listdir(STORE) if os.path.isdir(STORE) else []:
        try:
            out.append(json.load(open(os.path.join(STORE, n, "manifest.json"))))
        except (OSError, ValueError):
            pass
    return sorted(out, key=lambda m: m.get("created", 0), reverse=True)     # newest first


def check_sid(sid):
    if not re.fullmatch(r"[0-9]{8}-[0-9]{6}(-[a-z0-9]+)*", sid) or not os.path.isdir(os.path.join(STORE, sid)):
        raise ValueError("no snapshot " + sid)
    return os.path.join(STORE, sid)


def remove(path):
    if os.path.islink(path) or os.path.isfile(path):
        os.remove(path)
    elif os.path.isdir(path):
        shutil.rmtree(path)


def swap_in(src, paths):
    """Replace each path in your home with its copy under src (removed if src has none).
    Through linked folders too (~/.local/share on another disk…): moves handle that."""
    for p in paths:
        dest, new = os.path.join(HOME, p), os.path.join(src, p)
        remove(dest)
        if os.path.lexists(new):
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            shutil.move(new, dest)


def linked(paths):
    """Paths (or their folders in your home) that are symlinks: an installer writes through them
    into wherever they point, which a snapshot of the link itself can't bring back."""
    out = []
    for p in paths:
        parts = p.split("/")
        for n in range(1, len(parts) + 1):
            sub = "/".join(parts[:n])
            if os.path.islink(os.path.join(HOME, sub)):
                out.append(sub)
                break
    return sorted(set(out))


def restore(sid):
    d = check_sid(sid)
    man = json.load(open(os.path.join(d, "manifest.json")))
    paths = [safe_rel(p) for p in man["paths"] + man.get("missing", [])]
    # keep what's there now, named after the setup you're leaving
    now = next((s["name"] for s in CATALOG if any(os.path.exists(os.path.join(HOME, p)) for p in s["detect"])), "Your setup")
    # unpack into a temporary folder first: nothing is touched until the whole snapshot is
    # out and checked (a bad or tampered archive then changes nothing)
    tmp = tempfile.mkdtemp(prefix=".kws-restore-", dir=HOME)
    try:
        with tarfile.open(os.path.join(d, "files.tar.gz")) as t:
            members = t.getmembers()
            for m in members:           # only what the manifest says, inside those paths
                if not any(m.name == p or m.name.startswith(p + "/") for p in man["paths"]):
                    raise RuntimeError("unexpected file in snapshot: " + m.name)
            t.extractall(tmp, members=members, filter="tar")
        saved = snapshot(now, paths)     # what's there now, named after the setup you're leaving
        try:
            swap_in(tmp, paths)
        except BaseException:
            # put back what was there, from the save just made
            back = tempfile.mkdtemp(prefix=".kws-restore-", dir=HOME)
            try:
                with tarfile.open(os.path.join(STORE, saved["id"], "files.tar.gz")) as t:
                    t.extractall(back, filter="tar")
                swap_in(back, paths)
            finally:
                shutil.rmtree(back, ignore_errors=True)
            raise
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("hyprctl"):
        subprocess.run(["hyprctl", "reload"], capture_output=True, timeout=10)
    return man


def prepare(i):
    s = setup(i)
    r = repo_dir(s)
    os.makedirs(REPOS, exist_ok=True)
    if os.path.isdir(os.path.join(r, ".git")):
        subprocess.run(["git", "-C", r, "fetch", "--depth", "1", "origin", s["branch"]], check=True)
        subprocess.run(["git", "-C", r, "reset", "--hard", "FETCH_HEAD"], check=True)
    else:
        subprocess.run(["git", "clone", "--depth", "1", "--branch", s["branch"], s["repo"], r], check=True)
    links = linked(ALWAYS + touched(s))
    if links:
        raise RuntimeError("%s %s a link (a dotfiles manager?). The installer would write into what it points to, "
                           "which can't be saved and switched back. Back that up yourself or make it a normal folder, then try again."
                           % (", ".join("~/" + l for l in links), "is" if len(links) == 1 else "are"))
    man = snapshot("Before " + s["name"], ALWAYS + touched(s))
    print("Saved your current setup (%d folders and files) as \"%s\"." % (len(man["paths"]), man["label"]), file=sys.stderr)
    print(r)


def listing():
    out = []
    for s in CATALOG:
        out.append(dict({k: s[k] for k in ("id", "name", "author", "repo", "description")},
                        installed=any(os.path.exists(os.path.join(HOME, p)) for p in s["detect"]),
                        cloned=os.path.isdir(repo_dir(s))))
    return {"setups": out, "snapshots": snapshots()}


def main(argv):
    try:
        cmd = argv[1] if len(argv) > 1 else ""
        if cmd == "list" and len(argv) == 2:
            print(json.dumps(listing()))
        elif cmd == "prepare" and len(argv) == 3:
            prepare(argv[2])
        elif cmd == "repo" and len(argv) == 3:
            print(repo_dir(setup(argv[2])))
        elif cmd == "snapshot" and len(argv) == 3:
            print(json.dumps(snapshot(argv[2])))
        elif cmd == "restore" and len(argv) == 3:
            print(json.dumps(restore(argv[2])))
        elif cmd == "delete" and len(argv) == 3:
            shutil.rmtree(check_sid(argv[2]))
        else:
            print(__doc__, file=sys.stderr)
            return 2
        return 0
    except (OSError, ValueError, RuntimeError, tarfile.TarError, subprocess.SubprocessError) as e:
        print("setups.py: " + (str(e).strip().splitlines() or ["failed"])[-1], file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
