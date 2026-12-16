pragma ComponentBehavior: Bound
pragma Singleton

// Lock screen state, shared so the IPC handler, the logind Lock signal and the
// surfaces themselves all drive one source of truth. The password buffer lives
// here too, so typing works no matter which monitor's surface has focus.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Singleton {
    id: root

    enum Status {
        Idle,
        Authenticating,
        Failed,
        Error,
        MaxTries
    }

    property bool locked: false
    // Authenticated and playing the exit; the session is still locked.
    property bool leaving: false
    property string buffer: ""
    property int status: LockState.Idle
    property string message: ""

    // The lock is useless — and a lockout — without its PAM stack, which only
    // exists after `security.pam.services.quickshell` is switched in. Until
    // then, hand off to swaylock rather than trapping the session.
    property bool pamReady: false
    readonly property var fallbackCmd: ["swaylock", "--screenshots", "--clock", "--indicator", "--effect-blur", "7x5", "--effect-vignette", "0.5:0.5", "--fade-in", "0.2"]

    signal shake
    // Raised by a surface on Enter; LockScreen owns the PamContext.
    signal submit

    function lock() {
        // A lock request mid-exit keeps the session locked.
        if (leaving) {
            leaveTimer.stop();
            leaving = false;
            buffer = "";
            status = LockState.Idle;
            message = "";
            return;
        }
        if (locked)
            return;
        if (!pamReady) {
            Quickshell.execDetached(root.fallbackCmd);
            return;
        }
        buffer = "";
        status = LockState.Idle;
        message = "";
        locked = true;
    }

    // The surfaces play their exit before the compositor is told; nothing
    // takes input meanwhile.
    function unlock() {
        if (!locked || leaving)
            return;
        leaving = true;
        buffer = "";
        status = LockState.Idle;
        leaveTimer.restart();
    }

    Timer {
        id: leaveTimer

        interval: 460
        onTriggered: {
            root.locked = false;
            root.leaving = false;
        }
    }

    FileView {
        path: "/etc/pam.d/quickshell"
        printErrors: false // absent until the NixOS switch; that is the signal
        // Watched, so a switch flips this in the running shell. Read once, a
        // shell started before the switch keeps falling back to swaylock until
        // it is restarted — which reads as the lock simply not working.
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.pamReady = true
        onLoadFailed: root.pamReady = false
    }

    // `loginctl lock-session` — which the power menu, the dashboard and any
    // idle daemon already call — only emits a D-Bus signal; something has to
    // listen for it, or those buttons would do nothing once hyprlock is gone.
    Process {
        running: true
        command: ["dbus-monitor", "--system", "type='signal',interface='org.freedesktop.login1.Session',member='Lock'", "type='signal',interface='org.freedesktop.login1.Session',member='Unlock'"]

        stdout: SplitParser {
            onRead: data => {
                if (data.includes("member=Lock"))
                    root.lock();
                else if (data.includes("member=Unlock"))
                    root.unlock();
            }
        }
    }
}
