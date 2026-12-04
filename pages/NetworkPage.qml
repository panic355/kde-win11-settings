import QtQuick
import QtQuick.Layouts
import "../components"
import "../components/nmcli.js" as Nmcli

Page {
    id: p
    property bool wifi: false
    property bool hasWifi: false
    property bool airplane: false
    property var active: []
    // the connection that carries the default route
    property var primary: null         // { dev, name, type, ip }

    function load() {
        sh.run("nmcli -t -f WIFI,WWAN g; nmcli -t -f TYPE d | grep -qx wifi && echo hasWifi", o => {
            const l = o.trim().split("\n")
            const f = l[0].split(":")
            wifi = f[0] === "enabled"
            airplane = f[0] !== "enabled" && f[1] !== "enabled"
            hasWifi = o.includes("hasWifi")
        })
        sh.run("nmcli -t -e yes -f NAME,TYPE,DEVICE c show --active", o => {
            active = o.split("\n").filter(l => l).map(l => { const f = Nmcli.splitTerse(l); return { name: f[0], type: f[1] || "", dev: f[2] || "" } })
                      .filter(a => !/^(loopback|bridge|tun)$/.test(a.type) && a.dev !== "lo")
        })
        sh.run("d=$(ip route show default | awk '{for(i=1;i<NF;i++) if($i==\"dev\"){print $(i+1); exit}}'); [ -n \"$d\" ] && echo \"$d\" && nmcli -g GENERAL.CONNECTION,GENERAL.TYPE,IP4.ADDRESS d show \"$d\"", (o, code) => {
            const l = o.split("\n")
            if (code !== 0 || !l[0]) { primary = null; return }
            primary = { dev: l[0], name: Nmcli.splitTerse(l[1] || "").join(":") || l[0], type: l[2] || "",
                        ip: (l[3] || "").split(" | ")[0].replace(/\/\d+$/, "") }
        })
    }
    Component.onCompleted: load()
    // the main connection's metered flag and DNS servers (NetworkManager)
    property var props: null           // { uuid, metered, dns, manualDns }
    property string propsError: ""
    readonly property var dnsChoices: [["Automatic (from your network)", ""], ["Cloudflare (1.1.1.1)", "1.1.1.1,1.0.0.1"],
                                       ["Google (8.8.8.8)", "8.8.8.8,8.8.4.4"], ["Quad9 (9.9.9.9)", "9.9.9.9,149.112.112.112"], ["Custom", "custom"]]
    onPrimaryChanged: loadProps()
    function loadProps() {
        if (!primary) { props = null; return }
        sh.run("u=$(nmcli -g GENERAL.CON-UUID d show " + sh.q(primary.dev) + ") && echo \"$u\" && nmcli -g connection.metered,ipv4.dns,ipv4.ignore-auto-dns c show uuid \"$u\"", (o, code) => {
            const l = o.split("\n")
            props = code === 0 && l[0] ? { uuid: l[0], metered: l[1] || "unknown", dns: (l[2] || "").replace(/\s/g, ""), manualDns: l[3] === "yes" } : null
        })
    }
    function modProps(args) {
        propsError = ""
        sh.run(sh.agent + "nmcli c mod uuid " + sh.q(props.uuid) + " " + args + " && nmcli d reapply " + sh.q(primary.dev), (o, code, err) => {
            if (code !== 0) { propsError = (err || o).trim() || "exit code " + code; props = null }   // combos snap back to what's real
            loadProps()
        })
    }
    function typeIcon(t) { return t.includes("wireless") || t === "wifi" ? "network-wireless-symbolic" : t.includes("vpn") || t.includes("wireguard") ? "network-vpn-symbolic" : "network-wired-symbolic" }

    HeroCard {
        icon: p.primary ? p.typeIcon(p.primary.type) : "network-offline-symbolic"
        title: p.primary ? p.primary.name : "Not connected"
        subtitle: p.primary ? (p.primary.type === "wifi" ? "Wi‑Fi" : p.primary.type === "ethernet" ? "Ethernet" : p.primary.type)
                              + " · Connected" + (p.primary.ip ? " · IPv4 " + p.primary.ip : "")
                            : "No active network connections"
        FButton { text: "Properties"; onClicked: sh.kcm("kcm_networkmanagement") }
    }

    InfoBar { visible: p.propsError !== ""; severity: "error"; title: "Couldn't change the connection"; message: p.propsError }
    ExpanderCard {
        visible: !!p.props
        icon: "network-connect-symbolic"; iconFallback: "network-wired-symbolic"; title: "Connection properties"
        description: p.primary ? p.primary.name + " · metered, DNS servers" : ""
        SettingCard {
            indent: true; title: "Metered connection"
            description: "Apps that respect it download less, and updates wait (for limited data plans)"
            Toggle {
                accessibleName: "Metered connection"
                checked: !!p.props && p.props.metered.indexOf("yes") === 0
                onToggled: c => p.modProps("connection.metered " + (c ? "yes" : "no"))
            }
        }
        SettingCard {
            id: dnsCard
            indent: true; title: "DNS servers"
            property bool wantCustom: false
            readonly property int cur: !p.props || !p.props.manualDns || !p.props.dns ? 0
                                     : (i => i > 0 ? i : 4)(p.dnsChoices.findIndex(d => d[1] === p.props.dns))
            description: p.props && p.props.manualDns && p.props.dns ? p.props.dns.replace(/,/g, ", ") : "Given by your router"
            FCombo {
                implicitWidth: 260
                model: p.dnsChoices.map(d => d[0])
                currentIndex: dnsCard.wantCustom ? 4 : dnsCard.cur
                onActivated: i => {
                    dnsCard.wantCustom = p.dnsChoices[i][1] === "custom"
                    if (dnsCard.wantCustom) return
                    p.modProps(p.dnsChoices[i][1] ? "ipv4.dns " + sh.q(p.dnsChoices[i][1]) + " ipv4.ignore-auto-dns yes" : "ipv4.dns '' ipv4.ignore-auto-dns no")
                }
            }
        }
        SettingCard {
            indent: true; title: "Custom DNS servers"; visible: dnsCard.cur === 4 || dnsCard.wantCustom
            description: "IPv4 addresses separated by commas"
            FTextField {
                id: dnsField
                Accessible.name: "Custom DNS servers"
                implicitWidth: 260; placeholderText: "e.g. 192.168.1.2, 1.1.1.1"
                text: p.props && p.props.manualDns ? p.props.dns.replace(/,/g, ", ") : ""
                onEditingFinished: {
                    const v = text.replace(/\s/g, "")
                    if (/^(\d{1,3}\.){3}\d{1,3}(,(\d{1,3}\.){3}\d{1,3})*$/.test(v) && v !== (p.props || {}).dns)
                        p.modProps("ipv4.dns " + sh.q(v) + " ipv4.ignore-auto-dns yes")
                }
            }
        }
    }
    SettingCard {
        visible: p.hasWifi
        icon: "network-wireless-symbolic"; title: "Wi‑Fi"; description: "Connect, manage known networks"
        clickable: true; onClicked: app.go("wifi")
        Toggle {
            accessibleName: "Wi‑Fi"
            checked: p.wifi
            onToggled: c => { p.wifi = c; sh.run("nmcli radio wifi " + (c ? "on" : "off"), () => p.load()) }
        }
    }
    Repeater {
        model: p.active.filter(a => !a.type.includes("wireless"))
        SettingCard { icon: p.typeIcon(modelData.type); title: modelData.type.includes("ethernet") ? "Ethernet" : modelData.name; description: modelData.name + " · " + modelData.dev; external: true; clickable: true; onClicked: sh.kcm("kcm_networkmanagement") }
    }
    SettingCard { icon: "network-vpn-symbolic"; title: "VPN"; description: "Add, connect, manage"; external: true; clickable: true; onClicked: sh.kcm("kcm_networkmanagement") }
    SettingCard {
        icon: "network-flightmode-on-symbolic"; title: "Airplane mode"; description: "Stop all wireless communication"
        Toggle {
            accessibleName: "Airplane mode"
            checked: p.airplane
            onToggled: c => { p.airplane = c; sh.run("nmcli radio all " + (c ? "off" : "on") + "; rfkill " + (c ? "block" : "unblock") + " bluetooth", () => p.load()) }
        }
    }
    SettingCard { icon: "internet-services-symbolic"; title: "Proxy"; description: "Proxy server for Wi‑Fi and Ethernet connections"; external: true; clickable: true; onClicked: sh.kcm("kcm_proxy") }

    SectionLabel { text: "Related settings" }
    SettingCard { requires: "kde";
        icon: "network-connect-symbolic"; title: "Advanced network settings"; description: "View all network adapters, network reset"
        external: true; clickable: true
        onClicked: sh.launchFirst(["kde-nm-connection-editor", "systemsettings kcm_networkmanagement"])
    }
    SettingCard { icon: "security-high-symbolic"; title: "Firewall"; description: "Allow or block incoming connections"; external: true; clickable: true; onClicked: sh.kcm("kcm_firewall") }
}
