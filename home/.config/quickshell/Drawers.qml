import QtQuick
import Quickshell
import Quickshell.Wayland

// One surface per screen holding the bar and every panel.
//
// This is the structural reason the shell reads as a single designed object
// rather than a collection of windows: panels share a coordinate space with
// the bar, so they can be positioned against the module that opened them and
// animate out of it. Input is masked to just the bar while nothing is open,
// so the rest of the desktop stays clickable.
PanelWindow {
    id: drawer
    required property var shellState
    required property var shell

    // Derived in shell.qml from its own list of panels, rather than restated
    // here where it silently fell out of date.
    readonly property bool anyOpen: shell.anyPanelOpen

    // Which screen shows toasts (primary while connected, else focused).
    property string toastScreenName: ""

    // Live focus. The OSD rides this: volume and brightness feedback belongs
    // wherever you are looking right now, and it owns no input, so following
    // the cursor across monitors costs nothing. Falls back to true when the
    // focused monitor is unknown so a missing signal cannot silence it.
    readonly property bool isFocusedScreen: {
        // KDE: the monitor under the pointer, else the active window's.
        const name = DockState.cursorScreen || DockState.activeOutput;
        if (!name) return true;
        return screen.name === name;
    }

    // Latched focus. Panels present here: the screen is claimed when a panel
    // opens and held until it closes, so a panel stays on the monitor it was
    // opened on instead of chasing the cursor. Only while nothing has claimed
    // a screen does this fall back to live focus, which is what makes the
    // claim on the next open land on the right monitor.
    readonly property bool isPanelScreen: {
        const owner = shell.panelScreenName;
        if (owner == null || owner.length === 0) return drawer.isFocusedScreen;
        return screen.name === owner;
    }
    readonly property bool showingPanel: drawer.anyOpen && drawer.isPanelScreen
    readonly property bool isToastScreen: drawer.screen.name === drawer.toastScreenName

    // The one knob for how much room the shell frames the desktop with.
    property int border: 0
    property var activePanel: null

    // ---- The shell's one animated form --------------------------------
    //
    // Every panel shares this. Opening unfolds it from the module that was
    // clicked; closing retracts it back into that module; switching panels
    // simply retargets it, so the shape travels and reshapes across the bar
    // rather than one panel vanishing and another appearing.
    property real lastAnchorCentre: width / 2
    property real lastAnchorWidth: 120

    readonly property real shapeY: bar.height

    readonly property real targetX: activePanel
        ? activePanel.targetX : lastAnchorCentre - lastAnchorWidth / 2
    readonly property real targetWidth: activePanel ? activePanel.cardWidth : lastAnchorWidth
    readonly property real targetHeight: activePanel ? activePanel.cardHeight : 0

    // Assigned rather than bound, so a fresh open can be snapped onto its own
    // anchor before animating. Bound, the form would start from wherever the
    // last panel left it and appear to fly in from across the screen.
    property bool animateShape: true
    property real shapeX: 0
    property real shapeWidth: 0
    property real shapeHeight: 0

    function applyTargets() {
        shapeX = targetX;
        shapeWidth = targetWidth;
        shapeHeight = targetHeight;
    }

    onActivePanelChanged: {
        if (activePanel && shapeHeight < 1) {
            // Nothing is open yet: place the collapsed form on this trigger.
            animateShape = false;
            shapeX = activePanel.anchorCentre - activePanel.anchorWidth / 2;
            shapeWidth = activePanel.anchorWidth;
            shapeHeight = 0;
            animateShape = true;
        }
        applyTargets();
    }

    onTargetXChanged: applyTargets()
    onTargetWidthChanged: applyTargets()
    onTargetHeightChanged: applyTargets()

    Behavior on shapeX {
        enabled: drawer.animateShape
        NumberAnimation {
            duration: Theme.durationSpatial
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveSpatial
        }
    }
    Behavior on shapeWidth {
        enabled: drawer.animateShape
        NumberAnimation {
            duration: Theme.durationSpatial
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveSpatial
        }
    }
    Behavior on shapeHeight {
        enabled: drawer.animateShape
        NumberAnimation {
            duration: Theme.durationSpatial
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveSpatial
        }
    }

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "hyperion-shell"
    WlrLayershell.keyboardFocus: drawer.showingPanel && !emojiOverlay.active
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // With a panel open the whole surface takes input, so clicking anywhere
    // outside the card dismisses it -- on every screen, not just the one
    // showing it, because "click away to close" has to include the other
    // monitors. Otherwise only the bar and any live toast are clickable and
    // everything else falls through to the desktop.
    mask: drawer.anyOpen ? null : idleRegion

    Region {
        id: idleRegion
        Region { item: bar }
        Region { item: toast }
    }

    // Everything below is drawn onto this one shape.
    ShellShape {
        id: shape
        border: drawer.border
        barHeight: bar.height
        panelX: drawer.shapeX
        panelY: drawer.shapeY
        panelWidth: drawer.shapeWidth
        panelHeight: drawer.shapeHeight
        osdWidth: osd.tabWidth
        osdHeight: osd.tabHeight
    }

    // The screens that are not showing the panel still have to dismiss it: the
    // Popover that would catch this click only exists on the owning screen.
    // Sits below the bar, so bar buttons over here keep working and simply
    // open their own panel instead.
    MouseArea {
        anchors.fill: parent
        enabled: drawer.anyOpen && !drawer.isPanelScreen
        onPressed: drawer.shell.closePanels()
    }

    Bar {
        id: bar
        shellState: drawer.shellState
        shell: drawer.shell
        border: drawer.border
        screenName: drawer.screen.name
    }

    CalendarPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.clockAnchor
    }
    NetworkPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.networkAnchor
    }
    SystemPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.systemAnchor
    }
    LevelsPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.levelsAnchor
    }
    AiUsagePanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.aiAnchor
    }
    LocalModelPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.localModelAnchor
    }
    TorrentsPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.torrentsAnchor
    }
    ContainersPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.containersAnchor
    }
    BatteryPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.batteryAnchor
    }
    NotificationCenter {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.notificationsAnchor
    }
    SettingsPanel {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.settingsAnchor
    }
    SessionMenu {
        shellState: drawer.shellState
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
        anchorItem: bar.sessionAnchor
    }
    TrayMenu {
        shell: drawer.shell
        host: drawer
        border: drawer.border
        presenting: drawer.isPanelScreen
    }
    ShortcutsPanel {
        shell: drawer.shell
        presenting: drawer.isPanelScreen
    }

    Launcher {
        shell: drawer.shell
        presenting: drawer.isPanelScreen
    }

    // Keep the existing surface in tiled apps: destroying a separate layer
    // can redirect keyboard focus to the tile under the mouse on dismissal.
    Loader {
        anchors.fill: parent
        active: drawer.shell.emojiOpen && drawer.isPanelScreen && !drawer.shell.emojiOverlay
        sourceComponent: EmojiPicker { shell: drawer.shell }
    }

    // Fullscreen apps hide the bar's Top layer. Only then create an overlay.
    Loader {
        id: emojiOverlay
        active: drawer.shell.emojiOpen && drawer.isPanelScreen && drawer.shell.emojiOverlay
        sourceComponent: PanelWindow {
            screen: drawer.screen
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "emoji-picker"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            EmojiPicker {
                anchors.fill: parent
                shell: drawer.shell
            }
        }
    }

    ThemeCarousel {
        shell: drawer.shell
        presenting: drawer.isPanelScreen
    }

    NotificationToast {
        id: toast
        shellState: drawer.shellState
        presenting: drawer.isToastScreen
    }
    Osd {
        id: osd
        shellState: drawer.shellState
        barHeight: bar.height
        // A panel open on this screen already shows the level it would report,
        // and its card is where the tab would grow.
        presenting: drawer.isFocusedScreen && !drawer.showingPanel
    }
}
