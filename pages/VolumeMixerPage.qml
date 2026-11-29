import QtQuick
import QtQuick.Layouts
import "../components"

// Sound › Volume mixer (Win11): system volume plus one row per app that's playing sound,
// each with its own volume, mute and output device. PipeWire via pactl.
Page {
    id: p
    property var sinks: []          // [{ index, name, description }]
    property string defSink: ""
    property real sysVol: 0
    property bool sysMute: false
    property var streams: []        // [{ index, name, icon, media }] — the list itself
    property var levels: ({})       // index → { vol, mute, sink } — updated in place, no row rebuilds
    property bool loaded: false
    property string error: ""

    function sinkName(index) { const s = sinks.find(x => x.index === index); return s ? s.description : "" }

    function load() {
        sh.run("pactl -f json list sinks; echo; echo @@; pactl get-default-sink; echo @@; wpctl get-volume @DEFAULT_AUDIO_SINK@; echo @@; pactl -f json list sink-inputs", o => {
            const part = o.split("@@\n")
            try { sinks = JSON.parse(part[0]).map(s => ({ index: s.index, name: s.name, description: s.description })) } catch (e) {}
            defSink = (part[1] || "").trim()
            const m = (part[2] || "").match(/([\d.]+)/)
            if (m) sysVol = +m[1] * 100
            sysMute = /MUTED/.test(part[2] || "")
            let list = []
            try { list = JSON.parse(part[3] || "[]") } catch (e) {}
            const next = [], lv = {}
            for (const s of list) {
                const pr = s.properties || {}
                // skip our own/system event sounds and monitor streams
                if (pr["media.role"] === "event" || pr["stream.monitor"] === "true") continue
                const chans = Object.values(s.volume || {})
                const vol = chans.length ? chans.reduce((a, c) => a + parseInt(c.value_percent), 0) / chans.length : 100
                next.push({
                    index: s.index,
                    name: pr["application.name"] || pr["application.process.binary"] || "Unknown app",
                    icon: pr["application.icon_name"] || pr["application.process.binary"] || "",
                    media: pr["media.name"] || ""
                })
                lv[s.index] = { vol: vol, mute: !!s.mute, sink: s.sink }
            }
            // rebuild rows only when apps come or go (keeps sliders/expanders stable)
            const key = l => l.map(x => x.index + ":" + x.name + ":" + x.media).join("|")
            if (key(next) !== key(streams)) streams = next
            // don't fight a slider the user is dragging right now
            for (const idx in lv) if (dragging === +idx && levels[idx]) lv[idx].vol = levels[idx].vol
            levels = lv
            loaded = true
        })
    }
    Component.onCompleted: load()
    Timer { interval: 1500; repeat: true; running: p.visible; onTriggered: p.load() }

    property int dragging: -1
    function setLevel(idx, key, value) {
        const lv = Object.assign({}, levels); lv[idx] = Object.assign({}, lv[idx]); lv[idx][key] = value; levels = lv
    }
    function run(cmd) {
        sh.run(cmd, (o, code, err) => { error = code === 0 ? "" : ((err || o).trim() || "PipeWire refused the change"); if (code !== 0) load() })
    }

    InfoBar { visible: p.error !== ""; severity: "error"; title: "Couldn't change the volume"; message: p.error }

    // ---- system -----------------------------------------------------------------
    SectionLabel { text: "System"; Layout.topMargin: 0 }
    SettingCard {
        icon: "audio-speakers-symbolic"; title: "Output device"
        description: "Where apps play sound unless you choose otherwise below"
        FCombo {
            implicitWidth: 280
            model: p.sinks.map(s => s.description)
            currentIndex: p.sinks.findIndex(s => s.name === p.defSink)
            onActivated: i => p.run("pactl set-default-sink " + sh.q(p.sinks[i].name))
        }
    }
    SettingCard {
        title: "Volume"
        MuteButton {
            name: "Mute system volume"; muted: p.sysMute
            mutedIcon: "audio-volume-muted-symbolic"; unmutedIcon: "audio-volume-high-symbolic"
            onToggled: { p.sysMute = !p.sysMute; p.run("wpctl set-mute @DEFAULT_AUDIO_SINK@ " + (p.sysMute ? 1 : 0)) }
        }
        Txt { text: Math.round(sysSlider.value); secondary: true; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight }
        FSlider {
            id: sysSlider; implicitWidth: 240
            property real frozenTo: 100
            to: pressed ? frozenTo : Math.max(100, Math.round(p.sysVol))
            onPressedChanged: if (pressed) frozenTo = to
            value: to > 0 ? p.sysVol : 0
            onThrottledMoved: v => { p.sysVol = v; p.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + (v / 100).toFixed(2)) }
        }
    }

    // ---- apps -------------------------------------------------------------------
    SectionLabel { text: "Apps" }
    SettingCard {
        visible: p.loaded && p.streams.length === 0
        icon: "audio-volume-muted-symbolic"
        title: "No apps are playing sound right now"
        description: "Apps show up here while they play audio, each with its own volume"
    }
    Repeater {
        model: p.streams
        ExpanderCard {
            id: row
            readonly property int idx: modelData.index
            readonly property var lv: p.levels[idx] || { vol: 0, mute: false, sink: -1 }
            icon: modelData.icon; iconFallback: "audio-x-generic-symbolic"
            descriptionLines: 1
            title: modelData.name
            description: (modelData.media && modelData.media !== modelData.name ? modelData.media : "")
            header: [
                MuteButton {
                    name: "Mute " + modelData.name; muted: row.lv.mute
                    mutedIcon: "audio-volume-muted-symbolic"; unmutedIcon: "audio-volume-high-symbolic"
                    onToggled: { p.setLevel(row.idx, "mute", !row.lv.mute); p.run("pactl set-sink-input-mute " + row.idx + " " + (row.lv.mute ? 1 : 0)) }
                },
                Txt { text: Math.round(appSlider.value); secondary: true; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight },
                FSlider {
                    id: appSlider; implicitWidth: 200
                    Accessible.name: modelData.name + " volume"
                    property real frozenTo: 100
                    to: pressed ? frozenTo : Math.max(100, Math.round(row.lv.vol))
                    onPressedChanged: { if (pressed) { frozenTo = to; p.dragging = row.idx } else if (p.dragging === row.idx) p.dragging = -1 }
                    value: to > 0 ? row.lv.vol : 0
                    onThrottledMoved: v => { p.setLevel(row.idx, "vol", v); p.run("pactl set-sink-input-volume " + row.idx + " " + Math.round(v) + "%") }
                }
            ]
            SettingCard {
                indent: true; title: "Output device"
                description: "Play " + modelData.name + " on a different device"
                FCombo {
                    implicitWidth: 260
                    model: p.sinks.map(s => s.description)
                    currentIndex: p.sinks.findIndex(s => s.index === row.lv.sink)
                    onActivated: i => p.run("pactl move-sink-input " + row.idx + " " + sh.q(p.sinks[i].name))
                }
            }
        }
    }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "audio-card-symbolic"; title: "All sound devices"; description: "Profiles, ports and per-app volume in KDE's sound settings"; external: true; clickable: true; onClicked: sh.kcm("kcm_pulseaudio") }
}
