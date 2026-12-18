pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Common
import qs.Modules.Popouts
import qs.Services

// One layer-shell surface per monitor, covering the whole output, hosting the
// bar and every interactive panel.
//
// This is the point of the whole arrangement: the surface is created once at
// screen size and never resized, so a panel growing or sliding is ordinary
// scene-graph work rather than a layer-shell reconfigure per frame (which is
// what made animated panels stutter when each one owned its own window). Input
// is confined to what is actually drawn by `mask`, so the rest of the output
// stays click-through. Updating that region is a cheap commit — unlike a
// resize, it needs no buffer reallocation or round-trip.

PanelWindow {
    id: win

    required property var modelData

    readonly property string screenName: win.screen ? win.screen.name : ""
    readonly property var drawers: [networkPopout, statsPopout, batteryPopout, dashboard, activities, notes, clipboard, powermenu, processes, cheatsheet, overview]
    readonly property bool anyPanel: Popups.current(screenName) !== ""

    // A fullscreen window covers the Top layer anyway; sliding the bar out
    // means it glides back in on exit instead of popping into place.
    readonly property HyprlandMonitor monitor: win.screen ? Hyprland.monitorFor(win.screen) : null
    readonly property bool fullscreen: Hypr.monitorFullscreen(monitor)
    property real hidden: fullscreen ? 1 : 0
    readonly property real hideY: -hidden * (Theme.barHeight + 16)

    onFullscreenChanged: if (fullscreen)
        Popups.closeAll(screenName)

    Behavior on hidden {
        Anim {
            type: Anim.Emphasized
        }
    }

    screen: modelData
    color: "transparent"

    WlrLayershell.namespace: "quickshell-shell"
    WlrLayershell.layer: WlrLayer.Top
    // The bar's strut is reserved by a separate zero-size window, so this one
    // must not also claim space.
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: anyPanel ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    mask: Region {
        // Explicit rather than `item: bar.island`, so the bar's clickability
        // does not depend on how nested-item geometry is mapped.
        Region {
            x: bar.islandInset
            y: bar.islandTop
            width: win.fullscreen ? 0 : bar.width - bar.islandInset * 2
            height: win.fullscreen ? 0 : bar.height - bar.islandTop
        }
        PanelRegion {
            panel: networkPopout
        }
        PanelRegion {
            panel: statsPopout
        }
        PanelRegion {
            panel: batteryPopout
        }
        PanelRegion {
            panel: dashboard
        }
        PanelRegion { panel: activities }
        PanelRegion {
            panel: notes
        }
        PanelRegion {
            panel: clipboard
        }
        PanelRegion {
            panel: powermenu
        }
        PanelRegion {
            panel: processes
        }
        PanelRegion {
            panel: cheatsheet
        }
        PanelRegion {
            panel: overview
        }
    }

    // Click anywhere outside to dismiss whatever is open — with everything in
    // one window this is a single grab instead of one per popup. Clicks on the
    // bar itself are inside the window, so switching between bar items does not
    // clear.
    HyprlandFocusGrab {
        active: win.anyPanel
        windows: [win]
        onCleared: Popups.closeAll(win.screenName)
    }

    // Dims everything behind the power menu; input still goes through the
    // focus grab, so it stays out of the mask.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.45 * Math.min(1, powermenu.reveal)
        visible: opacity > 0.001
    }

    Backdrop {
        anchors.fill: parent
        islandX: bar.islandInset
        islandW: bar.width - bar.islandInset * 2
        surfaces: win.drawers
        transform: Translate {
            y: win.hideY
        }
    }

    Bar {
        id: bar

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right

        screenName: win.screenName
        barScreen: win.screen
        active: !win.fullscreen
        transform: Translate {
            y: win.hideY
        }
    }

    Panel {
        id: networkPopout

        name: "network"
        keyboard: true
        anchors.top: parent.top
        anchors.topMargin: Theme.barHeight
        width: networkBody.implicitWidth
        height: networkBody.implicitHeight
        x: Math.max(Theme.islandInset, Math.min(parent.width - width - Theme.islandInset, (openerX - width / 2)))
        screenName: win.screenName

        NetPopout {
            id: networkBody
            live: networkPopout.shown
        }
    }

    Panel {
        id: statsPopout

        name: "stats"
        anchors.top: parent.top
        anchors.topMargin: Theme.barHeight
        width: statsBody.implicitWidth
        height: statsBody.implicitHeight
        x: Math.max(Theme.islandInset, Math.min(parent.width - width - Theme.islandInset, (openerX - width / 2)))
        screenName: win.screenName

        StatsPopout {
            id: statsBody
            screenName: win.screenName
            live: statsPopout.shown
        }
    }

    Panel {
        id: batteryPopout

        name: "battery"
        anchors.top: parent.top
        anchors.topMargin: Theme.barHeight
        width: batteryBody.implicitWidth
        height: batteryBody.implicitHeight
        x: Math.max(Theme.islandInset, Math.min(parent.width - width - Theme.islandInset, (openerX - width / 2)))
        screenName: win.screenName

        BatteryPopout {
            id: batteryBody
        }
    }
    Dashboard {
        id: dashboard

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.barHeight
        anchors.rightMargin: Theme.islandInset

        screenName: win.screenName
    }

    ActivityPanel {
        id: activities
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Theme.barHeight
        screenName: win.screenName
    }

    NotificationCenter {
        id: notes

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Theme.barHeight

        screenName: win.screenName
    }

    Clipboard {
        id: clipboard

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.barHeight
        anchors.rightMargin: Theme.islandInset

        screenName: win.screenName
    }

    Overview {
        id: overview

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Theme.barHeight

        screenName: win.screenName
        monitor: win.monitor
    }

    Cheatsheet {
        id: cheatsheet

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Theme.barHeight

        screenName: win.screenName
    }

    PowerMenu {
        id: powermenu

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Theme.barHeight

        screenName: win.screenName
    }

    // Grows out of the bar's CPU/RAM cluster rather than appearing under the
    // clock, so the panel visibly belongs to the thing that opened it.
    ProcessList {
        id: processes

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.barHeight
        anchors.rightMargin: Theme.islandInset

        screenName: win.screenName
        morphFrom: Qt.rect(bar.statsRect.x - processes.x, bar.statsRect.y - processes.y, bar.statsRect.width, bar.statsRect.height)
    }
}
