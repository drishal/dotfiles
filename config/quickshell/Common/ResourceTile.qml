pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

Rectangle {
    id: tile
    required property string metric
    required property bool live
    readonly property bool download: metric === "Download"
    readonly property bool traffic: download || metric === "Upload"
    readonly property real rate: samples[inspecting ? sample : samples.length - 1] ?? 0
    readonly property int unit: rate < 1024 ? 0 : rate < 1048576 ? 1 : rate < 1073741824 ? 2 : 3
    readonly property bool cpu: metric === "CPU"
    readonly property bool load: metric === "Load"
    readonly property bool ram: metric === "Memory"
    readonly property real used: ram ? Sys.memUsedGb : Sys.swapUsedGb
    readonly property real total: traffic ? 0 : ram ? Sys.memTotalGb : Sys.swapTotalGb
    readonly property color tint: download ? Theme.base0C : cpu ? Theme.base0C : load ? Theme.accent : ram ? Theme.base09 : Theme.base0E
    readonly property var samples: !live ? [] : traffic ? (download ? Net.received : Net.sent) : cpu ? Sys.cpuHistory : load ? Sys.loadHistory : []
    readonly property bool inspecting: hover.containsMouse && samples.length > 1
    readonly property int sample: Math.round(Math.max(0, Math.min(1, (hover.mouseX - 16) / Math.max(1, width - 32))) * (samples.length - 1))
    readonly property real ceiling: traffic ? Math.max(1024, ...samples) : cpu ? 100 : Math.max(1, Sys.cores.length, ...samples)
    implicitHeight: 100
    radius: 16
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.tint(Theme.card, Qt.alpha(tile.tint, 0.13)) }
        GradientStop { position: 1; color: Qt.tint(Theme.card, Qt.alpha(tile.tint, 0.035)) }
    }

    Row {
        x: 13
        y: 10
        spacing: 7
        StyledIcon {
            text: tile.traffic ? (tile.download ? "󰁅" : "󰁝") : tile.cpu ? "" : tile.load ? "󰄪" : tile.ram ? "" : "󰓡"
            color: tile.tint
            font.pixelSize: 14
        }
        StyledText {
            text: tile.metric
            font.weight: Font.DemiBold
            color: tile.tint
            font.pixelSize: 12
        }
    }

    StyledText {
        anchors.right: parent.right
        anchors.rightMargin: 12
        y: 11
        visible: tile.inspecting || (!tile.cpu && !tile.load && tile.total > 0)
        text: tile.inspecting ? (tile.samples.length - 1 - tile.sample) * (tile.traffic ? 1 : 3) + "s ago" : (tile.ram ? Sys.memPercent : Sys.swapPercent) + "%"
        color: tile.tint
        font.pixelSize: 11
        font.weight: Font.DemiBold
    }

    Row {
        x: 12
        y: 29
        spacing: 5
        StyledText {
            id: number
            text: {
                if (tile.traffic)
                    return tile.samples.length ? (tile.rate / Math.pow(1024, tile.unit)).toFixed(tile.unit ? 1 : 0) : "–";
                if (tile.cpu)
                    return (tile.inspecting ? tile.samples[tile.sample] : Sys.cpu) + "%";
                if (tile.load)
                    return (tile.inspecting ? tile.samples[tile.sample] : Sys.loadAvg[0]).toFixed(2);
                return tile.total ? tile.used.toFixed(1) : "Off";
            }
            color: (tile.cpu && Sys.cpu >= 85) || (tile.ram && Sys.memPercent >= 90) ? Theme.base08 : Theme.ink
            font.weight: Font.Bold
            font.pixelSize: tile.traffic ? 21 : 24
        }
        StyledText {
            anchors.baseline: number.baseline
            text: tile.traffic ? ["B/s", "KiB/s", "MiB/s", "GiB/s"][tile.unit] : tile.cpu ? Sys.cores.length + " threads" : tile.load ? "1 min" : tile.total ? "/ " + tile.total.toFixed(0) + " GiB" : ""
            font.pixelSize: 11
            color: Theme.inkDim
        }
    }

    Item {
        visible: !tile.cpu && !tile.load && tile.total > 0
        x: 13
        y: 69
        width: tile.width - 26
        height: 16
        Row {
            id: segments
            width: parent.width
            spacing: 2
            Repeater {
                model: 30
                delegate: StyledRect {
                    required property int index
                    width: (segments.width - 58) / 30
                    height: 15
                    radius: 2
                    color: tile.used / tile.total * 30 > index + 0.5 ? tile.tint : Qt.alpha(tile.tint, 0.16)
                }
            }
        }
    }

    Canvas {
        id: graph
        visible: tile.cpu || tile.load || tile.traffic
        x: 12
        y: 61
        width: tile.width - 24
        height: 32
        property color ink: tile.tint
        onInkChanged: if (tile.live) requestPaint()
        Connections {
            target: tile
            function onSamplesChanged() {
                if (tile.live && graph.visible)
                    graph.requestPaint();
            }
        }
        onPaint: {
            const c = getContext("2d");
            c.reset();
            const samples = tile.samples;
            if (!samples.length)
                return;
            const dx = (width - 8) / Math.max(1, samples.length - 1);
            const start = width - 4 - (samples.length - 1) * dx;
            const y = v => height - 5 - (height - 9) * v / tile.ceiling;
            c.beginPath();
            c.moveTo(start, y(samples[0]));
            for (let i = 1; i < samples.length; i++) {
                const mid = start + (i - 0.5) * dx;
                c.bezierCurveTo(mid, y(samples[i - 1]), mid, y(samples[i]), start + i * dx, y(samples[i]));
            }
            c.strokeStyle = ink;
            c.lineWidth = 1.8;
            c.stroke();
            c.lineTo(width - 4, height);
            c.lineTo(start, height);
            const wash = c.createLinearGradient(0, 0, 0, height);
            wash.addColorStop(0, Qt.alpha(ink, 0.34));
            wash.addColorStop(1, Qt.alpha(ink, 0));
            c.fillStyle = wash;
            c.fill();
            c.beginPath();
            c.arc(width - 4, y(samples[samples.length - 1]), 3, 0, 2 * Math.PI);
            c.fillStyle = ink;
            c.fill();
        }
    }

    Rectangle {
        visible: tile.inspecting
        x: 16 + tile.sample * (tile.width - 32) / Math.max(1, tile.samples.length - 1)
        y: graph.y
        width: 1
        height: graph.height
        color: Qt.alpha(tile.tint, 0.5)
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: graph.height - 9 - (graph.height - 9) * (tile.samples[tile.sample] ?? 0) / tile.ceiling
            width: 8
            height: 8
            radius: 4
            color: tile.tint
            border.color: Theme.card
        }
    }
    MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }
}
