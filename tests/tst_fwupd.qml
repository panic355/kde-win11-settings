import QtQuick
import QtTest
import "../components/fwupd.js" as Fw

TestCase {
    name: "Fwupd"
    readonly property string devs: JSON.stringify({ Devices: [
        { Name: "System Firmware", Version: "1.2", Flags: ["internal", "updatable"] },
        { Name: "Webcam", Version: "3", Flags: ["registered"] } ] })
    readonly property string ups: JSON.stringify({ Devices: [
        { Name: "System Firmware", Version: "1.2", Flags: ["needs-reboot"], Plugin: "uefi_capsule", Releases: [{ Version: "1.4", Summary: "UEFI update" }, { Version: "1.3" }] },
        { Name: "UEFI dbx", Version: "1", Plugin: "uefi_dbx", Protocols: ["org.uefi.dbx2"], Releases: [{ Version: "2" }] },
        { Name: "No releases", Version: "9", Releases: [] } ] })
    function test_devices_only_updatable() { compare(Fw.devices(devs).map(d => d.name), ["System Firmware"]) }
    function test_updates_newest_release() {
        const u = Fw.updates(ups)
        compare(u.length, 2)
        compare(u[0].from, "1.2"); compare(u[0].to, "1.4"); compare(u[0].summary, "UEFI update")
        verify(u[0].reboot); verify(!u[0].secureBoot)
        verify(u[1].secureBoot); verify(!u[1].reboot)
    }
    function test_plain_text_means_nothing() {
        compare(Fw.updates("No updatable devices").length, 0)
        compare(Fw.devices("").length, 0)
    }
}
