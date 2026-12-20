import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

// Bottom dock, one per screen. Auto-hides: a thin strip along the bottom edge
// reveals it on hover, and it slides away shortly after the pointer leaves.
// Left click focuses / cycles / launches, middle click opens a new window,
// right click opens a context menu (desktop actions, new window, pin, close).
// Hovering an app with windows lists them in a popup above the icon.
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
    // Frozen while an icon is dragged: the list is rebuilt on every window
    // update, and destroying the delegate under the pointer ends the drag.
    readonly property var liveItems: DockState.itemsFor(screen ? screen.name : "")
    property var items: liveItems
    onLiveItemsChanged: if (!dragKey) items = liveItems

    // Drag to reorder. The dragged icon follows the pointer and the others
    // slide aside; the new order is committed on release.
    readonly property int cellStep: iconSize + 6 + 6
    property string dragKey: ""
    property int dragFrom: -1
    property real dragDx: 0
    readonly property int pinnedCount: items.filter(i => i.pinned).length
    // The divider counts as a slot of its own while dragging: an unpinned app
    // pulled half a cell left of its first place stays put and the divider
    // hops to its right (pinned last, nothing else moves); further left it
    // slides in among the pinned ones. Pinned apps stay in the pinned block.
    readonly property var dragTarget: {
        if (dragKey === "") return { to: -1, pin: false };
        const n = items.length, p = pinnedCount, steps = dragDx / cellStep;
        if (items[dragFrom] && items[dragFrom].pinned)
            return { to: Math.max(0, Math.min(p - 1, Math.round(dragFrom + steps))), pin: true };
        const slot = Math.round(dragFrom + 1 + steps);
        if (slot >= p + 1) return { to: Math.max(p, Math.min(n - 1, slot - 1)), pin: false };
        return { to: Math.max(0, Math.min(p, slot)), pin: true };
    }
    readonly property int dragTo: dragTarget.to
    // Pinned count as it will be after the drop: where the divider goes.
    readonly property int dividerAt: dragKey !== "" && dragTarget.pin && !(items[dragFrom] || {}).pinned
        ? pinnedCount + 1 : pinnedCount
    function endDrag(commit) {
        const pinning = dragTarget.pin && !(items[dragFrom] || {}).pinned;
        if (commit && (dragTo !== dragFrom || pinning)) DockState.move(items, dragFrom, dragTo, dragTarget.pin);
        dragKey = "";
        dragDx = 0;
        dragFrom = -1;
        items = liveItems;
    }
    // A button held over the dock pins it open. Without this, a slow right
    // click (or one that lands while the pointer crosses the body) could start
    // the hide timer, swap the input mask to the bottom strip mid-press, and
    // let the release fall through to the window underneath: pinning and
    // activating something at the same time.
    property bool holdingButton: false
    property bool revealed: bodyHover.hovered || hitArea.containsMouse || edge.containsMouse
        || menuOpen || preview.visible || holdingButton
    readonly property bool menuOpen: menu.visible
    property bool shown: false

    onRevealedChanged: {
        if (revealed) { hideTimer.stop(); shown = true; }
        else hideTimer.restart();
    }
    Timer { id: hideTimer; interval: 500; onTriggered: dock.shown = false }
    onShownChanged: if (!shown) { preview.visible = false; menu.visible = false; }

    // Hover preview: opens after a short dwell on an icon with windows, and
    // closes a moment after the pointer leaves both the icon and the popup.
    // Tracked by key, not by delegate: the Repeater rebuilds every cell on
    // each window-list update, which would destroy an anchored Item.
    property string hoverKey: ""
    function itemByKey(key) { return key ? dock.items.find(i => i.key === key) || null : null; }
    // Anchor rect (window coords) of the icon with that key, top edge of the cell.
    function cellRect(key) {
        const index = dock.items.findIndex(i => i.key === key);
        const cell = dock.iconSize + 6;
        const x = dock.sideRoom + row.x + Math.max(index, 0) * (cell + row.spacing);
        return Qt.rect(x, dock.tipRoom + (dock.bodyHeight - cell) / 2, cell, cell);
    }
    // The popups never move: each spans the whole dock window, anchored above
    // the body, and only its box (the input mask) slides over the icon. A
    // shown popup was not repositioned when its anchor changed, so moving
    // from one icon to another left the list over the first one.
    function boxX(key, boxWidth) {
        const r = cellRect(key);
        return Math.max(0, Math.min(dock.width - boxWidth, r.x + r.width / 2 - boxWidth / 2));
    }
    // Worth a preview: windows to list, or a player to control (an app hidden
    // to the tray that is still playing).
    function hasPreview(item) {
        return !!item && (item.windows.length > 0 || !!DockState.playerFor(item)
            || (Torrents.reachable && DockState.isTorrent(item)));
    }
    function showAt(popup, key) {
        popup.key = key;
        popup.visible = true;
    }

    // Popup state lives here; the windows themselves are rebuilt on every
    // open (LazyLoader) and whenever the dock changes width. Quickshell
    // places a popup once, when it is first mapped, and a later anchor or size
    // change left it where it was: over the wrong icon, or off to one side.
    // Fixed height, box at the bottom, so content changes never resize it.
    readonly property int popupHeight: 480
    property bool relayout: false
    onWidthChanged: if (preview.visible || menu.visible) {
        relayout = true;
        Qt.callLater(() => dock.relayout = false);
    }
    QtObject {
        id: preview
        property bool visible: false
        property bool hovered: false
        property string key: ""
        readonly property var item: dock.itemByKey(key)
        readonly property var entry: item ? DockState.entryFor(item.key) : null
        // Its MPRIS player, if any: media controls above the window list.
        readonly property var player: DockState.playerFor(item)
        // qBittorrent: its transfers above the window list.
        readonly property bool torrents: Torrents.reachable && DockState.isTorrent(item)
        onVisibleChanged: if (!visible) { key = ""; hovered = false; }
        // Gone when the app's last window closes and no player is left.
        onItemChanged: if (visible && !dock.hasPreview(item)) visible = false
        onPlayerChanged: if (visible && !dock.hasPreview(item)) visible = false
    }
    QtObject {
        id: menu
        property bool visible: false
        property string title: ""
        property var items: []
        property string key: ""
    }

    Timer {
        id: previewOpenTimer
        interval: 350
        onTriggered: {
            const item = dock.itemByKey(dock.hoverKey);
            if (menu.visible || !dock.hasPreview(item)) return;
            dock.showAt(preview, dock.hoverKey);
        }
    }
    Timer {
        id: previewCloseTimer
        interval: 250
        onTriggered: if (!preview.hovered && dock.hoverKey !== preview.key) preview.visible = false
    }
    function cellHovered(key, inside) {
        if (inside) {
            hoverKey = key;
            previewCloseTimer.stop();
            const item = itemByKey(key);
            if (preview.visible && preview.key !== key) {
                // Moving along the dock: swap at once instead of waiting again.
                if (hasPreview(item)) { showAt(preview, key); return; }
                preview.visible = false;
            }
            previewOpenTimer.restart();
        } else {
            if (hoverKey === key) hoverKey = "";
            previewOpenTimer.stop();
            previewCloseTimer.restart();
        }
    }

    function openMenu(item, entry) {
        previewOpenTimer.stop();
        preview.visible = false;
        const list = [];
        for (const action of (entry && entry.actions) || [])
            list.push({ label: action.name, icon: action.icon, run: () => DockState.runAction(entry, action) });
        if (list.length) list.push({ separator: true });
        if (entry) list.push({ label: "New window", icon: "window-new", run: () => DockState.launch(item, true) });
        list.push({ label: item.pinned ? "Unpin from dock" : "Pin to dock",
                    icon: item.pinned ? "window-unpin" : "window-pin",
                    run: () => DockState.togglePin(item) });
        if (item.windows.length > 0) {
            list.push({ separator: true });
            const here = dock.screen ? dock.screen.name : "";
            const many = item.windows.length > 1;
            if (here) list.push({ label: many ? "Move all to this screen" : "Move to this screen",
                                  icon: "transform-move",
                                  run: () => item.windows.forEach(w => DockState.moveTo(w, here)) });
            for (const s of Quickshell.screens) {
                if (s.name === here) continue;
                list.push({ label: "Move to " + s.name + (s.model ? " (" + s.model + ")" : ""),
                            icon: "go-next",
                            run: () => item.windows.forEach(w => DockState.moveTo(w, s.name)) });
            }
            list.push({ label: item.windows.length > 1 ? "Close all windows" : "Close window",
                        icon: "window-close",
                        run: () => item.windows.forEach(w => DockState.close(w)) });
        }
        menu.title = entry ? entry.name : item.key;
        menu.items = list;
        showAt(menu, item.key);
    }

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

        // Divider between pinned apps and the running unpinned ones, drawn in
        // the gap between two icons so it changes neither layout nor drag math.
        Rectangle {
            visible: dock.dividerAt > 0 && dock.dividerAt < dock.items.length
            x: row.x + dock.dividerAt * dock.cellStep - row.spacing / 2 - width / 2
            Behavior on x {
                enabled: dock.dragKey !== ""
                NumberAnimation { duration: Theme.motionMicro; easing.type: Easing.OutCubic }
            }
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: dock.iconSize - 12
            radius: 1
            color: Theme.border
        }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6

            Repeater {
                model: dock.items
                Item {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property bool dragged: dock.dragKey !== "" && dock.dragFrom === index
                    // Make room for the dragged icon at its target slot.
                    readonly property real shift: dock.dragKey === "" || dragged ? 0
                        : dock.dragFrom < index && index <= dock.dragTo ? -dock.cellStep
                        : dock.dragTo <= index && index < dock.dragFrom ? dock.cellStep : 0
                    z: dragged ? 1 : 0
                    transform: Translate {
                        x: cell.dragged ? dock.dragDx : cell.shift
                        Behavior on x {
                            enabled: !cell.dragged && dock.dragKey !== ""
                            NumberAnimation { duration: Theme.motionMicro; easing.type: Easing.OutCubic }
                        }
                    }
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
                        source: AppIcons.lookup(cell.entry ? cell.entry.icon : cell.modelData.key,
                                                    "application-x-executable")
                        opacity: cell.running || mouse.containsMouse ? 1 : 0.8
                    }

                    // qBittorrent: how much of what is still downloading is done.
                    Ring {
                        visible: Torrents.downloading && DockState.isTorrent(cell.modelData)
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: width / 2 - thickness / 2
                        thickness: 2.5
                        value: (Torrents.progress || 0) * 100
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
                        property real pressX: 0
                        property bool wasDrag: false
                        onPressed: event => {
                            dock.holdingButton = true;
                            pressX = mapToItem(row, event.x, event.y).x;
                            wasDrag = false;
                        }
                        onPositionChanged: event => {
                            if (!(pressedButtons & Qt.LeftButton)) return;
                            const dx = mapToItem(row, event.x, event.y).x - pressX;
                            if (dock.dragKey === "" && Math.abs(dx) > 8) {
                                previewOpenTimer.stop();
                                preview.visible = false;
                                dock.dragFrom = cell.index;
                                dock.dragKey = cell.modelData.key;
                                wasDrag = true;
                            }
                            if (dock.dragKey !== "") dock.dragDx = dx;
                        }
                        onReleased: {
                            dock.holdingButton = false;
                            // Deferred, like togglePin: committing rebuilds the
                            // delegates, this one included, mid-handler.
                            if (dock.dragKey !== "") Qt.callLater(() => dock.endDrag(true));
                        }
                        onCanceled: {
                            dock.holdingButton = false;
                            if (dock.dragKey !== "") dock.endDrag(false);
                        }
                        onContainsMouseChanged: if (dock.dragKey === "") dock.cellHovered(cell.modelData.key, containsMouse)
                        onClicked: event => {
                            event.accepted = true;
                            if (wasDrag) return;
                            if (event.button === Qt.RightButton) { dock.openMenu(cell.modelData, cell.entry); return; }
                            preview.visible = false;
                            previewOpenTimer.stop();
                            if (event.button === Qt.MiddleButton) DockState.launch(cell.modelData, true);
                            else DockState.activate(cell.modelData, dock.screen ? dock.screen.name : "");
                        }
                    }

                    // Name / window title above the icon on hover.
                    Rectangle {
                        visible: mouse.containsMouse && !menu.visible && dock.dragKey === ""
                            && !(preview.visible && preview.key === cell.modelData.key)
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

    // Window list for the hovered app.
    LazyLoader {
    active: preview.visible && !dock.relayout
    PopupWindow {
        anchor.window: dock
        anchor.rect.x: 0
        anchor.rect.y: dock.tipRoom
        anchor.rect.width: dock.width
        anchor.rect.height: 1
        mask: Region { item: previewBox }
        anchor.edges: Edges.Top
        anchor.gravity: Edges.Top
        implicitWidth: dock.width
        implicitHeight: dock.popupHeight
        color: "transparent"
        visible: true

        HoverHandler {
            onHoveredChanged: {
                preview.hovered = hovered;
                if (hovered) previewCloseTimer.stop(); else previewCloseTimer.restart();
            }
        }

        Rectangle {
            id: previewBox
            // Wider with media controls: cover + transport leave the title
            // little room at 300.
            width: preview.player || preview.torrents ? 360 : 300
            x: dock.boxX(preview.key, width)
            y: parent.height - height - 6
            height: previewCol.implicitHeight + 12
            radius: Theme.radiusMedium
            color: Theme.bar
            border.width: 1
            border.color: Theme.border

            Column {
                id: previewCol
                x: 6; y: 6
                width: parent.width - 12
                spacing: 2

                Text {
                    width: parent.width
                    leftPadding: 8; topPadding: 2; bottomPadding: 4
                    text: preview.entry ? preview.entry.name : (preview.item ? preview.item.key : "")
                    elide: Text.ElideRight
                    color: Theme.textDim
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fontCaption
                    font.weight: Font.Medium
                }

                MediaControls {
                    width: previewCol.width
                    player: preview.player
                }

                TorrentList {
                    width: previewCol.width
                    visible: preview.torrents
                }

                Repeater {
                    model: preview.item ? preview.item.windows : []
                    Rectangle {
                        id: winRow
                        required property var modelData
                        width: previewCol.width
                        height: 34
                        radius: Theme.radiusSmall
                        color: winMouse.containsMouse ? Theme.surfaceHover
                             : modelData.active ? Theme.accentSoft : "transparent"

                        MouseArea {
                            id: winMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: event => {
                                if (event.button === Qt.MiddleButton) DockState.close(winRow.modelData);
                                else { DockState.focus(winRow.modelData); preview.visible = false; }
                            }
                        }
                        IconImage {
                            id: winIcon
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            implicitSize: 18
                            source: AppIcons.lookup(preview.entry ? preview.entry.icon : winRow.modelData.appId,
                                                        "application-x-executable")
                            opacity: winRow.modelData.minimized ? 0.5 : 1
                        }
                        Text {
                            anchors.left: winIcon.right
                            anchors.leftMargin: 8
                            anchors.right: closeBtn.left
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: winRow.modelData.title || "(untitled)"
                            elide: Text.ElideRight
                            color: winRow.modelData.minimized ? Theme.textDim : Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontBody
                            font.italic: winRow.modelData.minimized
                        }
                        Rectangle {
                            id: closeBtn
                            anchors.right: parent.right
                            anchors.rightMargin: 5
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24; height: 24
                            radius: Theme.radiusSmall
                            visible: winMouse.containsMouse || closeMouse.containsMouse
                            color: closeMouse.containsMouse ? Theme.surfaceRaised : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                color: closeMouse.containsMouse ? Theme.text : Theme.textDim
                                font.pixelSize: 12
                            }
                            MouseArea {
                                id: closeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: DockState.close(winRow.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
    }

    // Right-click menu.
    LazyLoader {
    active: menu.visible && !dock.relayout
    PopupWindow {
        anchor.window: dock
        anchor.rect.x: 0
        anchor.rect.y: dock.tipRoom
        anchor.rect.width: dock.width
        anchor.rect.height: 1
        mask: Region { item: menuBox }
        anchor.edges: Edges.Top
        anchor.gravity: Edges.Top
        implicitWidth: dock.width
        implicitHeight: dock.popupHeight
        color: "transparent"
        visible: true
        grabFocus: true
        // Dismissed by the compositor (click outside): drop the state too.
        onVisibleChanged: if (!visible) menu.visible = false
        Component.onCompleted: Qt.callLater(() => menuCol.forceActiveFocus())

        Rectangle {
            id: menuBox
            width: 240
            x: dock.boxX(menu.key, width)
            y: parent.height - height - 6
            height: menuCol.implicitHeight + 12
            radius: Theme.radiusMedium
            color: Theme.bar
            border.width: 1
            border.color: Theme.border

            Column {
                id: menuCol
                x: 6; y: 6
                width: parent.width - 12
                spacing: 2
                focus: true
                Keys.onEscapePressed: menu.visible = false

                Text {
                    width: parent.width
                    leftPadding: 8; topPadding: 2; bottomPadding: 4
                    text: menu.title
                    elide: Text.ElideRight
                    color: Theme.textDim
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fontCaption
                    font.weight: Font.Medium
                }

                Repeater {
                    model: menu.items
                    Rectangle {
                        id: menuRow
                        required property var modelData
                        width: menuCol.width
                        height: modelData.separator ? 9 : 32
                        radius: Theme.radiusSmall
                        color: !modelData.separator && rowMouse.containsMouse ? Theme.accentSoft : "transparent"

                        Rectangle {
                            visible: !!menuRow.modelData.separator
                            anchors.centerIn: parent
                            width: parent.width - 16
                            height: 1
                            color: Theme.border
                        }
                        IconImage {
                            id: rowIcon
                            visible: !menuRow.modelData.separator
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            implicitSize: 16
                            source: menuRow.modelData.icon ? Quickshell.iconPath(menuRow.modelData.icon, true) : ""
                        }
                        Text {
                            visible: !menuRow.modelData.separator
                            anchors.left: rowIcon.right
                            anchors.leftMargin: 10
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: menuRow.modelData.label || ""
                            elide: Text.ElideRight
                            color: rowMouse.containsMouse ? Theme.accentText : Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontBody
                        }
                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            enabled: !menuRow.modelData.separator
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const run = menuRow.modelData.run;
                                menu.visible = false;
                                if (run) run();
                            }
                        }
                    }
                }
            }
        }
    }
    }
}
