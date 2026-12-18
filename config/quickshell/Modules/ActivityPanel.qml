pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

Panel {
    id: drawer
    name: "activities"
    width: 382
    height: content.implicitHeight + 24
    keyboard: true
    slideFrom: Qt.TopEdge

    component Button: StyledRect {
        id: button
        required property string label
        property bool primary: false
        signal clicked
        height: 32
        radius: 16
        color: primary ? Theme.base0A : Qt.alpha(Theme.ink, 0.075)
        StyledText {
            anchors.centerIn: parent
            text: button.label
            color: button.primary ? Theme.accentInk : Theme.ink
            font.weight: Font.DemiBold
            font.pixelSize: 12
        }
        StateLayer { onClicked: button.clicked() }
    }

    Column {
        id: content
        x: 12
        y: 12
        width: parent.width - 24
        spacing: 10

        NowPlaying {
            width: parent.width
            visible: !!player
            // Keep the opening height stable so Panel.adoptSize() does not skip the spring.
            player: Players.active
            live: drawer.shown && !!player
            onRaised: drawer.close()
        }

        StyledRect {
            visible: Activities.task !== ""
            width: parent.width
            height: 48
            radius: 14
            color: Qt.alpha(Theme.accent, 0.09)
            StyledText {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 114
                text: Activities.task + "   " + Activities.progress + "%"
                elide: Text.ElideRight
            }
            Button {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 80
                label: "Dismiss"
                onClicked: Activities.task = ""
            }
        }

        Rectangle {
            width: parent.width
            height: 102
            radius: 16
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.tint(Theme.card, Qt.alpha(Theme.base0A, 0.13)) }
                GradientStop { position: 1; color: Theme.card }
            }
            Row {
                x: 15
                y: 16
                spacing: 9
                StyledIcon { text: "󰔛"; color: Theme.base0A; font.pixelSize: 18 }
                StyledText { text: "Focus timer"; font.pixelSize: 16; font.weight: Font.Bold }
            }
            RollingText {
                anchors.right: parent.right
                anchors.rightMargin: 16
                y: 13
                text: Activities.remaining ? Activities.countdown : ""
                pixelSize: 21
                color: Theme.base0A
                weight: Font.Bold
            }
            Row {
                x: 12
                y: 54
                spacing: 6
                visible: !Activities.remaining
                Repeater {
                    model: [5, 15, 25, 45]
                    Button {
                        required property int modelData
                        label: modelData + " min"
                        width: 79
                        primary: modelData === 25
                        onClicked: Activities.start(modelData * 60)
                    }
                }
            }
            Row {
                x: 12
                y: 54
                spacing: 6
                visible: Activities.remaining > 0
                Button { width: 164; label: Activities.running ? "Pause" : "Resume"; primary: true; onClicked: Activities.pauseResume() }
                Button { width: 164; label: "Cancel"; onClicked: Activities.cancel() }
            }
        }
    }
}
