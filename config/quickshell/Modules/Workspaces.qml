pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Common

// Per-monitor workspace numbers. A pill sits behind the row, and the accent
// indicator marks the focused one; its leading and trailing edges animate at
// different speeds, so it stretches into a trail as it moves and settles back.
// Hyprland IPC again since quickshell 0.3.2 parses 0.56's workspace addresses;
// the ext-workspace-v1 stand-in used until then failed to activate some
// workspaces ("Windowset cannot be activated"). This Hyprland runs
// configType = "lua", hence the Lua expression in the wheel dispatch.

Item {
    id: root

    required property string screenName

    required property real maxWidth
    readonly property int pitch: 26
    readonly property int extra: 10
    readonly property int count: Math.min(slots.length, Math.max(1, Math.floor((maxWidth - extra - 4) / pitch)))
    readonly property int first: Math.min(slots.length - count, Math.max(0, activeIdx - Math.floor(count / 2)))

    // Hyprland only keeps a workspace alive while it holds windows or is
    // focused, so everything it reports here is worth a slot. Special
    // workspaces (negative ids) stay off the bar.
    readonly property var slots: Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor?.name === root.screenName).sort((a, b) => a.id - b.id)

    readonly property int activeIdx: {
        for (let i = 0; i < root.slots.length; i++)
            if (root.slots[i].active)
                return i;
        return -1;
    }

    implicitWidth: slots.length ? Math.min(maxWidth, count * pitch + extra + 4) : 0
    implicitHeight: 24
    clip: true

    StyledRect {
        anchors.fill: parent
        radius: height / 2
        color: Theme.base01
    }

    Item {
        readonly property int selected: Math.max(0, root.activeIdx) * root.pitch
        x: 2 - root.first * root.pitch
        width: root.slots.length * root.pitch + root.extra
        height: root.height
        Behavior on x { Anim { type: Anim.DefaultEffects } }

        StyledRect {
            property real leading: parent.selected
            property real trailing: parent.selected
            visible: root.activeIdx >= 0
            x: Math.min(leading, trailing)
            width: Math.abs(leading - trailing) + root.pitch + root.extra
            height: 20
            radius: 10
            color: Theme.accent
            anchors.verticalCenter: parent.verticalCenter
            Behavior on leading { Anim { type: Anim.FastSpatial } }
            Behavior on trailing { Anim { type: Anim.DefaultSpatial } }
        }

        Repeater {
            model: ScriptModel {
                values: root.slots
            }

            delegate: StyledRect {
                id: slot

                required property var modelData

                readonly property bool active: modelData?.active ?? false
                readonly property bool isUrgent: modelData?.urgent ?? false

                required property int index
                x: index * root.pitch + (root.activeIdx >= 0 && index > root.activeIdx ? root.extra : 0)
                y: 2
                width: root.pitch + (active ? root.extra : 0)
                Behavior on x { Anim { type: Anim.FastEffects } }
                Behavior on width { Anim { type: Anim.FastEffects } }
                height: 20
                radius: 10
                // The pills behind paint occupied and active; only urgent needs
                // its own surface here.
                color: !active && isUrgent ? Theme.alertBg : "transparent"

                StyledText {
                    anchors.centerIn: parent
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    font.weight: slot.active ? Font.Bold : Font.Medium
                    text: slot.modelData?.name ?? ""
                    color: {
                        if (slot.active)
                            return Theme.accentInk;
                        if (slot.isUrgent)
                            return Theme.base08;
                        if (slotState.containsMouse)
                            return Theme.ink;
                        return Theme.inkDim;
                    }
                }
                StateLayer {
                    id: slotState

                    color: slot.active ? Theme.accentInk : Theme.ink
                    onClicked: slot.modelData?.activate()
                }
            }
        }
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + (event.angleDelta.y < 0 ? "e+1" : "e-1") + "\" })");
        }
    }
}
