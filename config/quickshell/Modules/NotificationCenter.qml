pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Services.Notifications
import qs.Common
import qs.Services

// Notification center + calendar + weather, top-center. Left: scrollable
// notification list with DND toggle + clear-all. Right: date, current month
// calendar, Open-Meteo weather card.

Panel {
    id: win

    name: "notes"
    keyboard: true
    slideFrom: Qt.TopEdge

    width: 800
    height: 560

    onShownChanged: {
        if (shown)
            Weather.fetchNow();
        else {
            // Closing the panel must not cancel a Clear all that is still
            // playing its slide-out — that left every notification in place.
            clearTimer.stop();
            if (card.clearing) {
                Notif.clearAll();
                clearSettleTimer.restart();
            }
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // ── grouping by app ──
    // Groups keep the order of their newest notification. A group of two or
    // more gets a header on its newest card; folded groups show only that
    // card. Groups of three or more start folded until toggled.
    property var foldedApps: ({})

    function appOf(e) {
        return (e && e.n && e.n.appName) || "Other";
    }
    function isFolded(app, count) {
        return count > 1 && (win.foldedApps[app] ?? count >= 3);
    }
    // Set around grouping changes: rows they add skip the drop-in arrival,
    // and those in `revealing` grow open from zero height instead.
    property bool regrouping: false
    property var revealing: new Set()
    function markRegroup(reveal) {
        win.regrouping = true;
        win.revealing = new Set(reveal);
        regroupTimer.restart();
    }
    Timer {
        id: regroupTimer
        interval: 150
        onTriggered: {
            win.regrouping = false;
            win.revealing = new Set();
        }
    }

    function toggleGroup(app, count) {
        const f = Object.assign({}, win.foldedApps);
        f[app] = !win.isFolded(app, count);
        const members = Notif.list.filter(e => win.appOf(e) === app);
        if (f[app]) {
            win.markRegroup([]);
            win.keepScroll(() => win.foldedApps = f);
            return;
        }
        win.markRegroup(members.slice(1));
        const v = nlistScroll;
        const from = v.contentY;
        win.foldedApps = f;
        v.forceLayout();
        // The revealed rows start at zero height, so aim for where the group
        // ends once they are open, without pushing the head off the top.
        const head = win.grouping.rows.indexOf(members[0]);
        const h = v.itemAtIndex(head);
        if (!h)
            return;
        let bottom = h.y + h.fullHeight;
        for (let i = head + 1; i < head + members.length; i++) {
            const it = v.itemAtIndex(i);
            bottom += it ? it.fullHeight : h.fullHeight;
        }
        const want = Math.min(bottom - v.height, h.y);
        win.scrollFrom(from, Math.max(from, want));
    }
    // Dismissing a folded head lets its successor take its place as is; any
    // further rows from the group unfolding (3 → 2) grow open.
    function dismissCard(n, group) {
        if (group && group.folded) {
            const rest = Notif.list.filter(e => win.appOf(e) === group.app && e.n !== n);
            win.markRegroup(rest.slice(1));
        }
        Notif.dismiss(n);
    }
    function clearGroup(app) {
        win.keepScroll(() => Notif.dismissMany(Notif.list.filter(e => win.appOf(e) === app).map(e => e.n)));
    }

    // Shrinking the list while scrolled to its end makes ListView clamp
    // contentY in one jump; ease to the clamped position instead.
    function keepScroll(change) {
        const v = nlistScroll;
        const from = v.contentY;
        change();
        v.forceLayout();
        const top = v.originY - v.topMargin;
        const end = Math.max(top, v.originY + v.contentHeight + v.bottomMargin - v.height);
        win.scrollFrom(from, Math.max(top, Math.min(from, end)));
    }
    function scrollFrom(from, to) {
        foldScroll.stop();
        nlistScroll.contentY = from;
        if (Math.abs(to - from) < 1)
            return;
        foldScroll.from = from;
        foldScroll.to = to;
        foldScroll.start();
    }

    readonly property var grouping: {
        const order = [];
        const by = {};
        for (const e of Notif.list) {
            const a = win.appOf(e);
            if (!by[a]) {
                by[a] = [];
                order.push(a);
            }
            by[a].push(e);
        }
        const rows = [];
        const heads = new Map();
        for (const a of order) {
            const g = by[a];
            const folded = win.isFolded(a, g.length);
            heads.set(g[0], {
                app: a,
                count: g.length,
                folded: folded
            });
            if (folded)
                rows.push(g[0]);
            else
                rows.push(...g);
        }
        return {
            rows: rows,
            heads: heads
        };
    }


    Item {
        id: card
        anchors.fill: parent

        // Drives the staggered card slide-out; the timer waits for the last
        // card to finish before actually dismissing them all.
        property bool clearing: false
        // Stagger: 50ms per card, capped so the clear still commits quickly on
        // a long list (uncapped it ran to 5s at maxList and had to be waited
        // out with the panel open).
        readonly property int staggerStep: 50
        readonly property int staggerMax: 12
        readonly property int clearDelay: Math.min(Notif.list.length - 1, staggerMax) * staggerStep + Theme.animDurations[Anim.EmphasizedAccel] + 80

        Timer {
            id: clearTimer
            onTriggered: {
                Notif.clearAll();
                // Hold the clearing state through the model update. Resetting
                // it in the same tick snapped the cards back to full opacity
                // while the empty state was already showing.
                clearSettleTimer.restart();
            }
        }

        // The remove transition is what actually takes the delegates away, so
        // the state must outlive it before new arrivals can be shown again.
        Timer {
            id: clearSettleTimer
            interval: Theme.animDurations[Anim.Emphasized] + 60
            onTriggered: card.clearing = false
        }
        Row {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 0

            // ── LEFT: notification list ──
            Item {
                width: 420
                height: parent.height

                Column {
                    anchors.fill: parent
                    anchors.rightMargin: 16 // breathing room before the divider
                    spacing: 8

                    // A ListView, not a Repeater over the whole list: Notif.list
                    // grows all session, and a Repeater would hold a decoded
                    // Image for every notification ever received. This keeps
                    // only the visible rows alive.
                    Item {
                        width: parent.width
                        height: parent.height - footer.height - 8

                        FadeListView {
                            id: nlistScroll

                            anchors.fill: parent
                            // The gap lives inside each row so it opens and closes
                            // with the card; ListView spacing could not.
                            readonly property int gap: 6
                            clip: true

                            onMovementStarted: foldScroll.stop()

                            Anim {
                                id: foldScroll
                                target: nlistScroll
                                property: "contentY"
                                type: Anim.Emphasized
                            }

                            model: ScriptModel {
                                values: win.grouping.rows
                            }

                            add: win.regrouping ? null : arriveAdd

                            // New notifications drop in from above.
                            Transition {
                                id: arriveAdd
                                Anim {
                                    property: "y"
                                    from: ViewTransition.destination.y - 60
                                    type: Anim.Emphasized
                                }
                                Anim {
                                    property: "opacity"
                                    from: 0
                                    to: 1
                                    type: Anim.DefaultEffects
                                }
                            }
                            // Removed rows close up, mirroring the reveal. No `y`
                            // here: ViewTransition.item is null while a remove
                            // transition is being built, so a `y` target threw.
                            remove: Transition {
                                Anim {
                                    property: "reveal"
                                    to: 0
                                    type: Anim.Emphasized
                                }
                            }
                            // A displacement interrupts a running add, which
                            // otherwise strands the card at its mid-fade opacity.
                            displaced: Transition {
                                Anim {
                                    property: "y"
                                    type: Anim.Emphasized
                                }
                                Anim {
                                    property: "opacity"
                                    to: 1
                                    type: Anim.DefaultEffects
                                }
                            }

                            delegate: Item {
                                id: slot
                                required property var modelData
                                required property int index
                                // Scales the row, gap included: unfolding grows it from
                                // 0 and removal shrinks it, so the rows below follow the
                                // card's edge frame by frame instead of a separate transition.
                                property real reveal: 1
                                readonly property real fullHeight: ncard.implicitHeight + nlistScroll.gap
                                width: nlistScroll.width - 4
                                height: fullHeight * reveal
                                clip: reveal < 1
                                // Earlier cards cover later ones; removed ones sink under all.
                                z: index >= 0 ? -index : -1000

                                function startReveal() {
                                    revealAnim.stop();
                                    if (win.revealing.has(slot.modelData)) {
                                        slot.reveal = 0;
                                        revealAnim.start();
                                    } else {
                                        slot.reveal = 1;
                                    }
                                }
                                Component.onCompleted: startReveal()
                                // Pooled delegates come back shrunk and faded from removal.
                                ListView.onReused: {
                                    ncard.expanded = false;
                                slot.opacity = 1;
                                    startReveal();
                                }
                                Anim {
                                    id: revealAnim
                                    target: slot
                                    property: "reveal"
                                    from: 0
                                    to: 1
                                    type: Anim.Emphasized
                                }

                                StyledRect {
                                id: ncard
                                readonly property var modelData: slot.modelData
                                readonly property int index: slot.index
                                // modelData.n goes null transiently while the
                                // ScriptModel recycles delegates during a reload;
                                // every nested binding reads through this guard.
                                readonly property var n: modelData ? modelData.n : null
                                readonly property var acts: n ? Notif.visibleActions(n) : []
                                readonly property var group: modelData ? (win.grouping.heads.get(modelData) ?? null) : null
                                property bool expanded: false
                                readonly property bool isHead: group !== null && group.count > 1
                                width: parent.width
                                height: implicitHeight
                                radius: 12
                                color: ncma.containsMouse ? Theme.cardHi : Theme.card
                                border.width: n && n.urgency === NotificationUrgency.Critical ? 1 : 0
                                border.color: Theme.base08
                                implicitHeight: ncontent.implicitHeight + 18 + groupHeader.height

                                // The next card of a folded group, peeking out
                                // from underneath (fits in the row's gap).
                                StyledRect {
                                    z: -1
                                    visible: ncard.isHead && ncard.group.folded
                                    x: 10
                                    y: ncard.height - 8
                                    width: ncard.width - 20
                                    height: 13
                                    radius: 8
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Theme.base02
                                }

                                // Staggered slide-out on Clear all: each card glides
                                // off to the right + fades, delayed by its position
                                // (mirrors ags .ncard.clearing-out). Translate keeps
                                // the Column positioner from fighting the motion.
                                transform: Translate {
                                    id: ncardSlide
                                }
                                states: State {
                                    name: "clearing"
                                    when: card.clearing
                                    PropertyChanges {
                                        target: ncardSlide
                                        x: 520
                                    }
                                    PropertyChanges {
                                        target: ncard
                                        opacity: 0
                                    }
                                }
                                transitions: Transition {
                                    to: "clearing"
                                    SequentialAnimation {
                                        PauseAnimation {
                                            // Clamped: index is -1 while a delegate is
                                            // recycled, and the stagger must match
                                            // card.clearDelay.
                                            duration: Math.max(0, Math.min(ncard.index, card.staggerMax)) * card.staggerStep
                                        }
                                        ParallelAnimation {
                                            Anim {
                                                target: ncardSlide
                                                property: "x"
                                                type: Anim.EmphasizedAccel
                                            }
                                            Anim {
                                                target: ncard
                                                property: "opacity"
                                                type: Anim.EmphasizedAccel
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: ncma
                                    anchors.fill: parent
                                    hoverEnabled: true
                                }

                                // group header: app · count, clear group, fold
                                Item {
                                    id: groupHeader
                                    visible: !!ncard.group
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 8
                                    height: ncard.group ? 30 : 0

                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: 3
                                        spacing: 6
                                        Item {
                                            width: 18
                                            height: 18
                                            anchors.verticalCenter: parent.verticalCenter
                                            Image {
                                                id: appIcon
                                                anchors.fill: parent
                                                fillMode: Image.PreserveAspectFit
                                                sourceSize.width: 36
                                                sourceSize.height: 36
                                                source: {
                                                    if (!ncard.group || !ncard.n)
                                                        return "";
                                                    const icon = ncard.n.appIcon || "";
                                                    if (icon.startsWith("/"))
                                                        return "file://" + icon;
                                                    if (icon.includes(":/"))
                                                        return icon;
                                                    const app = ncard.group.app;
                                                    const entry = DesktopEntries.heuristicLookup(app === "Zen" ? "zen-beta" : app);
                                                    return (icon && Quickshell.iconPath(icon, true)) || (entry && entry.icon && Quickshell.iconPath(entry.icon, true)) || Quickshell.iconPath(app.toLowerCase(), true);
                                                }
                                            }
                                            StyledRect {
                                                anchors.fill: parent
                                                visible: appIcon.status !== Image.Ready
                                                radius: 6
                                                color: Theme.base02
                                                StyledText {
                                                    anchors.centerIn: parent
                                                    text: ncard.group ? ncard.group.app.charAt(0).toUpperCase() : ""
                                                    font.pixelSize: 11
                                                    font.weight: Font.Bold
                                                    color: Theme.accent
                                                }
                                            }
                                        }
                                        StyledText {
                                            width: Math.min(implicitWidth, groupHeader.width - countText.implicitWidth - 110)
                                            elide: Text.ElideRight
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: ncard.group ? ncard.group.app : ""
                                            color: Theme.accent
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }
                                        StyledRect {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: ncard.isHead
                                            width: countText.implicitWidth + 10
                                            height: 16
                                            radius: 8
                                            color: Theme.base02
                                            StyledText {
                                                id: countText
                                                anchors.centerIn: parent
                                                text: ncard.group ? ncard.group.count : ""
                                                color: Theme.inkDim
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }
                                    Row {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: 3
                                        spacing: 2
                                        Repeater {
                                            model: ncard.isHead ? ["clear", "fold"] : []
                                            delegate: StyledRect {
                                                id: gbtn
                                                required property string modelData
                                                width: 24
                                                height: 22
                                                radius: 8
                                                StyledIcon {
                                                    anchors.centerIn: parent
                                                    text: gbtn.modelData === "clear" ? "󰎟" : "󰅀"
                                                    rotation: gbtn.modelData === "fold" && ncard.group && !ncard.group.folded ? 180 : 0
                                                    color: gbState.containsMouse ? (gbtn.modelData === "clear" ? Theme.base08 : Theme.ink) : Theme.inkDim
                                                    font.pixelSize: 13
                                                    Behavior on rotation {
                                                        Anim {
                                                            type: Anim.DefaultSpatial
                                                        }
                                                    }
                                                }
                                                StateLayer {
                                                    id: gbState
                                                    onClicked: {
                                                        if (!ncard.group)
                                                            return;
                                                        if (gbtn.modelData === "clear")
                                                            win.clearGroup(ncard.group.app);
                                                        else
                                                            win.toggleGroup(ncard.group.app, ncard.group.count);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Row {
                                    id: ncontent
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: groupHeader.bottom
                                    anchors.margins: 9
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Image {
                                        id: thumbnail
                                        width: 36
                                        height: 36
                                        visible: status === Image.Ready
                                        source: ncard.n ? ncard.n.image || "" : ""
                                        sourceSize.width: 72
                                        sourceSize.height: 72
                                        fillMode: Image.PreserveAspectFit
                                    }

                                    Column {
                                        width: ncard.width - 24 - (thumbnail.status === Image.Ready ? thumbnail.width + ncontent.spacing : 0)
                                        spacing: 3
                                        Row {
                                            width: parent.width
                                            spacing: 6
                                            StyledText {
                                                id: summaryText
                                                width: parent.width - tt.width - cl.width - 12
                                                text: ncard.n ? (ncard.n.summary || ncard.n.appName || "Notification").replace(/\*\*([^*]+)\*\*/g, "$1") : ""
                                                color: Theme.ink
                                                font.family: Theme.fontSans
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                wrapMode: Text.Wrap
                                                maximumLineCount: ncard.expanded ? 2147483647 : 3
                                                elide: Text.ElideRight
                                            }
                                            StyledText {
                                                id: tt
                                                text: ncard.modelData ? Qt.formatDateTime(new Date(ncard.modelData.time), "HH:mm") : ""
                                                color: Theme.inkDim
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                anchors.top: parent.top
                                            }
                                            StyledText {
                                                id: cl
                                                text: "󰅖"
                                                color: clma.containsMouse ? Theme.base08 : Theme.inkDim
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                anchors.top: parent.top
                                                MouseArea {
                                                    id: clma
                                                    anchors.fill: parent
                                                    anchors.margins: -4
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: if (ncard.n)
                                                        win.dismissCard(ncard.n, ncard.group)
                                                }
                                            }
                                        }
                                        StyledText {
                                            width: parent.width
                                            id: bodyText
                                            visible: ncard.n && (ncard.n.body || "") !== ""
                                            text: ncard.n && ncard.n.body ? ncard.n.body : ""
                                            color: Theme.inkDim
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            textFormat: Text.MarkdownText
                                            wrapMode: Text.Wrap
                                            maximumLineCount: ncard.expanded ? 2147483647 : 3
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            visible: ncard.expanded || summaryText.truncated || bodyText.truncated
                                            text: ncard.expanded ? "Show less" : "Show more"
                                            color: Theme.accent
                                            font.pixelSize: 12
                                            topPadding: 3
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: ncard.expanded = !ncard.expanded
                                            }
                                        }
                                        Row {
                                            spacing: 6
                                            visible: ncard.acts.length > 0
                                            topPadding: 4
                                            Repeater {
                                                model: ncard.acts
                                                delegate: StyledRect {
                                                    id: nab
                                                    required property var modelData
                                                    width: nabt.implicitWidth + 20
                                                    height: 26
                                                    radius: 9
                                                    color: nabma.containsMouse ? Theme.accent : Theme.base02
                                                    StyledText {
                                                        id: nabt
                                                        anchors.centerIn: parent
                                                        text: nab.modelData.text
                                                        color: nabma.containsMouse ? Theme.accentInk : Theme.ink
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 12
                                                    }
                                                    MouseArea {
                                                        id: nabma
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: nab.modelData.invoke()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                }
                            }
                        }

                        // empty state
                        Column {
                            width: parent.width
                            visible: Notif.list.length === 0
                            topPadding: 120
                            spacing: 8
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "󰂚"
                                font.family: Theme.fontMono
                                font.pixelSize: 34
                                color: Theme.base03
                            }
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "No notifications"
                                color: Theme.inkDim
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                            }
                        }
                    }

                    // footer: DND toggle + clear
                    Item {
                        id: footer
                        width: parent.width
                        height: 40
                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Do Not Disturb"
                                color: Theme.ink
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            StyledRect {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 42
                                height: 22
                                radius: 999
                                color: Notif.dnd ? Theme.accent : Theme.base02
                                StyledRect {
                                    width: 16
                                    height: 16
                                    radius: 999
                                    y: 3
                                    x: Notif.dnd ? parent.width - width - 3 : 3
                                    color: Notif.dnd ? Theme.accentInk : Theme.ink
                                    Behavior on x {
                                        Anim {
                                            type: Anim.FastSpatial
                                        }
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Notif.toggleDnd()
                                }
                            }
                        }
                        StyledRect {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: clrTxt.implicitWidth + 36
                            height: 34
                            radius: 10
                            opacity: card.clearing ? 0.5 : 1
                            color: (clrMa.containsMouse && !card.clearing) ? Theme.accent : Theme.card
                            StyledText {
                                id: clrTxt
                                anchors.centerIn: parent
                                text: "Clear all"
                                color: (clrMa.containsMouse && !card.clearing) ? Theme.accentInk : Theme.ink
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                            }
                            MouseArea {
                                id: clrMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (card.clearing || Notif.list.length === 0)
                                        return;
                                    card.clearing = true;
                                    // last card's delay + slide + a little slack
                                    clearTimer.interval = card.clearDelay;
                                    clearTimer.restart();
                                }
                            }
                        }
                    }
                }
            }

            // divider
            StyledRect {
                width: 1
                height: parent.height - 12
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.base02
            }

            // ── RIGHT: date · calendar · weather ──
            Item {
                width: parent.width - 420 - 1
                height: parent.height

                Column {
                    id: rightCol
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 4
                    spacing: 12

                    // Calendar block and weather card split the space left under
                    // the date header equally, so the two fill the right side
                    // symmetrically (3 children → 2 gaps of `spacing`).
                    readonly property real blockH: (height - rightHeader.height - spacing * 2) / 2

                    Column {
                        id: rightHeader
                        width: parent.width
                        spacing: 2
                        StyledText {
                            text: Qt.formatDateTime(clock.date, "dddd")
                            color: Theme.inkDim
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                        }
                        StyledText {
                            text: Qt.formatDateTime(clock.date, "d MMMM yyyy")
                            color: Theme.ink
                            font.family: Theme.fontSans
                            font.pixelSize: 22
                            font.weight: Font.Bold
                        }
                    }

                    // compact current-month calendar, vertically centred in its half
                    Item {
                        width: parent.width
                        height: rightCol.blockH

                        Grid {
                        id: cal
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        columns: 7
                        rowSpacing: 4
                        columnSpacing: 0
                        readonly property real cw: width / 7
                        readonly property var today: clock.date

                        Repeater {
                            model: ["S", "M", "T", "W", "T", "F", "S"]
                            delegate: Item {
                                required property var modelData
                                width: cal.cw
                                height: 26
                                StyledText {
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: Theme.inkDim
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Repeater {
                            model: {
                                const d = cal.today;
                                const year = d.getFullYear();
                                const month = d.getMonth();
                                const first = new Date(year, month, 1).getDay();
                                const days = new Date(year, month + 1, 0).getDate();
                                const cells = [];
                                for (let i = 0; i < first; i++)
                                    cells.push(0);
                                for (let day = 1; day <= days; day++)
                                    cells.push(day);
                                return cells;
                            }
                            delegate: Item {
                                required property var modelData
                                readonly property bool isToday: modelData === cal.today.getDate()
                                width: cal.cw
                                height: 34
                                StyledRect {
                                    anchors.centerIn: parent
                                    width: 30
                                    height: 30
                                    radius: 999
                                    visible: parent.isToday
                                    color: Theme.accent
                                }
                                StyledText {
                                    anchors.centerIn: parent
                                    visible: modelData > 0
                                    text: modelData > 0 ? modelData : ""
                                    color: parent.isToday ? Theme.accentInk : Theme.ink
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: parent.isToday ? Font.Bold : Font.Normal
                                }
                            }
                        }
                        }
                    }

                    // ── weather card (fills the lower half symmetrically) ──
                    StyledRect {
                        width: parent.width
                        height: rightCol.blockH
                        radius: 12
                        color: Theme.card

                        Column {
                            id: wcol
                            anchors.fill: parent
                            anchors.margins: 12
                            // Size the three blocks + two separators to their
                            // content and spread the leftover space evenly between
                            // them (5 children → 4 gaps), so the rows keep a
                            // consistent vertical rhythm.
                            spacing: Weather.status === "ready"
                                ? Math.max(0, (height - curBlock.height - detailsRow.height - hourlyRow.height - wsep1.height - wsep2.height) / 4)
                                : 0

                            // loading / error
                            StyledText {
                                visible: Weather.status !== "ready"
                                text: Weather.status === "error" ? "Weather unavailable" : "Loading weather…"
                                color: Weather.status === "error" ? Theme.base08 : Theme.inkDim
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }

                            // current conditions — icon + temp/desc on the left,
                            // location pinned to the right (anchored, so it can't
                            // overflow the card like a fixed-width spacer would)
                            Item {
                                id: curBlock
                                visible: Weather.status === "ready"
                                width: parent.width
                                height: Math.max(curIcon.height, curTemp.height)

                                StyledText {
                                    id: curIcon
                                    // ink-centred over the first grid column below
                                    x: curBlock.width / 10 - (curTm.tightBoundingRect.x + curTm.tightBoundingRect.width / 2)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Weather.current ? Weather.wmoInfo(Weather.current.weatherCode, Weather.current.isDay).icon : ""
                                    font.family: Theme.fontMono
                                    font.pixelSize: 32
                                    color: Theme.accent
                                    TextMetrics {
                                        id: curTm
                                        font: curIcon.font
                                        text: curIcon.text
                                    }
                                }
                                Column {
                                    id: curTemp
                                    anchors.left: curIcon.right
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1
                                    StyledText {
                                        text: Weather.current ? Weather.current.temp + "°C" : ""
                                        color: Theme.ink
                                        font.family: Theme.fontSans
                                        font.pixelSize: 22
                                        font.weight: Font.Bold
                                    }
                                    StyledText {
                                        text: Weather.current ? Weather.wmoInfo(Weather.current.weatherCode, Weather.current.isDay).desc : ""
                                        color: Theme.inkDim
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                    }
                                }
                                Column {
                                    // pinned to the card's right edge, both lines
                                    // flush right
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    StyledText {
                                        anchors.right: parent.right
                                        text: Weather.locationName
                                        color: Theme.inkDim
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                    StyledText {
                                        anchors.right: parent.right
                                        text: Weather.current ? "Feels " + Weather.current.feelsLike + "°" : ""
                                        color: Theme.base03
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                    }
                                }
                            }

                            StyledRect {
                                id: wsep1
                                visible: Weather.status === "ready"
                                width: parent.width
                                height: 1
                                color: Theme.base03
                                opacity: 0.25
                            }

                            // Each metric owns one fixed-width column. Keeping the
                            // icon/value/label together avoids Grid laying out the
                            // three repeaters as independently-sized rows.
                            Row {
                                id: detailsRow
                                visible: Weather.status === "ready" && Weather.current
                                width: parent.width
                                readonly property var metrics: Weather.current ? [
                                    { i: "󰖎", v: Weather.current.humidity + "%", l: "HUMIDITY" },
                                    { i: "󰖝", v: Weather.current.windSpeed + " " + Weather.windDirToCompass(Weather.current.windDir), l: "WIND" },
                                    { i: "󰓅", v: "" + Weather.current.uvIndex, l: "UV INDEX" },
                                    { i: "󰖛", v: Weather.current.cloudCover + "%", l: "CLOUDS" },
                                    { i: "󰖗", v: Weather.current.precipitation + " mm", l: "RAIN" }
                                ] : []
                                // clean grid: equal-width cells, everything centered.
                                // Both this row and the hourly strip have 5 columns,
                                // so the column centre-lines run straight through both.
                                readonly property real cellW: width / Math.max(1, metrics.length)

                                Repeater {
                                    model: detailsRow.metrics
                                    delegate: Column {
                                        required property var modelData
                                        width: detailsRow.cellW
                                        spacing: 2
                                        // centre the icon by its painted ink, not its
                                        // advance box — Nerd Font glyphs overflow the
                                        // box and lean right when box-centred
                                        Item {
                                            width: parent.width
                                            height: mIcon.height
                                            StyledText {
                                                id: mIcon
                                                x: parent.width / 2 - (mTm.tightBoundingRect.x + mTm.tightBoundingRect.width / 2)
                                                text: modelData.i
                                                color: Theme.accent
                                                font.family: Theme.fontMono
                                                font.pixelSize: 16
                                                TextMetrics {
                                                    id: mTm
                                                    font: mIcon.font
                                                    text: mIcon.text
                                                }
                                            }
                                        }
                                        StyledText {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.v
                                            color: Theme.ink
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                        }
                                        StyledText {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.l
                                            color: Theme.base03
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                        }
                                    }
                                }
                            }

                            StyledRect {
                                id: wsep2
                                visible: Weather.status === "ready"
                                width: parent.width
                                height: 1
                                color: Theme.base03
                                opacity: 0.25
                            }

                            // One column per hour keeps time/icon/temp/rain as a
                            // single aligned unit across the five-hour strip.
                            Row {
                                id: hourlyRow
                                visible: Weather.status === "ready"
                                width: parent.width
                                // same equal-cell centred grid as the details row
                                readonly property real cellW: width / Math.max(1, Weather.hourly.length)

                                Repeater {
                                    model: Weather.hourly
                                    delegate: Column {
                                        required property var modelData
                                        width: hourlyRow.cellW
                                        spacing: 2
                                        StyledText {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.time.slice(11, 16)
                                            color: Theme.base03
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                        }
                                        // ink-centred like the details-row icons
                                        Item {
                                            width: parent.width
                                            height: hIcon.height
                                            StyledText {
                                                id: hIcon
                                                x: parent.width / 2 - (hTm.tightBoundingRect.x + hTm.tightBoundingRect.width / 2)
                                                text: Weather.wmoInfo(modelData.weatherCode, true).icon
                                                font.family: Theme.fontMono
                                                font.pixelSize: 18
                                                color: Theme.accent
                                                TextMetrics {
                                                    id: hTm
                                                    font: hIcon.font
                                                    text: hIcon.text
                                                }
                                            }
                                        }
                                        StyledText {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.temp + "°"
                                            color: Theme.ink
                                            font.family: Theme.fontSans
                                            font.pixelSize: 14
                                            font.weight: Font.Bold
                                        }
                                        StyledText {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.precipProb + "%"
                                            color: modelData.precipProb > 0 ? Theme.base0D : Theme.base03
                                            opacity: modelData.precipProb > 0 ? 1 : 0.45
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
