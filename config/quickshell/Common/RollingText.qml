pragma ComponentBehavior: Bound
import QtQuick
import qs.Common

// Text that rolls like an odometer: only the characters that change move, the
// new one rising in from below as the old one rises out of its clipped slot.
// Digits are tabular where the font has them, so the row does not jitter.
Row {
    id: root

    property string text
    property int pixelSize: 13
    property int weight: Font.Normal
    property color color: Theme.ink

    Repeater {
        model: root.text.length

        delegate: Item {
            id: slot

            required property int index

            readonly property string ch: root.text.charAt(index)
            property string shown
            property string prev
            // 0 right after a change, 1 settled.
            property real roll: 1

            width: cur.implicitWidth
            height: cur.implicitHeight
            clip: roll < 1

            onChChanged: {
                if (ch === shown)
                    return;
                prev = shown;
                shown = ch;
                rollAnim.restart();
            }
            Component.onCompleted: shown = ch

            Behavior on width {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            StyledText {
                y: -slot.roll * slot.height
                visible: slot.roll < 1
                text: slot.prev
                color: root.color
                opacity: 1 - slot.roll
                font.pixelSize: root.pixelSize
                font.weight: root.weight
                font.features: {
                    "tnum": 1
                }
            }
            StyledText {
                id: cur

                y: (1 - slot.roll) * slot.height
                text: slot.shown
                color: root.color
                font.pixelSize: root.pixelSize
                font.weight: root.weight
                font.features: {
                    "tnum": 1
                }
            }

            Anim {
                id: rollAnim

                target: slot
                property: "roll"
                from: 0
                to: 1
                type: Anim.DefaultSpatial
            }
        }
    }
}
