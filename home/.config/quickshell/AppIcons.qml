pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// App icons by file path, so an app installed after the shell started still
// shows its icon. Qt's theme lookup keeps the icon directories it read at
// startup and misses icons installed later. This index reads hicolor and
// pixmaps straight from disk and is rebuilt whenever the installed apps
// change.
Singleton {
    id: root

    // icon name -> absolute path of its best file (scalable SVG, else the
    // largest PNG)
    property var index: ({})

    // A source for IconImage: the theme's icon when Qt finds it, else the
    // file from the index, else `fallback` from the theme. "" when nothing
    // matches.
    function lookup(name, fallback) {
        if (name) {
            if (name.startsWith("/")) return "file://" + name;
            if (name.indexOf("://") > 0) return name;
            const themed = Quickshell.iconPath(name, true);
            if (themed) return themed;
            const file = root.index[name];
            if (file) return "file://" + file;
        }
        return fallback ? Quickshell.iconPath(fallback, true) : "";
    }

    function rank(path) {
        if (path.indexOf("/scalable/") >= 0 && path.endsWith(".svg")) return 100000;
        const m = /\/(\d+)x\d+(@\d+)?\//.exec(path);
        if (m) return parseInt(m[1]);
        return 1; // pixmaps
    }

    function rebuild(lines) {
        const best = {};
        for (const path of lines) {
            if (!path) continue;
            const file = path.substring(path.lastIndexOf("/") + 1);
            const name = file.replace(/\.(png|svg)$/, "");
            const r = rank(path);
            if (!best[name] || r > best[name].rank) best[name] = { path: path, rank: r };
        }
        const out = {};
        for (const name in best) out[name] = best[name].path;
        root.index = out;
    }

    Process {
        id: scan
        command: ["sh", "-c",
            'for d in "$HOME/.local/share/icons/hicolor" /usr/share/icons/hicolor '
            + '"$HOME/.local/share/flatpak/exports/share/icons/hicolor" '
            + '/var/lib/flatpak/exports/share/icons/hicolor; do '
            + '[ -d "$d" ] && find -L "$d" -path "*/apps/*" \\( -name "*.png" -o -name "*.svg" \\); done; '
            + '[ -d /usr/share/pixmaps ] && find -L /usr/share/pixmaps -maxdepth 1 \\( -name "*.png" -o -name "*.svg" \\); true']
        stdout: StdioCollector {
            onStreamFinished: root.rebuild(text.split("\n"))
        }
    }

    // Package installs touch several files at once: scan once they settle.
    Timer {
        id: rescan
        interval: 1500
        onTriggered: scan.running = true
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { rescan.restart(); }
    }

    Component.onCompleted: scan.running = true
}
