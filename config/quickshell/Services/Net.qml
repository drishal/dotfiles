pragma ComponentBehavior: Bound
pragma Singleton

// Network readout + wifi control via nmcli (mirrors ags lib/network.ts, which
// keyed off NetworkManager's primary connection). Shows the wired interface
// name when ethernet is primary, the SSID on wifi, else the radio state.
//
// Also backs the dashboard's expandable wifi panel (DMS-style): scan results,
// saved profiles, connect/disconnect/forget. Rescanning only runs while a panel
// holds a ref (addRef/removeRef), so idle cost stays one nmcli poll.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string icon: "󰤭"
    property string label: "…"
    property bool active: false

    property bool wifiEnabled: false
    property bool wifiPresent: false
    property string ssid: ""
    // [{ ssid, signal, secured, saved, active }] — active first, then strongest
    property var networks: []
    readonly property bool busy: conn.running
    property bool scanning: false
    property string busySsid: ""
    property string error: ""
    property string scanError: ""
    property string statusError: ""

    property int refs: 0
    property string iface: ""
    property bool wired: false
    property string address: ""
    property string gateway: ""
    property int speed: 0
    property var received: []
    property var sent: []
    property var previous: null
    readonly property bool monitoring: refs > 0 && iface !== ""
    readonly property bool canScan: refs > 0 && wifiPresent && wifiEnabled
    onCanScanChanged: {
        if (canScan)
            scan(true);
        else if (!wifiEnabled || !wifiPresent) {
            networks = [];
            scanError = "";
        }
    }
    onIfaceChanged: resetTraffic()
    onMonitoringChanged: resetTraffic()

    function resetTraffic() {
        previous = null;
        received = [];
        sent = [];
        address = "";
        gateway = "";
        speed = 0;
        if (monitoring) {
            counters.reload();
            readDetails();
        }
    }

    function readDetails() {
        if (!monitoring || details.running)
            return;
        details.device = iface;
        details.command = ["bash", "-c", 'nmcli -t -f IP4.ADDRESS,IP4.GATEWAY device show "$1"; cat "/sys/class/net/$1/speed" 2>/dev/null', "net", iface];
        details.running = true;
    }

    Process {
        id: details
        property string device
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.monitoring || root.iface !== details.device)
                    return;
                root.address = this.text.match(/^IP4\.ADDRESS\[1\]:([^/\n]+)/m)?.[1] ?? "";
                root.gateway = this.text.match(/^IP4\.GATEWAY:([^\n]+)/m)?.[1] ?? "";
                root.speed = Number(this.text.match(/^(\d+)$/m)?.[1]) || 0;
            }
        }
    }

    Timer {
        interval: 1000
        running: root.monitoring
        repeat: true
        onTriggered: counters.reload()
    }
    FileView {
        id: counters
        path: "/proc/net/dev"
        onLoaded: {
            if (!root.monitoring)
                return;
            const line = counters.text().split("\n").find(l => l.trim().startsWith(root.iface + ":"));
            if (!line)
                return;
            const fields = line.slice(line.lastIndexOf(":") + 1).trim().split(/\s+/);
            const now = { time: Date.now(), rx: Number(fields[0]), tx: Number(fields[8]) };
            const prev = root.previous;
            root.previous = now;
            if (!prev || now.time <= prev.time)
                return;
            const elapsed = (now.time - prev.time) / 1000;
            root.received = root.received.slice(-29).concat(Math.max(0, now.rx - prev.rx) / elapsed);
            root.sent = root.sent.slice(-29).concat(Math.max(0, now.tx - prev.tx) / elapsed);
        }
    }

    function addRef() {
        refs += 1;
        if (refs === 1)
            refresh();
    }

    function removeRef() {
        refs = Math.max(0, refs - 1);
    }

    function refresh() {
        proc.running = true;
    }

    // nmcli -t escapes ':' inside values as '\:' — split on the unescaped ones.
    function splitFields(line) {
        const out = [];
        let cur = "";
        for (let i = 0; i < line.length; i++) {
            const c = line[i];
            if (c === "\\" && i + 1 < line.length) {
                cur += line[++i];
            } else if (c === ":") {
                out.push(cur);
                cur = "";
            } else {
                cur += c;
            }
        }
        out.push(cur);
        return out;
    }

    function scan(rescan) {
        if (!canScan || list.running)
            return;
        scanning = true;
        list.command = ["bash", "-c", 'export LC_ALL=C.UTF-8; nmcli -t -f IN-USE,SIGNAL,SECURITY,SSID device wifi list --rescan "$1" || exit 1; echo "---"; nmcli -t -f TYPE,NAME connection show', "wifi", rescan ? "yes" : "no"];
        list.running = true;
    }

    function connect(ssid, password, saved = false) {
        error = "";
        busySsid = ssid;
        conn.command = saved ? ["nmcli", "connection", "up", "id", ssid]
            : ["nmcli", "device", "wifi", "connect", ssid].concat(password ? ["password", password] : []);
        conn.running = true;
    }

    function disconnect(ssid) {
        error = "";
        busySsid = ssid;
        conn.command = ["nmcli", "connection", "down", "id", ssid];
        conn.running = true;
    }

    function forget(ssid) {
        error = "";
        busySsid = ssid;
        conn.command = ["nmcli", "connection", "delete", "id", ssid];
        conn.running = true;
    }

    function toggleWifi() {
        error = "";
        conn.command = ["nmcli", "radio", "wifi", wifiEnabled ? "off" : "on"];
        conn.running = true;
    }

    function signalIcon(strength) {
        if (strength >= 75)
            return "󰤨";
        if (strength >= 50)
            return "󰤥";
        if (strength >= 25)
            return "󰤢";
        return "󰤟";
    }

    // Every tick spawns nmcli; poll briskly only while something is showing
    // the result. User-initiated changes call refresh() directly anyway.
    Timer {
        interval: root.refs > 0 ? 5000 : 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    // Rescan while a panel is open; nmcli caches results, so this is cheap.
    Timer {
        interval: 15000
        running: root.canScan
        repeat: true
        onTriggered: root.scan(true)
    }

    Process {
        id: proc
        command: ["bash", "-c", 'export LC_ALL=C.UTF-8; nmcli -t -f TYPE,STATE,CONNECTION,DEVICE device || exit 1; echo "---"; nmcli -t radio wifi']
        stderr: StdioCollector {
            onStreamFinished: root.statusError = this.text.trim().replace(/^Error:\s*/, "")
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.split(/^---$/m);
                if (parts.length !== 2 || !parts[1].trim())
                    return;
                const dev = (parts[0] || "").split("\n");
                const wifiEnabled = (parts[1] || "").trim() === "enabled";

                let eth = null, wifi = null, hasWifi = false;
                for (const line of dev) {
                    const f = root.splitFields(line);
                    if (f.length < 2)
                        continue;
                    if (f[0] === "wifi")
                        hasWifi = true;
                    if (f[1] !== "connected")
                        continue;
                    if (f[0] === "ethernet" && !eth)
                        eth = { conn: f[2], iface: f[3] };
                    else if (f[0] === "wifi" && !wifi)
                        wifi = { ssid: f[2], iface: f[3] };
                }

                root.wired = !!eth;
                root.iface = eth?.iface || wifi?.iface || "";
                root.readDetails();
                root.wifiEnabled = wifiEnabled;
                root.wifiPresent = hasWifi;
                root.ssid = wifi ? (wifi.ssid || "") : "";

                if (eth) {
                    root.icon = "󰈁"; // ethernet
                    root.label = eth.iface || "Wired";
                    root.active = true;
                } else if (wifi) {
                    root.icon = "󰤨";
                    root.label = wifi.ssid || "Wi-Fi";
                    root.active = true;
                } else {
                    root.icon = wifiEnabled ? "󰤭" : "󰖪";
                    root.label = !hasWifi || wifiEnabled ? "Disconnected" : "Off";
                    root.active = false;
                }
            }
        }
    }

    Process {
        id: list
        stderr: StdioCollector {
            onStreamFinished: root.scanError = root.canScan ? this.text.trim().replace(/^Error:\s*/, "") : ""
        }
        stdout: StdioCollector {
            onStreamFinished: {
                root.scanning = false;
                const parts = this.text.split(/^---$/m);
                if (parts.length !== 2 || !root.canScan)
                    return;

                const saved = Object.create(null);
                for (const line of (parts[1] || "").split("\n")) {
                    const f = root.splitFields(line);
                    if (f[0] === "802-11-wireless" && f[1])
                        saved[f[1]] = true;
                }

                const seen = Object.create(null);
                const out = [];
                for (const line of (parts[0] || "").split("\n")) {
                    const f = root.splitFields(line);
                    if (f.length < 4)
                        continue;
                    const ssid = f.slice(3).join(":");
                    if (!ssid || seen[ssid])
                        continue;
                    seen[ssid] = true;
                    const sec = (f[2] || "").trim();
                    out.push({
                        ssid: ssid,
                        signal: parseInt(f[1]) || 0,
                        secured: sec !== "" && sec !== "--",
                        saved: !!saved[ssid],
                        active: f[0] === "*"
                    });
                }
                out.sort((a, b) => (b.active - a.active) || (b.signal - a.signal));

                root.networks = out;
            }
        }
    }

    Process {
        id: conn
        stderr: StdioCollector {
            onStreamFinished: {
                const e = this.text.trim();
                root.error = e ? e.replace(/^Error:\s*/, "") : "";
            }
        }
        onExited: {
            conn.command = [];
            root.busySsid = "";
            root.refresh();
            root.scan();
        }
    }
}
