pragma ComponentBehavior: Bound
import QtQuick
import qs.Common

StyledRect {
    id: button
    required property string glyph
    required property string hint
    property color ink: Theme.inkDim
    signal hintChangedByMouse(string message)
    signal triggered
    width: 29
    height: 29
    radius: 10
    color: hover.containsMouse ? Qt.alpha(ink, 0.16) : "transparent"
    StyledIcon {
        anchors.centerIn: parent
        inkCentered: true
        text: button.glyph
        color: button.ink
        font.pixelSize: 15
    }
    StateLayer {
        id: hover
        onClicked: button.triggered()
        onContainsMouseChanged: button.hintChangedByMouse(containsMouse ? button.hint : "")
    }
}
