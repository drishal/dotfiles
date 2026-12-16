pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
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

    width: 404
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

        property string glyph
        property string title
        property string subtitle
        property bool on: false
        property bool chevron: false
        property bool expanded: false
        signal clicked

        implicitHeight: 50
        // M3 Expressive toggle: rounds off when on, squishes while pressed.
        radius: on ? height / 2 : Theme.radiusSm
        color: on ? Theme.accent : Theme.card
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
            anchors.leftMargin: 11
            anchors.rightMargin: 11
            spacing: 0

            StyledIcon {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                text: tile.glyph
                font.pixelSize: 17
                color: tile.on ? Theme.accentInk : Theme.ink
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 26 - (tile.chevron ? 18 : 0)
                spacing: 0

                StyledText {
                    width: parent.width
                    text: tile.title
                    color: tile.on ? Theme.accentInk : Theme.ink
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                StyledText {
                    width: parent.width
                    text: tile.subtitle
                    color: tile.on ? Theme.accentInk : Theme.inkDim
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }
            }
            StyledIcon {
                anchors.verticalCenter: parent.verticalCenter
                visible: tile.chevron
                width: tile.chevron ? 18 : 0
                text: "󰅂"
                color: tile.on ? Theme.accentInk : Theme.inkDim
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

            color: tile.on ? Theme.accentInk : Theme.ink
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

        height: open ? 248 : 0
        clip: true
        visible: height > 0

        Behavior on height {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        WifiDetail {
            width: parent.width
            height: 240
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
        property alias knobBtn: knobBtn
        signal knobClicked

        from: 0
        to: 1

        background: Item {
            StyledRect {
                x: s.knobBtn.width + 10
                y: s.height / 2 - 3
                width: s.availableWidth - s.knobBtn.width - 10
                height: 6
                radius: 999
                color: Theme.base02

                StyledRect {
                    width: s.visualPosition * parent.width
                    height: parent.height
                    radius: 999
                    color: s.fill
                }
            }
        }
        handle: StyledRect {
            x: knobBtn.width + 10 + s.visualPosition * (s.availableWidth - knobBtn.width - 10 - width)
            y: s.height / 2 - height / 2
            width: 14
            height: 14
            radius: 999
            color: Theme.base07
        }

        StyledRect {
            id: knobBtn

            width: 34
            height: 34
            radius: 999
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.card

            StyledIcon {
                anchors.centerIn: parent
                text: s.knob
                color: Theme.ink
                font.pixelSize: 15
            }
            StateLayer {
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
                    spacing: 9
                    height: 38

                    // ClippingRectangle clips children to the rounded shape, so
                    // the .face image is masked to a proper circle.
                    ClippingRectangle {
                        width: 34
                        height: 34
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.base02
                        border.width: 1
                        border.color: Theme.accent

                        Image {
                            anchors.fill: parent
                            source: Quickshell.env("HOME") + "/.face"
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 76
                            sourceSize.height: 76
                            visible: status === Image.Ready
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Quickshell.env("USER") || "user"
                        font.weight: Font.DemiBold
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

            StyledText {
                text: "Quick Controls"
                color: Theme.inkDim
                font.pixelSize: 11
                font.weight: Font.DemiBold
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
                        title: "Do Not Disturb"
                        subtitle: Notif.dnd ? "On" : "Off"
                        on: Notif.dnd
                        onClicked: Notif.toggleDnd()
                    }
                    Tile {
                        width: tiles.tw
                        glyph: Audio.muted ? "󰖁" : "󰕾"
                        title: "Volume"
                        subtitle: Audio.percent + "%"
                        on: !Audio.muted
                        onClicked: Audio.toggleMute()
                    }
                }
            }

            // ── sliders ──
            ThemedSlider {
                width: parent.width
                height: 36
                fill: Theme.accent
                knob: Audio.muted ? "󰖁" : "󰕾"
                value: Audio.volume
                onMoved: Audio.setVolume(value)
                onKnobClicked: Audio.toggleMute()
            }
            // Moves every screen together; with more than one, the chevron
            // drops down a slider per monitor.
            Item {
                width: parent.width
                height: 36
                visible: Brightness.available

                readonly property bool multi: Brightness.all.length > 1

                ThemedSlider {
                    width: parent.width - (parent.multi ? 42 : 0)
                    height: 36
                    fill: Theme.base0A
                    knob: "󰃢"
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
                                leftPadding: 44
                                text: screenRow.modelData.name + (screenRow.modelData.connector ? "  ·  " + screenRow.modelData.connector : "")
                                color: Theme.inkDim
                                font.pixelSize: 11
                            }
                            ThemedSlider {
                                width: parent.width - 42
                                height: 32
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
