// Only generated markup reaches the rich-text renderer.
function escape(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        .replace(/\t/g, "    ").replace(/ {2,}/g, spaces => "&nbsp;".repeat(spaces.length))
        .replace(/\r?\n/g, "<br>");
}

function render(text, entry, colors) {
    if (!entry)
        return "";
    const wrap = (token, tint) => '<font color="' + tint + '">' + escape(token) + '</font>';
    if (entry.category === "Links")
        return wrap(text, colors[0]);
    if (entry.category !== "Code")
        return escape(text);
    const syntax = /"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|#[^\n]*|\/\/[^\n]*|\b(?:true|false|null|let|in|with|inherit|import|rec|if|then|else|for|return|def|class|const|var|function|from|async|await|export|sudo|git|nix|npm|docker|python3?|curl|systemctl|nixos-rebuild)\b|--?[a-zA-Z][\w-]*|\b\d+(?:\.\d+)?\b/g;
    let html = "", last = 0;
    text.replace(syntax, (token, offset) => {
        const kind = /^["']/.test(token) ? 1 : /^(#|\/\/)/.test(token) ? 2 : /^[-0-9]/.test(token) ? 3 : 0;
        html += escape(text.slice(last, offset)) + wrap(token, colors[kind]);
        last = offset + token.length;
        return token;
    });
    return html + escape(text.slice(last));
}
