pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

// Load at a glance: totals, every core, and what is actually eating the CPU.
// Holds a ref on Procs only while mounted, so sampling stops when it closes.
Item {
    id: root

    // Only sample while actually on screen.
    property bool live: false
    required property string screenName
    property bool byMemory: false

    implicitWidth: 370
    implicitHeight: col.implicitHeight + 24
    width: implicitWidth
    height: implicitHeight

    onLiveChanged: {
        if (live)
            Procs.addRef();
        else
            Procs.removeRef();
    }
    Component.onDestruction: if (live)
        Procs.removeRef()

    Column {
        id: col
        x: 12
        y: 12
        width: root.width - 24
        spacing: 11

        Item {
            width: parent.width
            height: 24
            StyledText {
                x: 3
                anchors.verticalCenter: parent.verticalCenter
                text: "System monitor"
                font.pixelSize: 17
                font.weight: Font.Bold
            }
            StyledText {
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                text: "Up " + Sys.formatUptime()
                color: Theme.inkDim
                font.pixelSize: 12
            }
        }

        Grid {
            columns: 2
            spacing: 8
            Repeater {
                model: ["CPU", "Load", "Memory", "Swap"]
                delegate: ResourceTile {
                    required property string modelData
                    metric: modelData
                    width: (col.width - 8) / 2
                    live: root.live
                }
            }
        }

        StyledRect {
            width: col.width
            height: 83
            color: Theme.card
            radius: 15
            StyledText {
                x: 12
                y: 10
                font.pixelSize: 12
                font.weight: Font.DemiBold
                text: threads.hovered >= 0 ? "CPU " + threads.hovered + "   ·   " + Sys.cores[threads.hovered] + "%" : "Thread activity"
            }
            StyledText {
                anchors.right: parent.right
                anchors.rightMargin: 12
                y: 10
                text: "Load   " + Sys.loadAvg.map(v => v.toFixed(2)).join("   ")
                color: Theme.inkDim
                font.pixelSize: 11
            }
            Row {
                id: threads
                x: 12
                y: 35
                width: parent.width - 24
                height: 36
                spacing: 2
                readonly property int hovered: tracker.containsMouse ? Math.min(Sys.cores.length - 1, Math.floor(tracker.mouseX * Sys.cores.length / width)) : -1
                Repeater {
                    model: Sys.cores.length
                    delegate: StyledRect {
                        id: thread
                        required property int index
                        readonly property int usage: Sys.cores[index] ?? 0
                        width: (threads.width + threads.spacing) / Math.max(1, Sys.cores.length) - threads.spacing
                        height: threads.height
                        radius: 4
                        color: Qt.alpha(Theme.base0C, threads.hovered === index ? 0.3 : 0.09)
                        StyledRect {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: Math.max(3, parent.height * thread.usage / 100)
                            radius: 4
                            color: thread.usage >= 85 ? Theme.base08 : Theme.base0C
                            Behavior on height { Anim { type: Anim.Emphasized } }
                        }
                    }
                }
            }
            MouseArea {
                id: tracker
                anchors.fill: threads
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
            }
        }

        Item {
            width: parent.width
            height: 28
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                x: 4
                text: "Top processes"
                font.weight: Font.DemiBold
            }
            StyledRect {
                anchors.right: parent.right
                width: 136
                height: 28
                radius: 14
                color: Theme.card
                StyledRect {
                    x: root.byMemory ? 64 : 2
                    y: 2
                    width: root.byMemory ? 70 : 62
                    height: 24
                    radius: 12
                    color: root.byMemory ? Theme.base09 : Theme.base0C
                    Behavior on x { Anim { type: Anim.DefaultSpatial } }
                }
                Repeater {
                    model: ["CPU", "Memory"]
                    delegate: Item {
                        id: choice
                        required property int index
                        required property string modelData
                        x: index ? 64 : 2
                        width: index ? 70 : 62
                        height: 28
                        StyledText {
                            anchors.centerIn: parent
                            text: choice.modelData
                            color: root.byMemory === (choice.index === 1) ? Theme.accentInk : Theme.inkDim
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        StateLayer { radius: 14; onClicked: root.byMemory = choice.index === 1 }
                    }
                }
            }
        }

        Item {
            width: col.width
            height: 136
            StyledText {
                anchors.centerIn: parent
                visible: !Procs.list.length
                text: Procs.loading ? "Sampling…" : "No data"
                color: Theme.inkDim
            }
            Repeater {
                model: root.live ? Procs.list.slice().sort((a, b) => root.byMemory ? b.rssKb - a.rssKb : b.cpu - a.cpu).slice(0, 4) : []
                delegate: Item {
                    id: process
                    required property int index
                    required property var modelData
                    width: col.width
                    height: 34
                    y: index * height
                    ProcessBadge {
                        x: 4
                        width: 25
                        anchors.verticalCenter: parent.verticalCenter
                        processName: process.modelData.name
                    }
                    StyledText {
                        x: 39
                        width: parent.width - 130
                        anchors.verticalCenter: parent.verticalCenter
                        text: process.modelData.name
                        elide: Text.ElideRight
                        font.pixelSize: 12
                    }
                    StyledText {
                        anchors.right: parent.right
                        anchors.rightMargin: 5
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.byMemory ? Procs.formatMem(process.modelData.rssKb) : process.modelData.cpu.toFixed(1) + "%"
                        color: root.byMemory ? Theme.base09 : Theme.base0C
                        font.weight: Font.DemiBold
                        font.pixelSize: 12
                    }
                }
            }
        }

        StyledRect {
            width: parent.width
            height: 34
            radius: 13
            color: Qt.alpha(Theme.accent, 0.11)
            StyledText {
                anchors.centerIn: parent
                text: "All processes   →"
                color: Theme.accent
                font.weight: Font.DemiBold
                font.pixelSize: 12
            }
            StateLayer {
                onClicked: {
                    Procs.sortBy = root.byMemory ? "mem" : "cpu";
                    Procs.scope = "all";
                    Popups.open("processes", root.screenName);
                }
            }
        }
    }
}
