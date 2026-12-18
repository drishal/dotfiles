pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Common
import qs.Services

StyledRect {
    id: root
    property bool live: false
    property bool compact: true
    property bool held: false
    property bool details: false
    property string pending: ""
    property bool forgetting: false
    readonly property bool wireless: Net.wifiPresent && Net.wifiEnabled
    readonly property bool graphs: Net.active && (!compact || !wireless)
    readonly property color tone: Net.active ? Theme.base0C : Theme.base09
    readonly property string link: !Net.wired || !Net.speed ? "" : Net.speed >= 1000 ? (Net.speed / 1000) + " Gbps" : Net.speed + " Mbps"
    implicitHeight: 24 + header.height + 10 + (graphs ? 110 : 0) + radio.height
        + (wireless ? 10 + Math.min(212, Math.max(58, networks.implicitHeight)) : 0)
        + (error.visible ? error.height + 10 : 0)
    radius: 18
    color: compact ? Theme.card : "transparent"
    clip: true

    function cancel() {
        password.clear();
        pending = "";
        forgetting = false;
    }
    function prompt(name, forget) {
        cancel();
        forgetting = forget;
        pending = name;
        if (!forget)
            password.forceActiveFocus();
    }
    function submit() {
        if (!pending || Net.busy || (!forgetting && !password.text))
            return;
        if (forgetting)
            Net.forget(pending);
        else
            Net.connect(pending, password.text);
        cancel();
    }
    onWirelessChanged: if (!wireless) cancel()
    onLiveChanged: {
        if (live) {
            refTimer.start();
        } else {
            refTimer.stop();
            if (held) {
                held = false;
                Net.removeRef();
            }
            details = false;
            cancel();
            scroll.contentY = 0;
        }
    }
    Component.onDestruction: if (held) Net.removeRef()
    Timer {
        id: refTimer
        interval: 240
        onTriggered: {
            root.held = true;
            Net.addRef();
        }
    }

    component IconButton: StyledRect {
        id: btn
        property string glyph
        property bool spinning: false
        signal clicked
        width: 32
        height: 32
        radius: 16
        color: Qt.alpha(Theme.ink, 0.065)
        StyledIcon {
            anchors.verticalCenter: parent.verticalCenter
            inkCentered: true
            visible: !btn.spinning
            text: btn.glyph
            color: Theme.ink
        }
        LoadingIndicator {
            anchors.centerIn: parent
            width: 16
            height: 16
            running: root.live && btn.spinning
        }
        StateLayer { disabled: btn.spinning; onClicked: btn.clicked() }
    }

    Item {
        id: body
        anchors.fill: parent
        anchors.margins: 12

        Rectangle {
            id: header
            width: parent.width
            height: root.compact && root.wireless ? 54 : 64
            radius: 17
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.tint(Theme.card, Qt.alpha(root.tone, 0.16)) }
                GradientStop { position: 1; color: Qt.tint(Theme.card, Qt.alpha(root.tone, 0.04)) }
            }
            StyledRect {
                x: 11
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                radius: 13
                color: root.tone
                StyledIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    inkCentered: true
                    text: Net.icon
                    font.pixelSize: 18
                    color: Theme.base00
                }
            }
            Column {
                x: 58
                width: parent.width - 132
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                StyledText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: !Net.active ? "Disconnected" : root.details ? "IPv4   " + (Net.address || "Unavailable") : Net.wired ? "Ethernet" : Net.label
                    font.pixelSize: root.details ? 13 : 16
                    font.weight: Font.Bold
                }
                StyledText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: !Net.active ? "No active connection" : root.details ? "Gateway   " + (Net.gateway || "Unavailable")
                        : ["Connected", Net.iface, root.link].filter(Boolean).join("  ·  ")
                    font.pixelSize: 11
                    color: root.tone
                }
            }
            StyledIcon {
                x: parent.width - 65
                anchors.verticalCenter: parent.verticalCenter
                visible: Net.active
                text: "󰋽"
                color: root.details ? root.tone : Theme.inkDim
            }
            StateLayer {
                anchors.rightMargin: 46
                disabled: !Net.active
                onClicked: root.details = !root.details
            }
            IconButton {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                glyph: "󰒓"
                onClicked: Quickshell.execDetached(["nm-connection-editor"])
            }
        }

        Row {
            id: charts
            y: header.height + 10
            width: parent.width
            height: 100
            visible: root.graphs
            spacing: 8
            Repeater {
                model: ["Download", "Upload"]
                delegate: ResourceTile {
                    required property string modelData
                    metric: modelData
                    width: (charts.width - charts.spacing) / 2
                    live: root.live && root.graphs
                }
            }
        }

        Item {
            id: radio
            y: root.graphs ? charts.y + charts.height + 10 : header.height + 10
            width: parent.width
            height: 32
            StyledText {
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                text: "Wi-Fi"
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
            StyledText {
                x: 51
                anchors.verticalCenter: parent.verticalCenter
                text: !Net.wifiPresent ? "No adapter detected" : !Net.wifiEnabled ? "Off"
                    : Net.scanning ? "Scanning…" : Net.networks.length + " nearby"
                font.pixelSize: 12
                color: Theme.inkDim
            }
            IconButton {
                anchors.right: toggle.left
                anchors.rightMargin: 10
                visible: root.wireless
                spinning: Net.scanning
                glyph: "󰑐"
                onClicked: Net.scan(true)
            }
            StyledRect {
                id: toggle
                anchors.right: parent.right
                anchors.rightMargin: 3
                anchors.verticalCenter: parent.verticalCenter
                visible: Net.wifiPresent
                width: 42
                height: 24
                radius: 12
                color: Net.wifiEnabled ? Theme.accent : Theme.base02
                StyledRect {
                    x: Net.wifiEnabled ? 21 : 3
                    y: 3
                    width: 18
                    height: 18
                    radius: 9
                    color: Net.wifiEnabled ? Theme.accentInk : Theme.ink
                    Behavior on x { Anim { type: Anim.FastSpatial } }
                }
                StateLayer { disabled: Net.busy; onClicked: Net.toggleWifi() }
            }
        }

        StyledText {
            id: error
            anchors.bottom: parent.bottom
            width: parent.width
            visible: text !== ""
            text: Net.statusError || Net.error || Net.scanError
            color: Theme.base08
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.pixelSize: 11
        }

        Flickable {
            id: scroll
            y: radio.y + radio.height + 10
            width: parent.width
            height: Math.max(0, parent.height - y - (error.visible ? error.height + 10 : 0))
            visible: root.wireless && !root.pending
            contentHeight: networks.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 14
                visible: !Net.networks.length
                text: Net.scanning ? "Looking for networks…" : Net.scanError ? "Scan failed" : "No networks found"
                color: Theme.inkDim
            }
            Column {
                id: networks
                width: scroll.width
                spacing: 4
                Repeater {
                    model: Net.networks
                    delegate: StyledRect {
                        id: entry
                        required property var modelData
                        readonly property var n: modelData
                        readonly property color ink: n.active ? Theme.base0C : Theme.accent
                        width: networks.width
                        height: 50
                        radius: 14
                        color: Qt.alpha(ink, n.active ? 0.14 : 0.045)
                        StyledIcon {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: Net.signalIcon(entry.n.signal)
                            color: entry.ink
                            font.pixelSize: 17
                        }
                        Column {
                            x: 42
                            width: parent.width - 136
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            StyledText {
                                width: parent.width
                                elide: Text.ElideRight
                                text: entry.n.ssid
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                text: (entry.n.active ? "Connected  ·  " : entry.n.saved ? "Saved  ·  " : "")
                                    + (entry.n.secured ? "Secured" : "Open")
                                color: entry.n.active ? entry.ink : Theme.inkDim
                                font.pixelSize: 11
                            }
                        }
                        StyledText {
                            anchors.right: parent.right
                            anchors.rightMargin: entry.n.saved ? 52 : 16
                            anchors.verticalCenter: parent.verticalCenter
                            text: entry.n.signal + "%"
                            color: entry.ink
                            visible: Net.busySsid !== entry.n.ssid
                            font.pixelSize: 12
                        }
                        LoadingIndicator {
                            x: parent.width - 78
                            anchors.verticalCenter: parent.verticalCenter
                            running: root.live && Net.busySsid === entry.n.ssid
                        }
                        StateLayer {
                            anchors.rightMargin: entry.n.saved ? 46 : 0
                            disabled: Net.busy
                            onClicked: {
                                const n = entry.n;
                                if (n.active)
                                    Net.disconnect(n.ssid);
                                else if (n.saved || !n.secured)
                                    Net.connect(n.ssid, "", n.saved);
                                else
                                    root.prompt(n.ssid, false);
                            }
                        }
                        IconButton {
                            anchors.right: parent.right
                            anchors.rightMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            visible: entry.n.saved
                            enabled: !Net.busy
                            glyph: "󰆴"
                            onClicked: root.prompt(entry.n.ssid, true)
                        }
                    }
                }
            }
        }

        Column {
            y: scroll.y
            width: parent.width
            visible: !!root.pending
            spacing: 6
            StyledText {
                width: parent.width
                elide: Text.ElideRight
                text: (root.forgetting ? "Forget " : "Join ") + root.pending + (root.forgetting ? "?" : "")
                font.weight: Font.DemiBold
            }
            Row {
                spacing: 6
                IconButton { glyph: "󰅖"; onClicked: root.cancel() }
                TextField {
                    id: password
                    width: body.width - 124
                    height: 32
                    visible: !root.forgetting
                    echoMode: TextInput.Password
                    placeholderText: "Password"
                    placeholderTextColor: Theme.inkDim
                    color: Theme.ink
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    background: StyledRect {
                        color: Theme.base00
                        radius: 10
                        border.color: password.activeFocus ? Theme.accent : Theme.base02
                    }
                    onAccepted: root.submit()
                    Keys.onEscapePressed: root.cancel()
                }
                StyledRect {
                    width: 80
                    height: 32
                    radius: 16
                    color: root.forgetting ? Theme.base08 : Theme.accent
                    StyledText {
                        anchors.centerIn: parent
                        text: root.forgetting ? "Forget" : "Connect"
                        color: Theme.base00
                        font.weight: Font.DemiBold
                    }
                    StateLayer { onClicked: root.submit() }
                }
            }
        }
    }
}
