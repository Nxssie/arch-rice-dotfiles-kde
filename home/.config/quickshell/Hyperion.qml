pragma Singleton

import QtQuick
import QtWebSockets
import Quickshell
import Quickshell.Io

// The shell's link to Hyperion Core.
//
// Hyperion pushes "something changed" signals over its existing /ws; this
// re-fetches the shell snapshot when it hears one and holds the result in
// memory. Panels render the snapshot immediately. Token history has its own
// cache, revalidated on opening if older than a minute. Nothing here polls.
Singleton {
    id: root

    readonly property string host: Quickshell.env("HYPERION_HOST") || ""
    readonly property bool configured: host.length > 0
    readonly property string api: "http://" + host + "/api"

    // ---- Live state -------------------------------------------------------
    property bool connected: false
    property bool everLoaded: false
    property string lastError: ""

    property var calendarNext: null
    property var calendarUpcoming: []
    property var alarms: []
    property var aiProviders: []
    property string aiRefreshedAt: ""
    property var aiSpend: null
    // OpenCode's promotional free models: { go: [...], zen: [...] }.
    property var aiFreeModels: ({ go: [], zen: [] })
    // Public status pages: { providers, issues, models }, see ai-usage.
    property var aiStatus: ({})
    property bool aiSpendLoading: false
    property bool aiSpendFailed: false
    property double aiSpendLoadedAt: 0
    property var weatherCurrent: null
    property var weatherDaily: []
    property var acks: []

    // Events for whichever month the calendar is showing. Fetched per range
    // rather than "everything", so past months work and the payload stays
    // bounded no matter how many events accumulate.
    property var monthEvents: []
    property string monthKey: ""

    // AI usage now comes from ~/.local/bin/ai-usage (local files + Claude's
    // usage endpoint), not from Hyperion; "degraded" only tracks that.
    property bool aiLoaded: false
    readonly property bool degraded: !aiLoaded

    function request(path, onOk) {
        if (!configured) return;
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status === 200) {
                try {
                    onOk(JSON.parse(xhr.responseText));
                    root.lastError = "";
                } catch (error) {
                    root.lastError = "Bad response from Hyperion";
                }
            } else {
                root.lastError = xhr.status === 0
                    ? "Hyperion Core unreachable" : "Hyperion returned " + xhr.status;
            }
        };
        xhr.open("GET", root.api + path);
        xhr.send();
    }

    function post(path) {
        if (!configured) return;
        const xhr = new XMLHttpRequest();
        xhr.open("POST", root.api + path);
        xhr.send();
    }

    function refresh() {
        request("/shell/snapshot", data => {
            calendarNext = data.calendar ? data.calendar.next : null;
            calendarUpcoming = (data.calendar && data.calendar.upcoming) || [];
            alarms = data.alarms || [];
            weatherCurrent = data.weather ? data.weather.current : null;
            weatherDaily = (data.weather && data.weather.daily) || [];
            acks = data.acks || [];
            everLoaded = true;
        });
    }

    // The visible month, so the grid can mark days that have something on them.
    function loadMonth(year, month) {
        const key = year + "-" + month;
        if (key === monthKey) return;
        monthKey = key;
        const from = new Date(year, month, 1);
        const to = new Date(year, month + 1, 1);
        request("/calendar/events?from=" + encodeURIComponent(from.toISOString())
                + "&to=" + encodeURIComponent(to.toISOString()),
                data => {
                    const items = Array.isArray(data) ? data : (data.items || data.events || []);
                    monthEvents = items;
                });
    }

    function eventsOn(year, month, day) {
        return monthEvents.filter(item => {
            const start = new Date(item.startAt);
            return start.getFullYear() === year && start.getMonth() === month
                && start.getDate() === day;
        });
    }

    function acknowledge(kind, id) {
        post("/shell/acks/" + kind + "/" + id + "/acknowledge");
        refreshSoon.restart();
    }

    function refreshAiUsage() {
        if (!aiProcess.running) aiProcess.running = true;
    }
    function refreshAiSpend() { refreshAiUsage(); }

    Process {
        id: aiProcess
        running: true
        command: [Quickshell.env("HOME") + "/.local/bin/ai-usage"]
        onRunningChanged: root.aiSpendLoading = running
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text);
                    root.aiProviders = data.aiUsage.providers || [];
                    root.aiRefreshedAt = data.aiUsage.refreshedAt || "";
                    root.aiSpend = data.spend;
                    root.aiFreeModels = data.freeModels || { go: [], zen: [] };
                    root.aiStatus = data.status || {};
                    root.aiSpendFailed = false;
                    root.aiSpendLoadedAt = Date.now();
                    root.aiLoaded = true;
                } catch (error) {
                    root.aiSpendFailed = true;
                }
            }
        }
    }
    Timer { interval: 60000; running: true; repeat: true; onTriggered: root.refreshAiUsage() }

    Timer { id: spendSoon; interval: 700; onTriggered: root.refreshAiSpend() }

    Timer { id: refreshSoon; interval: 700; onTriggered: root.refresh() }

    // ---- Push -------------------------------------------------------------
    WebSocket {
        id: socket
        url: root.configured ? "ws://" + root.host + "/ws" : ""
        active: root.configured

        onStatusChanged: {
            if (socket.status === WebSocket.Open) {
                root.connected = true;
                root.lastError = "";
                root.refresh();
                spendSoon.restart();
            } else if (socket.status === WebSocket.Closed
                       || socket.status === WebSocket.Error) {
                root.connected = false;
                if (root.configured) reconnect.restart();
            }
        }

        onTextMessageReceived: message => {
            let type = "";
            try {
                type = (JSON.parse(message) || {}).type || "";
            } catch (error) {
                return;
            }
            // Hyperion's signals carry no payload, so any relevant one just
            // means "ask again".
            if (type.startsWith("calendar.") || type.startsWith("alarms.")
                || type.startsWith("acks.") || type.startsWith("ai.usage.")
                || type.startsWith("homeassistant.")) {
                root.refresh();
                if (type.startsWith("calendar.")) {
                    root.monthKey = "";  // force the visible month to reload
                }
            }
            if (type.startsWith("ai.usage.")) spendSoon.restart();
        }
    }

    Timer {
        id: reconnect
        interval: 5000
        onTriggered: {
            socket.active = false;
            socket.active = true;
        }
    }

    Component.onCompleted: refresh()
}
