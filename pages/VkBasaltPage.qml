import QtQuick
import QtQuick.Layouts
import "../components"

// vkBasalt — Vulkan post-processing layer, config ~/.config/vkBasalt/vkBasalt.conf
Page {
    id: p
    property bool installed: true
    ConfFile { id: conf; path: "~/.config/vkBasalt/vkBasalt.conf"; sep: " = " }
    Component.onCompleted: {
        sh.run("ls /usr/share/vulkan/implicit_layer.d/vkBasalt* >/dev/null 2>&1", (o, code) => installed = code === 0)
    }
    function val(key, def) { conf.lines; const v = conf.get(key); return v === undefined || v === "" ? def : v }
    // vkBasalt uses CAS only when there is no `effects` key at all; an empty value means none
    readonly property var effects: { conf.lines; const v = conf.get("effects"); return (v === undefined ? "cas" : v).split(":").map(x => x.trim()).filter(x => x) }
    // vkBasalt needs at least one effect, so the last one can't be switched off here
    // (turn vkBasalt itself off above instead)
    function isLast(name) { return effects.length === 1 && effects[0] === name }
    function setEffect(name, on) {
        let e = effects.filter(x => x !== name)
        if (on) e.push(name)
        if (!e.length) return
        conf.set("effects", e.join(":"))
    }

    NotInstalledCard { visible: !p.installed; tool: "vkBasalt"; pkg: "vkbasalt lib32-vkbasalt" }

    SectionLabel { text: "Enable"; Layout.topMargin: p.installed ? 0 : 22 }
    EnvToggleCard { title: "Use vkBasalt in all Vulkan games"; varName: "ENABLE_VKBASALT"; fileName: "vkbasalt" }
    SettingCard {
        icon: "utilities-terminal-symbolic"; title: "Per game"; description: "Launch option:  ENABLE_VKBASALT=1 %command%"
        FButton { text: "Launch options builder"; onClicked: app.go("launchopts") }
    }
    SettingCard {
        icon: "media-playback-start-symbolic"; title: "Active when the game starts"; description: "Otherwise press the toggle key to turn effects on"
        Toggle { accessibleName: "Active when the game starts"; checked: p.val("enableOnLaunch", "True") !== "False"; onToggled: c => conf.set("enableOnLaunch", c ? null : "False") }
    }
    SettingCard {
        icon: "input-keyboard-symbolic"; title: "Toggle key"; description: "X11 key name, default Home"
        FTextField { implicitWidth: 160; text: p.val("toggleKey", "Home"); onEditingFinished: conf.set("toggleKey", text === "Home" || !text ? null : text) }
    }

    SectionLabel { text: "Effects" }
    SettingCard {
        icon: "color-picker-symbolic"; title: "Contrast Adaptive Sharpening (CAS)"; description: p.isLast("cas") ? "AMD FidelityFX sharpening, cheap and effective · at least one effect stays on; turn vkBasalt off above to disable it" : "AMD FidelityFX sharpening, cheap and effective"
        Toggle { accessibleName: "CAS"; enabled: !p.isLast("cas"); checked: p.effects.includes("cas"); onToggled: c => p.setEffect("cas", c) }
    }
    SettingCard {
        visible: p.effects.includes("cas")
        icon: "draw-brush-symbolic"; title: "CAS sharpness"
        Txt { text: cs.value.toFixed(2); secondary: true; Layout.preferredWidth: 36; horizontalAlignment: Text.AlignRight }
        FSlider { id: cs; from: 0; to: 1; stepSize: 0.05; value: +p.val("casSharpness", "0.4"); onMoved: conf.set("casSharpness", value.toFixed(2)) }
    }
    SettingCard {
        icon: "color-picker-symbolic"; title: "Denoised Luma Sharpening (DLS)"; description: p.isLast("dls") ? "Sharpening that avoids boosting noise · at least one effect stays on; turn vkBasalt off above to disable it" : "Sharpening that avoids boosting noise"
        Toggle { accessibleName: "DLS"; enabled: !p.isLast("dls"); checked: p.effects.includes("dls"); onToggled: c => p.setEffect("dls", c) }
    }
    SettingCard {
        visible: p.effects.includes("dls")
        icon: "draw-brush-symbolic"; title: "DLS sharpness"
        Txt { text: ds.value.toFixed(2); secondary: true; Layout.preferredWidth: 36; horizontalAlignment: Text.AlignRight }
        FSlider { id: ds; from: 0; to: 1; stepSize: 0.05; value: +p.val("dlsSharpness", "0.5"); onMoved: conf.set("dlsSharpness", value.toFixed(2)) }
    }
    SettingCard {
        icon: "image-resize-symbolic"; title: "SMAA anti-aliasing"; description: p.isLast("smaa") ? "Higher quality, more expensive · at least one effect stays on; turn vkBasalt off above to disable it" : "Higher quality, more expensive"
        Toggle { accessibleName: "SMAA"; enabled: !p.isLast("smaa"); checked: p.effects.includes("smaa"); onToggled: c => p.setEffect("smaa", c) }
    }
    SettingCard {
        icon: "image-resize-symbolic"; title: "FXAA anti-aliasing"; description: p.isLast("fxaa") ? "Very cheap, slightly blurry · at least one effect stays on; turn vkBasalt off above to disable it" : "Very cheap, slightly blurry"
        Toggle { accessibleName: "FXAA"; enabled: !p.isLast("fxaa"); checked: p.effects.includes("fxaa"); onToggled: c => p.setEffect("fxaa", c) }
    }
    SettingCard {
        icon: "document-open-symbolic"; title: "Config file"; description: conf.exists ? "~/.config/vkBasalt/vkBasalt.conf" : "Not created yet"
        FButton { text: "Open"; enabled: conf.exists; onClicked: conf.open() }
        FButton { text: "Reset"; enabled: conf.exists; onClicked: conf.reset() }
    }
}
