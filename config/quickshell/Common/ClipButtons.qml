pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services

Row {
    id: buttons
    required property var entry
    signal closeRequested
    signal showHint(string message)
    spacing: 2
    ClipButton {
        onHintChangedByMouse: message => buttons.showHint(message)
        visible: ["Links", "Files"].includes(buttons.entry.category)
        glyph: buttons.entry.category === "Links" ? "󰌷" : "󰉋"
        hint: buttons.entry.category === "Links" ? "Open link" : "Reveal in file manager"
        ink: Theme.accent
        onTriggered: Clip.act("open", buttons.entry)
    }
    ClipButton {
        onHintChangedByMouse: message => buttons.showHint(message)
        visible: !buttons.entry.isImage
        glyph: "󰊄"
        hint: "Copy as plain text"
        onTriggered: {
            Clip.act("plain", buttons.entry);
            buttons.closeRequested();
        }
    }
    ClipButton {
        onHintChangedByMouse: message => buttons.showHint(message)
        glyph: buttons.entry.pin ? "󰓎" : "󰓒"
        hint: buttons.entry.pin ? "Unpin" : "Pin to favourites"
        ink: buttons.entry.pin ? Theme.base0A : Theme.inkDim
        onTriggered: Clip.pin(buttons.entry)
    }
    ClipButton {
        onHintChangedByMouse: message => buttons.showHint(message)
        visible: Clip.category !== "Pinned"
        glyph: "󰅖"
        hint: "Delete from history"
        ink: Theme.base08
        onTriggered: Clip.act("delete", buttons.entry)
    }
}
