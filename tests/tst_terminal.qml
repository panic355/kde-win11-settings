import QtQuick
import QtTest
import "../components"

// Installer: recognises the user's terminal from however it is started, and builds the
// right command line for it.
Item {
    QtObject {
        id: sh
        function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }
        function run(cmd, cb) {}
    }
    Installer { id: ins }
    TestCase {
        name: "Terminal"
        function test_kinds() {
            compare(ins.kindOf("konsole"), "konsole")
            compare(ins.kindOf("/usr/bin/konsole --profile Work"), "konsole")
            compare(ins.kindOf("/usr/bin/flatpak run --branch=stable --command=ghostty com.mitchellh.ghostty"), "ghostty")
            compare(ins.kindOf("gnome-terminal"), "gnome-terminal")
            compare(ins.kindOf("xfce4-terminal"), "xfce4-terminal")
            compare(ins.kindOf("some-unknown-term"), "")
        }
        function test_command_lines() {
            ins.terminal = "ghostty --gtk-single-instance=true"; ins.terminalKind = "ghostty"
            compare(ins.termCmd("x", ""), "ghostty --gtk-single-instance=false -e sh -c 'x' sh")
            ins.terminal = "konsole --profile Work"; ins.terminalKind = "konsole"
            compare(ins.termCmd("x", ""), "konsole --profile Work --nofork -e sh -c 'x' sh")
            ins.terminal = "ptyxis"; ins.terminalKind = "ptyxis"
            compare(ins.termCmd("x", ""), "ptyxis -- sh -c 'x' sh")
            ins.terminal = "st"; ins.terminalKind = ""
            compare(ins.termCmd("x", ""), "st -e sh -c 'x' sh")
        }
    }
}
