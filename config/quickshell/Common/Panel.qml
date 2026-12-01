pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.Common
import qs.Services

// Base for every panel hosted inside a shell surface. Panels are plain Items,
// not windows — the surface never resizes, so a panel can animate its geometry
// freely without a compositor round-trip per frame.
//
// An `attached` panel is a drawer hanging from the bar: it draws no surface of
// its own — Backdrop paints `surfaceX/W/H` joined to the island. It pours out
// of whatever opened it: a spring grows the surface from the opener's rect
// (`morphFrom`, else the bar item passed to Popups, else a pill at the top
// centre) to the full panel, and pulls it back in on close. While it moves it
// thins slightly and its fillets flare (`neck`), so it reads as liquid rather
// than a sliding box. The body never scales — native text is pixel-snapped, so
// it stays pinned and clipped, and resolves from blurred to sharp once the
// surface has most of its size. Surface edges are whole pixels for the same
// reason. A floating panel (attached: false) draws its own card and fades,
// scales and slides in from `slideFrom`.
//
// When one panel directly replaces another (dashboard → notifications), the
// two hand over instead of closing and reopening: the incoming surface starts
// from the outgoing one's live rect, the outgoing one springs to the incoming
// rect with the same parameters, so the two coincide and read as one surface
// morphing — while the bodies ride along centred in that moving surface and
// slide across like pages (`page`), towards the side the new panel sits on.
// The incoming side stays in handoff until the page has slid in *and* the
// surface has settled, the moment centred and resting positions coincide.
Item {
    id: root

    // Popups key. Empty means the panel drives `shown` itself (transient OSDs).
    property string name: ""
    required property string screenName
    property bool shown: name !== "" && Popups.isOpen(name, screenName)
    property bool keyboard: false
    property bool attached: true
    property real radius: Theme.radius
    property int slideFrom: Qt.TopEdge
    property real slideDistance: 26

    // Explicit origin rect in the panel's own coordinates (the bar item that
    // opens it). Overrides the origin passed to Popups.
    property rect morphFrom: Qt.rect(0, 0, 0, 0)
    readonly property bool morphing: morphFrom.width > 0

    // Window-coordinate centre of the opener, for panels that position
    // themselves under it. `origin` is panel-relative, so it can't drive `x`.
    property real openerX: 0

    default property alias content: inner.data

    property real fade: shown ? 1 : 0
    property real pop: 0

    // Settled open: the surface tracks the panel's size directly, so a panel
    // that resizes itself (an expanding dashboard section) is not lagged by
    // the spring.
    property bool emerged: false
    property rect origin: Qt.rect(0, 0, 0, 0)
    readonly property alias motion: spring

    // ── handoff between panels ─────────────────────────────────────────────
    property Item peer: null
    property bool handoffIn: false
    property bool handoffOut: false
    readonly property bool handoff: handoffIn || handoffOut
    property int pageDir: 1
    property real page: 1
    readonly property real pageShift: Math.min(120, width * 0.3)
    readonly property real pageX: handoffIn ? pageDir * pageShift * (1 - page) : handoffOut ? -pageDir * pageShift * page : 0

    // ── surface geometry, panel coordinates (read by Backdrop) ─────────────
    readonly property real _x: emerged ? 0 : spring.x1
    readonly property real _w: emerged ? width : spring.w
    readonly property real _h: emerged ? height : Math.max(0, spring.h)
    readonly property real thin: emerged ? 0 : Math.min(0.05, Math.abs(spring.vh) * 1.2e-5)
    readonly property real surfaceX: attached ? Math.round(_x + _w * thin / 2) : 0
    readonly property real surfaceY: 0
    readonly property real surfaceW: attached ? Math.round(_w * (1 - thin)) : width
    readonly property real surfaceH: attached ? Math.round(_h) : height
    readonly property real neck: emerged || !attached ? 0 : Math.min(1, Math.abs(spring.vh) / 2500)

    readonly property real reveal: attached ? (height > 0 ? _h / height : 0) : Math.max(0, pop)
    // The body waits until the surface has most of its size, so text does not
    // appear crammed into a sliver mid-expansion.
    // Pages overlap mid-handoff, so the outgoing one is gone a third of the way in and the
    // incoming one waits a beat — a muddy double exposure otherwise.
    readonly property real contentFade: handoffIn ? Math.max(0, Math.min(1, (page - 0.15) / 0.5)) : handoffOut ? Math.max(0, 1 - page / 0.35) : emerged ? 1 : Math.max(0, Math.min(1, (reveal - 0.35) / 0.45))

    readonly property real slideX: slideFrom === Qt.LeftEdge ? -(1 - pop) * slideDistance : slideFrom === Qt.RightEdge ? (1 - pop) * slideDistance : 0
    readonly property real slideY: slideFrom === Qt.TopEdge ? -(1 - pop) * slideDistance : slideFrom === Qt.BottomEdge ? (1 - pop) * slideDistance : 0

    function close() {
        if (name)
            Popups.close(name, screenName);
    }

    function pickOrigin() {
        if (morphing)
            return morphFrom;
        const o = name ? Popups.originFor(screenName) : null;
        if (o)
            return Qt.rect(o.x - root.x, o.y - root.y, o.width, o.height);
        const w = Math.min(width, 120);
        return Qt.rect((width - w) / 2, 0, w, 0);
    }

    function retarget() {
        if (shown)
            spring.retarget(0, width, height);
        else if (handoffOut && peer)
            spring.retarget(peer.x - x, peer.width, peer.height);
        else
            spring.retarget(origin.x, origin.width, 0);
    }

    // +1 when `to` sits right of `from`: by position, then by the bar item
    // that opened each, then by Popups' group order.
    function dirBetween(from, to) {
        const fc = from.x + from.width / 2, tc = to.x + to.width / 2;
        if (Math.abs(tc - fc) > 1)
            return tc > fc ? 1 : -1;
        const o = Popups.originFor(screenName);
        const foc = from.x + from.origin.x + from.origin.width / 2;
        if (o && Math.abs(o.x + o.width / 2 - foc) > 1)
            return o.x + o.width / 2 > foc ? 1 : -1;
        return Popups.group.indexOf(to.name) > Popups.group.indexOf(from.name) ? 1 : -1;
    }
    function canHandOff(other) {
        return other && other !== root && other.attached && other.visible && other.surfaceH > 0.5;
    }
    function startPage(other, dir) {
        peer = other;
        pageDir = dir;
        pageAnim.stop();
        page = 0;
        pageAnim.start();
    }
    // Outgoing side done: vanish under the incoming surface it now matches.
    function endHandoff() {
        pageAnim.stop();
        handoffOut = false;
        peer = null;
        spring.x1 = origin.x;
        spring.w = origin.width;
        spring.h = 0;
        spring.vx = spring.vw = spring.vh = 0;
        spring.retarget(origin.x, origin.width, 0);
    }

    onShownChanged: {
        if (!attached) {
            popAnim.stop();
            popAnim.to = shown ? 1 : 0;
            popAnim.type = shown ? Anim.DefaultSpatial : Anim.StandardAccel;
            popAnim.start();
            return;
        }
        if (shown) {
            const opener = name ? Popups.originFor(screenName) : null;
            if (opener)
                openerX = opener.x + opener.width / 2;
            else if (parent)
                openerX = parent.width / 2;
            const prev = Popups.panelFor(screenName, Popups.previousFor(screenName));
            handoffOut = false;
            if (canHandOff(prev)) {
                origin = pickOrigin();
                spring.x1 = prev.x + prev._x - x;
                spring.w = prev._w;
                spring.h = prev._h;
                spring.vx = prev.emerged ? 0 : prev.motion.vx;
                spring.vw = prev.emerged ? 0 : prev.motion.vw;
                spring.vh = prev.emerged ? 0 : prev.motion.vh;
                handoffIn = true;
                startPage(prev, dirBetween(prev, root));
            } else if (spring.h < 1) {
                handoffIn = false;
                origin = pickOrigin();
                spring.x1 = origin.x;
                spring.w = origin.width;
                spring.h = 0;
                spring.vx = spring.vw = spring.vh = 0;
            }
        } else {
            const next = Popups.panelFor(screenName, Popups.current(screenName));
            handoffIn = false;
            if (emerged) {
                spring.x1 = 0;
                spring.w = width;
                spring.h = height;
                spring.vx = spring.vw = spring.vh = 0;
            }
            if (next && next !== root && next.attached && visible) {
                handoffOut = true;
                startPage(next, dirBetween(root, next));
            } else {
                pageAnim.stop();
                peer = null;
            }
        }
        emerged = false;
        retarget();
    }
    function finishHandoffIn() {
        handoffIn = false;
        peer = null;
    }
    onEmergedChanged: if (emerged && handoffIn && !pageAnim.running)
        finishHandoffIn()
    onScreenNameChanged: if (name)
        Popups.register(screenName, name, root)
    Component.onDestruction: if (name)
        Popups.unregister(screenName, name, root)
    // A live body may resize while opening. Fall out of the transition at its
    // new resting geometry rather than restarting or interrupting a handoff.
    function adoptSize() {
        if (!attached || !shown || handoffIn)
            return;
        if (!emerged)
            spring.settle();
        emerged = true;
    }
    onWidthChanged: adoptSize()
    onHeightChanged: adoptSize()
    Component.onCompleted: {
        if (name)
            Popups.register(screenName, name, root);
        pop = shown ? 1 : 0;
        if (attached && shown) {
            spring.retarget(0, width, height);
            spring.settle();
            emerged = true;
        }
    }

    visible: attached ? surfaceH > 0.5 : fade > 0.001
    opacity: attached ? 1 : fade
    scale: attached ? 1 : 0.96 + 0.04 * pop
    transform: Translate {
        x: root.attached ? 0 : root.slideX
        y: root.attached ? 0 : root.slideY
    }

    focus: shown && keyboard
    Keys.onEscapePressed: root.close()

    // Opening is just under critical — fast, with no bounce worth calling one
    // on a tall surface. Closing is critically damped and stiffer, so the
    // drawer is sucked back in rather than lingering.
    Spring {
        id: spring

        stiffness: root.shown || root.handoffOut ? 380 : 520
        damping: root.shown || root.handoffOut ? 34 : 46

        onSettledChanged: if (settled && root.shown)
            root.emerged = true
    }

    Anim {
        id: popAnim

        target: root
        property: "pop"
    }
    Anim {
        id: pageAnim

        target: root
        property: "page"
        to: 1
        type: Anim.Standard

        onFinished: {
            if (root.handoffOut)
                root.endHandoff();
            else if (root.emerged)
                root.finishHandoffIn();
        }
    }
    // The panel being handed to closed or handed on mid-switch: it now covers
    // this surface, so drop out at once rather than linger at its rect.
    Connections {
        target: root.handoffOut ? root.peer : null

        function onShownChanged() {
            if (root.peer && !root.peer.shown)
                root.endHandoff();
        }
        // The peer may not be positioned yet when the handoff starts, and a
        // live body can resize it: keep chasing its rect.
        function onXChanged() {
            root.retarget();
        }
        function onWidthChanged() {
            root.retarget();
        }
        function onHeightChanged() {
            root.retarget();
        }
    }
    Behavior on fade {
        Anim {
            type: Anim.Emphasized
            duration: Theme.animDurations[Anim.DefaultEffects]
        }
    }

    // Clips the body to the growing surface.
    Item {
        id: clipper

        x: root.attached ? root.surfaceX : 0
        width: root.attached ? root.surfaceW : root.width
        height: root.attached ? Math.min(root.surfaceH, root.height) : root.height
        clip: root.attached

        Item {
            id: inner

            // Mid-handoff the page rides centred in the moving surface.
            x: root.attached && root.handoff ? Math.round((clipper.width - root.width) / 2 + root.pageX) : -clipper.x
            // Pinned to the surface's bottom edge until it has fully emerged;
            // pages in a handoff stay put vertically and only slide across.
            y: root.attached && !root.handoff ? Math.min(0, root.surfaceH - root.height) : 0
            width: root.width
            height: root.height
            opacity: root.attached ? root.contentFade : 1

            // Only layered mid-transition; settled text renders natively.
            layer.enabled: root.attached && !root.handoff && root.contentFade > 0.001 && root.contentFade < 0.999
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                blurEnabled: true
                blurMax: 32
                blur: 1 - root.contentFade
            }
        }
    }
}
