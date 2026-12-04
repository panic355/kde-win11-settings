#!/usr/bin/env python3
"""Builds components/searchindex.js: one search entry per setting card in pages/*.qml.

For every SettingCard / ExpanderCard / EnvToggleCard / OptionCard / CheckRow with a literal
title it records: title, description (if literal), the page route, the section heading above
it, and — for rows nested in an ExpanderCard — the expander's title (so search can expand it).

Usage:  tools/gen-search-index.py           # write the file
        tools/gen-search-index.py --check   # exit 1 if the file is out of date (used by tests)
"""
import json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "components", "searchindex.js")
CARD = re.compile(r"\b(SettingCard|ExpanderCard|EnvToggleCard|OptionCard|CheckRow|AppCard)\s*\{")
# messages shown in place of settings ("No startup apps", "hyprpaper isn't installed") aren't settings
NOT_A_SETTING = re.compile(r"^(No |Needs |Couldn't )|isn't installed|aren't installed", re.I)
# only plain-text headings (a computed one like "Scale — " + name would come out truncated)
SECTION = re.compile(r'SectionLabel\s*\{[^{}]*?\btext:\s*"((?:[^"\\]|\\.)*)"\s*(?:[;}\n])')
STR = r'"((?:[^"\\]|\\.)*)"'
# Background page: settings in these sections only exist on that tab of the page
TAB_MARKERS = {"BackgroundPage": [("// ================= Video", "background:video"),
                                  ("// ================= Wallpaper Engine", "background:wpe")]}


def routes():
    """file name → route id, from main.qml's routes table (first route wins)."""
    src = open(os.path.join(ROOT, "main.qml"), encoding="utf-8").read()
    out = {}
    for rid, f in re.findall(r'^\s*(\w+):\s*\{\s*file:\s*"(\w+)"', src, re.M):
        out.setdefault(f, rid)
    return out


def block_end(src, start):
    """Index just after the brace that closes the block opened at src[start] == '{'."""
    depth, i, n = 0, start, len(src)
    while i < n:
        c = src[i]
        if c == '"':                                   # skip string literals
            i += 1
            while i < n and src[i] != '"':
                i += 2 if src[i] == "\\" else 1
        elif c == "/" and src.startswith("//", i):     # skip line comments
            i = src.find("\n", i)
            if i < 0:
                return n
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return n


def top_level(src, start, end):
    """The card's own text with nested { … } blocks blanked out (keeps child props out)."""
    out, depth, i = [], 0, start + 1
    while i < end - 1:
        c = src[i]
        if c == '"':
            j = i + 1
            while j < end and src[j] != '"':
                j += 2 if src[j] == "\\" else 1
            if depth == 0:
                out.append(src[i:j + 1])
            i = j + 1
            continue
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
        elif depth == 0:
            out.append(c)
        i += 1
    return "".join(out)


def literal(own, prop):
    """Value of `prop:` if it is a plain string literal (not an expression)."""
    m = re.search(r"(?:^|[\s;{])" + prop + r":\s*" + STR + r"\s*(?:$|[;\n}])", own, re.M)
    return json.loads('"' + m.group(1) + '"') if m else None


def scan(path, route):
    src = open(path, encoding="utf-8").read()
    name = os.path.splitext(os.path.basename(path))[0]
    cards = []
    for m in CARD.finditer(src):
        start = m.end() - 1
        cards.append((m.group(1), m.start(), start, block_end(src, start)))
    # every heading counts (so cards never inherit an earlier one); computed ones have no name
    sections = []
    for h in re.finditer(r"SectionLabel\s*\{", src):
        lit = SECTION.match(src, h.start())
        sections.append((h.start(), json.loads('"' + lit.group(1) + '"') if lit else ""))
    markers = [(src.find(mk), r) for mk, r in TAB_MARKERS.get(name, []) if src.find(mk) >= 0]
    entries = []
    for kind, pos, start, end in cards:
        own = top_level(src, start, end)
        title = literal(own, "title")
        if not title or NOT_A_SETTING.search(title):
            continue
        # the desktop it's for: requires: "…", or shown only on / hidden on Hyprland
        req = literal(own, "requires") or ""
        vis = re.search(r"(?:^|[\s;{])visible:\s*([^\n;]+)", own, re.M)
        only = ""
        if vis and re.match(r"\s*!\s*desk\.isHyprland\b", vis.group(1)):
            only = "!hyprland"
        elif vis and re.match(r"\s*desk\.isHyprland\b", vis.group(1)):
            only = "hyprland"
        desc = literal(own, "description") or ""
        section = ([t for p, t in sections if p < pos] or [""])[-1]
        parent = ""
        for k2, p2, s2, e2 in cards:                    # innermost enclosing ExpanderCard
            if k2 == "ExpanderCard" and s2 < pos < e2 and (p2, s2) != (pos, start):
                ptitle = literal(top_level(src, s2, e2), "title")
                if ptitle:
                    parent = ptitle
        r = route
        for mpos, mroute in markers:                    # later marker wins
            if pos > mpos:
                r = mroute
        e = {"t": title, "d": desc, "r": r, "s": section, "p": parent}
        if req:
            e["q"] = req
        if only:
            e["o"] = only
        entries.append(e)
    return entries


def page_titles():
    src = open(os.path.join(ROOT, "main.qml"), encoding="utf-8").read()
    return {t.lower() for t in re.findall(r'file:\s*"\w+",\s*title:\s*"([^"]+)"', src)}


def build():
    rmap = routes()
    pages = page_titles()       # cards named like a page are just links to it: search finds the page itself
    entries, seen = [], set()
    for f in sorted(os.listdir(os.path.join(ROOT, "pages"))):
        name = os.path.splitext(f)[0]
        if not f.endswith(".qml") or name not in rmap:
            continue
        for e in scan(os.path.join(ROOT, "pages", f), rmap[name]):
            key = (e["t"].lower(), e["r"])
            if e["t"].lower() in pages:
                continue
            if key not in seen:
                seen.add(key)
                entries.append(e)
    body = ",\n".join("    " + json.dumps(e, ensure_ascii=False) for e in entries)
    return (".pragma library\n\n// GENERATED by tools/gen-search-index.py from pages/*.qml — do not edit by hand.\n"
            "// One entry per setting: t title, d description, r route, s section, p parent expander,\n"
            "// q the desktops it works on (requires), o hyprland / !hyprland when only shown there / hidden there.\n"
            "var entries = [\n" + body + "\n]\n"), len(entries)


if __name__ == "__main__":
    text, n = build()
    if "--check" in sys.argv:
        current = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
        if current != text:
            print("components/searchindex.js is out of date: run tools/gen-search-index.py")
            sys.exit(1)
        print("search index up to date (%d settings)" % n)
    else:
        with open(OUT, "w", encoding="utf-8") as f:
            f.write(text)
        print("wrote %d settings to components/searchindex.js" % n)
