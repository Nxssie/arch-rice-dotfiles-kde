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

    Process {
        id: watcher
        running: true
        command: ["sh", "-c",
            "emit() { busctl --user -j get-property org.kde.KWin /VirtualDesktopManager " +
            "org.kde.KWin.VirtualDesktopManager current desktops 2>/dev/null | " +
            "jq -c -s '{current: .[0].data, desktops: [.[1].data[] | {index: .[0], id: .[1], name: .[2]}]}' 2>/dev/null; }; " +
            "emit; " +
            "dbus-monitor --session \"type='signal',path='/VirtualDesktopManager'\" 2>/dev/null | " +
            // emit failing means our stdout is gone (Quickshell reloaded or
            // quit): leave, or this pipeline outlives the shell as an orphan.
            "while read -r line; do case \"$line\" in signal*) emit || exit 1 ;; esac; done"]
        stdout: SplitParser {
            onRead: data => {
                try {
                    const state = JSON.parse(data);
                    root.desktops = state.desktops || [];
                    root.current = state.current || "";
                } catch (e) {}
            }
        }
        // KWin restarting or the session bus hiccuping should not leave the
        // bar frozen: restart the watcher.
        onExited: restartTimer.start()
    }
    Timer {
        id: restartTimer
        interval: 2000
        onTriggered: watcher.running = true
    }
}
