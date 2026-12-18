pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common

// Focused window's title. A new window or title rises in from below as the old
// one rises out; a few characters changing in one place (a spinner, a counter
// or a clock in a terminal title) update in place without the roll. The width
// follows a spring, so titles changing faster than it settles keep its speed.
Item {
    id: root

    property real maxWidth: 370
    readonly property string appId: toplevel?.appId ?? ""
    readonly property var entry: appId ? DesktopEntries.heuristicLookup(appId === "zen" ? "zen-beta" : appId) : null
    readonly property string appName: entry?.name || appId.split(".").pop()
    readonly property bool showName: appName !== "" && maxWidth >= 180
    readonly property bool showTitle: maxWidth >= 92 && !(showName && title === appName)
    readonly property int leftPadding: showName ? 34 + nameLabel.width : 26
    property color color: Theme.inkDim
    readonly property real rise: 12

    readonly property var toplevel: ToplevelManager.activeToplevel
    readonly property string title: toplevel ? (toplevel.title || "") : ""

    property string current: ""
    property string previous: ""
    property var owner: null
    // 0 right after a swap, 1 settled.
    property real roll: 1

    readonly property real targetW: current === "" ? 0 : Math.min((showTitle ? now.textWidth : 0) + leftPadding, maxWidth)
    readonly property bool settled: spring.settled && roll >= 1

    // Few characters changed in one place, and at least twice as many kept.
    function smallChange(a, b) {
        const n = Math.min(a.length, b.length);
        let head = 0;
        while (head < n && a[head] === b[head])
            head++;
        let tail = 0;
        while (tail < n - head && a[a.length - 1 - tail] === b[b.length - 1 - tail])
            tail++;
        const kept = head + tail;
        const changed = Math.max(a.length, b.length) - kept;
        return changed <= 4 && kept >= Math.max(3, 2 * changed);
    }

    function update() {
        const t = title;
        if (t === current) {
            owner = toplevel;
            return;
        }
        if (toplevel === owner && current !== "" && t !== "" && smallChange(current, t)) {
            current = t;
            return;
        }
        previous = current;
        current = t;
        owner = toplevel;
        rollAnim.restart();
    }

    onTitleChanged: update()
    onToplevelChanged: update()
    onTargetWChanged: spring.retarget(0, targetW, 0)
    Component.onCompleted: {
        current = title;
        owner = toplevel;
        spring.retarget(0, targetW, 0);
        spring.settle();
    }

    clip: true
    visible: maxWidth >= 20
    implicitWidth: Math.min(maxWidth, Math.max(0, spring.w))
    implicitHeight: 22

    // Just under critical: quick, without going past.
    Spring {
        id: spring

        stiffness: 420
        damping: 36
    }

    Image {
        id: icon
        x: 3
        anchors.verticalCenter: parent.verticalCenter
        width: 16
        height: 16
        sourceSize: Qt.size(16, 16)
        source: root.appId ? Quickshell.iconPath(root.entry?.icon || root.appId, true) : ""
    }
    StyledIcon {
        anchors.centerIn: icon
        visible: icon.status !== Image.Ready
        text: "󰖯"
    }
    StyledText {
        id: nameLabel
        visible: root.showName
        x: 26
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, 108)
        elide: Text.ElideRight
        font.weight: Font.DemiBold
        text: root.appName
    }

    ScrollingText {
        id: now

        anchors.verticalCenter: parent.verticalCenter
        visible: root.showTitle
        x: root.leftPadding
        width: Math.max(0, root.width - x)
        text: root.current
        color: root.color
        active: root.settled
        opacity: Math.min(1, root.roll)
        transform: Translate {
            y: (1 - root.roll) * root.rise
        }
    }

    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        x: root.leftPadding
        width: Math.max(0, root.width - x)
        visible: root.showTitle && root.roll < 1 && text !== ""
        text: root.previous
        color: root.color
        elide: Text.ElideRight
        opacity: Math.max(0, 1 - root.roll * 1.6)
        transform: Translate {
            y: -root.roll * root.rise
        }
    }

    Anim {
        id: rollAnim

        target: root
        property: "roll"
        from: 0
        to: 1
        type: Anim.FastSpatial
    }
}
