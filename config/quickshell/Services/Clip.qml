pragma ComponentBehavior: Bound
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Services

Singleton {
    id: root

    readonly property var categories: ["All", "Text", "Images", "Links", "Code", "Files", "Colors", "Pinned"]
    property string category: "All"
    property string query: ""
    property var entries: []
    property var pins: []
    readonly property int count: entries.length
    readonly property var filtered: {
        const q = query.trim().toLowerCase();
        const source = category === "Pinned" ? pins : entries;
        return source.filter(e => (category === "All" || category === "Pinned" || e.category === category)
            && (!q || (e.preview + " " + e.label).toLowerCase().includes(q)));
    }

    property bool expanded: false
    property var detail: null
    property string detailText: ""
    property bool detailTruncated: false
    property string detailImage: ""
    property bool detailBusy: false
    property string error: ""
    property int revision: 0
    property int selection: 0
    readonly property string helper: Quickshell.shellPath("Services/clipboard.py")

    Component {
        id: operation
        Process {
            id: job
            required property var done
            stderr: StdioCollector {}
            stdout: StdioCollector {
                onStreamFinished: {
                    let data = null;
                    try {
                        data = JSON.parse(this.text);
                    } catch (e) {}
                    job.done(data);
                    job.destroy();
                }
            }
        }
    }

    function run(action, key, fmt, callback) {
        const proc = operation.createObject(root, {
            command: ["python3", root.helper, action, key, fmt],
            done: callback
        });
        proc.running = true;
    }


    function refresh() {
        const token = ++root.revision;
        root.run("list", "", "", result => {
            if (root.revision !== token)
                return;
            root.entries = result?.history ?? [];
            root.pins = result?.pins ?? [];
            root.error = result ? "" : "Could not read clipboard history";
        });
    }

    function select(entry) {
        const token = ++root.selection;
        root.detail = entry;
        root.detailImage = "";
        root.detailText = "";
        root.detailTruncated = false;
        root.detailBusy = !!entry;
        if (!entry)
            return;
        root.run("preview", entry.id, entry.imageType, result => {
            if (root.selection !== token)
                return;
            root.detailBusy = false;
            if (!result)
                root.detailText = "Preview unavailable";
            else if (entry.isImage)
                root.detailImage = result;
            else {
                root.detailText = result.text;
                root.detailTruncated = result.truncated;
            }
        });
    }

    function clearDetail() {
        root.select(null);
    }

    function act(action, entry) {
        const key = action === "unpin" ? entry.pin : entry?.id ?? "";
        root.run(action, key, entry?.imageType ?? "", ok => {
            if (!ok) {
                Activities.flash("󰀪", "Clipboard action failed");
                return;
            }
            if (action === "copy" || action === "plain")
                Activities.flash("󰅍", entry.isImage ? "Image copied" : action === "plain" ? "Plain text copied" : "Text copied");
            else if (action !== "open") {
                if (action === "pin" || action === "unpin")
                    Activities.flash("󰐃", action === "pin" ? "Pinned" : "Unpinned");
                root.refresh();
            }
        });
    }

    function copy(entry) { root.act("copy", entry); }
    function pin(entry) { root.act(entry.pin ? "unpin" : "pin", entry); }
    function wipe() { root.act("wipe", null); }
}
