#!/usr/bin/env python3
"""helpers/input.py and the input part of hypr.py without a running desktop: the xkb catalog,
unified changes → Hyprland options, validation, the generated Lua/.conf lines, and the KDE
kxkbrc/kcminputrc writes (kwriteconfig6 into a scratch config folder, no KWin needed)."""
import importlib.util, json, os, shutil, subprocess, sys, tempfile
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
    inp, h = load("input", t), load("hypr", t)

    if inp.RULES:
        c = inp.catalog()
        dk = next((l for l in c["layouts"] if l["id"] == "dk"), None)
        check("catalog has Danish with variants", dk is not None and any(v["id"] == "nodeadkeys" for v in dk["variants"]))
        check("catalog skips the 'custom' placeholder", all(l["id"] != "custom" for l in c["layouts"]))
        check("catalog has the Alt+Shift switch", any(s["id"] == "grp:alt_shift_toggle" for s in c["switches"]))

    o = inp.hyprland_input({"keyboard": {"layouts": ["dk", "us"], "variants": ["nodeadkeys"], "options": "grp:alt_shift_toggle",
                                         "repeatDelay": 50, "repeatRate": 30, "numlock": "on"},
                            "mouse": {"speed": -2, "precision": False, "naturalScroll": True, "scrollFactor": 1.5, "leftHanded": True},
                            "touchpad": {"tapToClick": False}})
    check("layouts and padded variants", o["kb_layout"] == "dk,us" and o["kb_variant"] == "nodeadkeys,")
    check("repeat delay clamped", o["repeat_delay"] == 100 and o["repeat_rate"] == 30 and o["numlock_by_default"] is True)
    check("mouse options mapped and clamped", o["sensitivity"] == -1 and o["accel_profile"] == "flat" and o["natural_scroll"] is True
          and o["scroll_factor"] == 1.5 and o["left_handed"] is True)
    check("touchpad nested", o["touchpad"] == {"tap_to_click": False})
    check("removing layouts resets variants", inp.hyprland_input({"keyboard": {"layouts": ["us"]}})["kb_variant"] == "")

    for bad, why in (({"keyboard": {"layouts": ["dk;rm -rf"]}}, "shell characters in a layout"),
                     ({"keyboard": {"layouts": []}}, "no layouts"),
                     ({"keyboard": {"layouts": ["a", "b", "c", "d", "e"]}}, "five layouts"),
                     ({"keyboard": {"layouts": ["dk,us"]}}, "a comma inside one layout"),
                     ({"keyboard": {"options": "grp:x$(id)"}}, "shell characters in options")):
        try:
            inp.hyprland_input(bad); ok = False
        except ValueError:
            ok = True
        check("refused: " + why, ok)
    for bad, why in (({"kb_layout": 1}, "a number as layout"), ({"sensitivity": True}, "a bool as a number"),
                     ({"bogus": 1}, "an unknown option"), ({"touchpad": {"tap_to_click": "yes"}}, "a string as a bool"),
                     ({"kb_options": 'x" })--'}, "Lua injection")):
        try:
            h.check_input(bad); ok = False
        except ValueError:
            ok = True
        check("hypr.py refuses " + why, ok)

    st = {"input": {"kb_layout": "dk,us", "numlock_by_default": True, "sensitivity": -0.4, "touchpad": {"tap_to_click": False}}}
    h.write_managed(st)
    lua = open(os.path.join(t, "hypr", "kde-win11-settings.lua")).read()
    check("Lua input line", 'hl.config({ input = { kb_layout = "dk,us", numlock_by_default = true, sensitivity = -0.4, touchpad = { tap_to_click = false } } })' in lua)
    check("input counts as saved", h.load_state() is not None and bool(st.get("input")))
    check("conf lines use hyprlang names", h.input_conf_lines(st["input"]) == [
        "input:kb_layout = dk,us", "input:numlock_by_default = true", "input:sensitivity = -0.4", "input:touchpad:tap-to-click = false"])

    # set_input merges into the saved state (live part stubbed: no Hyprland here)
    calls = []
    h.hyprctl = lambda *a, **k: calls.append(a) or "ok"
    h.set_input({"kb_layout": "dk", "touchpad": {"natural_scroll": True}})
    h.set_input({"touchpad": {"tap_to_click": True}, "repeat_rate": 40})
    s = h.load_state()["input"]
    check("set_input merges", s == {"kb_layout": "dk", "repeat_rate": 40, "touchpad": {"natural_scroll": True, "tap_to_click": True}})
    check("set_input applies live with eval", calls[0][0] == "eval" and calls[0][1].startswith("hl.config({ input = {"))

# KDE: kxkbrc / kcminputrc writes (kwriteconfig6 into a scratch folder; dbus-send just fails quietly)
if shutil.which("kwriteconfig6") and shutil.which("kreadconfig6"):
    with tempfile.TemporaryDirectory() as t:
        env = dict(os.environ, XDG_CONFIG_HOME=t, DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent")
        py = [sys.executable, "-I", os.path.join(here, "..", "helpers", "input.py"), "kde"]
        open(os.path.join(t, "kxkbrc"), "w").write("[Layout]\nUse=true\nLayoutList=us,dk\nVariantList=,\nDisplayNames=EN,\nOptions=grp:ctrl_shift_toggle\n")
        r = subprocess.run(py + ["set", json.dumps({"keyboard": {"layouts": ["dk", "us", "de"], "variants": ["", "", "nodeadkeys"],
                                                                  "options": "grp:alt_shift_toggle,caps:escape"}})], env=env, capture_output=True, text=True)
        x = open(os.path.join(t, "kxkbrc")).read()
        check("KDE layouts written", r.returncode == 0 and "LayoutList=dk,us,de" in x and "VariantList=,,nodeadkeys" in x
              and "Options=grp:alt_shift_toggle,caps:escape" in x and "ResetOldOptions=true" in x)
        check("KDE display names follow their layout", "DisplayNames=,EN," in x)
        r = subprocess.run(py + ["set", json.dumps({"keyboard": {"repeatDelay": 250, "repeatRate": 45, "numlock": "on"}})], env=env, capture_output=True, text=True)
        k = open(os.path.join(t, "kcminputrc")).read()
        check("KDE repeat and NumLock written", r.returncode == 0 and "RepeatDelay=250" in k and "RepeatRate=45.00" in k and "NumLock=0" in k)
        g = json.loads(subprocess.run(py + ["get"], env=env, capture_output=True, text=True).stdout)["keyboard"]
        check("KDE get reads them back", g["layouts"] == ["dk", "us", "de"] and g["variants"] == ["", "", "nodeadkeys"]
              and g["repeatDelay"] == 250 and g["repeatRate"] == 45 and g["numlock"] == "on")

print("%d failed" % fails)
sys.exit(1 if fails else 0)
