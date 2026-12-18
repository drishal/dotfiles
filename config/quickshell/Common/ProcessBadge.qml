pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Common

StyledRect {
    id: badge
    required property string processName
    readonly property string key: processName.replace(/^\[|\]$/g, "").replace(/^\./, "").replace(/-wrapped$/, "")
    readonly property color tint: [Theme.accent, Theme.base0C, Theme.base0E, Theme.base09][(key.charCodeAt(0) || 0) % 4]
    width: 28
    height: width
    radius: width * 0.32
    color: Qt.alpha(tint, 0.12)
    Image {
        id: icon
        anchors.centerIn: parent
        width: badge.width * 0.69
        height: width
        sourceSize.width: 40
        sourceSize.height: 40
        fillMode: Image.PreserveAspectFit
        source: {
            if (!badge.key || badge.processName.startsWith("["))
                return "";
            const app = DesktopEntries.heuristicLookup(badge.key === "zen" ? "zen-beta" : badge.key);
            return Quickshell.iconPath(app?.icon || badge.key, true);
        }
    }
    StyledText {
        anchors.centerIn: parent
        visible: icon.status !== Image.Ready
        text: badge.key.charAt(0).toUpperCase()
        color: badge.tint
        font.pixelSize: 12
        font.weight: Font.Bold
    }
}
