import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import org.kde.kirigami as K
import "../components"

Page {
    id: p
    property var sinks: []
    property var sources: []
    property string defSink: ""
    property string defSource: ""
    property real outVol: 0
    property bool outMute: false
    property real inVol: 0
    property bool inMute: false

    function load() {
        sh.run("pactl -f json list sinks", o => { try { sinks = JSON.parse(o) } catch (e) {} })
        sh.run("pactl -f json list sources", o => { try { sources = JSON.parse(o).filter(s => !s.name.endsWith(".monitor")) } catch (e) {} })
        sh.run("pactl get-default-sink; pactl get-default-source", o => { const l = o.trim().split("\n"); defSink = l[0] || ""; defSource = l[1] || "" })
        sh.run("wpctl get-volume @DEFAULT_AUDIO_SINK@", o => { const m = o.match(/([\d.]+)/); outVol = m ? +m[1] * 100 : 0; outMute = o.includes("MUTED") })
        sh.run("wpctl get-volume @DEFAULT_AUDIO_SOURCE@", o => { const m = o.match(/([\d.]+)/); inVol = m ? +m[1] * 100 : 0; inMute = o.includes("MUTED") })
    }
    Component.onCompleted: load()
    function setMute(source, on) {
        if (source) inMute = on; else outMute = on
        sh.run("wpctl set-mute " + (source ? "@DEFAULT_AUDIO_SOURCE@ " : "@DEFAULT_AUDIO_SINK@ ") + (on ? 1 : 0), () => p.load())
    }

    SectionLabel { text: "Output"; Layout.topMargin: 0 }
    ExpanderCard {
        icon: "audio-speakers-symbolic"
        title: "Choose where to play sound"
        description: (p.sinks.find(s => s.name === p.defSink) || {}).description || ""
        expanded: true
        Repeater {
            model: p.sinks
            SettingCard {
                indent: true; clickable: true; chevron: false
                title: modelData.description
                description: modelData.name === p.defSink ? "Default output" : ""
                Txt { visible: modelData.name === p.defSink; text: "✓"; color: theme.accent; font.pixelSize: 16 }
                onClicked: sh.run("pactl set-default-sink " + sh.q(modelData.name), () => p.load())
            }
        }
    }
    SettingCard {
        title: "Volume"
        description: p.outMute ? "Muted" : ""
        MuteButton { name: "Mute output"; muted: p.outMute; mutedIcon: "audio-volume-muted-symbolic"; unmutedIcon: "audio-volume-high-symbolic"; onToggled: p.setMute(false, !p.outMute) }
        Txt { text: Math.round(vs.value); secondary: true; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight }
        FSlider {
            // wpctl allows boosting past 100 %; keep such a level instead of clamping it
            id: vs; implicitWidth: 260
            // reads `to` too, so it is re-applied after the range grows (otherwise a boosted
            // volume would be clamped to the old maximum)
            value: to > 0 ? p.outVol : 0
            // the range follows a boosted (>100 %) volume, but is frozen while dragging so it
            // never changes under the cursor
            property real frozenTo: 100
            to: pressed ? frozenTo : Math.max(100, Math.round(p.outVol))
            onPressedChanged: if (pressed) frozenTo = to
            onThrottledMoved: v => { p.outVol = v; sh.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + (v / 100).toFixed(2), null) }
        }
    }

    SectionLabel { text: "Input" }
    ExpanderCard {
        icon: "audio-input-microphone-symbolic"
        title: "Choose a device for speaking or recording"
        description: (p.sources.find(s => s.name === p.defSource) || {}).description || ""
        Repeater {
            model: p.sources
            SettingCard {
                indent: true; clickable: true; chevron: false
                title: modelData.description
                description: modelData.name === p.defSource ? "Default input" : ""
                Txt { visible: modelData.name === p.defSource; text: "✓"; color: theme.accent; font.pixelSize: 16 }
                onClicked: sh.run("pactl set-default-source " + sh.q(modelData.name), () => p.load())
            }
        }
    }
    SettingCard {
        title: "Input volume"
        description: p.inMute ? "Muted" : ""
        MuteButton { name: "Mute microphone"; muted: p.inMute; mutedIcon: "microphone-sensitivity-muted-symbolic"; unmutedIcon: "microphone-sensitivity-high-symbolic"; onToggled: p.setMute(true, !p.inMute) }
        Txt { text: Math.round(is.value); secondary: true; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight }
        FSlider {
            id: is; implicitWidth: 260
            // reads `to` too, so it is re-applied after the range grows (otherwise a boosted
            // volume would be clamped to the old maximum)
            value: to > 0 ? p.inVol : 0
            // the range follows a boosted (>100 %) volume, but is frozen while dragging so it
            // never changes under the cursor
            property real frozenTo: 100
            to: pressed ? frozenTo : Math.max(100, Math.round(p.inVol))
            onPressedChanged: if (pressed) frozenTo = to
            onThrottledMoved: v => { p.inVol = v; sh.run("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ " + (v / 100).toFixed(2), null) }
        }
    }

    SectionLabel { text: "Advanced" }
    SettingCard { icon: "view-media-equalizer-symbolic"; title: "Volume mixer"; description: "App volume, mute and output device for each app"; clickable: true; onClicked: app.go("mixer") }

    SectionLabel { text: "Related settings" }
    SettingCard { icon: "audio-card-symbolic"; title: "All sound devices"; description: "Profiles, ports, per-app volume"; external: true; clickable: true; onClicked: sh.kcm("kcm_pulseaudio") }
    SettingCard { requires: "kde"; icon: "audio-speakers-symbolic"; title: "System sounds"; description: "Sound theme and event sounds"; external: true; clickable: true; onClicked: sh.kcm("kcm_soundtheme") }
    SettingCard { icon: "audio-card-symbolic"; title: "Audio information"; description: "PipeWire and sound card details"; external: true; clickable: true; onClicked: sh.launchFirst(["kinfocenter kcm_audio_information", "systemsettings kcm_audio_information"]) }
}
