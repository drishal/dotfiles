pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import "NotificationMarkup.js" as Markup

// StyledText supports line limits and elision in compact previews.
StyledText {
    required property string message
    textFormat: Text.StyledText
    text: Markup.format(message, Theme.accent.toString())
    wrapMode: Text.Wrap
    elide: Text.ElideRight
}
