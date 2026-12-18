pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

Item {
    id: details
    required property int dayIndex
    required property var current
    readonly property var day: Weather.days[dayIndex]
    property int tab: 0
    property int metric: 0
    property int unfolded: -1
    readonly property int low: Math.min(...Weather.days.map(d => d.low))
    readonly property int high: Math.max(...Weather.days.map(d => d.high))
    readonly property real span: Math.max(1, high - low)

    function reset() {
        tab = 0;
        metric = 0;
        unfolded = -1;
        chart.reset();
    }

    component Switcher: StyledRect {
        id: bar
        required property var labels
        required property int selected
        signal choose(int option)
        width: details.width
        height: 34
        radius: 17
        color: Qt.alpha(Theme.ink, 0.055)
        StyledRect {
            width: (bar.width - 6) / bar.labels.length
            height: bar.height - 6
            x: 3 + bar.selected * width
            y: 3
            radius: height / 2
            color: bar.labels.length === 2 ? Theme.accent : Qt.alpha(Theme.accent, 0.18)
            Behavior on x { Anim { type: Anim.DefaultSpatial } }
        }
        Repeater {
            model: bar.labels
            delegate: Item {
                id: choice
                required property int index
                required property string modelData
                width: (bar.width - 6) / bar.labels.length
                height: bar.height
                x: 3 + index * width
                StyledText {
                    anchors.centerIn: parent
                    text: choice.modelData
                    font.weight: Font.DemiBold
                    font.pixelSize: 12
                    color: choice.index !== bar.selected ? Theme.inkDim : bar.labels.length === 2 ? Theme.accentInk : Theme.accent
                }
                StateLayer { radius: 16; onClicked: bar.choose(choice.index) }
            }
        }
    }

    Switcher {
        labels: ["Hourly", "7 days"]
        selected: details.tab
        onChoose: option => details.tab = option
    }

    Item {
        width: parent.width
        height: parent.height - 44
        y: 44
        opacity: details.tab === 0 ? 1 : 0
        visible: opacity > 0
        enabled: details.tab === 0
        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Switcher {
            labels: ["Temp °C", "Rain %", "Wind", "UV"]
            selected: details.metric
            onChoose: option => details.metric = option
        }
        ForecastChart {
            id: chart
            y: 42
            width: parent.width
            height: 169
            hours: details.dayIndex ? details.day?.hours ?? [] : Weather.upcoming
            metric: details.metric
        }
        Grid {
            y: 229
            columns: 2
            spacing: 7
            Repeater {
                model: details.current && details.day ? [
                    ["Humidity", details.current.humidity + "%", "󰖎"],
                    ["Wind", details.current.windSpeed + " km/h " + Weather.windDirToCompass(details.current.windDir), "󰖝"],
                    ["UV index", details.current.uvIndex.toFixed(1), "󰓅"],
                    ["Sunrise  /  Sunset", details.day.sunrise + "  /  " + details.day.sunset, "󰖜"]
                ] : []
                delegate: StyledRect {
                    id: tile
                    required property var modelData
                    width: (details.width - 7) / 2
                    height: 59
                    radius: 13
                    color: Qt.alpha(Theme.accent, 0.075)
                    StyledIcon {
                        x: 10
                        y: 9
                        text: tile.modelData[2]
                        color: Theme.accent
                        font.pixelSize: 14
                    }
                    StyledText {
                        x: 30
                        y: 8
                        text: tile.modelData[0]
                        font.pixelSize: 11
                        color: Theme.inkDim
                    }
                    StyledText {
                        x: 12
                        y: 27
                        text: tile.modelData[1]
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }

    Column {
        y: 42
        width: parent.width
        opacity: details.tab === 1 ? 1 : 0
        visible: opacity > 0
        enabled: details.tab === 1
        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Repeater {
            model: Weather.days
            delegate: StyledRect {
                id: row
                required property var modelData
                required property int index
                readonly property bool open: details.unfolded === index
                readonly property real barStart: (modelData.low - details.low) / details.span
                width: details.width
                height: details.unfolded < 0 ? 51 : open ? 137 : 37
                transform: Rise {
                    id: arrival
                    distance: 12
                    delay: row.index * 34
                }
                Connections {
                    target: details
                    function onTabChanged() {
                        if (details.tab === 1)
                            arrival.anim.restart();
                    }
                }
                radius: 12
                clip: true
                color: Qt.alpha(Theme.accent, open ? 0.11 : index === details.dayIndex ? 0.06 : 0)
                Behavior on height { Anim { type: Anim.Emphasized } }
                Item {
                    width: parent.width
                    height: 35
                    y: details.unfolded < 0 ? 8 : 1
                    Behavior on y { Anim { type: Anim.Emphasized } }
                    StyledText {
                        x: 9
                        y: 9
                        text: row.index ? Qt.formatDate(row.modelData.date, "ddd d") : "Today"
                        font.weight: Font.DemiBold
                        color: row.index === details.dayIndex ? Theme.accent : Theme.ink
                    }
                    StyledIcon {
                        x: 65
                        y: 7
                        text: Weather.wmoInfo(row.modelData.weatherCode, true).icon
                        color: row.modelData.rain >= 30 ? Theme.accent : Theme.base0A
                        font.pixelSize: 17
                    }
                    StyledText {
                        x: 87
                        y: 11
                        text: row.modelData.rain ? row.modelData.rain + "%" : ""
                        color: Theme.accent
                        font.pixelSize: 10
                    }
                    StyledText {
                        x: 117
                        width: 28
                        y: 9
                        horizontalAlignment: Text.AlignRight
                        text: row.modelData.low + "°"
                        color: Theme.inkDim
                    }
                    Rectangle {
                        id: track
                        x: 152
                        y: 15
                        width: row.width - x - 44
                        height: 6
                        radius: 3
                        color: Theme.base02
                        Rectangle {
                            x: row.barStart * track.width
                            width: Math.min(1, arrival.progress) * Math.max(5, (row.modelData.high - row.modelData.low) / details.span * track.width)
                            height: 6
                            radius: 3
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.accent }
                                GradientStop { position: 0.65; color: Theme.base0A }
                                GradientStop { position: 1; color: Theme.base09 }
                            }
                        }
                        Rectangle {
                            visible: row.index === 0
                            x: Math.min(1, Math.max(0, ((Weather.current?.temp ?? 0) - details.low) / details.span)) * track.width - 5
                            y: -2
                            width: 10
                            height: 10
                            radius: 5
                            color: Theme.ink
                            border.color: Theme.card
                            border.width: 2
                        }
                    }
                    StyledText {
                        x: track.x + track.width + 8
                        y: 9
                        text: row.modelData.high + "°"
                        font.weight: Font.DemiBold
                    }
                }
                Column {
                    y: 40
                    visible: row.height > 36
                    spacing: 6
                    width: parent.width
                    Row {
                        Repeater {
                            model: [0, 4, 8, 12, 16, 20]
                            delegate: Column {
                                id: mini
                                required property int modelData
                                readonly property var hour: row.modelData.hours[modelData]
                                width: row.width / 6
                                StyledText { anchors.horizontalCenter: parent.horizontalCenter; text: mini.hour.time.slice(11); color: Theme.inkDim; font.pixelSize: 10 }
                                StyledIcon { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.wmoInfo(mini.hour.weatherCode, mini.hour.isDay).icon; color: Theme.accent }
                                StyledText { anchors.horizontalCenter: parent.horizontalCenter; text: mini.hour.temp + "°"; font.weight: Font.DemiBold }
                            }
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: row.modelData.total + " mm   ·   " + row.modelData.wind + " km/h   ·   UV " + row.modelData.uv.toFixed(1)
                        font.pixelSize: 11
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Sunrise " + row.modelData.sunrise + "     Sunset " + row.modelData.sunset
                        color: Theme.inkDim
                        font.pixelSize: 11
                    }
                }
                StateLayer { onClicked: details.unfolded = row.open ? -1 : row.index }
            }
        }
    }
}
