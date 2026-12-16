pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

// Shapes plus a blinking caret rather than a real TextInput: the surface never
// holds the password in an input item, only in LockState's buffer. Each
// character is a Material shape that springs in turning into place; while PAM
// checks, the shapes morph and spin in a wave, so the field is the loading
// indicator.
StyledRect {
    id: root

    readonly property bool busy: LockState.status === LockState.Authenticating
    readonly property bool failed: LockState.status === LockState.Failed || LockState.status === LockState.MaxTries

    // Past this the shapes would outgrow the pill; the count keeps scrolling.
    readonly property int maxDots: 14
    // (lobes, amplitude): cookie, clover, burst, pentagon, flower, pill, …
    readonly property var shapes: [[9, 0.07], [4, 0.2], [7, 0.14], [5, 0.12], [8, 0.1], [2, 0.16], [6, 0.12], [3, 0.18]]

    property alias riseDelay: rise.delay

    implicitWidth: 340
    implicitHeight: 50
    opacity: rise.progress

    // Head shake on a rejected password — damped, so it reads as "no", not
    // as a glitch.
    onFailedChanged: if (failed)
        shake.shake()
    transform: [
        Shake {
            id: shake
        },
        Rise {
            id: rise
        }
    ]

    radius: height / 2
    color: Qt.rgba(Theme.base00.r, Theme.base00.g, Theme.base00.b, 0.78)
    border.width: 2
    border.color: root.failed ? Theme.base08 : root.busy ? Theme.base0A : Theme.accent

    Row {
        anchors.centerIn: parent
        spacing: 10

        StyledIcon {
            anchors.verticalCenter: parent.verticalCenter
            visible: !root.busy
            text: "󰌾"
            color: root.failed ? Theme.base08 : Theme.inkDim
            font.pixelSize: 17
        }
        // Only for an empty submit; otherwise the shapes are the indicator.
        LoadingIndicator {
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            running: root.busy && LockState.buffer.length === 0
            color: Theme.base0A
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
            visible: LockState.buffer.length > 0

            Repeater {
                model: Math.min(root.maxDots, LockState.buffer.length)

                delegate: Item {
                    id: glyph

                    required property int index
                    readonly property var shape: root.shapes[(index * 3) % root.shapes.length]
                    readonly property var next: root.shapes[(index * 3 + 1) % root.shapes.length]
                    property real pop: 0

                    width: 15
                    height: 15
                    scale: pop
                    rotation: (1 - pop) * -90
                    Component.onCompleted: popIn.start()

                    PolarShape {
                        id: ps

                        anchors.fill: parent
                        segments: 72
                        lobes: glyph.shape[0]
                        amplitude: glyph.shape[1]
                        lobes2: glyph.next[0]
                        amplitude2: glyph.next[1]
                        fillColor: root.failed ? Theme.base08 : root.busy ? Theme.base0A : Theme.ink

                        Behavior on fillColor {
                            CAnim {}
                        }
                    }

                    Anim {
                        id: popIn

                        target: glyph
                        property: "pop"
                        from: 0
                        to: 1
                        type: Anim.FastSpatial
                    }

                    // The wave: each shape starts a beat after the one before.
                    SequentialAnimation {
                        running: root.busy
                        onRunningChanged: if (!running)
                            ps.morph = 0

                        PauseAnimation {
                            duration: glyph.index * 70
                        }
                        SequentialAnimation {
                            loops: Animation.Infinite

                            Anim {
                                target: ps
                                property: "morph"
                                to: 1
                                type: Anim.DefaultSpatial
                            }
                            Anim {
                                target: ps
                                property: "morph"
                                to: 0
                                type: Anim.DefaultSpatial
                            }
                        }
                    }
                    RotationAnimator {
                        target: ps
                        running: root.busy
                        loops: Animation.Infinite
                        from: 0
                        to: 360
                        duration: 1600
                    }
                }
            }
        }

        // Blinks only while idle — a caret that keeps blinking under a spinner
        // reads as though input is still being taken.
        StyledRect {
            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: 20
            radius: 1
            color: Theme.accent
            visible: !root.busy

            SequentialAnimation on opacity {
                running: !root.busy
                loops: Animation.Infinite

                PropertyAction {
                    value: 1
                }
                PauseAnimation {
                    duration: 520
                }
                PropertyAction {
                    value: 0
                }
                PauseAnimation {
                    duration: 420
                }
            }
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: LockState.buffer.length === 0
            text: root.busy ? "Checking…" : "Enter password"
            color: Theme.inkDim
            font.pixelSize: 13
        }
    }

    StyledText {
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        visible: LockState.buffer.length > root.maxDots
        text: "+" + (LockState.buffer.length - root.maxDots)
        color: Theme.inkDim
        font.pixelSize: 11
    }
}
