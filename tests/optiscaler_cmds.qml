import QtQuick
import ".."
import "../pages"

// Harness for test_optiscaler_cmds.py: drives OptiScalerPage with a stub shell that records
// every command (quoting comes from the real Shell.qml), then prints them as JSON and quits.
//   saves: the five save commands · load: the read-everything command · flush: what a page
//   destroyed with edits still waiting writes on its way out
Item {
    width: 900; height: 600
    Theme { id: theme }
    Shell { id: realShell }
    QtObject {
        id: sh
        property var cmds: []
        property bool answer: true          // call callbacks right away (false: leave jobs waiting)
        function q(s) { return realShell.q(s) }
        function run(cmd, cb) { cmds = cmds.concat([cmd]); if (cb && answer) cb("", 0, "") }
        function launch(c) {}
        function kcm(c) {}
    }
    QtObject { id: app; function go(r) {} }
    QtObject { id: installer; property var state: ({}); function resolve(t, cb) {} function install(t, cb) {} }
    property var result: ({})
    OptiScalerPage {
        id: page; anchors.fill: parent
        Component.onCompleted: {
            channels = ["stable"]; sh.cmds = []
            setConf("GOVERLAY_OPTISCALER", "1")
            setConf("DLL", "winmm.dll")
            setOptiMany([["FrameGen", "FGOutput", "fsrfg"], ["FrameGen", "Enabled", "true"]])
            setOpti("Menu", "ShortcutKey", "0x24")
            setNv("force_reflex", "2")
            result.saves = sh.cmds.filter(c => c.indexOf(" set ") >= 0)
            sh.cmds = []; load()
            result.load = sh.cmds.find(c => c.indexOf(" get ") >= 0) || ""
            flushTest.active = true
        }
    }
    Loader {
        id: flushTest; active: false
        sourceComponent: OptiScalerPage {
            Component.onCompleted: {
                channels = ["stable"]
                sh.answer = false                       // first edit stays "running", the rest wait
                setOpti("Sharpness", "Sharpness", "0.40")
                setOpti("Sharpness", "Sharpness", "0.70")   // 0.40 is "running", so this one waits
                setConf("PRESERVE_INI", "false")
                sh.cmds = []
                Qt.callLater(() => { flushTest.active = false; Qt.callLater(finish) })
            }
        }
    }
    function finish() {
        result.flush = sh.cmds.join("\n")
        console.log("CMDS " + JSON.stringify(result))
        Qt.quit()
    }
}
