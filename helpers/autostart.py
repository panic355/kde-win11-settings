#!/usr/bin/env python3
"""Startup apps: XDG autostart entries (~/.config/autostart, /etc/xdg/autostart).

  autostart.py list            → JSON: [{ id, name, comment, icon, enabled, user, system }]
  autostart.py apps            → JSON: installed apps that can be added [{ id, name, icon }]
  autostart.py set ID on|off   turn one on or off (a system entry gets a user copy with Hidden=true)
  autostart.py add APP_ID      start this app when you sign in
  autostart.py remove ID       stop starting an app you added (a system entry is turned off instead)
  autostart.py run             start every enabled entry for this desktop (Hyprland doesn't by itself)

Plasma starts these itself; turning one off follows the XDG rule (Hidden=true in your copy).
"""
import glob, importlib.util, json, os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
CONF = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
USER = os.path.join(CONF, "autostart")
SYSTEM = [os.path.join(d, "autostart") for d in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":") if d]
DATA = [os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")] + \
       (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
ID = re.compile(r"^[A-Za-z0-9_.+@-]+\.desktop$")


def ini():
    spec = importlib.util.spec_from_file_location("ini", os.path.join(HERE, "ini.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m


def entry(path):
    """[Desktop Entry] keys (unlocalized)."""
    out, sec = {}, ""
    try:
        for line in open(path, encoding="utf-8", errors="replace"):
            line = line.strip()
            if line.startswith("["):
                sec = line
            elif sec == "[Desktop Entry]" and "=" in line and not line.startswith("#"):
                k, v = line.split("=", 1)
                out.setdefault(k.strip(), v.strip())
    except OSError:
        pass
    return out


def desktops():
    return [d for d in (os.environ.get("XDG_CURRENT_DESKTOP") or "").split(":") if d]


def shown_here(e):
    cur = desktops()
    only = [x for x in e.get("OnlyShowIn", "").split(";") if x]
    never = [x for x in e.get("NotShowIn", "").split(";") if x]
    if only and not any(d in only for d in cur):
        return False
    return not any(d in never for d in cur)


def enabled(e):
    return e.get("Hidden", "false").lower() != "true" and e.get("X-GNOME-Autostart-enabled", "true").lower() != "false"


def check_id(i):
    if not ID.match(i):
        raise ValueError("not a .desktop file name: " + i)


def system_path(i):
    return next((os.path.join(d, i) for d in SYSTEM if os.path.exists(os.path.join(d, i))), None)


def all_entries():
    ids = set()
    for d in [USER] + SYSTEM:
        ids.update(os.path.basename(p) for p in glob.glob(os.path.join(d, "*.desktop")))
    out = []
    for i in sorted(ids):
        user = os.path.join(USER, i)
        sysp = system_path(i)
        e = entry(user if os.path.exists(user) else sysp)
        out.append((i, e, os.path.exists(user), sysp is not None))
    return out


def listing():
    out = []
    for i, e, user, system in all_entries():
        # system parts of the desktop (no menu entry, started early by Plasma) aren't "apps"
        if not user and (e.get("NoDisplay", "").lower() == "true" or "X-KDE-autostart-phase" in e):
            continue
        if not shown_here(e):
            continue
        out.append({"id": i, "name": e.get("Name", i[:-8]), "comment": e.get("Comment", ""), "icon": e.get("Icon", ""),
                    "enabled": enabled(e), "user": user, "system": system})
    return sorted(out, key=lambda x: x["name"].lower())


def apps():
    seen, out = set(), []
    for d in DATA:
        for p in sorted(glob.glob(os.path.join(d, "applications", "*.desktop"))):
            i = os.path.basename(p)
            if i in seen:
                continue
            seen.add(i)
            e = entry(p)
            if e.get("Type", "Application") != "Application" or e.get("NoDisplay", "").lower() == "true" or not e.get("Exec"):
                continue
            out.append({"id": i, "name": e.get("Name", i[:-8]), "icon": e.get("Icon", "")})
    return sorted(out, key=lambda x: x["name"].lower())


def app_path(i):
    return next((os.path.join(d, "applications", i) for d in DATA if os.path.exists(os.path.join(d, "applications", i))), None)


def set_hidden(i, hidden):
    check_id(i)
    user = os.path.join(USER, i)
    if not os.path.exists(user):
        src = system_path(i)
        if not src:
            raise ValueError("no startup entry " + i)
        if not hidden and enabled(entry(src)):
            return                          # the system entry is already on
        os.makedirs(USER, exist_ok=True)
        shutil.copyfile(src, user)
    m = ini()
    with m.Lock(user):
        m.write(user, m.set_values(m.read(user), [("Desktop Entry", "Hidden", "true" if hidden else "false")]))
        if not hidden and entry(user).get("X-GNOME-Autostart-enabled", "").lower() == "false":
            m.write(user, m.set_values(m.read(user), [("Desktop Entry", "X-GNOME-Autostart-enabled", "true")]))


def add(i):
    check_id(i)
    src = app_path(i)
    if not src:
        raise ValueError("no installed app " + i)
    user = os.path.join(USER, i)
    if os.path.exists(user):
        set_hidden(i, False)
        return
    os.makedirs(USER, exist_ok=True)
    shutil.copyfile(src, user)


def remove(i):
    check_id(i)
    if system_path(i):
        set_hidden(i, True)
    elif os.path.exists(os.path.join(USER, i)):
        os.remove(os.path.join(USER, i))


def run():
    for i, e, user, system in all_entries():
        if not enabled(e) or not shown_here(e) or e.get("Type", "Application") != "Application":
            continue
        tx = e.get("TryExec")
        if tx and not shutil.which(tx):
            continue
        path = os.path.join(USER, i) if user else system_path(i)
        subprocess.Popen(["gio", "launch", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def main(argv):
    try:
        cmd = argv[1] if len(argv) > 1 else ""
        if cmd == "list" and len(argv) == 2:
            print(json.dumps(listing()))
        elif cmd == "apps" and len(argv) == 2:
            print(json.dumps(apps()))
        elif cmd == "set" and len(argv) == 4 and argv[3] in ("on", "off"):
            set_hidden(argv[2], argv[3] == "off")
        elif cmd == "add" and len(argv) == 3:
            add(argv[2])
        elif cmd == "remove" and len(argv) == 3:
            remove(argv[2])
        elif cmd == "run" and len(argv) == 2:
            run()
        else:
            print(__doc__, file=sys.stderr)
            return 2
        return 0
    except (OSError, ValueError) as e:
        print("autostart.py: " + str(e), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
