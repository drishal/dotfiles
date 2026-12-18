pragma ComponentBehavior: Bound
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import qs.Services

Singleton {
    id: root

    // The overlay routes level changes to the matching visible bar first.
    property var bars: ({})
    property string eventIcon: ""
    property string eventText: ""
    property var pending: null
    readonly property bool micMuted: Audio.source?.audio?.muted ?? false
    readonly property string device: Bluetooth.defaultAdapter?.devices?.values.find(d => d.connected)?.name ?? ""
    readonly property string network: Net.ssid
    property string task: ""
    property int progress: 0

    function flash(icon, text) {
        if (expire.running && eventIcon !== icon) {
            pending = { icon, text };
            return;
        }
        eventIcon = icon;
        eventText = text;
        expire.restart();
    }
    Timer {
        id: expire
        interval: 2600
        onTriggered: {
            root.eventText = "";
            if (root.pending) {
                const next = root.pending;
                root.pending = null;
                root.flash(next.icon, next.text);
            }
        }
    }
    Timer { id: startup; running: true; interval: 3500 }
    onDeviceChanged: if (!startup.running && device) flash("󰂯", device)
    onNetworkChanged: if (!startup.running && network) flash("󰤨", network)
    onMicMutedChanged: if (!startup.running) flash(micMuted ? "󰍭" : "󰍬", micMuted ? "Mic muted" : "Mic on")

    PersistentProperties {
        id: timerState
        reloadableId: "island-focus"
        property real deadline: 0
        property int durationSec: 0
        property int pausedSec: 0
    }
    property real now: Date.now()
    readonly property bool running: timerState.deadline > 0
    readonly property int remaining: running ? Math.max(0, Math.ceil((timerState.deadline - now) / 1000)) : timerState.pausedSec
    readonly property real fraction: remaining / Math.max(1, timerState.durationSec)
    readonly property string countdown: Math.floor(remaining / 60) + ":" + String(remaining % 60).padStart(2, "0")

    function start(seconds) {
        now = Date.now();
        timerState.durationSec = seconds;
        timerState.pausedSec = 0;
        timerState.deadline = now + seconds * 1000;
    }
    function pauseResume() {
        now = Date.now();
        if (running) {
            timerState.pausedSec = remaining;
            timerState.deadline = 0;
        } else if (remaining) {
            timerState.deadline = now + remaining * 1000;
            timerState.pausedSec = 0;
        }
    }
    function cancel() {
        timerState.deadline = 0;
        timerState.pausedSec = 0;
    }
    Timer {
        interval: 1000
        running: root.running
        repeat: true
        onTriggered: {
            root.now = Date.now();
            if (root.remaining === 0) {
                root.cancel();
                root.flash("󰄬", "Timer complete");
                Quickshell.execDetached(["notify-send", "-a", "Focus timer", "Time’s up", "Your focus timer has finished."]);
            }
        }
    }
    IpcHandler {
        target: "island"
        function timer(minutes: int): void {
            if (minutes > 0 && minutes <= 180)
                root.start(minutes * 60);
        }
        function cancel(): void { root.cancel(); }
        function update(label: string, percent: int): void {
            root.task = label.slice(0, 100);
            root.progress = Math.max(0, Math.min(100, percent));
        }
        function finish(message: string): void {
            root.task = "";
            if (message)
                root.flash("󰄬", message);
        }
    }
}
