pragma ComponentBehavior: Bound
import QtQuick
import qs.Common

Rectangle {
    id: cal
    required property date now
    required property bool active
    readonly property date today: new Date(now.getFullYear(), now.getMonth(), now.getDate(), 12)
    property var hoveredDate: null
    property var picked: null
    readonly property date selected: picked ?? today
    readonly property int distance: Math.round((selected - today) / 86400000)
    readonly property int first: new Date(selected.getFullYear(), selected.getMonth(), 1).getDay()
    readonly property int days: new Date(selected.getFullYear(), selected.getMonth() + 1, 0).getDate()
    readonly property int rows: Math.max(5, Math.ceil((first + days) / 7))
    readonly property int week: Math.floor((first + selected.getDate() - 1) / 7)
    radius: 18
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.tint(Theme.card, Qt.alpha(Theme.accent, 0.115)) }
        GradientStop { position: 1; color: Theme.card }
    }

    function choose(date) {
        const delta = (date.getFullYear() - selected.getFullYear()) * 12 + date.getMonth() - selected.getMonth();
        hoveredDate = null;
        picked = date.getTime() === today.getTime() ? null : date;
        if (delta) {
            slide.from = Math.sign(delta) * 28;
            slide.restart();
            fade.restart();
        }
    }

    function moveMonth(step) {
        const y = selected.getFullYear(), m = selected.getMonth() + step;
        const last = new Date(y, m + 1, 0).getDate();
        choose(new Date(y, m, Math.min(selected.getDate(), last), 12));
    }

    onActiveChanged: if (active) picked = null

    WheelHandler {
        onWheel: event => {
            if (event.angleDelta.y)
                cal.moveMonth(event.angleDelta.y < 0 ? 1 : -1);
        }
    }

    Column {
        x: 15
        y: 10
        width: controls.x - x - 4
        spacing: 1
        StyledText {
            width: parent.width
            text: Qt.formatDate(cal.selected, "MMMM yyyy")
            font.pixelSize: 21
            font.weight: Font.Bold
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 15
        }
        StyledText {
            width: parent.width
            readonly property int days: Math.abs(cal.distance)
            readonly property string relative: !days ? "Today" : days === 1 ? (cal.distance > 0 ? "Tomorrow" : "Yesterday") : cal.distance > 0 ? "In " + days + " days" : days + " days ago"
            text: Qt.formatDate(cal.selected, "ddd, d MMM") + "  ·  " + relative
            font.pixelSize: 12
            color: Theme.accent
            elide: Text.ElideRight
        }
    }

    Row {
        id: controls
        anchors.right: parent.right
        anchors.rightMargin: 10
        y: 16
        spacing: 4
        Repeater {
            model: ["‹", "Today", "›"]
            delegate: StyledRect {
                id: button
                required property int index
                required property string modelData
                width: index === 1 ? 53 : 28
                height: 28
                radius: 14
                color: Qt.alpha(Theme.accent, index === 1 ? 0.16 : 0.07)
                StyledText {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: button.index === 1 ? 0 : -2
                    text: button.modelData
                    font.pixelSize: button.index === 1 ? 11 : 22
                    font.weight: Font.DemiBold
                    color: button.index === 1 ? Theme.accent : Theme.ink
                }
                StateLayer {
                    onClicked: button.index === 1 ? cal.choose(cal.today) : cal.moveMonth(button.index - 1)
                }
            }
        }
    }

    Row {
        x: 8
        y: 63
        Repeater {
            model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
            StyledText {
                required property int index
                required property string modelData
                width: grid.cellW
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: index === 0 || index === 6 ? Theme.base0E : Theme.inkDim
            }
        }
    }

    Item {
        x: 8
        y: 82
        width: parent.width - 16
        height: parent.height - y - 8
        clip: true

        Item {
            id: grid
            width: parent.width
            height: parent.height
            readonly property real cellW: width / 7
            readonly property real cellH: height / cal.rows
            Anim { id: slide; target: grid; property: "x"; to: 0; type: Anim.DefaultSpatial }
            Anim { id: fade; target: grid; property: "opacity"; from: 0.25; to: 1; type: Anim.DefaultEffects }

            StyledRect {
                width: parent.width
                height: grid.cellH - 2
                y: cal.week * grid.cellH + 1
                radius: height / 2
                color: Qt.alpha(Theme.accent, 0.09)
                Behavior on y { Anim { type: Anim.DefaultSpatial } }
            }
            PolarShape {
                width: Math.min(36, grid.cellH - 1)
                height: width
                x: (cal.selected.getDay() + 0.5) * grid.cellW - width / 2
                y: (cal.week + 0.5) * grid.cellH - height / 2
                lobes: 10
                amplitude: 0.065
                rotation: cal.selected.getDay() * 18
                scale: cal.active ? 1 : 0
                Behavior on x { Anim { type: Anim.DefaultSpatial } }
                Behavior on y { Anim { type: Anim.DefaultSpatial } }
                Behavior on rotation { Anim { type: Anim.DefaultSpatial } }
                Behavior on scale { Anim { type: Anim.SlowSpatial } }
            }

            Repeater {
                model: cal.rows * 7
                delegate: Item {
                    id: cell
                    required property int index
                    readonly property int day: index - cal.first + 1
                    readonly property bool inMonth: day >= 1 && day <= cal.days
                    readonly property date date: new Date(cal.selected.getFullYear(), cal.selected.getMonth(), day, 12)
                    readonly property bool chosen: day === cal.selected.getDate()
                    readonly property bool today: date.getTime() === cal.today.getTime()
                    width: grid.cellW
                    height: grid.cellH
                    x: (index % 7) * width
                    y: Math.floor(index / 7) * height

                    StyledRect {
                        anchors.centerIn: parent
                        width: Math.min(32, cell.height - 2)
                        height: width
                        radius: width / 2
                        color: hit.containsMouse && !cell.chosen ? Qt.alpha(Theme.accent, 0.16) : "transparent"
                        border.width: cell.today && !cell.chosen ? 1 : 0
                        border.color: Theme.accent
                    }
                    StyledText {
                        anchors.centerIn: parent
                        text: cell.date.getDate()
                        font.pixelSize: 13
                        font.weight: cell.chosen || cell.today ? Font.Bold : Font.Normal
                        color: cell.chosen ? Theme.accentInk : cell.today ? Theme.accent : cell.index % 7 === 0 || cell.index % 7 === 6 ? Theme.base0E : Theme.ink
                        opacity: cell.inMonth || cell.today || hit.containsMouse ? 1 : 0.38
                    }
                    MouseArea {
                        id: hit
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: cal.hoveredDate = cell.date
                        onExited: cal.hoveredDate = null
                        onClicked: cal.choose(cell.date)
                    }
                }
            }
        }
    }
}
