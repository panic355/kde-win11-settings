import QtQuick
import QtTest
import "../components/nmcli.js" as Nmcli

TestCase {
    name: "NmcliParse"
    function test_plain() { compare(Nmcli.splitTerse("*:HomeNet:80:WPA2"), ["*", "HomeNet", "80", "WPA2"]) }
    function test_escaped_colon() { compare(Nmcli.splitTerse(" :My\\:Net:55:WPA1 WPA2")[1], "My:Net") }
    function test_backslash() { compare(Nmcli.splitTerse(" :a\\\\b:10:")[1], "a\\b") }
    function test_empty_fields() { compare(Nmcli.splitTerse(" ::30:"), [" ", "", "30", ""]) }
}
