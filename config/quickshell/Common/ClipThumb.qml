pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs.Services
import qs.Common

ClippingRectangle {
    id: root
    required property var entry
    property bool active: true
    property string image: ""
    property string loaded: ""
    readonly property string key: active && entry?.isImage ? entry.id : ""
    color: Theme.base02
    radius: 11
    onKeyChanged: delay.restart()
    Timer {
        id: delay
        interval: 75
        onTriggered: {
            const key = root.key;
            if (!key || key === root.loaded)
                return;
            Clip.run("thumb", key, root.entry.imageType, data => {
                if (root && key === root.key && data) {
                    root.image = data;
                    root.loaded = key;
                }
            });
        }
    }
    StyledIcon { anchors.centerIn: parent; text: "󰋩"; color: Theme.accent }
    Image {
        anchors.fill: parent
        source: root.loaded === root.key ? root.image : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
    }
}
