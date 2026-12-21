//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland

// Orchestration only. The bar is per-screen; transient surfaces (panels,
// launcher, toasts, OSD) exist once and present on a single screen: panels,
// launcher and OSD follow the focused monitor, toasts stay on the primary
// (DP-4 while connected, else focused). IPC and shortcuts have exactly one
// owner no matter how many displays are attached.
Scope {
    id: root

    property bool launcherOpen: false
    property string launcherMode: "applications"
    property bool emojiOpen: false
    property bool emojiOverlay: false
    property point emojiOrigin: Qt.point(-1, -1)
    property string emojiTarget: ""
    readonly property alias emojiStore: emojiData
    property bool notificationsOpen: false
    property bool sessionOpen: false
    property bool shortcutsOpen: false
    property bool calendarOpen: false
    property bool networkOpen: false
    property bool systemOpen: false
    property bool levelsOpen: false
    property bool aiOpen: false
    property bool localModelOpen: false
    property bool containersOpen: false
    property bool torrentsOpen: false
    property bool batteryOpen: false
    property bool settingsOpen: false
    // One-shot: the Audio panel opens with its earbuds drawer unfolded.
    property bool levelsExpand: false
    property bool themeCarouselOpen: false
    // A tray item's context menu (TrayMenu.qml): the menu to show and the bar
    // icon it unfolds from, which lives on the screen that claimed it.
    property bool trayMenuOpen: false
    property var trayMenuHandle: null
    property Item trayMenuAnchor: null

    // Now playing over a game (MediaTab.qml in MiniPlayer.qml): a tab hanging
    // from the top edge on the overlay layer, the one layer KWin keeps over a
    // focused fullscreen window. Games only: with no focused fullscreen
    // window it does not show. Not a panel: it comes and goes on its own, so
    // it is not in panelFlags. It peeks for a few seconds: on the shortcut
    // (Meta+Shift+M) and when a music player changes track. Hovering keeps it
    // up. Its screen is latched when it appears.
    property bool miniPlayerOpen: false
    property bool miniPlayerHovered: false
    property string miniPlayerScreen: ""
    // The surface outlives the tab by its retract animation.
    property bool miniPlayerOverlayLoaded: false
    function peekMiniPlayer() {
        if (!miniPlayerOpen) {
            const game = DockState.windows.find(w => w.active && w.fullScreen && w.output);
            if (!game) return;
            miniPlayerScreen = game.output;
            miniPlayerUnload.stop();
            miniPlayerOverlayLoaded = true;
            // A frame later, so a freshly loaded surface maps with the tab
            // closed and then animates it open.
            Qt.callLater(() => root.miniPlayerOpen = true);
        }
        miniPlayerHide.restart();
    }
    Timer {
        id: miniPlayerHide
        interval: 4000
        onTriggered: if (root.miniPlayerHovered) restart(); else root.miniPlayerOpen = false
    }
    onMiniPlayerHoveredChanged: if (!miniPlayerHovered && miniPlayerOpen) miniPlayerHide.restart()
    onMiniPlayerOpenChanged: if (!miniPlayerOpen) { miniPlayerHovered = false; miniPlayerUnload.restart(); }
    Timer {
        id: miniPlayerUnload
        interval: Theme.durationSpatial + 100
        onTriggered: root.miniPlayerOverlayLoaded = false
    }

    // Track changes only peek for music players: a browser publishes every
    // YouTube video too, and that was noise. Matched on the MPRIS bus name.
    readonly property var peekPlayers: ["limusic"]
    readonly property string nowPlaying: {
        const p = Mpris.players.values.find(c => c.isPlaying
            && peekPlayers.includes((c.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "")));
        return p ? (p.trackTitle || "") : "";
    }
    onNowPlayingChanged: if (nowPlaying.length > 0) peekMiniPlayer()

    // The screen that owns whatever is currently open, latched when it opens
    // and held until it closes. Panels used to derive their screen from the
    // live focused monitor, but follow_mouse means crossing a monitor changes
    // focus, which tore the panel down on one screen and rebuilt it on the
    // other mid-use. The screen is decided once, at the moment of opening.
    // Empty when nothing is open, which hands the decision back to focus.
    property string panelScreenName: ""

    // The launcher's frecency store. Owned here rather than inside Launcher:
    // the launcher instance lives inside each screen's drawer, so state inside
    // it is per-screen — and a store per screen would mean several stale
    // copies each rewriting the whole file from what they last saw, with the
    // second monitor erasing whatever the first launched. One owner, one file,
    // every launcher reads the same state.
    property var launchHistory: ({})
    property int launchHistoryRevision: 0
    readonly property real launchHalfLifeMs: 7 * 24 * 60 * 60 * 1000
    readonly property real historyRetentionMs: 90 * 24 * 60 * 60 * 1000

    readonly property var focusedScreen: {
        // KDE: the monitor under the pointer (rice-windows KWin script), else
        // the screen of the active window.
        const name = DockState.cursorScreen || DockState.activeOutput;
        const screens = Quickshell.screens;
        if (screens.length === 0) return null;
        return screens.find(candidate => candidate.name === name)
            || screens.find(candidate => candidate.name === "DP-2")
            || screens[0];
    }

    // Toasts live on exactly one screen: the designated primary while it is
    // connected, otherwise wherever focus is. Computed from names (not object
    // identity) so a disconnected DP-4 degrades to follow-focus instead of
    // stranding toasts on a dead output.
    readonly property string toastScreenName: {
        const screens = Quickshell.screens;
        if (screens.length === 0) return "";
        // Matched on the monitor's model, not its connector name. DP connector
        // numbers are reassigned every time the dock is re-plugged -- DP-4 came
        // back as DP-6 after one unplug -- which silently stranded toasts on
        // follow-focus with nothing in the logs to say why.
        const desk = screens.find(candidate =>
            candidate.name === "DP-2");
        if (desk) return desk.name;
        const focused = focusedScreen;
        if (focused) return focused.name;
        return screens[0].name;
    }

    // Every transient surface, named once. Both "is anything open" and
    // "close everything" derive from this, so adding a panel cannot leave the
    // drawer's input mask behind — which is exactly what happened when the AI
    // panel was added and clicks stopped reaching it.
    readonly property var panelFlags: [
        "launcherOpen", "emojiOpen", "notificationsOpen", "sessionOpen", "shortcutsOpen", "calendarOpen",
        "networkOpen", "systemOpen", "levelsOpen", "aiOpen", "localModelOpen", "containersOpen", "torrentsOpen", "batteryOpen", "settingsOpen", "themeCarouselOpen", "trayMenuOpen"
    ]

    readonly property bool anyPanelOpen: launcherOpen || emojiOpen || notificationsOpen
        || sessionOpen || shortcutsOpen || calendarOpen || networkOpen || systemOpen
        || levelsOpen || aiOpen || localModelOpen || containersOpen || torrentsOpen || batteryOpen || settingsOpen || themeCarouselOpen
        || trayMenuOpen

    function closePanels() {
        for (const flag of panelFlags) root[flag] = false;
        panelScreenName = "";
    }

    // Where a panel opening right now would go. Read once on open, never
    // re-read while it is up.
    // KDE: KWin gives no focused-monitor signal, so a click on a bar names
    // its own screen here first; keyboard shortcuts fall back to focus.
    property string pointerScreen: ""
    // Only for the call chained right after it: a click that closed a panel
    // (no claim made) used to leave it set, and the next keyboard shortcut
    // opened on that bar's screen instead of the focused one.
    function fromScreen(name) {
        pointerScreen = name || "";
        Qt.callLater(() => root.pointerScreen = "");
        return root;
    }

    function claimScreen() {
        if (pointerScreen.length > 0) {
            panelScreenName = pointerScreen;
            pointerScreen = "";
            return;
        }
        const focused = root.focusedScreen;
        panelScreenName = focused ? focused.name : "";
    }

    // Only one transient surface at a time; opening one dismisses the rest.
    function show(target) {
        const wasOpen = root[target];
        closePanels();
        if (wasOpen) return;
        claimScreen();
        root[target] = true;
    }

    function showLauncher(mode) {
        const wasOpen = launcherOpen && launcherMode === mode;
        closePanels();
        launcherMode = mode;
        if (wasOpen) return;
        claimScreen();
        launcherOpen = true;
    }

    function toggleLauncher() { showLauncher("applications"); }
    function toggleClipboard() { showLauncher("clipboard"); }
    function toggleCalculator() { showLauncher("calculator"); }

    function toggleEmoji(x, y, address) {
        emojiOrigin = Qt.point(x, y);
        emojiTarget = address;
        emojiOverlay = !!ToplevelManager.activeToplevel?.fullscreen;
        show("emojiOpen");
    }

    function toggleThemePicker() { show("themeCarouselOpen"); }

    // Same icon again closes it; another icon's menu replaces it.
    function toggleTrayMenu(anchor, menu) {
        const same = trayMenuOpen && trayMenuAnchor === anchor;
        closePanels();
        if (same || !menu) return;
        trayMenuAnchor = anchor;
        trayMenuHandle = menu;
        claimScreen();
        trayMenuOpen = true;
    }

    function toggleNotifications() { show("notificationsOpen"); }
    function toggleNetwork() { show("networkOpen"); }
    function toggleSystem() { show("systemOpen"); }
    function toggleLevels() { show("levelsOpen"); }
    function toggleAi() { show("aiOpen"); }
    function toggleLocalModel() { show("localModelOpen"); }
    function toggleContainers() { show("containersOpen"); }
    function toggleTorrents() { show("torrentsOpen"); }
    function toggleBattery() { show("batteryOpen"); }
    function toggleSettings() { show("settingsOpen"); }
    function showEarbuds() {
        if (levelsOpen) { closePanels(); return; }
        levelsExpand = true;
        show("levelsOpen");
    }
    function toggleSession() { show("sessionOpen"); }
    function toggleShortcuts() { show("shortcutsOpen"); }
    function toggleCalendar() { show("calendarOpen"); }

    // Weighted, not cumulative: every launch contributes a weight that halves
    // each launchHalfLifeMs, so if habits shift the launcher's order follows
    // within days instead of waiting for lifetime totals to catch up.
    // Timestamps older than historyRetentionMs are pruned on write.
    function recordLaunch(entry) {
        const now = Date.now();
        const cutoff = now - historyRetentionMs;
        const previous = launchHistory[entry.id] || {};
        const launches = (previous.launches || []).filter(timestamp =>
            typeof timestamp === "number" && timestamp >= cutoff);
        launches.push(now);

        launchHistory = Object.assign({}, launchHistory, {
            [entry.id]: { "count": launches.length, "launches": launches }
        });
        launchHistoryRevision++;
        launchHistoryFile.setText(JSON.stringify({
            "version": 1,
            "applications": launchHistory
        }, null, 2) + "\n");
    }

    IpcHandler {
        target: "shell"
        function launcher(): void { root.toggleLauncher(); }
        function clipboard(): void { root.toggleClipboard(); }
        function calculator(): void { root.toggleCalculator(); }
        function emojiAt(x: int, y: int, address: string): void { root.toggleEmoji(x, y, address); }
        function emoji(): void {
            // KDE: the target is the focused window ("<id> <app id>");
            // emoji-insert refocuses it and pastes (Ctrl+Shift+V in terminals).
            const win = DockState.windows.find(w => w.active);
            root.toggleEmoji(-1, -1, win ? win.id + " " + (win.appId || win.desktopFile || "-") : "");
        }
        function localModel(): void { root.toggleLocalModel(); }
        function containers(): void { root.toggleContainers(); }
        function torrents(): void { root.toggleTorrents(); }
        function batteries(): void { root.toggleBattery(); }
        function themePicker(): void { root.toggleThemePicker(); }
        function notifications(): void { root.toggleNotifications(); }
        function session(): void { root.toggleSession(); }
        function shortcuts(): void { root.toggleShortcuts(); }
        function toggleCalendar(): void { root.toggleCalendar(); }
        function network(): void { root.toggleNetwork(); }
        function system(): void { root.toggleSystem(); }
        function levels(): void { root.toggleLevels(); }
        function ai(): void { root.toggleAi(); }
        function settings(): void { root.toggleSettings(); }
        function earbuds(): void { root.showEarbuds(); }
        function close(): void { root.closePanels(); }
        function miniPlayer(): void { root.peekMiniPlayer(); }
    }

    // Plain JSON beside the shell config — inspectable and hand-editable, no
    // database. blockWrites keeps the text property read-only; setText() is
    // the explicit write path and still works.
    FileView {
        id: launchHistoryFile
        path: "/home/nxssie/.config/quickshell/launcher-history.json"
        printErrors: false // The file is created on the first application launch.
        blockWrites: true
        onLoaded: {
            try {
                root.launchHistory = JSON.parse(text()).applications || ({});
            } catch (error) {
                root.launchHistory = ({});
            }
            root.launchHistoryRevision++;
        }
        onLoadFailed: root.launchHistory = ({})
    }

    EmojiStore { id: emojiData }
    ShellState { id: sharedState }

    Variants {
        model: Quickshell.screens
        Drawers {
            required property var modelData
            screen: modelData
            shellState: sharedState
            shell: root
            toastScreenName: root.toastScreenName
        }
    }

    Variants {
        model: Quickshell.screens
        Dock {}
    }

    LazyLoader {
        active: root.miniPlayerOverlayLoaded
        MiniPlayer {
            shell: root
            screen: Quickshell.screens.find(s => s.name === root.miniPlayerScreen)
                || Quickshell.screens[0]
        }
    }

    Variants {
        model: Quickshell.screens
        BarExclusion {
            required property var modelData
            screen: modelData
        }
    }
}
