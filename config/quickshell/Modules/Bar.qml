pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import qs.Common
import qs.Services

// The floating island. Lives inside ShellSurface as a plain Item — the window
// behind it spans the whole screen and never resizes, so nothing here has to
// fight the compositor. Its surface is painted by Backdrop, together with the
// drawers that hang from it; this item only lays out the content.

Item {
    id: bar

    required property string screenName
    required property var barScreen
    required property bool active
    readonly property int islandInset: Theme.islandInset
    readonly property int islandTop: Theme.islandTop
    readonly property alias island: island
    readonly property string launchCmd: "rofi -show drun -icon-theme Papirus -show-icons"

    readonly property bool compact: width < 1280 || (barScreen && barScreen.height > width)
    property bool expanded: false
    readonly property bool statsExpanded: !compact || expanded
    readonly property rect statsRect: Qt.rect(island.x + rightCluster.x + statsCell.x,
        island.y + rightCluster.y + statsCell.y, statsCell.width, statsCell.height)

    // Rect of a bar item in window coordinates: what a panel grows out of.
    function originOf(item) {
        const p = item.mapToItem(bar, 0, 0);
        return Qt.rect(p.x, p.y, item.width, item.height);
    }
    function togglePanel(item, name) {
        Popups.toggle(name, bar.screenName, originOf(item));
    }

    implicitHeight: Theme.barHeight

    // ── reusable glyph button ──────────────────────────────────────────────
    component IconButton: Item {
        id: ib

        property string glyph
        property color fg: Theme.inkDim
        property color hoverFg: Theme.accent
        property int glyphSize: 14
        property color fill: "transparent"
        property alias hovered: ibState.containsMouse
        signal clicked

        implicitWidth: 28
        implicitHeight: 24

        StyledRect {
            anchors.fill: parent
            radius: 12
            color: ib.fill

            StyledIcon {
                id: t

                anchors.verticalCenter: parent.verticalCenter
                inkCentered: true
                text: ib.glyph
                color: ibState.containsMouse ? ib.hoverFg : ib.fg
                font.pixelSize: ib.glyphSize
            }
            StateLayer {
                id: ibState

                onClicked: ib.clicked()
            }
        }
    }

    // ── status cell ────────────────────────────────────────────────────────
    // Left click opens this item's popout, right click its full panel. Both are
    // deliberate: opening on hover fires constantly just from crossing the bar.
    component Cell: Item {
        id: cell

        property string popout: ""
        property string panel: ""
        property color fill: Theme.base01
        default property alias content: inner.data
        implicitHeight: 24
        clip: true

        StyledRect {
            anchors.fill: parent
            radius: 12
            color: cell.fill

            Item {
                id: inner
                anchors.fill: parent
            }
            StateLayer {
                id: cellState

                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        if (cell.panel !== "")
                            bar.togglePanel(cell, cell.panel);
                        return;
                    }
                    if (cell.popout !== "")
                        bar.togglePanel(cell, cell.popout);
                }
            }
        }
    }

    // ── the floating island ────────────────────────────────────────────────
    Item {
        id: island

        clip: true

        anchors.fill: parent
        anchors.leftMargin: bar.islandInset
        anchors.rightMargin: bar.islandInset
        anchors.topMargin: bar.islandTop

        // ── LEFT: launcher · workspaces · focused window ──────────────────
        Row {
            id: leftCluster
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.right: clockAnchor.left
            anchors.rightMargin: 8
            clip: true
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            IconButton {
                glyph: "󰀻"
                fill: Qt.tint(Theme.island, Qt.alpha(Theme.accent, 0.12))
                scale: hovered ? 1.09 : 1
                Behavior on scale { Anim { type: Anim.FastSpatial } }
                fg: Theme.base0D
                hoverFg: Theme.base0C
                glyphSize: 16
                anchors.verticalCenter: parent.verticalCenter
                onClicked: Quickshell.execDetached(["bash", "-c", bar.launchCmd])
            }

            Workspaces {
                id: workspaces
                maxWidth: Math.max(0, Math.min(360, parent.width - 32))
                screenName: bar.screenName
                anchors.verticalCenter: parent.verticalCenter
            }

            // Marquee rather than a hard elide — long browser titles are all
            // suffix, so eliding at a fixed width shows nothing useful.
            WindowTitle {
                maxWidth: Math.max(0, Math.min(420, parent.width - x))
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        LiveIsland {
            id: clockAnchor
            anchors.verticalCenter: parent.verticalCenter
            x: Math.min(Math.round((island.width - width) / 2), rightCluster.x - 8 - width)
            clip: true
            screenName: bar.screenName
            active: bar.active
            // Reserve the launcher and one active workspace even during a media transition.
            readonly property int reserved: 104
            room: Math.max(0, rightCluster.x - reserved)
            onOpen: panel => bar.togglePanel(clockAnchor, panel)
        }

        // ── RIGHT: battery · net · mem · cpu · tray · settings · power ─────
        Row {
            id: rightCluster
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5

            // Budget from the other controls so the network label never measures itself.
            readonly property real fixedWidth: (batteryCell.present ? batteryCell.width + spacing : 0)
                + (bar.compact ? chevron.width + spacing : 0)
                + (tray.items.length ? tray.width + spacing : 0)
                + clipBtn.width + controls.width + 3 * spacing
            readonly property real available: island.width - anchors.rightMargin - fixedWidth
                - clockAnchor.reserved - clockAnchor.clockW - clockAnchor.timerWidth

            Cell {
                id: batteryCell
                readonly property var dev: UPower.displayDevice
                readonly property bool present: !!dev && dev.isLaptopBattery && dev.ready
                visible: present
                popout: "battery"
                width: bar.width >= 720 ? 63 : 28
                StyledIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    font.pixelSize: 13
                    text: batteryCell.present && batteryCell.dev.state === UPowerDeviceState.Charging ? "󰂅" : "󰁹"
                    color: Theme.base0B
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    x: 24
                    visible: bar.width >= 720
                    text: batteryCell.present ? Math.round(batteryCell.dev.percentage * 100) + "%" : ""
                }
            }

            IconButton {
                id: chevron
                visible: bar.compact
                width: 22
                glyph: "󰅁"
                rotation: bar.statsExpanded ? 180 : 0
                Behavior on rotation { Anim { type: Anim.DefaultSpatial } }
                onClicked: bar.expanded = !bar.expanded
            }

            Cell {
                popout: "network"
                panel: "dashboard"
                readonly property int labelRoom: Math.floor(rightCluster.available - statsCell.targetWidth - 28)
                width: 28 + (bar.statsExpanded && labelRoom >= 40
                    ? Math.min(Math.ceil(netSize.advanceWidth) + 5, labelRoom, 126) : 0)
                TextMetrics {
                    id: netSize
                    font: netLabel.font
                    text: Net.label
                }
                Behavior on width { Anim { type: Anim.DefaultEffects } }
                fill: Qt.tint(Theme.island, Qt.alpha(Theme.base0D, 0.09))
                StyledIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    font.pixelSize: 13
                    text: Net.icon
                    color: Theme.base0D
                }
                StyledText {
                    id: netLabel
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    x: 25
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    width: Math.max(0, parent.width - 32)
                    text: Net.label
                    color: Theme.base0D
                }
            }

            Cell {
                id: statsCell
                popout: "stats"
                panel: "processes"
                readonly property int targetWidth: !bar.statsExpanded ? 28 : rightCluster.available >= 162 ? 134 : 65
                width: targetWidth
                Behavior on width { Anim { type: Anim.DefaultEffects } }
                StyledIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    font.pixelSize: 13
                    text: ""
                    color: Sys.cpu >= 85 ? Theme.base08 : Theme.base0C
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    x: 25
                    visible: statsCell.width > 32
                    text: Sys.cpu + "%"
                    color: Sys.cpu >= 85 ? Theme.base08 : Theme.base0C
                }
                StyledIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 13
                    visible: statsCell.width > 70
                    x: 65
                    text: "󰍛"
                    color: Theme.base09
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    x: 83
                    text: Sys.memUsedGb.toFixed(1) + "G"
                    color: Sys.memPercent >= 90 ? Theme.base08 : Theme.base09
                }
            }

            IconButton {
                id: clipBtn
                glyph: "󰅍"
                fg: Theme.base0E
                fill: Qt.tint(Theme.island, Qt.alpha(Theme.base0E, 0.1))
                onClicked: bar.togglePanel(clipBtn, "clipboard")
            }

            Row {
                id: tray
                anchors.verticalCenter: parent.verticalCenter
                readonly property var items: SystemTray.items.values
                readonly property int capacity: Math.max(1, Math.floor((bar.width - 580) / 140))
                readonly property int pages: Math.ceil(items.length / capacity)
                property int page: 0
                readonly property int start: Math.min(page, Math.max(0, pages - 1)) * capacity
                visible: items.length > 0
                spacing: 2

                IconButton {
                    visible: tray.pages > 1
                    width: 22
                    glyph: "󰇙"
                    onClicked: tray.page = (Math.floor(tray.start / tray.capacity) + 1) % tray.pages
                }

                Repeater {
                    model: tray.items.slice(tray.start, tray.start + tray.capacity)

                    delegate: Item {
                        id: trayItem

                        required property var modelData

                        width: 22
                        height: 22
                        anchors.verticalCenter: parent.verticalCenter

                        StyledRect {
                            anchors.fill: parent
                            radius: 8
                            color: "transparent"

                            Image {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: trayItem.modelData.icon
                                fillMode: Image.PreserveAspectFit
                                sourceSize.width: 16
                                sourceSize.height: 16
                            }
                            StateLayer {
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton && trayItem.modelData.hasMenu)
                                        trayMenu.open();
                                    else
                                        trayItem.modelData.activate();
                                }
                            }
                        }
                        QsMenuAnchor {
                            id: trayMenu

                            menu: trayItem.modelData.menu
                            anchor.item: trayItem
                            anchor.margins.bottom: -6
                            anchor.edges: Edges.Bottom | Edges.Left
                            anchor.gravity: Edges.Bottom | Edges.Right
                            anchor.adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
                        }
                    }
                }
            }

            StyledRect {
                id: controls
                width: 56
                height: 24
                radius: 12
                color: Theme.base01
                IconButton {
                    id: dashBtn
                    glyph: "󰘮"
                    glyphSize: 15
                    fg: Theme.ink
                    onClicked: bar.togglePanel(dashBtn, "dashboard")
                }
                IconButton {
                    id: powerBtn
                    x: 28
                    glyph: "󰐥"
                    glyphSize: 15
                    hoverFg: Theme.base08
                    onClicked: bar.togglePanel(powerBtn, "powermenu")
                }
            }
        }
    }
}
