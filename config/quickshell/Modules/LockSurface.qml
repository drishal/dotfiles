pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.Common
import qs.Modules.Lock
import qs.Services

// Visuals for the session lock. Split out from LockScreen so it can be
// instantiated (and so type-checked) without actually locking the session.
//
// Three columns: ambient info left, auth centre, system state right. The side
// columns only render on the focused monitor — duplicating a notification list
// across every screen is noise, and the auth column is what matters everywhere.
Item {
    id: surface

    // The lock surface this fills; used only to tell which monitor is focused.
    property var screen: null

    readonly property string screenName: screen ? screen.name : ""
    readonly property bool primary: !screen || !Hyprland.focusedMonitor || Hyprland.focusedMonitor.name === screenName

    // Below this the three columns stop fitting side by side.
    readonly property bool wide: width >= 1280 && height >= 760

    // The veil (blur + dim) drops over the wallpaper on lock and lifts on
    // unlock, so the desktop comes back on the same, sharp wallpaper. `lift`
    // grows the content as it fades out.
    property real veil: 0
    property real lift: 0
    readonly property bool leaving: LockState.leaving

    Component.onCompleted: veilIn.start()
    onLeavingChanged: {
        if (leaving) {
            veilIn.stop();
            leave.start();
        } else {
            leave.stop();
            lift = 0;
            veil = 1;
        }
    }

    Anim {
        id: veilIn

        target: surface
        property: "veil"
        to: 1
        type: Anim.Emphasized
    }
    ParallelAnimation {
        id: leave

        Anim {
            target: surface
            property: "lift"
            to: 1
            type: Anim.EmphasizedAccel
            duration: Theme.animDurations[Anim.Emphasized]
        }
        Anim {
            target: surface
            property: "veil"
            to: 0
            type: Anim.Emphasized
        }
    }

    // ── blurred wallpaper ──
    Image {
        id: wall

        anchors.fill: parent
        source: Theme.wallpaper ? "file://" + Theme.wallpaper : ""
        fillMode: Image.PreserveAspectCrop
        visible: false
        asynchronous: true
        sourceSize.width: surface.width
        sourceSize.height: surface.height
    }
    MultiEffect {
        anchors.fill: parent
        source: wall
        visible: wall.status === Image.Ready
        blurEnabled: true
        blur: surface.veil
        blurMax: 48
        saturation: -0.2 * surface.veil
    }
    // Sits under the wallpaper when it fails to load, over it otherwise.
    Rectangle {
        anchors.fill: parent
        color: Theme.base00
        opacity: wall.status === Image.Ready ? 0.55 * surface.veil : 1
    }

    // ── columns ──
    // Anchored rather than packed in a Row: the centre column stays centred on
    // the screen whether or not the side columns are showing.
    Item {
        id: columns

        anchors.fill: parent
        anchors.margins: Math.round(Math.min(72, surface.width * 0.05))
        opacity: 1 - surface.lift
        scale: 1 + 0.06 * surface.lift

        readonly property bool sides: surface.wide && surface.primary
        readonly property int gap: 28

        Center {
            id: centre

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 380
        }

        Column {
            anchors.left: parent.left
            anchors.right: centre.left
            anchors.rightMargin: columns.gap
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            visible: columns.sides
            spacing: 14

            WeatherCard {
                width: parent.width
                opacity: riseWeather.progress
                transform: Rise {
                    id: riseWeather

                    delay: 140
                    distance: 36
                }
            }
            FetchCard {
                width: parent.width
                opacity: riseFetch.progress
                transform: Rise {
                    id: riseFetch

                    delay: 200
                    distance: 36
                }
            }
            MediaCard {
                width: parent.width
                opacity: riseMedia.progress
                transform: Rise {
                    id: riseMedia

                    delay: 260
                    distance: 36
                }
            }
        }

        Column {
            anchors.left: centre.right
            anchors.leftMargin: columns.gap
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            visible: columns.sides
            spacing: 14

            ResourcesCard {
                width: parent.width
                opacity: riseRes.progress
                transform: Rise {
                    id: riseRes

                    delay: 170
                    distance: 36
                }
            }
            NotifDock {
                width: parent.width
                height: Math.max(160, parent.height - y)
                opacity: riseNotif.progress
                transform: Rise {
                    id: riseNotif

                    delay: 230
                    distance: 36
                }
            }
        }
    }

    // ── status strip ──
    // Kept for the narrow/secondary case, where the side columns are hidden and
    // this is the only ambient readout.
    Row {
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.margins: 28
        visible: !surface.wide || !surface.primary
        opacity: 1 - surface.lift
        spacing: 18

        Row {
            spacing: 8

            StyledIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: Net.icon
                color: Theme.base0D
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: Net.label
                color: Theme.base06
                font.pixelSize: 12
            }
        }

        Row {
            readonly property var dev: UPower.displayDevice
            readonly property bool present: dev && dev.isLaptopBattery && dev.ready

            spacing: 8
            visible: present

            StyledIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰁹"
                color: Theme.base0B
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: parent.present ? Math.round(parent.dev.percentage * 100) + "%" : ""
                color: Theme.base06
                font.pixelSize: 12
            }
        }
    }

    // Keys go to whichever surface the compositor focused; the buffer is
    // shared, so it does not matter which one that is.
    Item {
        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            if (LockState.status === LockState.Authenticating || LockState.leaving)
                return;
            if (LockState.status === LockState.MaxTries)
                return;

            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                LockState.status = LockState.Authenticating;
                LockState.message = "";
                LockState.submit();
            } else if (event.key === Qt.Key_Backspace) {
                LockState.buffer = event.modifiers & Qt.ControlModifier ? "" : LockState.buffer.slice(0, -1);
            } else if (event.key === Qt.Key_Escape) {
                LockState.buffer = "";
            } else if (/^[^\x00-\x1F\x7F-\x9F]+$/.test(event.text)) {
                LockState.buffer += event.text;
            }
            event.accepted = true;
        }
    }
}
