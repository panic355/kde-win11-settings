.pragma library

// Split one line of `nmcli -t -e yes` output. Fields are separated by ":", and a ":" or "\\"
// inside a value is escaped with a backslash. (Qt's JS engine has no regex lookbehind, so
// a split(/(?<!\\\\):/) doesn't work here.)
function splitTerse(line) {
    const out = []
    let cur = ""
    for (let i = 0; i < line.length; i++) {
        const c = line[i]
        if (c === "\\" && i + 1 < line.length) { cur += line[++i]; continue }
        if (c === ":") { out.push(cur); cur = ""; continue }
        cur += c
    }
    out.push(cur)
    return out
}
