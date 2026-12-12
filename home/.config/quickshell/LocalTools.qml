pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Probe once per shell, not once per monitor or every few seconds. A clean
// install never starts a personal background tool or offers a dead button.
Singleton {
    id: root
    property var available: []
    function has(name) { return available.includes(name); }

    Process {
        running: true
        command: ["sh", "-c", `
            for tool in control-center cutout-cam-panel hex mail-toggle nothing-ear peripheral-battery update-guard emoji-insert; do
                [ -x "$HOME/.local/bin/$tool" ] && echo "$tool"
            done
            [ -r "$HOME/.face" ] && echo face
            exit 0`]
        stdout: StdioCollector {
            onStreamFinished: root.available = text.trim().split("\n")
        }
    }
}
