pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

Item {
    id: plot
    required property var hours
    required property int metric
    readonly property string unit: ["°", "%", " km/h", " UV"][metric]
    readonly property var values: hours.map(h => [h.temp, h.precipProb, h.windSpeed, h.uvIndex][metric])
    readonly property real low: metric === 0 ? Math.min(...values) - 1 : 0
    readonly property real high: metric === 1 ? 100 : Math.max(low + 3, ...values)
    readonly property real step: width / 6
    readonly property int focusIndex: Math.min(hours.length - 1, Math.max(0, Math.floor((view.contentX + pointer.mouseX) / step)))
    readonly property bool inspecting: pointer.containsMouse && !view.moving && focusIndex >= 0
    readonly property color accent: [Theme.accent, Theme.base0C, Theme.base0B, Theme.base0A][metric]

    function reset() {
        view.contentX = 0;
    }

    StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        font.pixelSize: 11
        color: plot.inspecting ? plot.accent : Theme.inkDim
        text: {
            const h = plot.hours[plot.focusIndex];
            if (!plot.inspecting || !h)
                return (plot.metric === 2 ? "Wind in km/h   ·   " : "") + "Scroll or drag for more hours";
            return h.time.slice(11) + "   ·   " + plot.values[plot.focusIndex] + plot.unit + "   ·   " + Weather.wmoInfo(h.weatherCode, h.isDay).desc;
        }
    }

    Flickable {
        id: view
        width: parent.width
        y: 20
        height: parent.height - y
        contentWidth: plot.hours.length * plot.step
        contentHeight: height
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        WheelHandler {
            onWheel: event => {
                const dy = event.pixelDelta.y || event.angleDelta.y / 120 * plot.step;
                if (dy) {
                    view.cancelFlick();
                    view.contentX = Math.max(0, Math.min(view.contentWidth - view.width, view.contentX - dy));
                }
            }
        }

        Canvas {
            id: line
            width: view.contentWidth
            height: 104
            property color ink: plot.accent
            onInkChanged: requestPaint()
            onPaint: {
                const c = getContext("2d");
                c.reset();
                if (!cells.count || !cells.itemAt(0))
                    return;
                c.beginPath();
                let last = cells.itemAt(0).valueY;
                c.moveTo(plot.step / 2, last);
                for (let i = 1; i < cells.count; ++i) {
                    const cell = cells.itemAt(i);
                    if (!cell)
                        return;
                    c.bezierCurveTo(cell.x, last, cell.x, cell.valueY, cell.x + plot.step / 2, cell.valueY);
                    last = cell.valueY;
                }
                c.strokeStyle = ink;
                c.lineWidth = 2;
                c.stroke();
                c.lineTo(width - plot.step / 2, height);
                c.lineTo(plot.step / 2, height);
                const wash = c.createLinearGradient(0, 16, 0, height);
                wash.addColorStop(0, Qt.alpha(ink, 0.36));
                wash.addColorStop(1, Qt.alpha(ink, 0));
                c.fillStyle = wash;
                c.fill();
            }
        }
        Repeater {
            id: cells
            model: plot.hours
            onItemAdded: line.requestPaint()
            delegate: Item {
                id: hour
                required property var modelData
                required property int index
                readonly property bool highlighted: plot.inspecting && plot.focusIndex === index
                readonly property var day: Weather.days.find(d => modelData.time.startsWith(d.key))
                readonly property bool sunrise: day?.sunrise.slice(0, 2) === modelData.time.slice(11, 13)
                readonly property bool sunset: day?.sunset.slice(0, 2) === modelData.time.slice(11, 13)
                property real valueY: 84 - 60 * ((plot.values[index] ?? 0) - plot.low) / (plot.high - plot.low)
                onValueYChanged: line.requestPaint()
                Behavior on valueY { Anim { type: Anim.Emphasized } }
                x: index * plot.step
                width: plot.step
                height: view.height
                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(hour.modelData.isDay ? Theme.base0A : Theme.base0E, hour.highlighted ? 0.15 : 0.045)
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: hour.valueY - height / 2
                    width: hour.highlighted ? 11 : 6
                    height: width
                    radius: width / 2
                    color: plot.accent
                    Behavior on width { Anim { type: Anim.FastSpatial } }
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: hour.valueY - 21
                    text: (plot.metric === 3 ? Number(plot.values[hour.index]).toFixed(1) : plot.values[hour.index]) + (plot.metric < 2 ? plot.unit : "")
                    font.weight: Font.DemiBold
                    font.pixelSize: 12
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 99
                    font.family: Theme.fontMono
                    font.pixelSize: 19
                    color: hour.modelData.isDay ? Theme.base0A : Theme.base0E
                    text: hour.sunrise || hour.sunset ? (hour.sunrise ? "󰖜" : "󰖛") : Weather.wmoInfo(hour.modelData.weatherCode, hour.modelData.isDay).icon
                    scale: hour.highlighted ? 1.2 : 1
                    transform: Translate {
                        y: (hour.sunrise || hour.sunset) && hour.highlighted ? -3 : 0
                        Behavior on y { Anim { type: Anim.DefaultSpatial } }
                    }
                    Behavior on scale { Anim { type: Anim.FastSpatial } }
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 125
                    text: hour.modelData.time.slice(11)
                    font.pixelSize: 11
                    color: hour.highlighted ? Theme.ink : Theme.inkDim
                }
            }
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
    }
    Rectangle {
        width: parent.width / 4
        height: 3
        radius: 2
        y: parent.height - 3
        x: view.contentX / 4
        color: Qt.alpha(plot.accent, 0.55)
    }
}
