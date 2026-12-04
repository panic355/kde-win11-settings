#!/usr/bin/env python3
"""The controller bridge must survive any controller.json (it runs as a service and a crash
would restart-loop). Run: python3 -I tests/test_bridge_config.py"""
import importlib.util, json, os, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))
cases = {
    "not json": "{nope",
    "a list": "[1, 2]",
    "null paddles": json.dumps({"paddles": None}),
    "bad types": json.dumps({"padSpeed": "x", "gyroSpeed": None, "padHaptics": ["a"], "rightPad": 5}),
    "bad paddle targets": json.dumps({"paddles": {"L4": "nuke", "R5": 3, "XX": "A", "L5": "B"}}),
    "huge speed": json.dumps({"padSpeed": 1e9, "gyroSpeed": -4}),
    "valid": json.dumps({"rightPad": "camera", "gyro": "mouse", "padSpeed": 1.5}),
}
fails = 0
with tempfile.TemporaryDirectory() as d:
    os.environ["XDG_CONFIG_HOME"] = d
    os.makedirs(os.path.join(d, "kde-win11-settings"))
    spec = importlib.util.spec_from_file_location("bridge", os.path.join(here, "..", "bridge", "steam-controller-bridge.py"))
    bridge = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bridge)          # only defines things; main() is guarded
    for name, text in cases.items():
        with open(bridge.CONFIG, "w") as f:
            f.write(text)
        try:
            cfg = bridge.load_config()
            assert cfg["rightPad"] in bridge.CHOICES["rightPad"]
            assert isinstance(cfg["padSpeed"], float) and 0.1 <= cfg["padSpeed"] <= 5
            assert 0.1 <= cfg["gyroSpeed"] <= 8
            assert all(v == "" or v in bridge.TARGETS for v in cfg["paddles"].values())
            assert set(cfg["paddles"]) == {"L4", "L5", "R4", "R5"}
            if name == "valid":
                assert (cfg["rightPad"], cfg["gyro"], cfg["padSpeed"]) == ("camera", "mouse", 1.5)
            if name == "bad paddle targets":
                assert cfg["paddles"]["L5"] == "B" and cfg["paddles"]["L4"] == ""
            print("PASS", name)
        except Exception as e:
            fails += 1
            print("FAIL", name, repr(e))
    # why virtual devices can't be made: after a kernel update (modules gone) vs not loaded vs no access
    import errno
    real_open, real_isdir = bridge.os.open, bridge.os.path.isdir
    def fake_open(code):
        def f(*a, **k):
            raise OSError(code, os.strerror(code))
        return f
    extra = 0
    for code, modules_there, want in ((errno.ENODEV, False, "needs-reboot"), (errno.ENODEV, True, "no-uinput"),
                                      (errno.EACCES, True, "no-access"), (errno.ENOENT, True, "no-uinput")):
        bridge.os.open = fake_open(code)
        bridge.os.path.isdir = lambda p, m=modules_there: m
        got = bridge.uinput_problem()
        extra += 1
        if got == want:
            print("PASS uinput", errno.errorcode[code], "modules" if modules_there else "no modules", "->", got)
        else:
            fails += 1
            print("FAIL uinput", errno.errorcode[code], "->", got, "want", want)
    bridge.os.open, bridge.os.path.isdir = real_open, real_isdir
    cases = dict(cases, **{"_uinput%d" % i: "" for i in range(extra)})
print("Totals:", len(cases) - fails, "passed,", fails, "failed")
sys.exit(1 if fails else 0)
