import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Quickshell.Widgets

// The bar is no longer its own window: it is the top edge of the shared
// drawer surface, which is what lets panels grow out of the module you
// clicked instead of appearing somewhere else entirely.
Item {
    id: panel
    required property var shellState
    required property var shell

    // Which monitor this bar lives on, for the per-screen workspace filter.
    property string screenName: ""
    // This monitor's active workspace, so the bar never ends up with zero
    // pills when the screen idles on an empty workspace. -1 when the
    // monitors API is unavailable, which just keeps the old behaviour.
    // KDE: virtual desktops span every monitor, so this is unused.
    readonly property int activeWorkspaceId: -1
    // DP-3 is 1080px wide after its 90° transform; the full module row
    // cannot fit there. Below the threshold only workspaces, the clock and
    // the two action buttons survive -- everything else stays reachable
    // through keybinds and opens on the focused screen anyway.
    readonly property bool compact: panel.width < 1400

    // Rough weekly high-quality tokens (billions) each plan is worth. Claude and
    // Codex are the main plans; Antigravity is a small top-up. OpenCode Go
    // and GLM are fallbacks, so they never colour the gauge.
    readonly property var aiProviderWeights: ({
        "claude": 3, "codex": 3, "gemini": 0.5, "claude (antigravity)": 0.5
    })

    // Share of high-quality capacity still usable: each weighted provider
    // counts at its tightest window, since an empty 5h window blocks it even
    // when the week is fine. Null when nothing weighted has reported.
    readonly property var aiWorstRemaining: {
        let capacity = 0, left = 0;
        for (const provider of Hyperion.aiProviders || []) {
            const weight = aiProviderWeights[(provider.name || "").toLowerCase()] || 0;
            let tightest = null;
            for (const window of provider.windows || []) {
                if (typeof window.usedPercent !== "number" || !isFinite(window.usedPercent)) continue;
                const remaining = Math.max(0, Math.min(100, 100 - window.usedPercent));
                if (tightest === null || remaining < tightest) tightest = remaining;
            }
            if (!weight || tightest === null) continue;
            capacity += weight;
            left += weight * tightest;
        }
        return capacity ? left / capacity : null;
    }

    // % left in a provider's weekly window, or null if it hasn't reported.
    // The week is the budget that matters: the 5 h window refills on its own
    // and read as a scare right after a weekly reset ("80%" with the week at
    // 100%). Providers without a weekly window fall back to their tightest.
    // KDE port: the headline is the tightest plan window (5 h, weekly or
    // monthly), like T3 Code shows it; model-scoped windows don't count.
    function planRemaining(name) {
        const provider = (Hyperion.aiProviders || []).find(candidate =>
            (candidate.name || "").toLowerCase() === name.toLowerCase());
        if (!provider) return null;
        let tightest = null;
        for (const window of provider.windows || []) {
            if (window.scoped) continue;
            if (typeof window.usedPercent !== "number" || !isFinite(window.usedPercent)) continue;
            const remaining = Math.max(0, Math.min(100, 100 - window.usedPercent));
            if (tightest === null || remaining < tightest) tightest = remaining;
        }
        return tightest;
    }
    function planStale(name) {
        const provider = (Hyperion.aiProviders || []).find(candidate =>
            (candidate.name || "").toLowerCase() === name.toLowerCase());
        return !provider || provider.status !== "ok";
    }

    // Where each panel should emerge from.
    readonly property alias aiAnchor: aiCluster
    // The System panel grows out of the resource meters.
    readonly property alias systemAnchor: resourcesCluster
    readonly property alias localModelAnchor: localModelCluster
    readonly property alias containersAnchor: containersCluster
    // qBittorrent's tray icon, set by its delegate; the tray row until then.
    property Item torrentTrayItem: null
    readonly property Item torrentsAnchor: torrentTrayItem || trayRow
    readonly property alias batteryAnchor: batteryCluster
    readonly property alias networkAnchor: networkModule
    readonly property alias levelsAnchor: levelsCluster
    // No bell: the notification centre opens with a right-click on the gear
    // and drops down the right edge, full height.
    readonly property alias notificationsAnchor: settingsButton
    readonly property alias sessionAnchor: settingsButton
    readonly property alias settingsAnchor: settingsButton
    readonly property alias clockAnchor: clockItem
    readonly property alias launcherAnchor: distroButton

    property int border: 5

    // The bar's visible band runs from the screen's top edge down past the
    // border, so the item has to cover all of it. Anchoring below the border
    // left the contents sitting low in their own band.
    property int barHeight: 38

    anchors { top: parent.top; left: parent.left; right: parent.right }
    anchors.leftMargin: border
    anchors.rightMargin: border
    height: border + barHeight

    // ---- Parts ------------------------------------------------------------

    // A readout that can also be a control: hover lifts it, the wheel and the
    // click do whatever the caller wires up.
    // A readout inside a block. It never highlights on its own: the block it
    // belongs to is the thing you click, so the block is what lights up.
    component Module: Item {
        id: module
        property string glyph: ""
        property string label: ""
        property string value: ""
        // textDim, not textFaint: at caption size the faint tone was
        // closer to decoration than to a label anyone could read.
        property color tone: Theme.textDim
        property color valueTone: Theme.text
        property bool active: false
        property bool scrollable: false
        property int contentSpacing: label.length > 0 ? 4 : 7
        property int valueAlignment: valueWidth > 0 ? Text.AlignRight : Text.AlignLeft
        // Percentages change digit count constantly; without a reserved width
        // the module jumps a few pixels wider every time volume crosses 100.
        property real glyphWidth: 0
        property real valueWidth: 0
        signal scrolled(int direction)

        implicitWidth: moduleRow.implicitWidth + 16
        implicitHeight: 32

        Row {
            id: moduleRow
            anchors.centerIn: parent
            spacing: module.contentSpacing

            // A three-letter label beats an ambiguous 12px glyph for the
            // readouts; icons are reserved for controls whose symbol is
            // genuinely unmistakable.
            Text {
                visible: module.label.length > 0
                text: module.label
                height: 18; verticalAlignment: Text.AlignVCenter
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                font.weight: Font.Medium; font.letterSpacing: 0.8
                color: module.active ? Theme.accent : module.tone
                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
            }
            Text {
                visible: module.glyph.length > 0
                text: module.glyph
                height: 18; verticalAlignment: Text.AlignVCenter
                width: module.glyphWidth > 0 ? module.glyphWidth : implicitWidth
                horizontalAlignment: Text.AlignHCenter
                font.family: Theme.fontIcon; font.pixelSize: 14
                color: module.active ? Theme.accent : module.tone
                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
            }
            Text {
                text: module.value
                height: 18; verticalAlignment: Text.AlignVCenter
                width: module.valueWidth > 0 ? module.valueWidth : implicitWidth
                horizontalAlignment: module.valueAlignment
                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                color: module.valueTone
                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
            }
        }

        // Wheel only; clicks belong to the surrounding block.
        MouseArea {
            anchors.fill: parent
            enabled: module.scrollable
            acceptedButtons: Qt.NoButton
            onWheel: wheel => module.scrolled(wheel.angleDelta.y > 0 ? 1 : -1)
        }
    }

    // One block per panel. Pressing anywhere in it highlights the whole
    // block, because the whole block is what opens the panel — highlighting
    // three separate readouts for one click reads as a bug.
    component Cluster: Rectangle {
        id: cluster
        default property alias items: inner.data
        property bool active: false
        signal triggered()

        implicitWidth: inner.implicitWidth + 12
        implicitHeight: 34
        radius: Theme.radiusSmall
        // Nothing at rest. A fill and a hairline on every block turned the
        // right half of the bar into a row of inert form buttons; the
        // StateLayer's hover wash already says "this is clickable", and only
        // the block whose panel is open earns a surface of its own.
        color: cluster.active ? Theme.alpha(Theme.accent, 0.16) : "transparent"
        border.width: 1
        border.color: cluster.active ? Theme.alpha(Theme.accent, 0.4) : "transparent"
        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
        Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }

        // Below the readouts so per-module wheel handlers still win.
        StateLayer { onClicked: cluster.triggered() }

        Row { id: inner; anchors.centerIn: parent; spacing: 2 }
    }

    component IconButton: Rectangle {
        id: button
        property string glyph: ""
        property bool active: false
        property bool highlight: false
        property real glyphSize: 15
        // Optical correction: some glyphs sit off-centre in their em box
        // (the gear rode 1.4 px high next to its neighbours).
        property real glyphOffset: 0
        // Overrides the idle colour (the camera glyph is green while in use).
        property color tint: "transparent"
        signal triggered()
        // Right-click, for the one control that has a context menu.
        signal secondaryTriggered()
        width: 34; height: 32; radius: Theme.radiusSmall
        color: button.active ? Theme.alpha(Theme.accent, 0.16) : "transparent"
        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
        // An SVG mark in its own colours instead of a font glyph (the distro
        // logo). Rasterised at the button's real pixel size so it stays crisp.
        property url image: ""
        Image {
            visible: button.image != ""
            anchors.centerIn: parent
            anchors.verticalCenterOffset: button.glyphOffset
            width: button.glyphSize; height: button.glyphSize
            sourceSize: Qt.size(button.glyphSize, button.glyphSize)
            source: button.image
            smooth: true
            opacity: button.active || button.highlight ? 1 : 0.9
        }
        Text {
            visible: button.image == ""
            anchors.centerIn: parent
            anchors.verticalCenterOffset: button.glyphOffset
            text: button.glyph
            font.family: Theme.fontIcon
            font.pixelSize: button.glyphSize
            color: button.tint.a > 0 ? button.tint
                : button.active || button.highlight ? Theme.accent : Theme.textDim
            Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
        }
        // Under the StateLayer: left clicks land on it, right clicks fall
        // through to this one.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: button.secondaryTriggered()
        }
        StateLayer { onClicked: button.triggered() }
    }

    // ---- Bar body ---------------------------------------------------------

    // No background of its own: the bar is part of the shell's fused shape.
    Item {
        anchors.fill: parent

        // The clock is centred on the screen, not on whatever space is left
        // over between the two sides.
        Rectangle {
            id: clockItem
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            implicitWidth: clockContent.implicitWidth + 22
            implicitHeight: Math.max(34, clockContent.implicitHeight + 4)
            radius: Theme.radiusSmall
            // Same language as every other block: hover is the StateLayer's
            // wash, open is the accent surface.
            color: panel.shell.calendarOpen ? Theme.alpha(Theme.accent, 0.16) : "transparent"
            Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
            StateLayer { onClicked: panel.shell.fromScreen(panel.screenName).toggleCalendar() }
            Column {
                id: clockContent
                anchors.centerIn: parent
                spacing: 0
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: panel.shellState.time
                        color: Theme.text
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontTitle; font.weight: Font.Medium
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: panel.shellState.date
                    color: Theme.textFaint
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                }
            }
        }

        // Sits against the clock rather than in the right-hand group, and is
        // anchored by its right edge so it grows leftward: a new icon extends
        // the row away from the clock instead of shoving the existing icons
        // sideways. Tray items come and go on their own schedule, and pinning
        // the edge nearest the clock keeps the ones already there still.
        Row {
            id: trayRow
            visible: !panel.compact
            anchors.right: clockItem.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            spacing: 8
            height: 34
            // Optional mail shortcut; the accent dot marks a pending Thunderbird
            // notification. Click opens mail (or hides it when nothing is pending).
            MouseArea {
                id: mailItem
                visible: LocalTools.has("mail-toggle")
                readonly property int pending: panel.shellState.mailNotifications.length
                width: 20; height: 34; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: panel.shellState.toggleMail()
                IconImage {
                    anchors.centerIn: parent
                    implicitSize: 16
                    // Absolute path: the icon theme lookup misses hicolor app icons here.
                    source: mailItem.visible ? "file:///usr/share/icons/hicolor/32x32/apps/org.mozilla.Thunderbird.png" : ""
                    opacity: mailItem.containsMouse || mailItem.pending > 0 ? 1 : 0.75
                    Behavior on opacity { NumberAnimation { duration: Theme.motionMicro } }
                }
                Rectangle {
                    visible: mailItem.pending > 0
                    width: 6; height: 6; radius: 3
                    color: Theme.accent
                    anchors.right: parent.right; anchors.rightMargin: 1
                    anchors.top: parent.top; anchors.topMargin: 9
                }
            }
            Repeater {
                id: trayRepeater
                model: SystemTray.items
                MouseArea {
                    id: trayItem
                    required property var modelData
                    width: 20; height: 34; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton || trayItem.modelData.onlyMenu) {
                            // Drawn by the shell as a panel (TrayMenu.qml): Qt's
                            // native menu came out with black corners and the
                            // process palette instead of the theme.
                            if (trayItem.modelData.hasMenu)
                                panel.shell.fromScreen(panel.screenName)
                                    .toggleTrayMenu(trayItem, trayItem.modelData.menu);
                        } else if (trayItem.torrent) {
                            panel.shell.fromScreen(panel.screenName).toggleTorrents();
                        } else if (/thunderbird/i.test(trayItem.modelData.id)) {
                            // Thunderbird's own Activate cannot raise its
                            // window on Wayland (no activation token).
                            panel.shellState.toggleMail();
                        } else {
                            trayItem.modelData.activate();
                        }
                    }
                    // Symbolic icons (fcitx5's input-keyboard, from Breeze)
                    // are recoloured with the Qt palette when rasterised. The
                    // palette follows the KDE colour scheme live, but a cached
                    // pixmap keeps the old colour, so after a light/dark switch
                    // the icon is reloaded, uncached, once the palette landed.
                    Loader {
                        id: trayIcon
                        anchors.centerIn: parent
                        sourceComponent: IconImage {
                            implicitSize: 16
                            backer.cache: false
                            source: trayItem.modelData.icon
                            opacity: trayItem.containsMouse ? 1 : 0.75
                            Behavior on opacity { NumberAnimation { duration: Theme.motionMicro } }
                        }
                        readonly property bool light: Theme.isLight
                        onLightChanged: trayIconRefresh.restart()
                        Timer {
                            id: trayIconRefresh
                            interval: 600
                            onTriggered: { trayIcon.active = false; trayIcon.active = true; }
                        }
                    }

                    // qBittorrent: progress ring round the icon; a click
                    // opens its panel (TorrentsPanel) instead of the window.
                    readonly property bool torrent: Torrents.reachable
                        && /qbittorrent/i.test(trayItem.modelData.id + " " + trayItem.modelData.title)
                    onTorrentChanged: if (torrent) panel.torrentTrayItem = trayItem
                    Component.onCompleted: if (torrent) panel.torrentTrayItem = trayItem
                    Ring {
                        visible: trayItem.torrent && Torrents.downloading
                        anchors.centerIn: parent
                        width: 24; height: 24
                        radius: 11
                        thickness: 2
                        value: (Torrents.progress || 0) * 100
                    }
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 10

            // Left: system, workspaces, focused window
            // The start button: opens the app launcher (same as its keybind).
            // Pending package updates (repo + AUR) ride on it as a numbered
            // badge, only once an update is due (7 days since the last full
            // upgrade, or action-required Arch news). Right-click opens a
            // terminal listing official updates, or update-guard where installed, even
            // before then; with nothing pending it re-checks.
            IconButton {
                id: distroButton
                Layout.alignment: Qt.AlignVCenter
                width: 40
                image: Qt.resolvedUrl("assets/cachyos.svg")
                glyphSize: 24
                active: panel.shell.launcherOpen && panel.shell.launcherMode === "applications"
                onTriggered: panel.shell.fromScreen(panel.screenName).toggleLauncher()
                onSecondaryTriggered: panel.shellState.updatesTotal > 0
                    ? panel.shellState.runUpdates() : panel.shellState.refreshUpdates()

                Rectangle {
                    visible: (panel.shellState.updatesDue && panel.shellState.updatesTotal > 0)
                             || panel.shellState.updating
                    height: 17
                    width: Math.max(17, updatesCount.implicitWidth + 8)
                    radius: 8.5
                    x: parent.width / 2 + 2
                    y: 0
                    color: panel.shellState.updating ? Theme.warn : Theme.accent
                    border.width: 2
                    border.color: Theme.bar
                    Text {
                        id: updatesCount
                        anchors.centerIn: parent
                        text: panel.shellState.updatesTotal > 0 ? panel.shellState.updatesTotal : "…"
                        color: Theme.onAccent
                        font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Black
                    }
                }
            }

            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: 5
                Repeater {
                    model: ScriptModel {
                        // KDE virtual desktops, all of them, on every screen.
                        values: KdeDesktops.desktops
                    }
                    Rectangle {
                        id: workspace
                        required property var modelData
                        readonly property bool active: workspace.modelData.id === KdeDesktops.current
                        width: workspace.active ? 30 : 24
                        height: 24
                        radius: Theme.radiusSmall
                        // Only the focused workspace gets a pill; the rest are
                        // bare numbers. Boxed, every inactive workspace read
                        // as a disabled button.
                        color: workspace.active ? Theme.accent : "transparent"
                        Behavior on width { NumberAnimation { duration: Theme.motionMicro; easing.type: Easing.OutCubic } }
                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                        Text {
                            anchors.centerIn: parent
                            // Scoped ranges displayed by last digit: 1-10,
                            // 11-20 and 21-30 all read 1..9,0, matching the
                            // SUPER+1..0 keys that address them.
                            text: (workspace.modelData.index + 1) % 10
                            color: workspace.active ? Theme.onAccent : Theme.textDim
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontCaption
                            font.weight: workspace.active ? Font.DemiBold : Font.Normal
                            Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                        }
                        StateLayer {
                            rippleEnabled: false
                            onClicked: KdeDesktops.activate(workspace.modelData.id)
                        }
                    }
                }
            }

            // Focused window: the app's own icon and name, then its title,
            // dimmer, with the app's " - Brave" style suffix dropped since the
            // name already says it.
            Row {
                id: focusedWindow
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 4
                visible: !panel.compact
                spacing: 8
                readonly property var toplevel: ToplevelManager.activeToplevel
                readonly property var entry: toplevel && toplevel.appId
                    ? DesktopEntries.heuristicLookup(toplevel.appId) : null
                readonly property string appName: entry && entry.name ? entry.name
                    : toplevel && toplevel.appId ? toplevel.appId : ""
                readonly property string iconPath: {
                    const names = [entry ? entry.icon : "", toplevel ? toplevel.appId : ""];
                    for (const name of names) {
                        if (!name) continue;
                        const path = AppIcons.lookup(name);
                        if (path && path.length > 0) return path;
                    }
                    return "";
                }
                readonly property string title: {
                    // Titles can carry a whole post, newlines included: fold
                    // them onto one line so the elide below can trim it.
                    let text = toplevel ? (toplevel.title || "").replace(/\s+/g, " ").trim() : "";
                    const words = appName.split(" ")[0];
                    for (const sep of [" - ", " — ", " – "]) {
                        const cut = text.lastIndexOf(sep);
                        if (cut > 0 && words.length > 0
                                && text.slice(cut + sep.length).toLowerCase().includes(words.toLowerCase()))
                            text = text.slice(0, cut);
                    }
                    return text === appName ? "" : text;
                }
                opacity: toplevel ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.motionMicro } }

                IconImage {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: focusedWindow.iconPath.length > 0
                    source: focusedWindow.iconPath
                    implicitSize: 18
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: focusedWindow.appName
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: focusedWindow.title.length > 0
                    width: 3; height: 3; radius: 1.5
                    color: Theme.textFaint
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text.length > 0
                    width: Math.min(implicitWidth, 300)
                    text: focusedWindow.title
                    color: Theme.textDim
                    textFormat: Text.PlainText
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                }
            }

            Item { Layout.fillWidth: true }

            // Right: machine, controls, actions
            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: 8

                // Hyperion's AI usage: the worst window across every provider,
                // which is the only number worth a permanent place in the bar.
                // Hidden in compact mode (narrow/vertical screens).
                Cluster {
                    id: aiCluster
                    // Not gated on Hyperion.configured: in this port the data
                    // comes from ~/.local/bin/ai-usage, not the Hyperion server.
                    visible: !panel.compact
                    active: panel.shell.aiOpen
                    onTriggered: panel.shell.fromScreen(panel.screenName).toggleAi()
                    // The two plans that matter, by their own marks: each
                    // shows its weekly window's % left, turning amber and
                    // red as it runs down. Dimmed while Hyperion is degraded.
                    Repeater {
                        model: ["Claude", "Codex", "OpenCode Go"]
                        Item {
                            id: plan
                            required property string modelData
                            readonly property var remaining: panel.planRemaining(modelData)
                            visible: remaining !== null
                            implicitWidth: planRow.implicitWidth + 12
                            implicitHeight: 32
                            opacity: Hyperion.degraded || panel.planStale(modelData) ? 0.45 : 1
                            Row {
                                id: planRow
                                anchors.centerIn: parent
                                spacing: 6
                                ProviderIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    providerId: Brand.keyOf(plan.modelData)
                                    size: 16
                                    color: Brand.colorOf(plan.modelData)
                                }
                                // "% left", spelled out: a bare number read as
                                // usage as easily as what remains.
                                // No fixed width: it left a hole between the
                                // mark and a two-digit number.
                                Text {
                                    id: planValue
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: plan.remaining === null ? "--" : Math.round(plan.remaining) + "%"
                                    color: plan.remaining !== null && plan.remaining <= 10 ? Theme.critical
                                         : plan.remaining !== null && plan.remaining <= 30 ? Theme.warn : Theme.text
                                    font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                                }
                                // Sits on the number's baseline: centring two
                                // different fonts and sizes left it floating.
                                Text {
                                    anchors.baseline: planValue.baseline
                                    text: "left"
                                    color: Theme.textFaint
                                    font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption; font.weight: Font.Medium
                                }
                            }
                        }
                    }
                }

                // Local model: its own button and panel.
                // Faint when switched off, dim on standby, pulsing while it
                // loads, green while it holds the GPU.
                Cluster {
                    id: localModelCluster
                    // Only where the local model's units exist (theseus).
                    visible: !panel.compact && panel.shellState.hasLocalModel
                    active: panel.shell.localModelOpen
                    onTriggered: panel.shell.fromScreen(panel.screenName).toggleLocalModel()
                    Item {
                        readonly property string state: panel.shellState.localModelState
                        readonly property color tone: state === "loaded" ? Theme.ok
                            : state === "loading" || state === "unloading" ? Theme.warn
                            : state === "failed" ? Theme.critical
                            : state === "standby" ? Theme.textDim : Theme.textFaint
                        implicitWidth: 34
                        implicitHeight: 32
                        Text {
                            id: localModelGlyph
                            anchors.centerIn: parent
                            text: Icons.localModel
                            color: parent.tone
                            font.family: Theme.fontIcon; font.pixelSize: 18
                            Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                            // Pulses while the model loads or unloads.
                            property real pulse: 1
                            readonly property bool busy: parent.state === "loading" || parent.state === "unloading"
                            opacity: (parent.state === "off" ? 0.6 : 1) * pulse
                            onBusyChanged: if (!busy) pulse = 1
                            SequentialAnimation on pulse {
                                running: localModelGlyph.busy
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.35; duration: 600; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: 600; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                }

                // Hex dictation: only while it records or transcribes. Red
                // and pulsing while the mic is open, amber while the words
                // are still being transcribed. Click stops (and transcribes),
                // right click discards the dictation.
                Cluster {
                    id: hexCluster
                    visible: panel.shellState.hexBusy
                    onTriggered: panel.shellState.hexStop()
                    Item {
                        readonly property bool recording: panel.shellState.hexCapture === "recording"
                            || panel.shellState.hexMeeting
                        implicitWidth: hexRow.implicitWidth + 14
                        implicitHeight: 32
                        Row {
                            id: hexRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                id: hexGlyph
                                anchors.verticalCenter: parent.verticalCenter
                                text: Icons.mic
                                color: hexRow.parent.recording ? Theme.critical : Theme.warn
                                font.family: Theme.fontIcon; font.pixelSize: 16
                                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                                property real pulse: 1
                                opacity: pulse
                                SequentialAnimation on pulse {
                                    running: hexCluster.visible
                                    loops: Animation.Infinite
                                    onRunningChanged: if (!running) hexGlyph.pulse = 1
                                    NumberAnimation { to: 0.4; duration: 650; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1; duration: 650; easing.type: Easing.InOutSine }
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: panel.shellState.hexMeeting ? "meeting"
                                    : hexRow.parent.recording ? "listening" : "transcribing"
                                color: Theme.textSoft
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption; font.weight: Font.Medium
                            }
                        }
                        // Under the cluster's StateLayer for left clicks, this
                        // one only takes the right button.
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.shellState.hexCancel()
                        }
                    }
                }

                // Docker: only while dockerd is up. Whale plus the number of
                // running containers; opens the containers panel.
                Cluster {
                    id: containersCluster
                    visible: !panel.compact && panel.shellState.dockerActive
                    active: panel.shell.containersOpen
                    onTriggered: panel.shell.fromScreen(panel.screenName).toggleContainers()
                    Item {
                        implicitWidth: dockerRow.implicitWidth + 16
                        implicitHeight: 32
                        Row {
                            id: dockerRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\uf308"   // docker
                                color: panel.shellState.dockerRunning > 0 ? Theme.textDim : Theme.textFaint
                                font.family: Theme.fontIcon; font.pixelSize: 17
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: panel.shellState.dockerRunning
                                color: panel.shellState.dockerRunning > 0 ? Theme.text : Theme.textFaint
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }
                        }
                    }
                }

                // Peripheral batteries: the mouse, the headset, anything else
                // that reports a level, most urgent first. The mark names the
                // device, the number is its charge. Absent when nothing
                // reports one, which is the normal state on a wired-only
                // desktop.
                Cluster {
                    id: batteryCluster
                    visible: !panel.compact && DeviceBattery.ranked.length > 0
                    active: panel.shell.batteryOpen
                    onTriggered: panel.shell.fromScreen(panel.screenName).toggleBattery()
                    Repeater {
                        model: DeviceBattery.ranked.slice(0, 3)
                        Item {
                            id: batteryDevice
                            required property var modelData
                            readonly property color tone: modelData.charging
                                ? Theme.accentText : DeviceBattery.tone(modelData.percent)
                            implicitWidth: batteryRow.implicitWidth + 10
                            implicitHeight: 32
                            Row {
                                id: batteryRow
                                anchors.centerIn: parent
                                spacing: 5
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: {
                                        const mark = DeviceBattery.kindGlyph(batteryDevice.modelData.kind);
                                        return mark.length > 0 ? mark
                                            : Icons.battery(batteryDevice.modelData.percent);
                                    }
                                    color: batteryDevice.tone
                                    font.family: Theme.fontIcon; font.pixelSize: 15
                                }
                                Text {
                                    readonly property bool known: DeviceBattery.known(batteryDevice.modelData)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: known ? batteryDevice.modelData.percent + "%" : Icons.bolt
                                    color: batteryDevice.tone
                                    font.family: known ? Theme.fontMono : Theme.fontIcon
                                    font.pixelSize: known ? Theme.fontLabel : 13
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }

                // Resource meters: CPU, RAM (and GPU where there is an NVIDIA
                // card) as slim bars, no numbers. Dim at rest, amber from
                // 70 %, red from 90 %. On a laptop the battery joins the same
                // block: both open the System panel.
                Cluster {
                    id: resourcesCluster
                    visible: !panel.compact
                    active: panel.shell.systemOpen
                    onTriggered: panel.shell.fromScreen(panel.screenName).toggleSystem()
                    Item {
                        implicitWidth: meterRow.implicitWidth + 16
                        implicitHeight: 32
                        Row {
                            id: meterRow
                            anchors.centerIn: parent
                            spacing: 3
                            Repeater {
                                model: panel.shellState.hasGpu
                                    ? [panel.shellState.cpuPercent, panel.shellState.memoryPercent,
                                       panel.shellState.gpuPercent]
                                    : [panel.shellState.cpuPercent, panel.shellState.memoryPercent]
                                Rectangle {
                                    id: meter
                                    required property int modelData
                                    width: 4; height: 16; radius: 2
                                    color: Theme.alpha(Theme.text, Theme.isLight ? 0.2 : 0.13)
                                    Rectangle {
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                        height: Math.max(2, parent.height * Math.min(100, meter.modelData) / 100)
                                        radius: 2
                                        color: meter.modelData >= 90 ? Theme.critical
                                            : meter.modelData >= 70 ? Theme.warn : Theme.textDim
                                        Behavior on height { NumberAnimation { duration: Theme.durationEffectsSlow; easing.type: Easing.OutCubic } }
                                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                                    }
                                }
                            }
                        }
                    }

                    // Battery as a battery: outline, proportional fill, nub,
                    // then the number. Red outline and number when low, green
                    // fill with a bolt while charging, plug on AC.
                    Item {
                        id: batteryModule
                        visible: panel.shellState.hasSystemBattery
                        readonly property int level: panel.shellState.batteryPercent
                        readonly property bool charging: panel.shellState.batteryCharging
                        readonly property bool low: !charging && level >= 0 && level <= 15
                        readonly property color fillTone: charging ? Theme.ok
                            : level < 0 ? Theme.textFaint
                            : level <= 15 ? Theme.critical
                            : level <= 30 ? Theme.warn : Theme.accent
                        implicitWidth: batteryRow.implicitWidth + 12
                        implicitHeight: 32

                        Row {
                            id: batteryRow
                            anchors.centerIn: parent
                            spacing: 8

                            Item {
                                width: 29; height: 13
                                anchors.verticalCenter: parent.verticalCenter
                                Rectangle {
                                    id: batteryBody
                                    width: 26; height: 13
                                    radius: 4
                                    color: "transparent"
                                    border.width: 1.5
                                    border.color: batteryModule.low ? Theme.critical : Theme.textDim
                                    Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                                    Rectangle {
                                        x: 3; y: 3
                                        height: parent.height - 6
                                        width: Math.max(batteryModule.level > 0 ? 2 : 0,
                                            (parent.width - 6) * Math.max(0, batteryModule.level) / 100)
                                        radius: 1.5
                                        color: batteryModule.fillTone
                                        Behavior on width { NumberAnimation { duration: Theme.durationEffects; easing.type: Easing.OutCubic } }
                                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: batteryModule.charging || panel.shellState.acOnline
                                        text: batteryModule.charging ? Icons.bolt : Icons.plug
                                        color: Theme.white
                                        style: Text.Outline
                                        styleColor: Theme.alpha(Theme.black, 0.35)
                                        font.family: Theme.fontIcon; font.pixelSize: 9
                                    }
                                }
                                Rectangle {
                                    anchors.left: batteryBody.right
                                    anchors.leftMargin: 0.5
                                    anchors.verticalCenter: batteryBody.verticalCenter
                                    width: 2.5; height: 5
                                    radius: 1
                                    color: batteryBody.border.color
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                text: batteryModule.level >= 0 ? batteryModule.level : "--"
                                color: batteryModule.low ? Theme.critical : Theme.text
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }
                        }
                    }
                }

                // Network: is there real Internet, per NetworkManager's
                // connectivity check. One drawn icon (NetGlyph) with a badge
                // and a fixed width, so the button never changes size. Bluetooth
                // lives in the panel.
                Cluster {
                    id: networkModule
                    visible: !panel.compact
                    active: panel.shell.networkOpen
                    onTriggered: panel.shell.fromScreen(panel.screenName).toggleNetwork()
                    Item {
                        readonly property string state: panel.shellState.connectivity
                        // On Wi-Fi with working Internet the glyph is the
                        // signal meter (lit arcs = signal); otherwise the
                        // connectivity glyph says what is wrong.
                        readonly property bool showWifi: panel.shellState.hasWifi
                            && panel.shellState.networkOnline && state === "full"
                        implicitWidth: 34
                        implicitHeight: 32
                        WifiGlyph {
                            anchors.centerIn: parent
                            visible: parent.showWifi
                            size: 20
                            signal: panel.shellState.networkSignal
                            online: true
                        }
                        NetGlyph {
                            anchors.centerIn: parent
                            visible: !parent.showWifi
                            size: 20
                            badge: parent.state === "none" ? "x"
                                : parent.state === "limited" || parent.state === "portal" ? "!" : ""
                            tone: parent.state === "none" ? Theme.critical
                                : parent.state === "limited" || parent.state === "portal" ? Theme.warn
                                : parent.state === "full" ? Theme.textDim : Theme.textFaint
                        }
                    }
                }

                Cluster {
                    id: levelsCluster
                    visible: !panel.compact
                    active: panel.shell.levelsOpen
                    onTriggered: panel.shell.fromScreen(panel.screenName).toggleLevels()
                    // The glyph carries the level, the number is exact. Scroll
                    // to adjust; the block itself opens the Audio panel.
                    Item {
                        implicitWidth: volumeRow.implicitWidth + 16
                        implicitHeight: 32
                        Row {
                            id: volumeRow
                            anchors.centerIn: parent
                            spacing: 6
                            VolumeGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: 1   // sat 0.7 px high
                                size: 21
                                percent: panel.shellState.volumePercent
                                muted: panel.shellState.volumeMuted
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                // Three digits reserved so the bar doesn't jump at 100.
                                width: panel.shellState.volumeMuted ? implicitWidth : 22
                                text: panel.shellState.volumeMuted ? "muted" : panel.shellState.volumePercent
                                color: panel.shellState.volumeMuted ? Theme.critical : Theme.text
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            onWheel: wheel => panel.shellState.adjustVolume(wheel.angleDelta.y > 0 ? "up" : "down")
                        }
                    }
                    // Screen brightness, only with a backlight (laptop panel):
                    // a sun that grows and fills, the number, scroll to adjust.
                    Item {
                        visible: panel.shellState.hasBacklight
                        implicitWidth: brightnessRow.implicitWidth + 16
                        implicitHeight: 32
                        Row {
                            id: brightnessRow
                            anchors.centerIn: parent
                            spacing: 6
                            SunGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 18
                                percent: panel.shellState.brightnessPercent
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                text: panel.shellState.brightnessPercent
                                color: Theme.text
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            onWheel: wheel => panel.shellState.adjustBrightness(wheel.angleDelta.y > 0 ? "up" : "down")
                        }
                    }
                }

                Row {
                    spacing: 2
                    // Settings (switches, lock, power). Power itself now lives
                    // in the panel's header and opens the centred session card;
                    // Super+M still opens that card directly.
                    IconButton {
                        id: settingsButton
                        tint: Theme.accent
                        glyphSize: 18
                        glyph: Icons.gear
                        glyphOffset: 1.5
                        active: panel.shell.settingsOpen || panel.shell.sessionOpen
                            || panel.shell.notificationsOpen
                        onTriggered: panel.shell.fromScreen(panel.screenName).toggleSettings()
                        // The bell's old job: right-click opens the
                        // notification centre down the right edge.
                        onSecondaryTriggered: panel.shell.fromScreen(panel.screenName).toggleNotifications()

                        // Something is waiting in the notification centre.
                        // Grey while Quiet is on.
                        Rectangle {
                            visible: panel.shellState.notificationCount > 0
                            anchors { right: parent.right; top: parent.top; rightMargin: 6; topMargin: 6 }
                            width: 7; height: 7; radius: 3.5
                            color: panel.shellState.doNotDisturb ? Theme.textDim : Theme.warn
                            border.width: 1.5
                            border.color: Theme.bar
                        }
                    }
                }
            }
        }
    }
}
