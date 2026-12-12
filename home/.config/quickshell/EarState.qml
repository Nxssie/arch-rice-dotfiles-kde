pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Nothing Ear earbuds, through a nothing-ear CLI (not included; without it this stays idle).
//
// The buds take exactly one RFCOMM link, so this never opens its own: it runs
// `nothing-ear watch`, which attaches to whichever process already owns the
// link (the GTK window, a daemon) or becomes the owner itself. Either way it
// prints one JSON line per state change, and the shell holds the latest.
// Commands go out as plain CLI calls, which are relayed through the owner.
Singleton {
    id: root

    readonly property string bin: "/home/nxssie/.local/bin/nothing-ear"

    property var state: ({})

    readonly property bool connected: state.connected === true
    readonly property var battery: state.battery || ({})
    readonly property int leftLevel: battery.left ? battery.left.level : -1
    readonly property int rightLevel: battery.right ? battery.right.level : -1
    readonly property int caseLevel: battery.case ? battery.case.level : -1
    readonly property bool charging: !!((battery.left && battery.left.charging)
        || (battery.right && battery.right.charging))

    // The bar's one number: the bud that will die first.
    readonly property int budsLevel: {
        const levels = [leftLevel, rightLevel].filter(level => level >= 0);
        return levels.length ? Math.min(...levels) : -1;
    }

    readonly property var ncLevels: ["high", "mid", "low", "adaptive"]
    readonly property string anc: state.anc || ""
    readonly property bool noiseCancelling: ncLevels.includes(anc)
    // "nc" | "transparency" | "off" | "" — the three-way mode, strength aside.
    readonly property string mode: noiseCancelling ? "nc" : anc
    readonly property string ncLevel: state.nc_level || "adaptive"
    readonly property string eq: state.eq || ""
    readonly property bool bassEnabled: state.bass_enabled === true
    readonly property int bassLevel: state.bass_level || 3
    readonly property bool lowLatency: state.low_latency === true
    readonly property bool inEar: state.in_ear === true
    readonly property string firmware: state.firmware || ""

    // Optimistic: the owner confirms within half a second, but a chip that
    // waits that long to light up reads as a missed click.
    function patch(changes) {
        root.state = Object.assign({}, root.state, changes);
    }

    function run(args) {
        Quickshell.execDetached([root.bin].concat(args));
    }

    function setMode(next) {
        const value = next === "nc" ? root.ncLevel : next;
        patch({ "anc": value });
        run(["anc", value]);
    }
    function setNcLevel(level) {
        patch({ "anc": level, "nc_level": level });
        run(["anc", level]);
    }
    function cycleMode() {
        const order = ["nc", "transparency", "off"];
        const index = order.indexOf(root.mode);
        setMode(order[(index + 1) % order.length]);
    }
    function setEq(preset) {
        patch({ "eq": preset });
        run(["eq", preset]);
    }
    function setBass(enabled, level) {
        const next = level || root.bassLevel;
        patch({ "bass_enabled": enabled, "bass_level": next });
        run(["bass", enabled ? String(next) : "off"]);
    }
    function setLowLatency(enabled) {
        patch({ "low_latency": enabled });
        run(["latency", enabled ? "on" : "off"]);
    }
    function setInEar(enabled) {
        patch({ "in_ear": enabled });
        run(["inear", enabled ? "on" : "off"]);
    }

    Process {
        id: watcher
        command: [root.bin, "watch"]
        running: LocalTools.has("nothing-ear")
        stdout: SplitParser {
            onRead: line => {
                try {
                    root.state = JSON.parse(line);
                } catch (error) {
                    // A partial line during shutdown; the next one replaces it.
                }
            }
        }
        // The watcher only exits if something is badly wrong (the script
        // moved, python broke). Back off and try again rather than spinning.
        onExited: {
            root.state = ({});
            restartTimer.start();
        }
    }

    Timer {
        id: restartTimer
        interval: 5000
        onTriggered: watcher.running = true
    }

    // For keybinds: `qs ipc call ear cycle`.
    IpcHandler {
        target: "ear"
        function cycle(): void { root.cycleMode(); }
        function mode(next: string): void { root.setMode(next); }
    }
}
