// Only emit known Qt styled-text tags. Never load notification-supplied resources.
function escapeText(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function format(message, accent) {
    const color = s => '<font color="' + accent + '">' + s + '</font>';
    const code = s => color("<tt>" + escapeText(s) + "</tt>");
    const tokens = new RegExp([
        /`([^`]+)`/.source,
        /\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/.source,
        /\*\*(\S(?:.*?\S)?)\*\*|\*(\S(?:.*?\S)?)\*/.source,
        /\b__(\S(?:.*?\S)?)__\b|\b_(\S(?:.*?\S)?)_\b/.source,
        "<(b|i|u)>(.*?)</\\8>",
        // Terminal summaries can flatten headings and cut off the last image path.
        /!\[([^\]]*)\]\((?:[^)]*\)|[^)]*(?:\.\.\.|…)$)/.source,
        /(?:^|\s)#{2,6}\s+([^!#]+?)(?=\s+!\[|\s+##|$)/.source,
        /&(?:amp|lt|gt|quot|apos);/.source
    ].join("|"), "gi");

    function inline(line) {
        let result = "", start = 0;
        line.replace(tokens, (match, literal, label, url, bold, italic, strong, emphasis, tag, content, image, heading, offset) => {
            result += escapeText(line.slice(start, offset));
            start = offset + match.length;
            if (literal)
                result += code(literal);
            else if (image !== undefined)
                result += color("▧ " + escapeText(image || "Image"));
            else if (heading)
                result += (offset ? "<br>" : "") + color("<b>" + escapeText(heading) + "</b>") + (line.slice(start).trim().startsWith("![") ? " ·" : "");
            else if (url)
                result += escapeText(label) + " (" + color(escapeText(url)) + ")";
            else if (bold || strong)
                result += "<b>" + escapeText(bold || strong) + "</b>";
            else if (italic || emphasis)
                result += "<i>" + escapeText(italic || emphasis) + "</i>";
            else if (tag)
                result += "<" + tag.toLowerCase() + ">" + escapeText(content) + "</" + tag.toLowerCase() + ">";
            else
                result += match;
            return match;
        });
        return result + escapeText(line.slice(start));
    }

    let fenced = false;
    const lines = [];
    for (const line of message.split(/\r?\n/)) {
        if (/^\s*```[\w.+-]*\s*$/.test(line)) {
            fenced = !fenced;
            continue;
        }
        if (fenced)
            lines.push(code(line));
        else if (/^#{1,6}\s/.test(line))
            lines.push(color("<b>" + inline(line.replace(/^#{1,6}\s+/, "")) + "</b>"));
        else if (/^\s*[-+*]\s/.test(line))
            lines.push(color("•") + " " + inline(line.replace(/^\s*[-+*]\s+/, "")));
        else
            lines.push(inline(line));
    }
    return lines.join("<br>");
}
