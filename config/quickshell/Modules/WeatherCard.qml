pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

Rectangle {
    id: card
    required property bool active
    required property real progress
    required property int preview
    property bool expanded: false
    property int chosen: 0
    readonly property int dayIndex: expanded ? chosen : preview
    readonly property var forecast: Weather.days[dayIndex]
    readonly property var current: dayIndex ? forecast?.hours[12] : Weather.current
    readonly property string heading: dayIndex && forecast ? Qt.formatDate(forecast.date, "ddd d MMM") + " · Noon" : Weather.locationName
    readonly property bool dusk: !dayIndex && !!forecast && Weather.upcoming[0]?.time.slice(11, 13) === forecast.sunset.slice(0, 2)
    clip: true
    onActiveChanged: if (!active) expanded = false

    function expand() {
        chosen = preview;
        if (details.item)
            details.item.reset();
        expanded = true;
    }

    readonly property bool ready: Weather.status === "ready" && !!current
    readonly property int code: current?.weatherCode ?? 0
    readonly property bool day: current?.isDay ?? true
    readonly property bool snow: (code >= 71 && code <= 77) || code === 85 || code === 86
    readonly property bool wet: code >= 51 && !snow
    readonly property color tint: !day ? Theme.base0E : wet || code >= 3 ? Theme.accent : Theme.base0A
    radius: 18
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.tint(Theme.card, Qt.alpha(card.dusk ? Theme.base09 : card.tint, 0.15 + card.progress * 0.11)) }
        GradientStop { position: 0.72; color: Qt.tint(Theme.card, Qt.alpha(Theme.accent, 0.055)) }
        GradientStop { position: 1; color: Theme.card }
    }

    StyledText {
        anchors.centerIn: parent
        visible: !card.ready
        text: Weather.status === "error" ? "Weather unavailable" : "Loading weather…"
        color: Theme.inkDim
    }

    Item {
        anchors.fill: parent
        visible: card.ready

        StyledText {
            id: city
            x: 16 + 28 * card.progress
            y: 11
            width: parent.width - 138
            text: card.heading + (Weather.stale ? " · offline" : "")
            elide: Text.ElideRight
            font.pixelSize: 12
            font.weight: Font.DemiBold
            color: card.tint
        }
        StyledText {
            id: temp
            x: 14
            y: 25 + 6 * card.progress
            text: (card.current?.temp ?? "") + "°"
            font.pixelSize: 42 + 6 * card.progress
            font.weight: Font.Bold
        }
        Column {
            x: temp.x + temp.width + 10
            y: 34 + 9 * card.progress
            width: sky.x - x + 22
            spacing: 2
            StyledText {
                width: parent.width
                elide: Text.ElideRight
                text: Weather.wmoInfo(card.code, card.day).desc
                font.weight: Font.DemiBold
            }
            StyledText {
                text: "Feels like " + (card.current?.feelsLike ?? "") + "°"
                font.pixelSize: 12
                color: Theme.inkDim
            }
        }

        Canvas {
            id: sky
            anchors.right: parent.right
            anchors.rightMargin: 8 + card.progress * 13
            width: Math.round(106 + card.progress * 19)
            height: Math.round(82 + card.progress * 15)
            y: 6 * card.progress
            property real phase: 0
            FrameAnimation {
                running: card.active && card.visible && card.ready
                onTriggered: {
                    sky.phase += Math.min(frameTime, 0.05);
                    sky.requestPaint();
                }
            }
            onPaint: {
                const c = getContext("2d");
                c.reset();
                c.scale(width / 106, height / 82);
                function disk(x, y, r, color) {
                    c.fillStyle = color;
                    c.beginPath();
                    c.arc(x, y, r, 0, 2 * Math.PI);
                    c.fill();
                }
                const t = phase;
                if (card.day && card.code < 2) {
                    for (let i = 0; i < 5; i++) {
                        const rise = (t * 0.08 + i / 5) % 1;
                        disk(14 + i * 19 + 3 * Math.sin(i + t), 75 - rise * 66, 1.2, Qt.alpha(Theme.base0A, Math.sin(rise * Math.PI) * 0.65));
                    }
                }
                if (card.dusk) {
                    const glow = c.createLinearGradient(0, 10, 0, 80);
                    glow.addColorStop(0, Qt.alpha(Theme.base0E, 0.12));
                    glow.addColorStop(1, Qt.alpha(Theme.base09, 0.45));
                    disk(55, 41, 38, glow);
                }
                if (card.code >= 95 && t % 7 < 0.35)
                    disk(54, 40, 38, Qt.alpha(Theme.base0A, 0.15 * Math.sin(Math.PI * (t % 7) / 0.35)));
                if (!card.day && card.code < 3 && t % 11 < 1) {
                    const f = t % 11;
                    disk(10 + 80 * f, 3 + 28 * f, 1.5, Qt.alpha(Theme.ink, Math.sin(f * Math.PI)));
                }
                const cloudy = card.code > 0;
                const x = cloudy ? 65 : 55;
                const y = (cloudy ? 31 : 40) + 1.6 * Math.sin(t * 1.4);
                const light = card.day ? Theme.base0A : Theme.base0E;
                if (card.code < 3) {
                    disk(x, y, 35, Qt.alpha(light, 0.07));
                    disk(x, y, 27, Qt.alpha(light, 0.11));
                    if (card.day) {
                        c.save();
                        c.translate(x, y);
                        c.rotate(t * 0.12);
                        for (let i = 0; i < 12; i++) {
                            c.rotate(Math.PI / 6);
                            c.fillStyle = light;
                            c.beginPath();
                            c.roundedRect(-2, -30, 4, 8, 2, 2);
                            c.fill();
                        }
                        c.restore();
                        disk(x, y, 18, light);
                        disk(x - 5, y - 6, 8, Qt.alpha(Theme.ink, 0.2));
                    } else {
                        disk(x, y, 21, light);
                        c.globalCompositeOperation = "destination-out";
                        disk(x + 9, y - 7, 18, "white");
                        c.globalCompositeOperation = "source-over";
                    }
                }
                for (let i = 0; i < 4; i++) {
                    const sx = [15, 88, 23, 91][i], sy = [32, 17, 63, 53][i];
                    c.fillStyle = Qt.alpha(light, 0.6 + 0.35 * Math.sin(t * 2 + i));
                    c.fillRect(sx - 3, sy, 7, 1);
                    c.fillRect(sx, sy - 3, 1, 7);
                }
                if (cloudy) {
                    const dx = 5 * Math.sin(t * 0.8);
                    const h = card.code < 3 ? 55 : 43;
                    const cloud = Theme.ink;
                    if (card.code >= 3) {
                        const drift = 7 * Math.sin(t * 0.45);
                        disk(65 + drift, 28, 14, Theme.inkDim);
                        disk(78 + drift, 33, 9, Theme.inkDim);
                        c.fillRect(65 + drift, 32, 13, 10);
                    }
                    disk(30 + dx, h, 11, cloud);
                    disk(48 + dx, h - 7, 18, cloud);
                    disk(66 + dx, h - 1, 12, cloud);
                    c.fillStyle = cloud;
                    c.fillRect(30 + dx, h, 36, 11);
                    if (card.wet || card.snow) {
                        for (let i = 0; i < 6; i++) {
                            const drop = (t * (card.snow ? 0.55 : 1.35) + i * 0.37) % 1;
                            c.globalAlpha = 1 - drop * drop;
                            if (card.snow)
                                disk(28 + i * 9 + Math.sin(t + i) * 3, 57 + drop * 21, 2, cloud);
                            else {
                                if (drop > 0.8) {
                                    const splash = (drop - 0.8) * 5;
                                    for (const side of [-1, 1])
                                        disk(25 + i * 9 + side * splash * 4, 78 - Math.sin(splash * Math.PI) * 3, 1, Theme.accent);
                                    continue;
                                }
                                c.beginPath();
                                c.strokeStyle = Theme.accent;
                                c.lineWidth = 2;
                                c.moveTo(30 + i * 9 - drop * 3, 56 + drop * 19);
                                c.lineTo(28 + i * 9 - drop * 3, 62 + drop * 19);
                                c.stroke();
                            }
                        }
                    } else if (card.code >= 45) {
                        c.fillStyle = Qt.alpha(cloud, 0.45);
                        c.fillRect(21 - dx, 60, 56, 2);
                        c.fillRect(32 + dx, 67, 48, 2);
                    }
                }
            }
        }
        StyledText {
            x: 16
            y: 76 + 16 * card.progress
            text: "↑ " + (card.forecast?.high ?? "") + "°    ↓ " + (card.forecast?.low ?? "") + "°"
            color: Theme.inkDim
            font.pixelSize: 12
        }
        StyledText {
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: 76 + 16 * card.progress
            text: (card.current?.precipitation ?? 0) + " mm rain" + (card.progress < 0.1 ? "   ↗" : "")
            color: Theme.inkDim
            font.pixelSize: 12
        }

        Item {
            id: chart
            opacity: Math.max(0, 1 - card.progress * 3)
            visible: opacity > 0
            x: 10
            y: 100
            width: parent.width - 20
            height: parent.height - y - 36
            readonly property var hours: card.dayIndex ? card.forecast?.hours.slice(13, 18) ?? [] : Weather.upcoming.slice(1, 6)
            readonly property real step: width / Math.max(1, hours.length)
            readonly property var points: {
                const temps = hours.map(h => h.temp);
                const lo = Math.min(...temps), hi = Math.max(...temps);
                return temps.map((v, i) => Qt.point((i + 0.5) * step, 27 + ((hi + lo) / 2 - v) * 16 / Math.max(4, hi - lo)));
            }
            onPointsChanged: curve.requestPaint()
            Item {
                clip: true
                width: card.active ? chart.width : 0
                height: parent.height
                Behavior on width { Anim { type: Anim.EmphasizedExtraLarge } }
                Canvas {
                    id: curve
                    width: chart.width
                    height: chart.height
                    property color ink: Theme.accent
                    onInkChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d");
                        c.reset();
                        const p = chart.points;
                        if (!p.length)
                            return;
                        c.beginPath();
                        c.moveTo(p[0].x, p[0].y);
                        for (let i = 1; i < p.length; i++) {
                            const mid = (p[i - 1].x + p[i].x) / 2;
                            c.bezierCurveTo(mid, p[i - 1].y, mid, p[i].y, p[i].x, p[i].y);
                        }
                        c.strokeStyle = ink;
                        c.lineWidth = 2;
                        c.stroke();
                        c.lineTo(p[p.length - 1].x, 53);
                        c.lineTo(p[0].x, 53);
                        const wash = c.createLinearGradient(0, 15, 0, 53);
                        wash.addColorStop(0, Qt.alpha(ink, 0.28));
                        wash.addColorStop(1, Qt.alpha(ink, 0));
                        c.fillStyle = wash;
                        c.fill();
                        for (const point of p) {
                            c.beginPath();
                            c.arc(point.x, point.y, 3, 0, Math.PI * 2);
                            c.fillStyle = ink;
                            c.fill();
                        }
                    }
                }
            }
            Repeater {
                model: chart.hours
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: chart.step
                    x: index * width
                    height: chart.height
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (chart.points[parent.index]?.y ?? 0) - 20
                        text: parent.modelData.temp + "°"
                        font.weight: Font.DemiBold
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 43
                        text: Weather.wmoInfo(parent.modelData.weatherCode, parent.modelData.isDay).icon
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                        color: parent.modelData.isDay ? Theme.base0A : Theme.base0E
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 65
                        text: parent.modelData.time.slice(11, 16)
                        font.pixelSize: 11
                        color: Theme.inkDim
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 79
                        visible: parent.modelData.precipProb > 0
                        text: parent.modelData.precipProb + "%"
                        font.pixelSize: 10
                        color: Theme.accent
                    }
                }
            }
        }

        Row {
            opacity: chart.opacity
            visible: opacity > 0
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 7
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6
            Repeater {
                model: card.current ? ["Humidity " + card.current.humidity + "%", card.current.windSpeed + " km/h " + Weather.windDirToCompass(card.current.windDir), "UV " + card.current.uvIndex.toFixed(1)] : []
                StyledRect {
                    required property string modelData
                    width: label.implicitWidth + 20
                    height: 25
                    radius: 12
                    color: Qt.alpha(Theme.accent, 0.09)
                    StyledText {
                        id: label
                        anchors.centerIn: parent
                        text: parent.modelData
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                }
            }
        }

        Loader {
            id: details
            active: card.expanded || card.progress > 0.6
            x: 12
            y: 122
            width: parent.width - 24
            height: parent.height - y
            sourceComponent: ForecastDetails {
                dayIndex: card.dayIndex
                current: card.current
            }
            opacity: Math.max(0, (card.progress - 0.6) / 0.4)
            visible: opacity > 0
            enabled: card.expanded
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: !card.expanded
        cursorShape: Qt.PointingHandCursor
        onClicked: card.ready ? card.expand() : Weather.fetchNow()
    }
    Row {
        x: 7
        y: 4
        spacing: card.width - 74
        visible: card.expanded
        Repeater {
            model: ["‹", "↻"]
            delegate: StyledRect {
                id: button
                required property int index
                required property string modelData
                width: 30
                height: 30
                radius: 15
                color: Qt.alpha(Theme.ink, 0.08)
                StyledText {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: button.index ? 0 : -2
                    text: button.modelData
                    font.pixelSize: button.index ? 17 : 23
                    color: Theme.ink
                    opacity: button.index && Weather.refreshing ? 0.45 : 1
                }
                StateLayer {
                    onClicked: {
                        if (button.index)
                            Weather.fetchNow();
                        else
                            card.expanded = false;
                    }
                }
            }
        }
    }
}
