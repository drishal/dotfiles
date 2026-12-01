pragma ComponentBehavior: Bound
pragma Singleton

// Mpris player selection + cover-art fallback (caelestia's Players.qml,
// condensed). `active` honours a manual `pick`, then whatever is playing, then
// mpv, then the first player. `artUrl(player)` falls back to the YouTube
// thumbnail when the player reports no trackArtUrl but plays from a watch URL
// — mpv + yt-dlp never set art, and this is what makes the cards show it.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

Singleton {
    id: root

    readonly property var players: Mpris.players ? Mpris.players.values : []
    // Set by cycle(); dropped when that player goes away.
    property var pick: null
    readonly property var active: {
        if (root.pick && root.players.indexOf(root.pick) !== -1)
            return root.pick;
        for (const p of root.players)
            if (p.playbackState === MprisPlaybackState.Playing)
                return p;
        for (const p of root.players)
            if (/mpv/i.test(p.identity || ""))
                return p;
        return root.players.length > 0 ? root.players[0] : null;
    }

    function cycle(step) {
        const n = root.players.length;
        if (n < 2)
            return;
        const i = root.players.indexOf(root.active);
        root.pick = root.players[((i + (step || 1)) % n + n) % n];
    }

    function artUrl(player) {
        if (!player)
            return "";
        if (player.trackArtUrl)
            return player.trackArtUrl;
        const url = player.metadata && player.metadata["xesam:url"];
        if (typeof url === "string" && url.startsWith("https://www.youtube.com/watch")) {
            const id = url.match(/[?&]v=([\w-]{11})/);
            return id ? `https://img.youtube.com/vi/${id[1]}/hqdefault.jpg` : "";
        }
        return "";
    }

    // Local copy of the active player's art. ColorQuantizer only reads local
    // files, so remote art is cached under ~/.cache; resolved only while refs > 0.
    property int artRefs: 0
    readonly property string activeArt: artRefs > 0 ? artUrl(active) : ""
    property string activeArtLocal: ""
    readonly property string artCache: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/quickshell/art"

    function addArtRef() {
        artRefs += 1;
    }
    function removeArtRef() {
        artRefs = Math.max(0, artRefs - 1);
    }

    onActiveArtChanged: {
        const u = activeArt;
        fetch.running = false;
        decode.running = false;
        activeArtLocal = u.startsWith("file://") ? u : "";
        if (/^https?:\/\//.test(u)) {
            fetch.url = u;
            fetch.path = artCache + "/" + Qt.md5(u);
            fetch.running = true;
        } else if (u.startsWith("data:") && u.indexOf(";base64,") !== -1) {
            // mpv-mpris embeds cover art inline; too big for argv, so it goes over stdin.
            decode.url = u;
            decode.path = artCache + "/" + Qt.md5(u);
            decode.running = true;
        }
    }

    Process {
        id: fetch

        property string url
        property string path

        // Cached hits skip curl; entries older than two weeks are pruned on each miss.
        command: ["sh", "-c", '[ -s "$2" ] && exit 0; mkdir -p "$3" && curl -sfL --max-time 10 -o "$2.part" "$1" && mv "$2.part" "$2"; s=$?; find "$3" -type f -mtime +14 -delete; exit $s', "sh", url, path, root.artCache]
        onExited: code => {
            if (code === 0 && fetch.url === root.activeArt)
                root.activeArtLocal = "file://" + fetch.path;
        }
    }

    Process {
        id: decode

        property string url
        property string path

        command: ["sh", "-c", 'mkdir -p "$2" && base64 -d > "$1.part" && mv "$1.part" "$1"', "sh", path, root.artCache]
        stdinEnabled: true
        onStarted: {
            write(url.slice(url.indexOf(",") + 1));
            stdinEnabled = false;
        }
        onExited: code => {
            stdinEnabled = true;
            if (code === 0 && decode.url === root.activeArt)
                root.activeArtLocal = "file://" + decode.path;
        }
    }
}
