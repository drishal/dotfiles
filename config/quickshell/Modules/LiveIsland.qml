pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Mpris
import qs.Common
import qs.Services

Item {
    id: root
    required property string screenName
    required property real room
    required property bool active
    signal open(string panel)

    readonly property var player: Players.active
    readonly property bool playing: player?.playbackState === MprisPlaybackState.Playing
    readonly property bool media: playing || (!!player && Popups.isOpen("activities", screenName))
    readonly property bool live: active && !LockState.locked
    readonly property int timerWidth: Activities.remaining > 0 ? 84 : 0
    readonly property bool timed: timerWidth > 0 && room >= clockW + timerWidth
    readonly property real extra: timed ? timerWidth : 0
    readonly property bool capable: live && room >= 255 + extra
    property string level: ""
    readonly property bool volume: level === "volume"
    readonly property bool muted: volume && Audio.muted
    readonly property real amount: volume ? Audio.volume : Brightness.value
    readonly property string mode: {
        if (capable) {
            if (level) return level;
            if (Activities.eventText) return "event";
            if (Activities.task) return "task";
            if (media) return "media";
        }
        return timed || room < clockW + date.implicitWidth + 16 ? "compact" : "date";
    }
    readonly property bool meter: mode === "volume" || mode === "brightness"
    readonly property bool expanded: mode !== "date" && mode !== "compact"
    readonly property bool showMedia: mode === "media"
    readonly property bool hasDot: Notif.count > 0 || Notif.dnd
    readonly property color tone: meter ? (muted ? Theme.base08 : volume ? Theme.base0C : Theme.base0A)
        : showMedia ? artworkTint : mode === "task" ? Theme.base0E : Theme.accent
    readonly property color artworkTint: {
        const colors = quant.colors;
        if (quant.source == "" || !colors) return Theme.base0C;
        for (const c of colors)
            if (c.hslSaturation > 0.22)
                return Qt.hsla(c.hslHue, 0.72, 0.76, 1);
        return Theme.base0C;
    }
    readonly property bool listening: live && showMedia && playing
    readonly property int clockW: time.implicitWidth + (hasDot ? 15 : 0) + (Activities.micMuted ? 21 : 0) + 22
    readonly property int endPad: showMedia ? 43 : mode === "task" ? 46 : 7
    readonly property real target: {
        let leading = 0;
        if (meter)
            leading = 166;
        else if (expanded)
            leading = Math.min(238, title.textWidth + 31 + endPad);
        else if (mode === "date")
            leading = date.implicitWidth + 16;
        return Math.min(Math.max(0, room - extra), clockW + leading);
    }
    height: 26
    width: Math.min(room, Math.round(main.width + Math.max(0, spring.w)))
    visible: room >= 54

    function pulse(kind) {
        level = kind;
        dismiss.restart();
    }
    Timer { id: dismiss; interval: 1800; onTriggered: root.level = "" }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    Spring {
        id: spring
        stiffnessX: 545
        dampingX: 34
        targetX1: root.target
        targetW: root.extra
        instant: !root.live
    }
    Component.onCompleted: {
        Activities.bars[screenName] = root;
        spring.settle();
    }
    Component.onDestruction: {
        if (Activities.bars[screenName] === root)
            delete Activities.bars[screenName];
        if (listening) {
            Players.removeArtRef();
            Cava.removeRef();
        }
    }
    onListeningChanged: {
        if (listening) {
            Players.addArtRef();
            Cava.addRef();
        } else {
            Players.removeArtRef();
            Cava.removeRef();
        }
    }
    ColorQuantizer {
        id: quant
        source: root.listening ? Players.activeArtLocal : ""
        depth: 2
        rescaleSize: 40
    }

    // Stretch a short neck between the two lobes until they separate.
    Shape {
        id: bridge
        visible: split > 0 && split < 1
        readonly property real split: Math.max(0, Math.min(1, (spring.w - 55) / 28))
        readonly property real pinch: 13 * split * split
        x: main.width - 14
        width: 34
        height: 26
        opacity: Math.min(1, split * 5, (1 - split) * 5)
        ShapePath {
            fillColor: Qt.tint(Theme.island, Qt.alpha(Theme.base0A, 0.17))
            strokeWidth: -1
            startX: 0; startY: 1
            PathCubic { control1X: 12; control1Y: bridge.pinch; control2X: 22; control2Y: bridge.pinch; x: 34; y: 1 }
            PathLine { x: 34; y: 25 }
            PathCubic { control1X: 22; control1Y: 26 - bridge.pinch; control2X: 12; control2Y: 26 - bridge.pinch; x: 0; y: 25 }
            PathLine { x: 0; y: 1 }
        }
    }

    // The countdown emerges from behind the clock, then separates into a second pill.
    StyledRect {
        id: satellite
        width: 78
        height: root.height
        x: root.width - width
        radius: height / 2
        visible: spring.w > 1
        scale: Math.min(1, spring.w / 76)
        transformOrigin: Item.Right
        color: Qt.tint(Theme.island, Qt.alpha(Theme.base0A, 0.15))
        opacity: Math.max(0, Math.min(1, (spring.w - 34) / 42))
        Shape {
            x: 8
            y: 5
            width: 16
            height: 16
            ShapePath {
                strokeWidth: 2
                strokeColor: Qt.alpha(Theme.base0A, 0.22)
                fillColor: "transparent"
                PathAngleArc { centerX: 8; centerY: 8; radiusX: 6; radiusY: 6; startAngle: -90; sweepAngle: 360 }
            }
            ShapePath {
                strokeWidth: 2
                strokeColor: Theme.base0A
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: 8; centerY: 8; radiusX: 6; radiusY: 6; startAngle: -90; sweepAngle: 360 * Activities.fraction }
            }
        }
        StyledIcon {
            x: 11
            anchors.verticalCenter: parent.verticalCenter
            text: "󰏤"
            visible: !Activities.running
            font.pixelSize: 9
            color: Theme.base0A
        }
        RollingText {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: 9
            text: Activities.countdown
            color: Theme.base0A
            pixelSize: 12
            weight: Font.Bold
        }
        StateLayer { onClicked: root.open("activities") }
    }

    StyledRect {
        id: main
        width: Math.min(root.room, Math.max(root.clockW, Math.round(spring.x1)))
        height: root.height
        radius: height / 2
        color: Qt.tint(Theme.island, Qt.alpha(root.tone, root.expanded ? 0.155 : 0.095))
        border.width: 1
        border.color: Qt.alpha(root.tone, root.expanded ? 0.34 : 0.15)

        ClippingRectangle {
            anchors.fill: parent
            radius: main.radius
            color: "transparent"
            Item {
                id: content
                width: Math.max(0, main.width - root.clockW)
                height: main.height
                clip: true
                property real enter: 1
                opacity: enter
                transform: Translate { y: 14 * (1 - content.enter) }
                Anim { id: lift; target: content; property: "enter"; from: 0; to: 1; type: Anim.Emphasized }
                Connections {
                    target: Players.active
                    ignoreUnknownSignals: true
                    function onTrackTitleChanged() {
                        if (root.showMedia)
                            lift.restart();
                    }
                }
                Connections {
                    target: root
                    function onModeChanged() { lift.restart(); }
                }

                StyledText {
                    id: date
                    x: 11
                    anchors.verticalCenter: parent.verticalCenter
                    text: Qt.formatDateTime(clock.date, "MMM d")
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Theme.accent
                    visible: root.mode === "date"
                }

                ClippingRectangle {
                    x: 4
                    y: 3
                    width: 20
                    height: 20
                    radius: 10
                    visible: root.showMedia
                    color: Qt.alpha(root.tone, 0.2)
                    Image {
                        id: art
                        anchors.fill: parent
                        source: root.showMedia ? Players.artUrl(root.player) : ""
                        sourceSize: Qt.size(44, 44)
                        fillMode: Image.PreserveAspectCrop
                    }
                    StyledIcon {
                        anchors.centerIn: parent
                        text: "󰎆"
                        color: root.tone
                        visible: art.status !== Image.Ready
                        font.pixelSize: 12
                    }
                }

                StyledIcon {
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.expanded && !root.showMedia
                    color: root.tone
                    font.pixelSize: 15
                    text: root.meter ? (root.volume ? (root.muted ? "󰖁" : "󰕾") : "󰃠") : root.mode === "task" ? "󰘦" : Activities.eventIcon
                }

                ScrollingText {
                    id: title
                    x: 31
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, content.width - 31 - root.endPad)
                    active: root.live && spring.settled
                    visible: root.expanded && !root.meter
                    text: root.showMedia ? root.player?.trackTitle || root.player?.identity || "Playing"
                        : root.mode === "task" ? Activities.task : Activities.eventText
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                StyledText {
                    anchors.right: parent.right
                    anchors.rightMargin: 7
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.mode === "task"
                    text: Activities.progress + "%"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: root.tone
                }
                Row {
                    visible: root.showMedia
                    anchors.right: parent.right
                    anchors.rightMargin: 9
                    height: parent.height
                    spacing: 2
                    Repeater {
                        model: 6
                        Rectangle {
                            required property int index
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: root.listening ? 4 + 14 * (Cava.values[index * 4 + 1] ?? 0) / 100 : 4
                            radius: 1.5
                            color: root.tone
                        }
                    }
                }
                StyledRect {
                    x: 32
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.meter
                    width: Math.max(0, parent.width - 80)
                    height: 6
                    radius: 3
                    color: Qt.alpha(root.tone, 0.22)
                    StyledRect {
                        width: parent.width * (root.muted ? 0 : Math.min(1, root.amount))
                        height: parent.height
                        radius: 3
                        color: root.tone
                        Behavior on width { Anim { type: Anim.FastEffects } }
                    }
                }
                StyledText {
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.meter
                    text: root.muted ? "Mute" : Math.round(root.amount * 100) + "%"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: root.tone
                }
                StyledRect {
                    visible: root.mode === "task"
                    x: 10
                    y: 23
                    height: 2
                    width: Math.max(0, parent.width - 16) * Activities.progress / 100
                    radius: 1
                    color: root.tone
                    Behavior on width { Anim { type: Anim.DefaultEffects } }
                }
            }

            StyledRect {
                x: content.width + 2
                anchors.verticalCenter: parent.verticalCenter
                width: 1
                height: 12
                color: Qt.alpha(root.tone, 0.42)
                visible: content.width > 12
            }
            Row {
                x: content.width + 11
                anchors.verticalCenter: parent.verticalCenter
                spacing: 7
                RollingText {
                    id: time
                    anchors.verticalCenter: parent.verticalCenter
                    text: Qt.formatDateTime(clock.date, "HH:mm")
                    weight: Font.Bold
                }
                StyledIcon {
                    visible: Activities.micMuted
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    text: "󰍭"
                    font.pixelSize: 13
                    color: Theme.base08
                }
                PolarShape {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.hasDot
                    width: 8
                    height: 8
                    lobes: 6
                    fillColor: Notif.dnd ? Theme.inkDim : Theme.base0A
                    scale: Notif.popups.length ? 1.45 : 1
                    rotation: Notif.popups.length ? 90 : 0
                    Behavior on scale { Anim { type: Anim.SlowSpatial } }
                    Behavior on rotation { Anim { type: Anim.SlowSpatial } }
                }
            }
        }
        StateLayer {
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: mouse => {
                if (mouse.button === Qt.MiddleButton) {
                    if (root.player?.canTogglePlaying) root.player.togglePlaying();
                    return;
                }
                const activity = mouse.button === Qt.RightButton || (mouse.x < content.width && (root.showMedia || root.mode === "task"));
                root.open(activity ? "activities" : "notes");
            }
        }
    }
}
