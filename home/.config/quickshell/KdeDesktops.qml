pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// KDE Plasma (KWin) virtual desktops, standing in for Quickshell.Hyprland's
// workspaces. Reads org.kde.KWin.VirtualDesktopManager over D-Bus and
// re-reads it whenever KWin signals a change on that object.
Singleton {
    id: root

    // [{ index, id, name }], in KWin's order
    property var desktops: []
    property string current: ""

    function activate(id) {
        Quickshell.execDetached(["busctl", "--user", "set-property", "org.kde.KWin",
            "/VirtualDesktopManager", "org.kde.KWin.VirtualDesktopManager", "current", "s", id]);
    }

    // One-shot read of the current state.
    Process {
        id: reader
        running: true
        command: ["sh", "-c",
            "busctl --user -j get-property org.kde.KWin /VirtualDesktopManager " +
            "org.kde.KWin.VirtualDesktopManager current desktops 2>/dev/null | " +
            "jq -c -s '{current: .[0].data, desktops: [.[1].data[] | {index: .[0], id: .[1], name: .[2]}]}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const state = JSON.parse(text);
                    root.desktops = state.desktops || [];
                    root.current = state.current || "";
                } catch (e) {}
            }
        }
    }
    function refresh() {
        if (reader.running) rereadTimer.restart();
        else reader.running = true;
    }
    Timer { id: rereadTimer; interval: 100; onTriggered: root.refresh() }

    // dbus-monitor run directly, not at the end of a shell pipeline: a
    // pipeline outlived every hot reload as an orphan (they piled up in the
    // service's cgroup); a direct child is killed with its Process.
    Process {
        id: watcher
        running: true
        command: ["dbus-monitor", "--session", "type='signal',path='/VirtualDesktopManager'"]
        stdout: SplitParser {
            onRead: line => { if (line.startsWith("signal")) root.refresh(); }
        }
        // KWin restarting or the session bus hiccuping should not leave the
        // bar frozen: restart the watcher.
        onExited: restartTimer.start()
    }
    Timer {
        id: restartTimer
        interval: 2000
        onTriggered: { watcher.running = true; root.refresh(); }
    }
}
