import QtQuick
import Quickshell
import Quickshell.Io
import "Emoji.js" as Emoji

// The catalogue and ranking belong to the shell, shared by every display.
Scope {
    id: store

    property var catalogue: []
    property var history: ({})
    property int skin: 0
    property bool failed: false

    Process {
        running: true
        command: ["python3", Quickshell.shellPath("emoji-catalog.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    store.catalogue = JSON.parse(text);
                } catch (e) {
                    store.failed = true;
                    console.warn("Could not read the GTK emoji catalogue", e);
                }
            }
        }
    }

    FileView {
        id: file
        path: Quickshell.statePath("emoji-history.json")
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const state = JSON.parse(text());
                if (state.version !== 1) return;
                if (Number.isInteger(state.skin) && state.skin >= 0 && state.skin <= 5)
                    store.skin = state.skin;
                if (state.history && typeof state.history === "object" && !Array.isArray(state.history))
                    store.history = state.history;
            } catch (e) {
                console.warn("Ignoring malformed emoji history", e);
            }
        }
        onSaveFailed: console.warn("Could not save emoji history", file.path)
    }

    function save() {
        file.setText(JSON.stringify({version: 1, skin, history}) + "\n");
    }

    function choose(entry, address, copyOnly) {
        const glyph = Emoji.display(entry, skin);
        history = Emoji.record(history, entry.glyph, Date.now());
        save();
        if (copyOnly || !LocalTools.has("emoji-insert") || !/^0x[0-9a-f]+$/i.test(address)) {
            Quickshell.execDetached(["wl-copy", "--", glyph]);
        } else {
            Quickshell.execDetached(["sh", "-c",
                '"$HOME/.local/bin/emoji-insert" "$1" "$2" || ' +
                'notify-send -t 3500 "No se pudo insertar el emoji" "Usa el clic derecho para copiarlo."',
                "emoji-picker", address, glyph]);
        }
    }
}
