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
// Both kinds bounce a little. A drawer overshoots its rest size by a fixed few
// pixels (damping is picked per open from the distance travelled, so a tall
// dashboard wobbles no more than a small popout) and on close pinches past its
// opener's width as it is sucked back in. A floating panel overshoots on the
// way in and winds up slightly before leaving.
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

    // Damping ratios for the current open/close, from tune().
    property real zetaH: 1
    property real zetaX: 1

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
    // Round the leading edge and hold the sides in until the drawer unfurls.
    readonly property bool opening: shown && attached && !emerged && !handoff
    readonly property real growth: !opening ? 1 : Math.max(0, Math.min(1,
        width > origin.width + 1 ? (_w - origin.width) / (width - origin.width) : reveal))
    readonly property real bloom: 4 * growth * (1 - growth)
    readonly property real thin: emerged ? 0 : Math.min(0.05, Math.abs(spring.vh) * 1.2e-5) + 0.12 * bloom
    // Overshoot stays within the island's span, so a drawer flush with its end
    // never bulges past it.
    readonly property real minX: parent ? Theme.islandInset - x : -Infinity
    readonly property real maxX: parent ? parent.width - Theme.islandInset - x : Infinity
    readonly property real _l: Math.max(minX, _x + _w * thin / 2)
    readonly property real _r: Math.min(maxX, _x + _w * (1 - thin / 2))
    readonly property real surfaceX: attached ? Math.round(_l) : 0
    readonly property real surfaceY: 0
    readonly property real surfaceW: attached ? Math.max(0, Math.round(_r) - Math.round(_l)) : width
    readonly property real surfaceH: attached ? Math.round(_h) : height
    readonly property real neck: emerged || !attached ? 0 : Math.min(1, Math.abs(spring.vh) / 2500) + bloom
    readonly property real surfaceRadius: radius + 20 * bloom

    readonly property real reveal: attached ? (height > 0 ? _h / height : 0) : Math.max(0, pop)
    readonly property real appear: Math.max(0, Math.min(1, (growth - 0.32) / 0.63))
    readonly property real contentFade: {
        if (handoffIn)
            return Math.max(0, Math.min(1, (page - 0.15) / 0.5));
        if (handoffOut)
            return Math.max(0, 1 - page / 0.35);
        if (shown)
            return appear * appear * (3 - 2 * appear);
        return Math.max(0, Math.min(1, (reveal - 0.35) / 0.45));
    }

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

    // Damping ratio that overshoots `travel` px by about `px`: a step response
    // overshoots by exp(-πζ/√(1-ζ²)) of its travel, solved here for ζ.
    function zetaFor(travel, px) {
        const f = Math.min(0.08, px / Math.max(1, Math.abs(travel)));
        const l = Math.log(f);
        return -l / Math.sqrt(Math.PI * Math.PI + l * l);
    }
    function tune() {
        const tx = shown ? 0 : origin.x;
        const tw = shown ? width : origin.width;
        zetaX = zetaFor(Math.max(Math.abs(tx - spring.x1), Math.abs(tx + tw - spring.x1 - spring.w)), shown ? 10 : 12);
        zetaH = zetaFor(height - spring.h, 14);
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
            popAnim.type = shown ? Anim.FastSpatial : Anim.Anticipate;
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
        tune();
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
    // Preserve velocity when live content changes size during an entrance.
    function adoptSize() {
        if (attached && shown && !emerged)
            retarget();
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
    scale: attached ? 1 : 0.9 + 0.1 * pop
    transform: Translate {
        x: root.attached ? 0 : root.slideX
        y: root.attached ? 0 : root.slideY
    }

    focus: shown && keyboard
    Keys.onEscapePressed: root.close()

    // Opening bounces by the few pixels tune() asked for. Closing is critically
    // damped and stiffer downwards, so the drawer is sucked back in rather than
    // lingering, while across it stays springy and pinches past its opener. A
    // panel handing over borrows its peer's spring, so the two surfaces coincide.
    Spring {
        id: spring

        readonly property bool borrow: root.handoffOut && root.peer !== null
        readonly property real kOpenH: root.handoffIn ? 420 : 270
        readonly property real kOpenX: root.handoffIn ? 520 : 315
        readonly property real kCloseX: 900

        stiffness: borrow ? root.peer.motion.stiffness : root.shown ? kOpenH : 520
        damping: borrow ? root.peer.motion.damping : root.shown ? 2 * root.zetaH * Math.sqrt(kOpenH) : 46
        stiffnessX: borrow ? root.peer.motion.stiffnessX : root.shown ? kOpenX : kCloseX
        dampingX: borrow ? root.peer.motion.dampingX : 2 * root.zetaX * Math.sqrt(root.shown ? kOpenX : kCloseX)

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
    // Leaving starts slow, so the wind-up shows before the panel fades.
    Behavior on fade {
        Anim {
            type: root.shown ? Anim.Emphasized : Anim.StandardAccel
            duration: Theme.animDurations[root.shown ? Anim.DefaultEffects : Anim.Anticipate]
        }
    }

    // Clips the body to the growing surface.
    Item {
        id: clipper

        x: root.attached ? root.surfaceX : 0
        width: root.attached ? root.surfaceW : root.width
        // Hold content above the curved edge while the drawer is narrow.
        readonly property real inset: root.opening ? Math.round(root.surfaceRadius * 0.42 * root.bloom) : 0
        height: root.attached ? Math.max(0, root.surfaceH - inset) : root.height
        clip: root.attached

        Item {
            id: inner

            // Mid-handoff the page rides centred in the moving surface.
            x: root.attached && root.handoff ? Math.round((clipper.width - root.width) / 2 + root.pageX) : -clipper.x
            // Reveal from the top on entry. On exit the body follows the retreating edge.
            y: {
                if (!root.attached || root.handoff)
                    return 0;
                const delta = root.surfaceH - root.height;
                if (delta >= 0)
                    return root.opening ? Math.min(7, delta / 2) : delta / 2;
                return root.opening ? Math.round(Math.max(delta, -root.slideDistance * (1 - root.growth))) : delta;
            }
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
