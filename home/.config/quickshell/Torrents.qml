pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// qBittorrent's transfers for the dock (ring on its icon, list in the hover
// preview). ~/.local/bin/rice-qbt does the talking: it answers at once with
// {"running":false} while qBittorrent is not running, and only then reaches
// the Web UI API (127.0.0.1:8080, password in KWallet).
Singleton {
    id: root

    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/rice-qbt"

    property bool running: false
    // Running but the API did not answer (Web UI off, wrong password).
    property bool reachable: false
    property real dl: 0
    property real up: 0
    // Downloaded share (0-1) of everything unfinished, null when nothing is.
    property var progress: null
    // Unfinished torrents that are not stopped.
    property int active: 0
    // [{ hash, name, progress, dlspeed, eta, state, stopped }]
    property var torrents: []
    readonly property bool downloading: reachable && active > 0 && progress !== null

    // The dock item that is qBittorrent: its desktop entry or window class.
    function matches(names) {
        return names.some(n => n === "org.qbittorrent.qbittorrent" || n === "qbittorrent");
    }

    function stop(hash) { act("stop", hash); }
    function start(hash) { act("start", hash); }
    function act(verb, hash) {
        Quickshell.execDetached([helper, verb, hash || "all"]);
        refreshSoon.restart();
    }

    function speed(bytes) {
        const units = ["B/s", "KB/s", "MB/s", "GB/s"];
        let value = bytes || 0, unit = 0;
        while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit++; }
        return (unit === 0 ? Math.round(value) : value.toFixed(value < 10 ? 1 : 0)) + " " + units[unit];
    }
    // qBittorrent reports 8640000 (100 days) for "unknown".
    function eta(seconds) {
        if (!(seconds > 0) || seconds >= 8640000) return "";
        if (seconds < 60) return seconds + " s";
        if (seconds < 3600) return Math.round(seconds / 60) + " min";
        if (seconds < 86400) {
            const h = Math.floor(seconds / 3600), m = Math.round((seconds % 3600) / 60);
            return h + " h" + (m > 0 ? " " + m + " min" : "");
        }
        return Math.round(seconds / 86400) + " d";
    }

    function apply(text) {
        let data;
        try { data = JSON.parse(text); } catch (e) { return; }
        running = !!data.running;
        reachable = running && !!data.api;
        dl = reachable ? data.dl || 0 : 0;
        up = reachable ? data.up || 0 : 0;
        progress = reachable ? data.progress : null;
        active = reachable ? data.active || 0 : 0;
        torrents = reachable ? data.torrents || [] : [];
    }

    Process {
        id: poll
        command: [root.helper, "status"]
        stdout: StdioCollector { onStreamFinished: root.apply(text) }
    }
    // Every 2 s while it runs; a cheap pgrep every 5 s otherwise.
    Timer {
        interval: root.running ? 2000 : 5000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: if (!poll.running) poll.running = true
    }
    Timer {
        id: refreshSoon
        interval: 400
        onTriggered: if (!poll.running) poll.running = true
    }
}
