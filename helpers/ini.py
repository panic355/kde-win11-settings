#!/usr/bin/env python3
"""Section-aware INI reader/editor that keeps comments, order and formatting.

  ini.py get FILE                     → JSON {section: {key: value}} (first value wins)
  ini.py set FILE SECTION KEY VALUE [SECTION KEY VALUE ...]
                                      → changes only those lines (adds missing keys at the
                                        end of their section, missing sections at the end)
  ini.py init FILE TEMPLATE           → copy TEMPLATE to FILE if FILE doesn't exist

Used for GOverlay's bgmod.conf and OptiScaler.ini / fakenvapi.ini (keys like `Enabled` repeat
in many sections; fakenvapi.ini has CRLF line endings). Everything not being changed stays
byte-for-byte the same: line endings, BOM, inline comments, spacing, a missing final newline.
Writes are atomic and serialized with a lock on the file's folder.
"""
import fcntl, json, os, re, shutil, sys, tempfile

SECTION = re.compile(r"^\ufeff?\s*\[([^\]]+)\]\s*(?:[;#].*)?\r?$")
# indent, key, " = ", value, tail (whitespace + inline comment / trailing spaces), CR.
# Possessive quantifiers (Python 3.11+) keep matching linear on long runs of spaces, and the
# CR is never swallowed by the "=" or value groups (so `K=\r` edits to `K=v\r`).
KEYVAL = re.compile(r"^(\ufeff?[ \t]*)([^;#=\s\[](?:[^=\s]++|\s++(?!=))*+)([ \t]*=(?:[ \t]++(?![;#]))?)"
                    r"((?:[^ \t\r]++|\r(?!$)|[ \t]++(?![;#]|\r?$))*+)((?:[ \t]+[;#](?:[^\r]|\r(?!$))*+)?[ \t]*+)(\r?)$")


def parse(lines):
    data, sec = {}, ""
    for line in lines:
        m = SECTION.match(line)
        if m:
            sec = m.group(1).strip()
            data.setdefault(sec, {})
            continue
        m = KEYVAL.match(line)
        if m:
            data.setdefault(sec, {}).setdefault(m.group(2).strip(), m.group(4))
    return data


def _blocks(lines, section):
    """(header, end) line ranges of every [section] block, in file order."""
    out, start = [], None
    for i, line in enumerate(lines):
        m = SECTION.match(line)
        if m:
            if start is not None:
                out.append((start, i)); start = None
            if m.group(1).strip() == section:
                start = i
    if start is not None:
        out.append((start, len(lines)))
    if section == "":                     # keys before the first header
        first = next((i for i, l in enumerate(lines) if SECTION.match(l)), len(lines))
        out.insert(0, (-1, first))
    return out


def set_values(lines, changes):
    """lines: file text split on "\\n" (a trailing "" means the file ends with a newline).
    changes: list of (section, key, value). Returns new lines."""
    lines = list(lines)
    cr = "\r" if any(l.endswith("\r") for l in lines) else ""
    for section, key, value in changes:
        blocks = _blocks(lines, section)
        exact = folded = None
        for h, e in blocks:
            for i in range(h + 1, e):
                m = KEYVAL.match(lines[i])
                if not m:
                    continue
                k = m.group(2).strip()
                if k == key and exact is None:
                    exact = (i, m)
                elif k.lower() == key.lower() and folded is None:
                    folded = (i, m)
        hit = exact or folded
        if hit:
            i, m = hit
            lines[i] = m.group(1) + m.group(2) + m.group(3) + value + m.group(5) + m.group(6)
            continue
        new = key + "=" + value + cr
        if blocks:                         # after the last non-blank line of the first block
            h, e = blocks[0]
            last = h
            for i in range(h + 1, e):
                if lines[i].strip():
                    last = i
            if h == -1:                    # keys before any section: at the top, after a BOM
                if last == -1 and lines and lines[0].startswith("\ufeff"):   # only when it goes on line 1
                    lines[0] = lines[0][1:]; new = "\ufeff" + new
                if not lines or lines == [""]:
                    lines = [new.rstrip("\r"), ""] if not lines else [new.rstrip("\r")] + lines
                    continue
            if last == len(lines) - 1 and last >= 0 and not lines[last].endswith("\r") and cr:
                lines[last] += cr          # was the final line without a newline
                lines.insert(last + 1, new.rstrip("\r"))
            else:
                lines.insert(last + 1, new)
            continue
        # a new section at the end, keeping the file's final newline (or its absence)
        if not lines or lines == [""]:
            body, trailing = [], True
        elif lines[-1] == "":
            body, trailing = lines[:-1], True
        else:
            body, trailing = lines[:], False
            if cr:
                body[-1] += cr
        if body and body[-1].strip():
            body.append(cr)
        body += ["[" + section + "]" + cr, new]
        if trailing:
            body.append("")
        else:
            body[-1] = body[-1].rstrip("\r")
        lines = body
    return lines


def read(path):
    with open(path, encoding="utf-8", errors="surrogateescape", newline="") as f:
        return f.read().split("\n")


def write(path, lines, mode_from=None):
    path = os.path.realpath(path)                  # edit a symlink's target, keep the link
    d = os.path.dirname(path)
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".ini-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", errors="surrogateescape", newline="") as f:
            f.write("\n".join(lines))
            f.flush()
            os.fsync(f.fileno())
        if os.path.exists(path):
            shutil.copymode(path, tmp)
        elif mode_from:
            shutil.copymode(mode_from, tmp)
        else:
            mask = os.umask(0); os.umask(mask)
            os.chmod(tmp, 0o666 & ~mask)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


class Lock:
    """Serializes edits of files in one folder (flock on the folder itself: no lock file)."""
    def __init__(self, path):
        self.fd = os.open(os.path.dirname(os.path.realpath(path)) or ".", os.O_RDONLY)
    def __enter__(self):
        fcntl.flock(self.fd, fcntl.LOCK_EX)
    def __exit__(self, *a):
        fcntl.flock(self.fd, fcntl.LOCK_UN); os.close(self.fd)


def check(section, key, value):
    for name, v in (("section", section), ("key", key), ("value", value)):
        if "\n" in v or "\r" in v:
            raise ValueError(name + " can't contain a line break")
    if "]" in section or "[" in section:
        raise ValueError("section can't contain [ or ]")
    if "=" in key or not key.strip():
        raise ValueError("key can't be empty or contain =")


def main(argv):
    try:
        return run(argv)
    except (OSError, ValueError) as e:     # one line for the UI instead of a traceback
        print("ini.py: " + (e.strerror + ": " + str(e.filename) if isinstance(e, OSError) and e.strerror else str(e)), file=sys.stderr)
        return 1


def run(argv):
    if len(argv) >= 3 and argv[1] == "get":
        print(json.dumps(parse(read(argv[2])) if os.path.exists(argv[2]) else {}))
        return 0
    if len(argv) >= 6 and argv[1] == "set" and (len(argv) - 3) % 3 == 0:
        triples = [tuple(argv[i:i + 3]) for i in range(3, len(argv), 3)]
        for t in triples:
            check(*t)
        with Lock(argv[2]):
            lines = read(argv[2]) if os.path.exists(argv[2]) else []
            write(argv[2], set_values(lines, triples))
        return 0
    if len(argv) == 4 and argv[1] == "init":
        os.makedirs(os.path.dirname(os.path.abspath(argv[2])), exist_ok=True)
        with Lock(argv[2]):
            if not os.path.exists(argv[2]):
                write(argv[2], read(argv[3]), mode_from=argv[3])      # temp file + rename: readers never see half a file
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
