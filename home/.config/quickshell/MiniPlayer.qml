import QtQuick
import Quickshell
import Quickshell.Wayland

// The media tab's surface over a fullscreen game. KWin raises a focused
// fullscreen window over the bar's Top layer (and over every keep-above
// window), never over the overlay layer. No bar to drop from here, so the
// tab hangs from the screen's top edge with the same fused shape: the bar
// part of the shape sits just above the screen, out of sight, and only its
// fillets into the tab show.
//
// Spans the screen, transparent, input masked to the tab. Takes no keyboard
// focus, so clicking it leaves the game focused.
PanelWindow {
    id: mini
    required property var shell

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "hyperion-media"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: tab.box }

    ShellShape {
        border: 0
        barHeight: 0
        osdWidth: tab.tabWidth
        osdHeight: tab.tabHeight
    }

    MediaTab {
        id: tab
        shell: mini.shell
        screenName: mini.screen ? mini.screen.name : ""
        barHeight: 0
    }
}
