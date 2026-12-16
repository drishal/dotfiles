pragma ComponentBehavior: Bound
import QtQuick
import qs.Common

// One step of a staggered entrance, as a Translate: put it in the item's
// `transform` (beside a Shake if it has one) and bind the item's opacity to
// `progress`. It starts on creation, waits `delay` ms, then lifts the item
// `distance` px into place with a little overshoot.
Translate {
    id: root

    property int delay: 0
    property real distance: 28
    property real progress: 0

    y: (1 - progress) * distance

    property SequentialAnimation anim: SequentialAnimation {
        PauseAnimation {
            duration: root.delay
        }
        Anim {
            target: root
            property: "progress"
            from: 0
            to: 1
            type: Anim.SlowSpatial
        }
    }

    Component.onCompleted: anim.start()
}
