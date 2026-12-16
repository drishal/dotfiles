pragma ComponentBehavior: Bound
pragma Singleton

// Brightness for the built-in panel (brightnessctl) and every external monitor
// that reports brightness (VCP 0x10) over DDC/CI (ddcutil). `all` holds one
// target per screen; `set()` drives them together, `setOne()` one at a time.
//
// DDC writes are slow (~0.2-0.4s each) and a slider moves per pixel, so each
// monitor has at most one `setvcp` in flight and only the latest value is sent
// after it: a drag used to queue dozens of writes and kept the panels
// flickering for minutes. Writes go straight to the I2C bus found at startup,
// so they skip ddcutil's display detection, and skip the read-back verify.
//
// ddcutil needs /dev/i2c-* access — `hardware.i2c.enable` (hosts/common/gui.nix)
// loads i2c-dev and installs the udev rules. Detection runs once at startup;
// DDC probing is slow, so it is never repeated in-session.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var all: [] // BrightnessTarget objects; rebuild() reassigns it
    readonly property bool available: all.length > 0
    readonly property var primary: all.length > 0 ? all[0] : null

    // Mean of the screens that have reported, for the shared slider and OSD.
    readonly property real value: {
        let sum = 0, n = 0;
        for (const t of root.all)
            if (t.known) {
                sum += t.value;
                n++;
            }
        return n > 0 ? sum / n : 0;
    }
    readonly property bool known: {
        for (const t of root.all)
            if (t.known)
                return true;
        return false;
    }

    // Bumped by user-initiated changes only (never the startup probe), so the
    // OSD can follow it the way it follows Audio.changePulse.
    property int changePulse: 0

    function set(v) {
        if (!root.available)
            return;
        for (const t of root.all)
            t.set(v);
        root.changePulse++;
    }
    // One screen, from the dashboard's per-monitor list; the OSD shows the
    // mean, so it stays out of this.
    function setOne(target, v) {
        if (target)
            target.set(v);
    }
    // Relative to the last reading, so it refuses until there is one — a
    // failed read once left value at 0 and a step dimmed the panel to 0%.
    function step(delta) {
        if (root.known)
            root.set(Math.max(0, Math.min(1, root.value + delta)));
    }

    // Number("") is 0, not NaN, so an empty read must not count as a reading.
    function parsePercent(text) {
        const t = text.trim();
        return /^\d+$/.test(t) ? Number(t) / 100 : -1;
    }

    Component.onCompleted: {
        probe.running = true;
        ddcProbe.running = true;
    }

    component BrightnessTarget: QtObject {
        id: target

        property string kind: "backlight" // "backlight" | "ddc"
        property string name: "" // ddc: monitor model; backlight: device
        property string connector: "" // ddc: DRM connector, e.g. DP-1
        property int bus: -1 // ddc: /dev/i2c-<bus>
        property real value: 0 // 0..1
        // False until a real reading arrives; relative steps wait for it.
        property bool known: false

        // Last percentage handed to ddcutil, and the one the user wants now.
        property int sent: -1
        property int want: -1

        function set(v) {
            const pct = Math.max(0, Math.min(100, Math.round(v * 100)));
            target.value = pct / 100;
            target.known = true;
            if (kind === "backlight") {
                Quickshell.execDetached(["brightnessctl", "s", pct + "%"]);
                return;
            }
            target.want = pct;
            target.flush();
        }
        function flush() {
            if (writer.running || want < 0 || want === sent)
                return;
            sent = want;
            writer.command = ["ddcutil", "--bus", "" + bus, "setvcp", "10", "" + sent, "--noverify", "--sleep-multiplier=0.1"];
            writer.running = true;
        }

        property Process writer: Process {
            onExited: target.flush()
        }
    }

    // ── backlight (built-in panel) ─────────────────────────────────────────
    property BrightnessTarget backlight: null

    Process {
        id: probe
        command: ["bash", "-c", "ls /sys/class/backlight 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text.trim() === "")
                    return;
                const t = targetComp.createObject(root, {
                        kind: "backlight",
                        name: this.text.trim()
                    });
                root.backlight = t;
                root.rebuild();
                readProc.running = true;
            }
        }
    }

    Process {
        id: readProc
        command: ["bash", "-c", "brightnessctl -m i | cut -d, -f4 | tr -d '%'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = root.parsePercent(this.text);
                if (v >= 0 && root.backlight) {
                    root.backlight.value = v;
                    root.backlight.known = true;
                }
            }
        }
    }

    // ── ddcutil (external monitors) ────────────────────────────────────────
    // Detected monitors still to be read; a monitor joins `ddcs` only once it
    // has answered a brightness read, so one without VCP 0x10 never shows.
    property var ddcPending: []
    property var ddcs: []

    function parseDetect(text) {
        const found = [];
        for (const block of text.split(/\n\s*\n/)) {
            const bus = block.match(/I2C bus:\s*\/dev\/i2c-(\d+)/);
            if (!block.match(/^Display \d+/m) || !bus)
                continue;
            const conn = block.match(/DRM connector:\s*card\d+-(\S+)/);
            const mon = block.match(/Monitor:\s*([^\n]*)/);
            const parts = mon ? mon[1].split(":") : [];
            found.push({
                bus: Number(bus[1]),
                connector: conn ? conn[1] : "",
                name: parts.length > 1 && parts[1].trim() !== "" ? parts[1].trim() : (conn ? conn[1] : "Monitor")
            });
        }
        return found;
    }

    // Reads go one bus at a time: two ddcutil runs at once contend for the lock.
    function readNext() {
        if (root.ddcPending.length === 0)
            return;
        ddcRead.mon = root.ddcPending[0];
        ddcRead.command = ["ddcutil", "--bus", "" + ddcRead.mon.bus, "getvcp", "10", "--brief", "--sleep-multiplier=0.1"];
        ddcRead.running = true;
    }

    Process {
        id: ddcProbe
        command: ["ddcutil", "detect", "--terse", "--sleep-multiplier=0.1"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.ddcPending = root.parseDetect(this.text);
                root.readNext();
            }
        }
    }

    // `--brief` prints "VCP 10 C <current> <max>".
    Process {
        id: ddcRead

        property var mon: null
        property int tries: 0

        stdout: StdioCollector {
            onStreamFinished: {
                const m = this.text.match(/VCP 10 C (\d+) (\d+)/);
                const mon = ddcRead.mon;
                if (m && mon) {
                    const t = targetComp.createObject(root, {
                            kind: "ddc",
                            name: mon.name,
                            connector: mon.connector,
                            bus: mon.bus,
                            value: Number(m[1]) / Math.max(1, Number(m[2])),
                            known: true
                        });
                    root.ddcs = root.ddcs.concat([t]);
                    root.rebuild();
                } else if (ddcRead.tries < 3) {
                    // ddcutil fails while another instance holds the bus lock.
                    ddcRead.tries++;
                    ddcRetry.start();
                    return;
                }
                ddcRead.tries = 0;
                root.ddcPending = root.ddcPending.slice(1);
                root.readNext();
            }
        }
    }

    Timer {
        id: ddcRetry

        interval: 2000
        onTriggered: root.readNext()
    }

    function rebuild() {
        const list = [];
        if (root.backlight)
            list.push(root.backlight);
        root.all = list.concat(root.ddcs);
    }

    Component {
        id: targetComp
        BrightnessTarget {}
    }
}
