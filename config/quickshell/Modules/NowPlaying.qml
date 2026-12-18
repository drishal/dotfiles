pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Mpris
import qs.Common
import qs.Services

// Dashboard now-playing card: art + title, inline seek bar, transport row.
// Tinted from the cover art; Players caches remote art because ColorQuantizer only reads local files.
ClippingRectangle {
    id: root

    property var player: null
    property bool live: false

    signal raised

    readonly property bool playing: player !== null && player.playbackState === MprisPlaybackState.Playing
    readonly property bool known: player !== null && player.positionSupported && player.length > 0
    readonly property string art: Players.artUrl(player)

    // Most vivid mid-tone of the cover, lifted so it reads on a dark card.
    readonly property color tint: {
        const cs = quant.colors;
        if (!root.art || quant.source == "" || !cs || cs.length === 0)
            return Theme.accent;
        let best = null;
        let score = -1;
        for (const c of cs) {
            const s = c.hslSaturation * Math.max(0, 1 - 1.6 * Math.abs(c.hslLightness - 0.5));
            if (s > score) {
                score = s;
                best = c;
            }
        }
        if (!best || best.hslSaturation < 0.15)
            return Theme.accent;
        return Qt.hsla(best.hslHue, Math.min(0.72, best.hslSaturation), Math.max(0.7, best.hslLightness), 1);
    }
    property color accent: tint
    Behavior on accent {
        CAnim {}
    }

    function fmt(s) {
        s = Math.max(0, Math.floor(s));
        const h = Math.floor(s / 3600);
        const m = Math.floor(s / 60) % 60;
        const sec = String(s % 60).padStart(2, "0");
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sec : m + ":" + sec;
    }

    onLiveChanged: live ? Players.addArtRef() : Players.removeArtRef()
    Component.onDestruction: if (live)
        Players.removeArtRef()

    implicitHeight: content.implicitHeight + 28
    radius: 19
    color: Theme.card
    border.width: 1
    border.color: Qt.alpha(root.accent, 0.25)

    ColorQuantizer {
        id: quant

        source: root.live && Players.active === root.player ? Players.activeArtLocal : ""
        depth: 3
        rescaleSize: 64
    }

    // ── backdrop: blurred cover under a scrim, spectrum along the bottom ──
    Image {
        id: bgArt

        anchors.fill: parent
        source: root.art
        sourceSize.width: 48
        sourceSize.height: 48
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: bgArt
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        blurMax: 48
        saturation: 0.2
        opacity: bgArt.status === Image.Ready ? 0.55 : 0

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Qt.alpha(Qt.tint(Theme.card, Qt.alpha(root.accent, 0.18)), 0.77)
            }
            GradientStop {
                position: 1
                color: Qt.alpha(Theme.card, 0.89)
            }
        }
    }
    Visualizer {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 1
        height: parent.height * 0.55
        active: root.playing && root.live
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.1)
    }

    // Text that fades out at the right edge instead of eliding.
    component FadeText: Item {
        id: ft

        property alias text: label.text
        property alias font: label.font
        property alias color: label.color
        readonly property bool overflowing: label.implicitWidth > width

        implicitHeight: label.implicitHeight
        clip: true
        layer.enabled: overflowing
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fadeMask
            maskSpreadAtMin: 1

            Item {
                id: fadeMask

                width: ft.width
                height: ft.height
                layer.enabled: true
                visible: false

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal

                        GradientStop {
                            position: 0.82
                            color: "black"
                        }
                        GradientStop {
                            position: 1
                            color: "transparent"
                        }
                    }
                }
            }
        }

        StyledText {
            id: label

            wrapMode: Text.NoWrap
        }
    }

    component TBtn: StyledRect {
        id: tb

        property string glyph
        property int size: 40
        property int iconSize: 20
        property bool enabledState: true
        property bool lit: false
        signal clicked

        width: size
        height: size
        radius: size / 2
        color: Qt.alpha(root.accent, lit ? 0.22 : 0.085)
        opacity: enabledState ? 1 : 0.35
        scale: tbState.pressed ? 0.88 : 1

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        StyledIcon {
            anchors.centerIn: parent
            inkCentered: true
            text: tb.glyph
            font.pixelSize: tb.iconSize
            color: tb.lit ? root.accent : tbState.containsMouse ? Theme.base07 : Theme.ink
        }
        StateLayer {
            id: tbState

            disabled: !tb.enabledState
            onClicked: tb.clicked()
        }
    }

    Column {
        id: content

        x: 14
        y: 14
        width: parent.width - 28
        spacing: 10

        // ── art + titles + source badge ──
        Item {
            width: parent.width
            height: 76

            // The record slips back into its sleeve when playback pauses.
            Rectangle {
                id: record
                width: 72
                height: 72
                radius: 36
                y: 2
                x: root.playing ? 26 : 7
                color: Qt.darker(Theme.island, 1.4)
                border.width: 1
                border.color: Qt.alpha(root.accent, 0.35)
                Behavior on x { Anim { type: Anim.SlowSpatial } }
                FrameAnimation {
                    running: root.live && root.playing && record.visible
                    onTriggered: record.rotation = (record.rotation + 38 * Math.min(frameTime, 0.05)) % 360
                }
                Repeater {
                    model: 5
                    Rectangle {
                        required property int index
                        anchors.centerIn: parent
                        width: 64 - 6 * index
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.alpha(root.accent, 0.18)
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 32
                    height: 32
                    radius: 16
                    color: root.accent
                }
                Repeater {
                    model: 2
                    Item {
                        required property int index
                        anchors.fill: parent
                        rotation: index * 180
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 3
                            width: 6
                            height: 15
                            radius: 3
                            color: Qt.alpha(root.accent, 0.32)
                        }
                    }
                }
            }

            ClippingRectangle {
                id: cover
                width: 76
                height: 76
                radius: 14
                color: Theme.island
                PolarShape {
                    anchors.centerIn: parent
                    width: 56
                    height: 56
                    visible: coverImg.status !== Image.Ready
                    fillColor: Qt.alpha(root.accent, 0.17)
                    lobes: 9
                    rotation: record.rotation
                }
                StyledIcon {
                    anchors.centerIn: parent
                    visible: coverImg.status !== Image.Ready
                    text: "󰝚"
                    font.pixelSize: 26
                    color: root.accent
                }
                Image {
                    id: coverImg

                    anchors.fill: parent
                    source: root.art
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 152
                    sourceSize.height: 152
                    opacity: status === Image.Ready ? 1 : 0

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }
                StateLayer {
                    disabled: !root.player || !root.player.canRaise
                    color: "white"
                    onClicked: {
                        root.player.raise();
                        root.raised();
                    }
                }
            }

            Column {
                anchors.left: record.right
                anchors.leftMargin: 13
                anchors.right: badge.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                StyledText {
                    text: outState.containsMouse ? "AUDIO OUTPUT" : root.playing ? "NOW PLAYING" : "PAUSED"
                    color: root.accent
                    font.weight: Font.Bold
                    font.letterSpacing: 1.2
                    font.pixelSize: 10
                }
                ScrollingText {
                    width: parent.width
                    text: root.player ? (root.player.trackTitle || "Unknown") : ""
                    color: Theme.ink
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    active: root.live
                }
                FadeText {
                    width: parent.width
                    text: {
                        if (outState.containsMouse && output.label)
                            return output.label;
                        const p = root.player;
                        if (!p)
                            return "";
                        return p.trackArtist || p.trackAlbum || p.identity || "";
                    }
                    color: Theme.inkDim
                    font.pixelSize: 12
                }
            }

            // Source app; with several players it cycles them, dots show which.
            Column {
                id: badge

                readonly property var entry: root.player ? DesktopEntries.heuristicLookup(root.player.desktopEntry || root.player.identity || "") : null
                readonly property string icon: {
                    const p = root.player;
                    if (entry && entry.icon)
                        return Quickshell.iconPath(entry.icon, true);
                    return p ? Quickshell.iconPath(p.desktopEntry || "", true) || Quickshell.iconPath((p.identity || "").toLowerCase(), true) : "";
                }
                readonly property int count: Players.players.length

                anchors.right: parent.right
                anchors.top: parent.top
                spacing: 5

                StyledRect {
                    width: 30
                    height: 30
                    radius: 15
                    color: Qt.rgba(Theme.base00.r, Theme.base00.g, Theme.base00.b, 0.45)

                    IconImage {
                        anchors.centerIn: parent
                        implicitSize: 18
                        source: badge.icon
                        visible: badge.icon !== ""
                    }
                    StyledIcon {
                        anchors.centerIn: parent
                        inkCentered: true
                        visible: badge.icon === ""
                        text: "󰝚"
                        font.pixelSize: 15
                        color: root.accent
                    }
                    StateLayer {
                        disabled: badge.count < 2
                        cursorShape: badge.count < 2 ? Qt.ArrowCursor : Qt.PointingHandCursor
                        onClicked: Players.cycle(1)
                    }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 3
                    visible: badge.count > 1

                    Repeater {
                        model: badge.count

                        delegate: StyledRect {
                            required property int index

                            readonly property bool current: Players.players[index] === root.player

                            width: current ? 10 : 4
                            height: 4
                            radius: 2
                            color: current ? root.accent : Theme.base03

                            Behavior on width {
                                Anim {
                                    type: Anim.FastSpatial
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── seek bar with inline times ──
        Item {
            id: seekRow

            width: parent.width
            height: 18
            visible: root.known

            readonly property real timeW: timeMetrics.advanceWidth + 2
            readonly property real shownPos: wave.scrubbing ? wave.scrub * root.player.length : (root.known ? root.player.position : 0)

            TextMetrics {
                id: timeMetrics

                font.family: Theme.fontSans
                font.pixelSize: 11
                text: root.known ? root.fmt(root.player.length).replace(/\d/g, "0") : "0:00"
            }

            Timer {
                interval: 1000
                repeat: true
                running: root.live && root.playing && root.known
                triggeredOnStart: true
                onTriggered: root.player.positionChanged()
            }

            StyledText {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: seekRow.timeW
                text: root.known ? root.fmt(seekRow.shownPos) : ""
                color: wave.scrubbing ? root.accent : Theme.inkDim
                font.pixelSize: 11
                font.features: {
                    "tnum": 1
                }
            }
            WavyProgress {
                id: wave

                anchors.verticalCenter: parent.verticalCenter
                x: seekRow.timeW + 8
                width: parent.width - 2 * (seekRow.timeW + 8)
                value: root.known ? root.player.position / root.player.length : 0
                playing: root.playing && root.live
                seekable: root.known && root.player.canSeek
                color: root.accent
                trackColor: Qt.rgba(Theme.ink.r, Theme.ink.g, Theme.ink.b, 0.16)
                onSeek: fraction => root.player.position = fraction * root.player.length
            }
            StyledText {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: seekRow.timeW
                horizontalAlignment: Text.AlignRight
                text: root.known ? root.fmt(root.player.length) : ""
                color: Theme.inkDim
                font.pixelSize: 11
                font.features: {
                    "tnum": 1
                }
            }
        }

        // ── transport ──
        Item {
            width: parent.width
            height: 52

            TBtn {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                visible: root.player !== null && root.player.shuffleSupported
                size: 34
                iconSize: 16
                glyph: lit ? "󰒝" : "󰒞"
                lit: root.player !== null && root.player.shuffle
                onClicked: root.player.shuffle = !root.player.shuffle
            }

            Row {
                anchors.centerIn: parent
                spacing: 16

                TBtn {
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: "󰒮"
                    enabledState: root.player !== null && root.player.canGoPrevious
                    onClicked: root.player.previous()
                }

                // M3 Expressive: a circle while paused, a wider squircle while playing.
                StyledRect {
                    id: play

                    anchors.verticalCenter: parent.verticalCenter
                    width: root.playing ? 66 : 52
                    height: 52
                    radius: root.playing ? 17 : 26
                    color: root.accent
                    opacity: root.player && root.player.canTogglePlaying ? 1 : 0.4
                    scale: playState.pressed ? 0.92 : 1

                    Behavior on width {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }
                    Behavior on radius {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }
                    Behavior on scale {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    Repeater {
                        model: [false, true]

                        delegate: StyledIcon {
                            required property bool modelData

                            readonly property bool on: modelData === root.playing

                            anchors.centerIn: parent
                            inkCentered: true
                            text: modelData ? "󰏤" : "󰐊"
                            font.pixelSize: 24
                            color: Theme.base00
                            opacity: on ? 1 : 0
                            scale: on ? 1 : 0.5
                            rotation: on ? 0 : (modelData ? -90 : 90)

                            Behavior on opacity {
                                Anim {
                                    type: Anim.FastEffects
                                }
                            }
                            Behavior on scale {
                                Anim {
                                    type: Anim.FastSpatial
                                }
                            }
                            Behavior on rotation {
                                Anim {
                                    type: Anim.DefaultSpatial
                                }
                            }
                        }
                    }
                    StateLayer {
                        id: playState

                        color: Theme.base00
                        disabled: !root.player || !root.player.canTogglePlaying
                        onClicked: root.player.togglePlaying()
                    }
                }

                TBtn {
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: "󰒭"
                    enabledState: root.player !== null && root.player.canGoNext
                    onClicked: root.player.next()
                }
            }

            // Active output; hover reveals its name, click opens the output tab.
            StyledRect {
                id: output

                readonly property var node: Audio.activeNode
                readonly property string label: node ? (node.nickname || node.description || node.name || "") : ""
                readonly property string kind: {
                    const s = node ? ((node.name || "") + " " + (node.description || "")).toLowerCase() : "";
                    if (s.indexOf("bluez") !== -1)
                        return "bt";
                    if (/hdmi|displayport/.test(s))
                        return "hdmi";
                    if (/headphone|headset|usb|spark|dac/.test(s))
                        return "phones";
                    return "speaker";
                }

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 34
                width: 34
                radius: 17
                color: Qt.alpha(root.accent, outState.containsMouse ? 0.18 : 0.085)
                clip: true

                StyledIcon {
                    anchors.centerIn: parent
                    text: output.kind === "bt" ? "󰂰" : output.kind === "hdmi" ? "󰍹" : output.kind === "phones" ? "󰋋" : "󰓃"
                    font.pixelSize: 17
                    color: outState.containsMouse ? root.accent : Theme.ink
                }
                StateLayer {
                    id: outState

                    radius: 17
                    color: root.accent
                    onClicked: Quickshell.execDetached(["pavucontrol", "-t", "3"])
                }
            }
        }
    }
}
