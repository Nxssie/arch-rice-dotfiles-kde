import QtQuick
import Quickshell
import Quickshell.Wayland

// The drawer covers the whole screen and must not reserve any of it, so these
// zero-input windows are what actually keep tiled windows inside the border
// and out from under the bar.
Scope {
    id: root
    required property var screen
    property int border: 0
    property int barHeight: 38

    component Zone: PanelWindow {
        screen: root.screen
        color: "transparent"
        implicitWidth: 1
        implicitHeight: 1
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "hyperion-exclusion"
        mask: Region {}
    }

    Zone {
        anchors { top: true; left: true; right: true }
        exclusiveZone: root.border + root.barHeight
    }
    Zone {
        anchors { left: true; top: true; bottom: true }
        exclusiveZone: root.border
    }
    Zone {
        anchors { right: true; top: true; bottom: true }
        exclusiveZone: root.border
    }
    Zone {
        anchors { bottom: true; left: true; right: true }
        exclusiveZone: root.border
    }
}
