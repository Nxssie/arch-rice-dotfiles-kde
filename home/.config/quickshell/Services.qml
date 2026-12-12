pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The background tools the Settings panel switches: Cutout Cam (virtual
// webcam, user service with a local web UI) and Hex (dictation, user
// service with its own window). Both are systemd user units, so "on" simply
// means the unit is running; their full settings live in their own windows.
Singleton {
    id: root

    property bool camActive: false
    property string camMode: ""          // blur | image | color | none
    property bool camPaused: false
    // Unit running but its API silent: cutout-cam is waiting for the webcam
    // to show up (it polls rather than crash-looping on a missing camera).
    property bool camWaiting: false
    property var camUsers: []            // other processes reading /dev/video10
    readonly property bool camInUse: camActive && camUsers.length > 0

    property bool hexActive: false
    property string hexHotkey: ""

    readonly property string camUrl: "http://127.0.0.1:8710/"

    // Fast while the panel is open, slow otherwise (the bar's camera glyph
    // still needs to notice a call starting).
    property bool watching: false

    readonly property bool installed: LocalTools.has("hex") || LocalTools.has("cutout-cam-panel")
    function refresh() { if (installed && !probe.running) probe.running = true; }

    function setCam(on) {
        camActive = on;
        Quickshell.execDetached(["systemctl", "--user", on ? "start" : "stop", "cutout-cam"]);
        settle.restart();
    }
    function setHex(on) {
        hexActive = on;
        Quickshell.execDetached(["systemctl", "--user", on ? "start" : "stop", "hex"]);
        settle.restart();
    }

    // Cutout Cam's settings are its web UI, a Brave app window parked on
    // special:cutoutcam. cutout-cam-panel shows / hides it (and starts the
    // service and the window when needed), same as the Stream Deck key.
    function openCam() {
        Quickshell.execDetached(["/home/nxssie/.local/bin/cutout-cam-panel"]);
        settle.restart();
    }
    function openHex() {
        if (!hexActive) setHex(true);
        Quickshell.execDetached(["sh", "-c", "$HOME/.local/bin/hex start >/dev/null 2>&1; $HOME/.local/bin/hex window show"]);
    }

    Timer { id: settle; interval: 1200; onTriggered: root.refresh() }
    Timer {
        interval: root.watching ? 2000 : 6000
        running: root.installed; repeat: true; triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: probe
        // Line 1: cam unit state. Line 2: hex unit state. Line 3: cam API
        // state (JSON) when running. Line 4: names of processes holding the
        // virtual camera other than cutout-cam itself.
        command: ["sh", "-c", `
            cam=$(systemctl --user is-active cutout-cam); echo "$cam"
            systemctl --user is-active hex
            if [ "$cam" = active ]; then
                curl -s --max-time 1 http://127.0.0.1:8710/api/state | tr -d '\\n'; echo
                for p in $(fuser /dev/video10 2>/dev/null); do
                    c=$(cat /proc/$p/comm 2>/dev/null); [ "$c" != cutout-cam ] && printf '%s ' "$c"
                done; echo
            fi`]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                root.camActive = lines[0] === "active";
                root.hexActive = lines[1] === "active";
                root.camWaiting = root.camActive && !lines[2];
                if (root.camActive && lines[2]) {
                    try {
                        const state = JSON.parse(lines[2]);
                        root.camMode = state.settings.mode;
                        root.camPaused = state.settings.paused;
                    } catch (error) {}
                    root.camUsers = (lines[3] || "").trim().split(/\s+/).filter(name => name.length > 0);
                } else {
                    root.camUsers = [];
                }
            }
        }
    }

    Process {
        command: [Quickshell.env("HOME") + "/.local/bin/hex", "settings", "get", "dictation_hotkey"]
        running: LocalTools.has("hex")
        stdout: StdioCollector {
            onStreamFinished: {
                // "control+space" -> "Ctrl+Space"
                const raw = text.trim().split(/\s+/).pop() || "";
                root.hexHotkey = raw.split("+").map(part => {
                    const names = { control: "Ctrl", option: "Alt", alt: "Alt", shift: "Shift", command: "Super", space: "Space" };
                    return names[part] ?? (part.charAt(0).toUpperCase() + part.slice(1));
                }).join("+");
            }
        }
    }
}
