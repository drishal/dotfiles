pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

Rectangle {
    id: card
    required property bool active
    readonly property var current: Weather.current
    readonly property bool ready: Weather.status === "ready" && !!current
    readonly property int code: current?.weatherCode ?? 0
    readonly property bool day: current?.isDay ?? true
    readonly property bool snow: (code >= 71 && code <= 77) || code === 85 || code === 86
    readonly property bool wet: code >= 51 && !snow
    readonly property color tint: !day ? Theme.base0E : wet || code >= 3 ? Theme.accent : Theme.base0A
    radius: 18
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.tint(Theme.card, Qt.alpha(card.tint, 0.15)) }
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
            x: 16
            y: 11
            width: parent.width - 138
            text: Weather.locationName
            elide: Text.ElideRight
            font.pixelSize: 12
            font.weight: Font.DemiBold
            color: card.tint
        }
        StyledText {
            id: temp
            x: 14
            y: 25
            text: (card.current?.temp ?? "") + "°"
            font.pixelSize: 42
            font.weight: Font.Bold
        }
        Column {
            x: temp.x + temp.width + 10
            y: 34
            width: sky.x - x + 4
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
            anchors.rightMargin: 8
            width: 106
            height: 82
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
                function disk(x, y, r, color) {
                    c.fillStyle = color;
                    c.beginPath();
                    c.arc(x, y, r, 0, 2 * Math.PI);
                    c.fill();
                }
                const t = phase;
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
                                c.fillStyle = Theme.accent;
                                c.fillRect(30 + i * 9 - drop * 3, 56 + drop * 19, 2, 6);
                            }
                        }
                    } else if (card.code >= 45) {
                        c.fillRect(21 - dx, 60, 56, 2);
                        c.fillRect(32 + dx, 67, 48, 2);
                    }
                }
            }
        }
        StyledText {
            x: 16
            y: 76
            text: "↑ " + (card.current?.high ?? "") + "°    ↓ " + (card.current?.low ?? "") + "°"
            color: Theme.inkDim
            font.pixelSize: 12
        }
        StyledText {
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: 76
            text: (card.current?.precipitation ?? 0) + " mm rain"
            color: Theme.inkDim
            font.pixelSize: 12
        }

        Item {
            id: chart
            x: 10
            y: 100
            width: parent.width - 20
            height: parent.height - y - 36
            readonly property var hours: Weather.hourly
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
    }
}
