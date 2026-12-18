pragma ComponentBehavior: Bound
pragma Singleton

// Notification server + state (mirrors ags AstalNotifd usage across
// NotificationCenter / NotificationPopups / the clock unread dot / DND tile).
//
// `list`  — all tracked notifications, newest first (the center).
// `popups`— transient stack that auto-hides after 5s (critical never hides).
//
// The center survives `qs kill; qs`: live notifications are snapshotted to
// XDG_STATE/quickshell/notifs.json (1s debounce) and reloaded as plain
// snapshot objects (live object methods are gone, so actions become no-ops).
// DND survives hot reloads via PersistentProperties.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.Services

Singleton {
    id: root

    // Aliased through PersistentProperties below, so DND survives hot reloads.
    property bool dnd: false
    property var list: [] // [{ n, time }], newest first, capped at maxList
    // Uncapped, this grows for the whole session and every entry pins a
    // notification object and its image.
    readonly property int maxList: 100
    property var popups: [] // [{ n, time }]
    // False until the state file has been folded in, so the restore itself
    // never triggers a save.
    property bool loaded: false

    readonly property int count: list.length

    // Any monitor showing a real fullscreen window (maximized does not count).
    function hasFullscreen() {
        return Hypr.anyFullscreen();
    }

    function visibleActions(n) {
        const out = [];
        for (const a of (n.actions || []))
            if (a.identifier !== "default" && (a.text || "").trim() !== "")
                out.push(a);
        return out;
    }

    function _removeFrom(arr, n) {
        return arr.filter(e => e.n !== n);
    }

    function dismiss(n) {
        try {
            n.dismiss();
        } catch (e) {}
    }
    // Drops every entry in one list update before dismissing. One dismiss per
    // update re-headed and unfolded folded groups mid-clear, adding rows whose
    // add transition raced the removal and stranded a card on screen.
    function dismissMany(ns) {
        const gone = new Set(ns);
        root.list = root.list.filter(e => !gone.has(e.n));
        root.popups = root.popups.filter(e => !gone.has(e.n));
        for (const n of ns)
            root.dismiss(n);
    }
    function clearAll() {
        root.dismissMany(root.list.map(e => e.n));
    }
    function toggleDnd() {
        root.dnd = !root.dnd;
    }

    function _drop(n) {
        root.list = root._removeFrom(root.list, n);
        root.popups = root._removeFrom(root.popups, n);
    }

    NotificationServer {
        id: server
        keepOnReload: false
        actionsSupported: true
        bodyMarkupSupported: true
        bodyImagesSupported: false
        imageSupported: true
        persistenceSupported: true

        onNotification: notif => {
            notif.tracked = true;
            const entry = {
                n: notif,
                time: Date.now()
            };

            // Prune the entry when the server closes the notification, with the
            // object captured here. This used to hang off a delegate in an
            // Instantiator that read `modelData` at signal time — undefined once
            // the delegate is recycled, so the handler threw and the
            // notification was never dropped from `list`.
            if (!root.list.some(e => e.n === notif) && notif.closed)
                notif.closed.connect(() => root._drop(notif));

            // center: replace if already present (same object on update), else prepend
            root.list = [entry].concat(root._removeFrom(root.list, notif)).slice(0, root.maxList);

            // Popups yield to fullscreen apps (they still land in the center);
            // critical breaks through so battery warnings reach a fullscreen game.
            const critical = notif.urgency === NotificationUrgency.Critical;
            if (!root.dnd && (critical || !root.hasFullscreen())) {
                if (!critical && notif.appName === "capture" && notif.summary.startsWith("Copied ") && !notif.body && !notif.actions.length) {
                    entry.islandScreens = Object.keys(Activities.bars).filter(name => Activities.bars[name]?.capable);
                    if (entry.islandScreens.length)
                        Activities.flash("󰄀", notif.summary);
                }
                root.popups = [entry].concat(root._removeFrom(root.popups, notif));
                if (!critical)
                    hideTimer.createObject(root, {
                        notif: notif
                    });
            }

            // A timed-out notification that was never shown still expires: the
            // client is saying the content is transient, not that it should wait.
            if (!critical && notif.expireTimeout > 0)
                expireTimer.createObject(root, {
                    notif: notif,
                    interval: notif.expireTimeout
                });
        }
    }

    // Transient popup auto-hide timers (only removes from the popup stack; the
    // notification stays in the center until dismissed).
    Component {
        id: hideTimer
        Timer {
            property var notif
            interval: 5000
            running: true
            onTriggered: {
                root.popups = root._removeFrom(root.popups, notif);
                destroy();
            }
        }
    }

    // Expiry. quickshell exposes the client's raw D-Bus expire_timeout in ms
    // (-1 = server's choice, 0 = never) and nothing else acts on it — libnotify
    // leaves the timeout to the server, so `notify-send -t 2000` used to sit in
    // the center for the whole session. Criticals are exempt, as in the popups.
    Component {
        id: expireTimer
        Timer {
            property var notif
            // Started explicitly: `interval` arrives with createObject, after a
            // declared `running: true` would already have fired it.
            Component.onCompleted: start()
            onTriggered: {
                // Already gone — dismissed, closed by the client, or dropped by a
                // reload — is fine: expire() is a no-op once the id is unknown.
                try {
                    notif.expire();
                } catch (e) {}
                destroy();
            }
        }
    }

    // ── persistence ────────────────────────────────────────────────────────
    Component {
        id: snapshotComp
        QtObject {
            property string summary: ""
            property string body: ""
            property string appName: ""
            property string appIcon: ""
            property string image: ""
            property int urgency: 1 // NotificationUrgency.Normal
            property var actions: []
            // Server-side tracking is gone for restored notifications, so
            // dismissal just drops them from the local list.
            function dismiss() {
                root._drop(this);
            }
        }
    }

    // Plain data URI images can be huge (screenshot bodies); beyond ~100k they
    // are not worth their JSON footprint.
    function _clipped(s, cap) {
        s = s || "";
        return s.length > cap ? "" : s;
    }

    // Quickshell image handles belong to the running notification server.
    function snapshotImage(url) {
        return String(url || "").startsWith("image://qsimage/") ? "" : root._clipped(url, 100000);
    }

    function _serialize() {
        return JSON.stringify(root.list.map(e => ({
                    time: e.time,
                    summary: (e.n.summary || "").slice(0, 4000),
                    body: (e.n.body || "").slice(0, 4000),
                    appName: e.n.appName || "",
                    appIcon: root._clipped(e.n.appIcon, 100000),
                    image: root.snapshotImage(e.n.image),
                    urgency: e.n.urgency === undefined ? 1 : e.n.urgency,
                    actions: (e.n.actions || []).filter(a => a.identifier !== "default" && (a.text || "").trim() !== "").map(a => ({
                                identifier: a.identifier || "",
                                text: a.text || ""
                            }))
                })));
    }

    Timer {
        id: saveTimer
        interval: 1000
        onTriggered: storage.setText(root._serialize())
    }

    onListChanged: {
        if (root.loaded)
            saveTimer.restart();
    }

    FileView {
        id: storage
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/quickshell/notifs.json"
        printErrors: false
        onLoaded: {
            let data = [];
            try {
                data = JSON.parse(text()) || [];
            } catch (e) {
                data = [];
            }
            const restored = data.filter(d => d && typeof d === "object").map(d => {
                const acts = (d.actions || []).map(a => ({
                            identifier: a.identifier || "",
                            text: a.text || "",
                            // Restored actions cannot reach the original server.
                            invoke: function () {}
                        }));
                return {
                    n: snapshotComp.createObject(root, {
                            summary: d.summary || "",
                            body: d.body || "",
                            appName: d.appName || "",
                            appIcon: d.appIcon || "",
                            image: root.snapshotImage(d.image),
                            urgency: d.urgency === undefined ? 1 : d.urgency,
                            actions: acts
                        }),
                    time: d.time || 0
                };
            });
            restored.sort((a, b) => b.time - a.time);
            root.list = restored.concat(root.list).slice(0, root.maxList);
            root.loaded = true;
        }
        onLoadFailed: err => {
            root.loaded = true;
            if (err === FileViewError.FileNotFound)
                Qt.callLater(() => storage.setText("[]"));
        }
    }

    // DND flips on hot reload otherwise. Aliasing (not a copy) means the
    // persisted value flows in when reload restores state and root writes
    // propagate back — no completion-order race.
    PersistentProperties {
        id: notifProps

        reloadableId: "notifs"

        property bool dnd: false

        onDndChanged: root.dnd = notifProps.dnd
    }

    Binding {
        target: notifProps
        property: "dnd"
        value: root.dnd
    }
}
