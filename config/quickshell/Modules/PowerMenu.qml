pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Common
import qs.Services

// Lock and Suspend run at once; Logout, Reboot and Shutdown ask first. The row
// gives way to a confirmation in the same drawer, which grows to fit it: the
// icon spins in on a cookie that turns into a burst while the pointer is on
// the action. Escape or Cancel goes back to the row.
Panel {
    id: win

    readonly property var actions: [
        {
            icon: "󰍁",
            label: "Lock",
            cmd: "loginctl lock-session"
        },
        {
            icon: "󰒲",
            label: "Suspend",
            cmd: "systemctl suspend"
        },
        {
            icon: "󰍃",
            label: "Logout",
            cmd: "hyprctl dispatch 'hl.dsp.exit()'",
            ask: "Log out?",
            detail: "Hyprland quits and every window closes.",
            verb: "Log out"
        },
        {
            icon: "󰜉",
            label: "Reboot",
            cmd: "systemctl reboot",
            ask: "Restart?",
            detail: "Every window closes and the machine restarts.",
            verb: "Restart"
        },
        {
            icon: "󰐥",
            label: "Shutdown",
            cmd: "systemctl poweroff",
            ask: "Shut down?",
            detail: "Every window closes and the machine powers off.",
            verb: "Shut down"
        }
    ]

    // Index of the action awaiting confirmation, -1 for the row.
    property int asking: -1
    // The last asked action, kept while the confirmation fades out.
    property var pending: actions[4]
    readonly property bool confirming: asking >= 0

    name: "powermenu"
    keyboard: true
    slideFrom: Qt.TopEdge

    width: rowFlow.implicitWidth + 32
    height: confirming ? 236 : rowFlow.implicitHeight + 32

    Behavior on height {
        Anim {
            type: Anim.DefaultSpatial
        }
    }

    onShownChanged: if (!shown)
        asking = -1

    function run(action) {
        win.close();
        Quickshell.execDetached(["bash", "-c", action.cmd]);
    }
    function pick(i) {
        const a = actions[i];
        if (!a.ask) {
            run(a);
            return;
        }
        pending = a;
        asking = i;
        spinIn.restart();
        confirm.forceActiveFocus();
    }
    function cancel() {
        asking = -1;
        win.forceActiveFocus();
    }

    Item {
        anchors.fill: parent

        Row {
            id: rowFlow

            anchors.horizontalCenter: parent.horizontalCenter
            y: 16
            spacing: 12
            opacity: win.confirming ? 0 : 1
            scale: win.confirming ? 0.94 : 1
            visible: opacity > 0.01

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

            Repeater {
                model: win.actions

                delegate: StyledRect {
                    id: pmBtn

                    required property var modelData
                    required property int index

                    width: 92
                    height: 96
                    radius: 14
                    color: pmState.containsMouse ? Theme.accent : Theme.card

                    Column {
                        anchors.centerIn: parent
                        spacing: 8

                        StyledIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: pmBtn.modelData.icon
                            font.pixelSize: 26
                            color: pmState.containsMouse ? Theme.accentInk : Theme.accent
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: pmBtn.modelData.label
                            font.pixelSize: 12
                            color: pmState.containsMouse ? Theme.accentInk : Theme.ink
                        }
                    }
                    StateLayer {
                        id: pmState

                        color: Theme.accentInk
                        onClicked: win.pick(pmBtn.index)
                    }
                }
            }
        }

        // ── confirmation ──
        Item {
            id: confirm

            anchors.fill: parent
            opacity: win.confirming ? 1 : 0
            scale: win.confirming ? 1 : 0.94
            visible: opacity > 0.01

            Keys.onEscapePressed: event => {
                win.cancel();
                event.accepted = true;
            }
            Keys.onReturnPressed: win.run(win.pending)
            Keys.onEnterPressed: win.run(win.pending)

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
            Behavior on scale {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 10

                Item {
                    id: badge

                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 72
                    height: 72

                    // Spins in each time a confirmation opens.
                    property real spin: 1

                    rotation: (1 - spin) * -150
                    scale: 0.4 + 0.6 * spin

                    PolarShape {
                        id: cookie

                        anchors.fill: parent
                        lobes: 9
                        amplitude: 0.07
                        lobes2: 14
                        amplitude2: 0.13
                        morph: goState.containsMouse ? 1 : 0
                        fillColor: Qt.rgba(Theme.base08.r, Theme.base08.g, Theme.base08.b, 0.2)

                        Behavior on morph {
                            Anim {
                                type: Anim.DefaultSpatial
                            }
                        }
                        RotationAnimator on rotation {
                            running: goState.containsMouse && win.confirming
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 6000
                        }
                    }
                    StyledIcon {
                        anchors.centerIn: parent
                        text: win.pending.icon
                        font.pixelSize: 30
                        color: Theme.base08
                        rotation: -badge.rotation
                    }
                    Anim {
                        id: spinIn

                        target: badge
                        property: "spin"
                        from: 0
                        to: 1
                        type: Anim.SlowSpatial
                    }
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: win.pending.ask || ""
                    font.pixelSize: 18
                    font.weight: Font.Bold
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: win.pending.detail || ""
                    color: Theme.inkDim
                    font.pixelSize: 12
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    topPadding: 6
                    spacing: 10

                    StyledRect {
                        width: 128
                        height: 40
                        radius: cancelState.pressed ? 10 : 20
                        color: Theme.card

                        Behavior on radius {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }
                        StyledText {
                            anchors.centerIn: parent
                            text: "Cancel"
                            font.weight: Font.DemiBold
                        }
                        StateLayer {
                            id: cancelState

                            onClicked: win.cancel()
                        }
                    }
                    // Squares off a little while pressed.
                    StyledRect {
                        width: 128
                        height: 40
                        radius: goState.pressed ? 10 : 20
                        color: Theme.base08

                        Behavior on radius {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }
                        StyledText {
                            anchors.centerIn: parent
                            text: win.pending.verb || ""
                            color: Theme.base00
                            font.weight: Font.DemiBold
                        }
                        StateLayer {
                            id: goState

                            color: Theme.base00
                            onClicked: win.run(win.pending)
                        }
                    }
                }
            }
        }
    }
}
