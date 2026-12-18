pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtCore
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Widgets
import qs.Common
import qs.Services

// Quick-settings control center, top-right. Tiles (network/bluetooth/airplane/
// mic/DND/volume), volume+brightness sliders, and the mpris media player.
//
// The card is free to grow and shrink now: the window behind this panel spans
// the whole screen and never resizes, so expanding a detail costs one input
// region update per frame instead of a layer-shell reconfigure. That retires
// the old reserved-height workaround entirely.

Panel {
    id: win

    name: "dashboard"
    keyboard: true
    slideFrom: Qt.TopEdge

    readonly property int iconCenter: 29
    readonly property int labelInset: iconCenter + 28

    width: 420
    height: card.implicitHeight

    // Inline detail panel below the tiles ("" = collapsed), DMS-style.
    property string expandedSection: ""
    // Per-monitor brightness list under the shared slider.
    property bool screensOpen: false
    onShownChanged: {
        if (shown) {
            Radios.addRef();
        } else {
            Radios.removeRef();
            expandedSection = "";
            screensOpen = false;
        }
    }

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var player: Players.active

    // ── reusable quick-toggle tile ─────────────────────────────────────────
    component Tile: StyledRect {
        id: tile

        property color tint: Theme.accent
        property string glyph
        property string title
        property string subtitle
        property bool on: false
        property bool chevron: false
        property bool expanded: false
        signal clicked

        implicitHeight: 60
        radius: on ? 21 : 16
        color: on ? Qt.tint(Theme.card, Qt.alpha(tint, 0.16)) : Theme.card
        scale: tileState.pressed ? 0.95 : 1

        Behavior on radius {
            Anim {
                type: Anim.DefaultSpatial
            }
        }
        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: win.iconCenter - 18
            anchors.rightMargin: 11
            spacing: 0

            StyledRect {
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                radius: tile.on ? 13 : 18
                color: tile.on ? tile.tint : Qt.alpha(Theme.ink, 0.07)
                Behavior on radius { Anim { type: Anim.DefaultSpatial } }
                StyledIcon {
                    anchors.centerIn: parent
                    inkCentered: true
                    text: tile.glyph
                    font.pixelSize: 18
                    color: tile.on ? Theme.accentInk : Theme.inkDim
                    rotation: tileState.pressed ? -12 : 0
                    Behavior on rotation { Anim { type: Anim.DefaultSpatial } }
                }
            }
            Item { width: 10; height: 1 }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 46 - (tile.chevron ? 16 : 0)
                spacing: 0

                StyledText {
                    width: parent.width
                    text: tile.title
                    color: Theme.ink
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                StyledText {
                    width: parent.width
                    text: tile.subtitle
                    color: tile.on ? tile.tint : Theme.inkDim
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
            StyledIcon {
                anchors.verticalCenter: parent.verticalCenter
                visible: tile.chevron
                width: tile.chevron ? 16 : 0
                text: "󰅂"
                color: tile.on ? tile.tint : Theme.inkDim
                rotation: tile.expanded ? 90 : 0

                Behavior on rotation {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }
            }
        }
        StateLayer {
            id: tileState

            color: Theme.ink
            onClicked: tile.clicked()
        }
    }

    // ── inline detail host ────────────────────────────────────────────────
    // Only the slot's height animates; the tiles below glide, and the card
    // grows with it.
    component Detail: Item {
        id: detail

        property string section
        readonly property bool open: win.expandedSection === section

        height: open ? wifi.height + 8 : 0
        clip: true
        visible: height > 0

        Behavior on height {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        WifiDetail {
            id: wifi
            width: parent.width
            height: wireless ? 240 : implicitHeight
            opacity: detail.open ? 1 : 0
            live: detail.open

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }
    }

    component ThemedSlider: Slider {
        id: s

        property color fill: Theme.accent
        property string knob
        property bool interactiveIcon: false
        signal knobClicked
        from: 0
        to: 1
        leftPadding: win.labelInset
        rightPadding: 49
        background: StyledRect {
            radius: height / 2
            color: Qt.tint(Theme.card, Qt.alpha(s.fill, 0.055))
            StyledRect {
                x: s.leftPadding
                anchors.verticalCenter: parent.verticalCenter
                width: s.availableWidth
                height: 10
                radius: 5
                color: Qt.alpha(s.fill, 0.18)
                StyledRect {
                    width: (parent.width - s.handle.width) * s.visualPosition + s.handle.width / 2
                    height: parent.height
                    radius: 5
                    color: s.fill
                }
            }
            StyledText {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(s.value * 100) + "%"
                color: s.fill
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }
        handle: StyledRect {
            x: s.leftPadding + s.visualPosition * (s.availableWidth - width)
            y: (s.height - height) / 2
            width: 7
            height: s.pressed ? 26 : 20
            radius: 4
            color: s.fill
            border.color: Theme.card
            border.width: 1
            Behavior on height { Anim { type: Anim.FastSpatial } }
        }
        StyledRect {
            x: win.iconCenter - width / 2
            width: s.height - 6
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.alpha(s.fill, 0.12)
            StyledIcon {
                anchors.centerIn: parent
                inkCentered: true
                text: s.knob
                color: s.fill
                font.pixelSize: 16
            }
            StateLayer {
                disabled: !s.interactiveIcon
                onClicked: s.knobClicked()
            }
        }
    }

    component RoundButton: StyledRect {
        id: rb

        property string glyph
        property color hoverFg: Theme.accent
        signal clicked

        width: 32
        height: 32
        radius: 999
        color: Theme.card

        StyledIcon {
            anchors.centerIn: parent
            text: rb.glyph
            color: rbState.containsMouse ? rb.hoverFg : Theme.inkDim
            font.pixelSize: 16
        }
        StateLayer {
            id: rbState

            onClicked: rb.clicked()
        }
    }


    Item {
        id: card

        anchors.fill: parent
        implicitHeight: layout.implicitHeight + 24

        Column {
            id: layout

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 12
            spacing: 10

            // ── header ──
            Item {
                width: parent.width
                height: 38

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: win.iconCenter - 19
                    spacing: 9
                    height: 38

                    ClippingRectangle {
                        width: 38
                        height: 38
                        radius: 19
                        color: Qt.alpha(Theme.accent, 0.12)
                        PolarShape {
                            anchors.fill: parent
                            fillColor: Theme.accent
                            visible: avatar.status !== Image.Ready
                            rotation: win.shown ? 36 : 0
                            Behavior on rotation { Anim { type: Anim.SlowSpatial } }
                        }
                        StyledText {
                            anchors.centerIn: parent
                            text: (Quickshell.env("USER") || "user").charAt(0).toUpperCase()
                            font.pixelSize: 17
                            font.weight: Font.Bold
                            color: Theme.accentInk
                            visible: avatar.status !== Image.Ready
                        }
                        Image {
                            id: avatar
                            anchors.fill: parent
                            source: StandardPaths.locate(StandardPaths.HomeLocation, ".face")
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(76, 76)
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        StyledText {
                            text: "Quick settings"
                            font.weight: Font.Bold
                            font.pixelSize: 17
                        }
                        StyledText {
                            text: (Quickshell.env("USER") || "user") + "   ·   Up " + Sys.formatUptime()
                            color: Theme.inkDim
                            font.pixelSize: 11
                        }
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    RoundButton {
                        glyph: "󰒓"
                        onClicked: Quickshell.execDetached(["pavucontrol"])
                    }
                    RoundButton {
                        glyph: "󰍁"
                        onClicked: {
                            win.close();
                            Quickshell.execDetached(["loginctl", "lock-session"]);
                        }
                    }
                    RoundButton {
                        glyph: "󰐥"
                        hoverFg: Theme.base08
                        onClicked: Popups.toggle("powermenu", win.screenName)
                    }
                }
            }

            // ── tiles ──
            // Rows are explicit (not a Grid) so the detail panel can slide in
            // directly under the row that owns the expanded tile.
            Column {
                id: tiles

                width: parent.width
                spacing: 0

                readonly property real tw: (width - 8) / 2

                Row {
                    spacing: 8
                    bottomPadding: 8

                    Tile {
                        width: tiles.tw
                        glyph: Net.icon
                        title: "Network"
                        subtitle: Net.label
                        chevron: true
                        on: Net.active
                        expanded: win.expandedSection === "wifi"
                        onClicked: win.expandedSection = win.expandedSection === "wifi" ? "" : "wifi"
                    }
                    Tile {
                        width: tiles.tw
                        glyph: "󰂯"
                        tint: Theme.base0E
                        title: "Bluetooth"
                        subtitle: {
                            if (!win.adapter || !win.adapter.enabled)
                                return "Off";
                            const d = win.adapter.devices ? win.adapter.devices.values.find(x => x.connected) : null;
                            return d ? d.name : "On";
                        }
                        on: win.adapter && win.adapter.enabled
                        onClicked: {
                            if (win.adapter)
                                win.adapter.enabled = !win.adapter.enabled;
                        }
                    }
                }

                Detail {
                    width: parent.width
                    section: "wifi"
                }

                Row {
                    spacing: 8
                    bottomPadding: 8

                    Tile {
                        width: tiles.tw
                        glyph: "󰀝"
                        tint: Theme.base09
                        title: "Airplane"
                        subtitle: Radios.airplaneOn ? "On" : "Off"
                        on: Radios.airplaneOn
                        onClicked: Radios.toggle()
                    }
                    Tile {
                        id: micTile

                        readonly property bool micMuted: Audio.source && Audio.source.audio ? Audio.source.audio.muted : true

                        width: tiles.tw
                        glyph: micMuted ? "󰍭" : "󰍬"
                        tint: Theme.base0B
                        title: "Microphone"
                        subtitle: micMuted ? "Muted" : "Active"
                        on: !micMuted
                        onClicked: {
                            if (Audio.source && Audio.source.audio)
                                Audio.source.audio.muted = !Audio.source.audio.muted;
                        }
                    }
                }

                Row {
                    spacing: 8

                    Tile {
                        width: tiles.tw
                        glyph: "󰂛"
                        tint: Theme.base0A
                        title: "Do Not Disturb"
                        subtitle: Notif.dnd ? "On" : "Off"
                        on: Notif.dnd
                        onClicked: Notif.toggleDnd()
                    }
                    Tile {
                        width: tiles.tw
                        glyph: Audio.muted ? "󰖁" : "󰕾"
                        tint: Theme.base0C
                        title: "Volume"
                        subtitle: Audio.muted ? "Muted" : "Sound on"
                        on: !Audio.muted
                        onClicked: Audio.toggleMute()
                    }
                }
            }

            // ── sliders ──
            ThemedSlider {
                width: parent.width
                height: 42
                fill: Audio.muted ? Theme.inkDim : Theme.base0C
                knob: Audio.muted ? "󰖁" : "󰕾"
                value: Audio.volume
                onMoved: Audio.setVolume(value)
                interactiveIcon: true
                onKnobClicked: Audio.toggleMute()
            }
            // Moves every screen together; with more than one, the chevron
            // drops down a slider per monitor.
            Item {
                width: parent.width
                height: 42
                visible: Brightness.available

                readonly property bool multi: Brightness.all.length > 1

                ThemedSlider {
                    width: parent.width - (parent.multi ? 42 : 0)
                    height: 42
                    fill: Theme.base0A
                    knob: "󰃠"
                    value: Brightness.value
                    onMoved: Brightness.set(value)
                }
                RoundButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: parent.multi
                    glyph: "󰅀"
                    color: win.screensOpen ? Theme.cardHi : Theme.card
                    rotation: win.screensOpen ? 180 : 0
                    onClicked: win.screensOpen = !win.screensOpen

                    Behavior on rotation {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }
                }
            }
            Item {
                width: parent.width
                height: win.screensOpen ? screenList.implicitHeight : 0
                visible: height > 0
                clip: true

                Behavior on height {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                Column {
                    id: screenList

                    width: parent.width
                    spacing: 4
                    opacity: win.screensOpen ? 1 : 0

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    Repeater {
                        model: Brightness.all

                        delegate: Column {
                            id: screenRow

                            required property var modelData

                            width: parent.width
                            spacing: 0

                            StyledText {
                                leftPadding: win.labelInset
                                text: screenRow.modelData.name + (screenRow.modelData.connector ? "  ·  " + screenRow.modelData.connector : "")
                                color: Theme.inkDim
                                font.pixelSize: 11
                            }
                            ThemedSlider {
                                width: parent.width - 42
                                height: 38
                                fill: Theme.base0A
                                knob: screenRow.modelData.kind === "backlight" ? "󰌢" : "󰍹"
                                value: screenRow.modelData.value
                                onMoved: Brightness.setOne(screenRow.modelData, value)
                            }
                        }
                    }
                }
            }

            // ── media player ──
            NowPlaying {
                width: parent.width
                visible: win.player !== null
                player: win.player
                live: win.shown && visible
                onRaised: win.close()
            }
        }
    }
}
