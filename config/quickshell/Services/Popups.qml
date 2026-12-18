pragma ComponentBehavior: Bound
pragma Singleton

// Per-monitor popup state (mirrors ags lib/windows.ts). At most one of the
// exclusive popups is open per screen at a time; opening one closes the others
// on the same monitor. Bar buttons and the popups themselves live in the same
// quickshell process, so this shared singleton replaces the ags per-monitor
// window toggling — no IPC needed.

import QtQuick
import Quickshell

Singleton {
    id: root

    // The exclusive group. Transient surfaces (volume OSD, notification
    // popups) are not tracked here.
    readonly property var group: ["dashboard", "activities", "notes", "powermenu", "clipboard", "processes", "cheatsheet", "overview", "network", "stats", "battery"]

    // screenName -> currently open popup name ("" = none). Reassigned wholesale
    // on every change so bindings referencing openByScreen re-evaluate.
    property var openByScreen: ({})
    // screenName -> rect (window coordinates) of the bar item that opened the
    // current popup, so the panel can grow out of it. Not a binding source.
    property var originByScreen: ({})

    // What was open before the current popup, when one replaced another
    // directly; lets the two panels hand one surface over.
    property var previousByScreen: ({})
    // "screen/name" -> Panel, so a handoff can read the other panel's geometry.
    property var panels: ({})

    function register(screenName, name, panel) {
        root.panels[screenName + "/" + name] = panel;
    }
    function unregister(screenName, name, panel) {
        if (root.panels[screenName + "/" + name] === panel)
            delete root.panels[screenName + "/" + name];
    }
    function panelFor(screenName, name) {
        return name ? (root.panels[screenName + "/" + name] || null) : null;
    }
    function previousFor(screenName) {
        return root.previousByScreen[screenName] || "";
    }
    function originFor(screenName) {
        return root.originByScreen[screenName] || null;
    }
    function _origin(screenName, origin) {
        root.originByScreen[screenName] = origin || null;
    }

    function current(screenName) {
        return root.openByScreen[screenName] || "";
    }
    function isOpen(name, screenName) {
        return root.current(screenName) === name;
    }
    function _set(screenName, name) {
        root.previousByScreen[screenName] = root.current(screenName);
        const next = Object.assign({}, root.openByScreen);
        next[screenName] = name;
        root.openByScreen = next;
    }
    function open(name, screenName, origin) {
        root._origin(screenName, origin);
        root._set(screenName, name);
    }
    function close(name, screenName) {
        if (root.current(screenName) === name)
            root._set(screenName, "");
    }
    function closeAll(screenName) {
        root._set(screenName, "");
    }
    function toggle(name, screenName, origin) {
        root._origin(screenName, origin);
        root._set(screenName, root.current(screenName) === name ? "" : name);
    }
}
