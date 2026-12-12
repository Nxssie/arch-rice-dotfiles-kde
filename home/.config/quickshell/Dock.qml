import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

// Bottom dock, one per screen. Auto-hides: a thin strip along the bottom edge
// reveals it on hover, and it slides away shortly after the pointer leaves.
// Left click focuses / cycles / launches, middle click opens a new window,
// right click pins or unpins.
PanelWindow {
    id: dock
    required property var modelData
    screen: modelData

    readonly property int iconSize: 40
    readonly property int pad: 8
    readonly property int gap: 8
    readonly property int tipRoom: 40   // space above the body for hover labels
    readonly property int sideRoom: 160 // space beside it so long labels aren't cut
    readonly property int bodyWidth: Math.max(row.implicitWidth + pad * 2, 120)
    readonly property int bodyHeight: iconSize + pad * 2 + 6
    readonly property var items: DockState.itemsFor(screen ? screen.name : "")
    // A button held over the dock pins it open. Without this, a slow right
    // click (or one that lands while the pointer crosses the body) could start
    // the hide timer, swap the input mask to the bottom strip mid-press, and
    // let the release fall through to the window underneath: pinning and
    // activating something at the same time.
    property bool holdingButton: false
    property bool revealed: bodyHover.hovered || hitArea.containsMouse || edge.containsMouse
        || menuOpen || holdingButton
    property bool menuOpen: false
    property bool shown: false

    onRevealedChanged: {
        if (revealed) { hideTimer.stop(); shown = true; }
        else hideTimer.restart();
    }
    Timer { id: hideTimer; interval: 500; onTriggered: dock.shown = false }

    anchors.bottom: true
    implicitWidth: bodyWidth + sideRoom * 2
    implicitHeight: tipRoom + bodyHeight + gap
    exclusiveZone: 0
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "rice-dock"
    // Input regions are fixed rectangles, never the sliding body: masking the
    // animated body made the pointer fall outside it mid-slide (and in the gap
    // under it), which hid the dock again and bounced it up and down.
    mask: Region { item: dock.shown ? hitArea : edge }

    // Hover target while hidden: the bottom 3 px under the dock.
    MouseArea {
        id: edge
        x: dock.sideRoom; width: dock.bodyWidth
        anchors.bottom: parent.bottom
        height: 3
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }
    // Hover target while shown: the body plus the gap below it.
    MouseArea {
        id: hitArea
        x: dock.sideRoom; width: dock.bodyWidth
        y: dock.tipRoom
        height: dock.bodyHeight + dock.gap
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }


    Rectangle {
        id: body
        width: dock.bodyWidth
        height: dock.bodyHeight
        x: dock.sideRoom
        y: dock.shown ? dock.tipRoom : dock.height + 4
        radius: Theme.radiusLarge
        color: Theme.bar
        border.width: 1
        border.color: Theme.border
        Behavior on y { NumberAnimation { duration: Theme.durationSpatialFast; easing.type: Easing.OutCubic } }
        // Passive: stays hovered while the pointer is over the icons' own
        // MouseAreas (a sibling MouseArea lost hover there and hid the dock).
        HoverHandler { id: bodyHover }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6

            Repeater {
                model: dock.items
                Item {
                    id: cell
                    required property var modelData
                    readonly property var entry: DockState.entryFor(modelData.key)
                    readonly property bool running: modelData.windows.length > 0 || !!modelData.hidden
                    readonly property bool focused: modelData.windows.some(w => w.active)
                    width: dock.iconSize + 6
                    height: dock.iconSize + 6

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusMedium
                        color: cell.focused ? Theme.accentSoft
                             : mouse.containsMouse ? Theme.surfaceHover : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.motionMicro } }
                    }

                    IconImage {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -2
                        implicitSize: dock.iconSize - 6
                        source: Quickshell.iconPath(cell.entry ? cell.entry.icon : cell.modelData.key,
                                                    "application-x-executable")
                        opacity: cell.running || mouse.containsMouse ? 1 : 0.8
                    }

                    // One dot per window (max 3), accent when focused.
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 1
                        spacing: 3
                        Repeater {
                            model: Math.min(cell.modelData.windows.length, 3)
                            Rectangle {
                                width: cell.focused ? 8 : 4; height: 4; radius: 2
                                color: cell.focused ? Theme.accent : Theme.textDim
                            }
                        }
                        // Hidden to the tray: running, but no window to count.
                        Rectangle {
                            visible: !!cell.modelData.hidden
                            width: 4; height: 4; radius: 2
                            color: "transparent"
                            border.width: 1
                            border.color: Theme.textDim
                        }
                    }

                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onPressed: dock.holdingButton = true
                        onReleased: dock.holdingButton = false
                        onCanceled: dock.holdingButton = false
                        onClicked: event => {
                            event.accepted = true;
                            if (event.button === Qt.MiddleButton) DockState.launch(cell.modelData, true);
                            else if (event.button === Qt.RightButton) DockState.togglePin(cell.modelData);
                            else DockState.activate(cell.modelData, dock.screen ? dock.screen.name : "");
                        }
                    }

                    // Name / window title above the icon on hover.
                    Rectangle {
                        visible: mouse.containsMouse
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -height - 8
                        width: tip.implicitWidth + 16
                        height: tip.implicitHeight + 8
                        radius: Theme.radiusSmall
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.border
                        Text {
                            id: tip
                            anchors.centerIn: parent
                            text: {
                                const w = cell.modelData.windows;
                                const name = cell.entry ? cell.entry.name : cell.modelData.key;
                                const title = w.length === 1 ? w[0].title : w.length > 1 ? w.length + " windows" : "";
                                // Drop the browser-style " - Helium" suffix; the name says it.
                                const first = (name || "").split(" ")[0];
                                const clean = first ? title.replace(new RegExp("\\s[-—–]\\s[^-—–]*" + first + "[^-—–]*$", "i"), "") : title;
                                const label = clean && clean !== name ? name + " · " + clean : name;
                                return label.length > 48 ? label.slice(0, 45) + "…" : label;
                            }
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontCaption
                        }
                    }
                }
            }
        }
    }
}
