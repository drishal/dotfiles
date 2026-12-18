pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Common
import qs.Services

import "../Common/ClipHighlight.js" as Highlight

Panel {
    id: win

    name: "clipboard"
    keyboard: true
    slideFrom: Qt.TopEdge

    property string actionHint: ""
    readonly property bool gallery: Clip.category === "Images"
    readonly property int listWidth: Math.min(560, maxWidth)
    readonly property int maxWidth: win.parent ? win.parent.width - Theme.islandInset * 2 : 1200
    readonly property int maxHeight: win.parent ? win.parent.height - Theme.barHeight - 24 : 800

    width: Clip.expanded ? Math.min(1240, maxWidth) : listWidth
    height: Clip.expanded ? Math.min(780, maxHeight) : Math.min(652, maxHeight)

    Behavior on width {
        Anim {
            type: Anim.DefaultSpatial
        }
    }
    Behavior on height {
        Anim {
            type: Anim.DefaultSpatial
        }
    }

    readonly property int rowH: 68
    readonly property int rowGap: 8

    // Selected row, driven by hover and Up/Down.
    property int sel: 0
    readonly property var current: sel >= 0 && sel < Clip.filtered.length ? Clip.filtered[sel] : null
    readonly property string currentId: current ? current.id : ""

    // Debounced so sweeping the mouse over the list does not decode every row.
    onCurrentIdChanged: {
        if (Clip.detail?.id !== currentId)
            Clip.clearDetail();
        selTimer.restart();
    }
    Timer {
        id: selTimer
        interval: 90
        onTriggered: {
            if (Clip.expanded && win.shown)
                Clip.select(win.current);
        }
    }
    Connections {
        target: Clip
        function onExpandedChanged() {
            if (Clip.expanded)
                selTimer.restart();
            else
                Clip.clearDetail();
        }
        function onQueryChanged() { win.resetSelection(); }
        function onCategoryChanged() { win.resetSelection(); }
        function onFilteredChanged() {
            win.sel = Math.min(win.sel, Math.max(0, Clip.filtered.length - 1));
        }
    }

    function resetSelection() {
        win.actionHint = "";
        win.sel = 0;
        scrollAnim.stop();
        Qt.callLater(() => {
            clipScroll.positionViewAtBeginning();
            grid.positionViewAtBeginning();
        });
    }

    function move(d) {
        const n = Clip.filtered.length;
        if (n === 0)
            return;
        win.sel = Math.max(0, Math.min(n - 1, win.sel + d));
        if (win.gallery) {
            grid.positionViewAtIndex(win.sel, GridView.Contain);
            return;
        }
        // Let the view work out where to go, then glide there.
        scrollAnim.stop();
        const from = clipScroll.contentY;
        clipScroll.positionViewAtIndex(win.sel, ListView.Contain);
        const to = clipScroll.contentY;
        if (to !== from) {
            clipScroll.contentY = from;
            scrollAnim.to = to;
            scrollAnim.start();
        }
    }

    function copyCurrent(plain = false) {
        if (!win.current)
            return;
        Clip.act(plain && !win.current.isImage ? "plain" : "copy", win.current);
        Popups.close("clipboard", win.screenName);
    }

    onShownChanged: {
        if (shown) {
            Clip.category = "All";
            Clip.query = "";
            resetSelection();
            selTimer.restart();
            search.text = "";
            win.sel = 0;
            Clip.refresh();
            search.forceActiveFocus();
        } else {
            confirm.stop();
            wipeTimer.stop();
            card.clearing = false;
            Clip.clearDetail();
        }
    }

    function tint(entry) {
        return ({"Images": Theme.base0E, "Links": Theme.accent, "Files": Theme.base0A,
            "Code": Theme.base0C, "Colors": Theme.base09, "Text": Theme.base0B})[entry.category];
    }

    Item {
        id: card
        anchors.fill: parent

        // Finish the visible slide-out before clearing history.
        property bool clearing: false
        Timer { id: confirm; interval: 3200 }
        Timer {
            id: wipeTimer
            onTriggered: {
                Clip.wipe();
                card.clearing = false;
            }
        }
        // Anchored right so the list stays put while the preview grows in on
        // its left.
        Column {
            id: listCol
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.margins: 14
            width: win.listWidth - 28
            spacing: 12

            // header
            Row {
                width: parent.width
                spacing: 0
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34
                    text: "󰅍"
                    font.family: Theme.fontMono
                    font.pixelSize: 20
                    color: Theme.accent
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 34 * 4
                    text: "Clipboard   ·   " + Clip.filtered.length
                    color: Theme.ink
                    font.family: Theme.fontSans
                    font.pixelSize: 17
                    font.weight: Font.Bold
                }
                StyledRect {
                    width: 34
                    height: 34
                    radius: 999
                    anchors.verticalCenter: parent.verticalCenter
                    color: (expandMa.containsMouse || Clip.expanded) ? Theme.card : "transparent"
                    StyledText {
                        anchors.centerIn: parent
                        text: Clip.expanded ? "󰊔" : "󰊓"
                        font.family: Theme.fontMono
                        font.pixelSize: 17
                        color: (expandMa.containsMouse || Clip.expanded) ? Theme.accent : Theme.inkDim
                    }
                    MouseArea {
                        id: expandMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Clip.expanded = !Clip.expanded
                    }
                }
                StyledRect {
                    width: 34
                    height: 34
                    radius: 999
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: card.clearing ? 0.5 : 1
                    color: (wipeMa.containsMouse && !card.clearing) ? Theme.card : "transparent"
                    StyledText {
                        anchors.centerIn: parent
                        text: "󰩹"
                        font.family: Theme.fontMono
                        font.pixelSize: 17
                        color: (wipeMa.containsMouse && !card.clearing) ? Theme.base08 : Theme.inkDim
                    }
                    MouseArea {
                        id: wipeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (card.clearing || Clip.count === 0)
                                return;
                            if (!confirm.running) {
                                confirm.start();
                                return;
                            }
                            confirm.stop();
                            card.clearing = true;
                            wipeTimer.interval = Math.min(8, Clip.filtered.length) * 50 + Theme.animDurations[Anim.EmphasizedAccel] + 80;
                            wipeTimer.restart();
                        }
                    }
                }
                StyledRect {
                    width: 34
                    height: 34
                    radius: 999
                    anchors.verticalCenter: parent.verticalCenter
                    color: closeMa.containsMouse ? Theme.card : "transparent"
                    StyledText {
                        anchors.centerIn: parent
                        text: "󰅖"
                        font.family: Theme.fontMono
                        font.pixelSize: 17
                        color: closeMa.containsMouse ? Theme.accent : Theme.inkDim
                    }
                    MouseArea {
                        id: closeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Popups.close("clipboard", win.screenName)
                    }
                }
            }

            // search
            StyledRect {
                width: parent.width
                height: 44
                radius: 999
                color: Theme.card
                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰍉"
                        font.family: Theme.fontMono
                        font.pixelSize: 16
                        color: Theme.inkDim
                    }
                    TextField {
                        id: search
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 30
                        placeholderText: "Search clipboard…"
                        color: Theme.ink
                        font.family: Theme.fontSans
                        font.pixelSize: 14
                        background: null
                        onTextChanged: Clip.query = text
                        Keys.onEscapePressed: win.close()
                        Keys.onDownPressed: win.move(win.gallery ? 3 : 1)
                        Keys.onUpPressed: win.move(win.gallery ? -3 : -1)
                        Keys.priority: Keys.BeforeItem
                        Keys.onLeftPressed: event => {
                            if (win.gallery && !search.text) win.move(-1);
                            else event.accepted = false;
                        }
                        Keys.onRightPressed: event => {
                            if (win.gallery && !search.text) win.move(1);
                            else event.accepted = false;
                        }
                        Keys.onPressed: event => {
                            if (!(event.modifiers & Qt.ControlModifier))
                                return;
                            if (event.key === Qt.Key_P && win.current)
                                Clip.pin(win.current);
                            else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_8)
                                Clip.category = Clip.categories[event.key - Qt.Key_1];
                            else
                                return;
                            event.accepted = true;
                        }
                        Keys.onReturnPressed: event => win.copyCurrent(!!(event.modifiers & Qt.ShiftModifier))
                        Keys.onEnterPressed: event => win.copyCurrent(!!(event.modifiers & Qt.ShiftModifier))
                        Keys.onTabPressed: Clip.expanded = !Clip.expanded
                    }
                }
            }

            StyledRect {
                id: filters
                width: parent.width
                height: 34
                radius: 17
                color: Theme.card
                readonly property real step: (width - 6) / Clip.categories.length
                StyledRect {
                    y: 3
                    x: 3 + filters.step * Clip.categories.indexOf(Clip.category)
                    width: filters.step
                    height: 28
                    radius: 14
                    color: Theme.accent
                    Behavior on x { Anim { type: Anim.DefaultSpatial } }
                }
                Repeater {
                    model: Clip.categories
                    delegate: Item {
                        id: tab
                        required property string modelData
                        required property int index
                        x: 3 + index * filters.step
                        width: filters.step
                        height: 34
                        StyledText {
                            anchors.centerIn: parent
                            text: tab.modelData
                            color: Clip.category === tab.modelData ? Theme.accentInk : Theme.inkDim
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        StateLayer { radius: 16; onClicked: Clip.category = tab.modelData }
                    }
                }
            }

            // list
            // A ListView, not a Repeater: a Repeater builds an Image for
            // every history entry at once, so opening the panel decoded the
            // whole clipboard. This keeps only the visible rows alive.
            Item {
                width: parent.width
                height: parent.height - 44 - 34 - filters.height - footer.height - 4 * listCol.spacing

                FadeListView {
                    id: clipScroll
                    visible: !win.gallery

                    anchors.fill: parent
                    // The gap lives inside each slot, so a removed row's slot
                    // can close it up along with the row.
                    spacing: 0
                    clip: true

                    Anim {
                        id: scrollAnim

                        target: clipScroll
                        property: "contentY"
                        type: Anim.Emphasized
                    }

                    // Removed rows close up and the ones below follow the
                    // shrinking slot. No `y` here: ViewTransition.item is null
                    // while a remove transition is built (Qt 6.12).
                    remove: Transition {
                        ParallelAnimation {
                            Anim {
                                property: "reveal"
                                to: 0
                                type: Anim.Emphasized
                            }
                            Anim {
                                property: "drop"
                                to: 0
                                type: Anim.FastEffects
                            }
                        }
                    }

                    // One highlight for the selection, above the rows. Its ends
                    // chase the selected row at different speeds, so it
                    // stretches as it moves and settles back.
                    StyledRect {
                        id: highlight

                        readonly property real target: clipScroll.originY + win.sel * (win.rowH + win.rowGap)
                        property real lead: target
                        property real trail: target

                        z: 10
                        y: Math.min(lead, trail)
                        width: clipScroll.width - 4
                        height: Math.abs(lead - trail) + win.rowH
                        radius: 14
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.08)
                        border.width: 1.5
                        border.color: Theme.accent
                        visible: Clip.filtered.length > 0 && !card.clearing

                        Behavior on lead {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }
                        Behavior on trail {
                            Anim {
                                type: Anim.DefaultSpatial
                            }
                        }
                    }

                    model: ScriptModel {
                        values: win.gallery ? [] : Clip.filtered
                        objectProp: "id"
                    }

                    delegate: Item {
                        id: cslot
                        required property var modelData
                        required property int index
                        // Slot height (row + gap) scale; removal shrinks it to 0.
                        property real reveal: 1
                        // Drop-in on open: 0 above and transparent, 1 in place.
                        property real drop: 1
                        width: clipScroll.width - 4
                        height: (win.rowH + win.rowGap) * reveal
                        clip: reveal < 1
                        opacity: Math.max(0, Math.min(1, drop))
                        transform: Translate {
                            y: (1 - cslot.drop) * -14
                        }

                        // Rows drop in one after another as the panel opens; only
                        // the first screenful staggers.
                        function dropIn() {
                            dropAnim.stop();
                            if (cslot.index > 10) {
                                cslot.drop = 1;
                                return;
                            }
                            cslot.drop = 0;
                            dropPause.duration = 70 + cslot.index * 35;
                            dropAnim.start();
                        }
                        Connections {
                            target: win
                            function onShownChanged() {
                                if (win.shown)
                                    cslot.dropIn();
                            }
                        }
                        // Pooled delegates come back closed up from removal.
                        ListView.onReused: {
                            dropAnim.stop();
                            cslot.reveal = 1;
                            cslot.drop = 1;
                        }
                        SequentialAnimation {
                            id: dropAnim
                            PauseAnimation {
                                id: dropPause
                            }
                            Anim {
                                target: cslot
                                property: "drop"
                                to: 1
                                type: Anim.DefaultSpatial
                            }
                        }

                        StyledRect {
                            id: crow
                            readonly property var modelData: cslot.modelData
                            readonly property int index: cslot.index
                            width: parent.width
                            radius: 14
                            readonly property bool selected: crow.index === win.sel
                            color: (rowHover.hovered || crow.selected) ? Theme.cardHi : Theme.card
                            implicitHeight: win.rowH

                            // Stagger only the visible rows.
                            transform: Translate {
                                id: crowSlide
                            }
                            states: State {
                                name: "clearing"
                                when: card.clearing
                                PropertyChanges {
                                    target: crowSlide
                                    x: 600
                                }
                                PropertyChanges {
                                    target: crow
                                    opacity: 0
                                }
                            }
                            transitions: Transition {
                                to: "clearing"
                                SequentialAnimation {
                                    PauseAnimation {
                                        duration: Math.max(0, Math.min(8, crow.index)) * 50
                                    }
                                    ParallelAnimation {
                                        Anim {
                                            target: crowSlide
                                            property: "x"
                                            type: Anim.EmphasizedAccel
                                        }
                                        Anim {
                                            target: crow
                                            property: "opacity"
                                            type: Anim.EmphasizedAccel
                                        }
                                    }
                                }
                            }

                            HoverHandler {
                                id: rowHover
                                onHoveredChanged: if (hovered && crow.index >= 0) win.sel = crow.index
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Clip.copy(crow.modelData);
                                    win.close();
                                }
                            }
                            StyledRect {
                                id: symbol
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: 42
                                height: 42
                                radius: 13
                                color: crow.modelData.category === "Colors" ? crow.modelData.preview : Qt.alpha(win.tint(crow.modelData), 0.14)
                                StyledIcon {
                                    anchors.centerIn: parent
                                    text: ({"Text":"󰅎", "Links":"󰌷", "Files":"󰉋", "Code":"󰘦"})[crow.modelData.category] ?? ""
                                    color: win.tint(crow.modelData)
                                    font.pixelSize: 20
                                }
                                ClipThumb {
                                    anchors.fill: parent
                                    entry: crow.modelData
                                    visible: entry.isImage
                                    active: win.shown
                                }
                            }
                            Column {
                                anchors.left: symbol.right
                                anchors.leftMargin: 13
                                anchors.right: actions.visible ? actions.left : star.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                StyledText {
                                    width: parent.width
                                    text: crow.modelData.label
                                    color: win.tint(crow.modelData)
                                    font.weight: Font.DemiBold
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    width: parent.width
                                    text: crow.modelData.preview
                                    font.family: crow.modelData.category === "Code" ? Theme.fontMono : Theme.fontSans
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                            }
                            StyledIcon {
                                id: star
                                anchors.right: parent.right
                                anchors.rightMargin: 15
                                anchors.verticalCenter: parent.verticalCenter
                                text: crow.modelData.pin ? "󰓎" : ""
                                visible: !actions.visible
                                color: Theme.base0A
                            }
                            ClipButtons {
                                id: actions
                                onShowHint: message => win.actionHint = message
                                onCloseRequested: win.close()
                                entry: crow.modelData
                                visible: rowHover.hovered
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                }

                GridView {
                    id: grid
                    anchors.fill: parent
                    visible: win.gallery
                    clip: true
                    cellWidth: width / 3
                    cellHeight: 141
                    boundsBehavior: Flickable.StopAtBounds
                    model: ScriptModel {
                        values: win.gallery ? Clip.filtered : []
                        objectProp: "id"
                    }
                    delegate: Item {
                        id: photo
                        required property var modelData
                        required property int index
                        width: grid.cellWidth
                        height: grid.cellHeight
                        StyledRect {
                            anchors.fill: parent
                            anchors.margins: 3
                            radius: 15
                            color: photo.index === win.sel ? Qt.tint(Theme.card, Qt.alpha(Theme.accent, 0.15)) : Theme.card
                            border.color: photo.index === win.sel ? Theme.accent : "transparent"
                            ClipThumb {
                                anchors.fill: parent
                                anchors.margins: 5
                                anchors.bottomMargin: 29
                                entry: photo.modelData
                                active: win.shown
                            }
                            StyledText {
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 7
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: (photo.modelData.pin ? "★  " : "") + photo.modelData.label
                                font.pixelSize: 11
                            }
                            HoverHandler {
                                id: photoHover
                                onHoveredChanged: if (hovered && photo.index >= 0) win.sel = photo.index
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { Clip.copy(photo.modelData); win.close(); }
                            }
                            StyledRect {
                                visible: photoHover.hovered
                                x: parent.width - width - 9
                                y: 9
                                radius: 12
                                width: photoActions.width + 4
                                height: 31
                                color: Theme.card
                                ClipButtons { id: photoActions; anchors.centerIn: parent; entry: photo.modelData; onShowHint: message => win.actionHint = message }
                            }
                        }
                    }
                }

                // empty state
                Column {
                    width: parent.width
                    visible: !Clip.filtered.length
                    topPadding: 160
                    spacing: 8
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "󰅎"
                        font.family: Theme.fontMono
                        font.pixelSize: 34
                        color: Theme.base03
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Clip.error || (Clip.query ? "No matching items" : Clip.category === "Pinned" ? "Pin an item with Ctrl+P" : "No items here")
                        color: Theme.inkDim
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                    }
                }
            }
            Item {
                id: footer
                width: parent.width
                height: 18
                StyledText {
                    anchors.centerIn: parent
                    text: confirm.running ? "Click the bin again to clear all history. Pins are kept." : win.actionHint || "↑ ↓  Navigate      Enter  Copy      Tab  Preview      Ctrl+P  Pin      Ctrl+1–8  Filter"
                    color: confirm.running ? Theme.base08 : Theme.inkDim
                    font.pixelSize: 12
                }
            }
        }

        // Preview pane: full text or full-size image of the selected row.
        StyledRect {
            id: pane

            readonly property var d: Clip.detail
            readonly property bool isImage: d ? d.isImage : false

            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: listCol.left
            anchors.margins: 14
            anchors.rightMargin: 14

            radius: 14
            color: Theme.card
            clip: true
            visible: width > 60 && opacity > 0.01
            opacity: Clip.expanded ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                Row {
                    id: paneHead
                    width: parent.width
                    height: 32

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - copyBtn.width - 12
                        elide: Text.ElideRight
                        color: pane.d ? win.tint(pane.d) : Theme.accent
                        font.weight: Font.DemiBold
                        text: {
                            if (!pane.d)
                                return "Preview";
                            if (pane.isImage)
                                return pane.d.imageType.toUpperCase() + "  ·  " + pane.d.preview;
                            if (Clip.detailBusy)
                                return "Text";
                            return pane.d.label + "  ·  " + Clip.detailText.length + (Clip.detailTruncated ? "+" : "") + " chars • " + Clip.detailText.split("\n").length + " lines";
                        }
                    }
                    StyledRect {
                        id: copyBtn
                        anchors.verticalCenter: parent.verticalCenter
                        width: copyLabel.implicitWidth + 28
                        height: 32
                        radius: 999
                        visible: pane.d !== null
                        color: copyMa.containsMouse ? Theme.accent : Theme.cardHi
                        StyledText {
                            id: copyLabel
                            anchors.centerIn: parent
                            text: "󰆏  Copy"
                            font.family: Theme.fontMono
                            color: copyMa.containsMouse ? Theme.accentInk : Theme.ink
                        }
                        MouseArea {
                            id: copyMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!pane.d)
                                    return;
                                Clip.copy(pane.d);
                                Popups.close("clipboard", win.screenName);
                            }
                        }
                    }
                }

                Item {
                    width: parent.width
                    height: parent.height - paneHead.height - 12

                    // text
                    StyledRect {
                        id: swatch
                        width: parent.width
                        height: visible ? 180 : 0
                        radius: 16
                        visible: pane.d?.category === "Colors"
                        color: pane.d?.category === "Colors" ? pane.d.preview : Theme.card
                    }
                    FadeFlickable {
                        id: textFlick
                        anchors.topMargin: swatch.height ? swatch.height + 15 : 0
                        onContentHeightChanged: contentY = 0
                        anchors.fill: parent
                        visible: pane.d !== null && !pane.isImage && !Clip.detailBusy
                        contentWidth: width
                        contentHeight: fullText.implicitHeight
                        clip: true

                        StyledText {
                            id: fullText
                            width: textFlick.width - 8
                            textFormat: Text.StyledText
                            text: Highlight.render(Clip.detailText, pane.d, [Theme.accent, Theme.base0B, Theme.inkDim, Theme.base09]) + (Clip.detailTruncated ? "<br>… truncated" : "")
                            opacity: Clip.detailBusy ? 0 : 1
                            Behavior on opacity { Anim { type: Anim.FastEffects } }
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            font.family: Theme.fontMono
                            font.pixelSize: 13
                            lineHeight: 1.15
                        }
                    }

                    // image
                    Image {
                        anchors.fill: parent
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Anim { type: Anim.DefaultEffects } }
                        visible: pane.isImage && Clip.detailImage !== ""
                        source: Clip.detailImage
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        sourceSize.width: 1600
                    }

                    StyledText {
                        anchors.centerIn: parent
                        visible: pane.d === null || Clip.detailBusy || (pane.isImage && !Clip.detailImage)
                        text: pane.d === null ? "Hover an entry to preview it" : Clip.detailBusy ? "Loading…" : "Preview unavailable"
                        color: Theme.inkDim
                    }
                }
            }
        }
    }
}
