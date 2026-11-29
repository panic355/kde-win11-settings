.pragma library

// Parses `fwupdmgr get-devices --json` and `fwupdmgr get-updates --json` output.
// Either may be empty or plain text (fwupdmgr prints a message and exits 2 when there is
// nothing to do), which counts as "no devices" / "no updates".

function devices(text) {
    try {
        const d = JSON.parse(text)
        return (d.Devices || []).filter(x => (x.Flags || []).indexOf("updatable") >= 0)
                                .map(x => ({ name: x.Name || "Unknown device", version: x.Version || "" }))
    } catch (e) { return [] }
}

// Secure Boot key databases (KEK, db, dbx): only matter while Secure Boot is on
function isSecureBoot(x) {
    return /^uefi_(kek|db|dbx|pk)$/.test(x.Plugin || "") || (x.Protocols || []).indexOf("org.uefi.dbx2") >= 0
}

// → [{ name, from, to, summary, reboot, secureBoot }], newest release per device
function updates(text) {
    try {
        const d = JSON.parse(text)
        const out = []
        for (const x of (d.Devices || [])) {
            const rel = (x.Releases || [])[0]
            if (!rel) continue
            out.push({ name: x.Name || "Unknown device", from: x.Version || "", to: rel.Version || "", summary: rel.Summary || "",
                       reboot: (x.Flags || []).indexOf("needs-reboot") >= 0, secureBoot: isSecureBoot(x) })
        }
        return out
    } catch (e) { return [] }
}
