pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// Window list + pinned apps for the dock.
//
// KWin does not offer wlr-foreign-toplevel to clients, so ToplevelManager is
// empty on Plasma. Instead the KWin script "rice-windows" pushes the window
// list over D-Bus to ~/.local/bin/rice-windows, whose stdout lands here.
Singleton {
    id: root

    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/rice-windows"
    readonly property string pinnedPath: Quickshell.env("HOME") + "/.config/quickshell/dock-pinned.json"

    // [{ id, appId, desktopFile, title, active, minimized, output }]
    property var windows: []
    property var pinned: []
    // Order of running unpinned apps the user dragged into place (this session).
    property var unpinnedOrder: []
    // Monitor under the pointer, from the KWin script ("" until it reports):
    // where keyboard shortcuts open the shell's panels.
    property string cursorScreen: ""
    // The primary monitor in System Settings, also from KWin.
    property string primaryScreen: ""
    // Output of the focused window (KWin gives no focused-monitor API to clients).
    readonly property string activeOutput: {
        const w = windows.find(win => win.active);
        return w && w.output ? w.output : "";
    }

    function keyOf(win) {
        return ((win.desktopFile || win.appId || "") + "").toLowerCase();
    }

    function entryFor(key) {
        if (!key) return null;
        return DesktopEntries.byId(key) || steamEntry(key) || DesktopEntries.heuristicLookup(key);
    }

    // Proton games report the class "steam_app_<appid>", which names no
    // desktop file. Steam's own shortcut for the game (Warframe.desktop) runs
    // "steam steam://rungameid/<appid>": match it by that id instead.
    function steamEntry(key) {
        const m = /^steam_app_(\d+)$/i.exec(key);
        if (!m) return null;
        const needle = "rungameid/" + m[1];
        return DesktopEntries.applications.values.find(e =>
            (e.command || []).join(" ").includes(needle) || (e.execString || "").includes(needle)) || null;
    }

    // Pinned apps first, then every running unpinned app. The dock is global:
    // every screen shows the same list, with every window whichever output it
    // lives on. screenName is unused; kept so callers need not change.
    function itemsFor(screenName) {
        const items = [];
        const byKey = {};
        for (const key of pinned) {
            const item = { key: key, pinned: true, windows: [] };
            byKey[key.toLowerCase()] = item;
            items.push(item);
        }
        for (const win of windows) {
            const key = keyOf(win);
            let item = byKey[key];
            if (!item) {
                const entry = entryFor(key);
                // Match a pinned item by its resolved desktop entry id too.
                if (entry) item = byKey[(entry.id || "").toLowerCase()];
            }
            if (item) {
                item.windows.push(win);
                continue;
            }
            item = { key: key, pinned: false, windows: [win] };
            byKey[key] = item;
            items.push(item);
        }
        // Unpinned apps in the order they were dragged to; new ones at the end.
        const rank = k => { const i = unpinnedOrder.indexOf(k); return i < 0 ? 1e6 : i; };
        const loose = items.filter(i => !i.pinned);
        loose.sort((a, b) => rank(a.key) - rank(b.key));
        items.splice(items.length - loose.length, loose.length, ...loose);
        // Running but hidden to the tray: no window anywhere, but its MPRIS
        // player can still raise it. Shown on every dock (it has no output),
        // flagged hidden so a click raises it instead of relaunching.
        for (const player of Mpris.players.values) {
            if (!player.canRaise) continue;
            const entry = playerEntry(player);
            if (!entry || entryHasWindow(entry)) continue;
            const id = (entry.id || "").toLowerCase();
            const existing = items.find(i => (i.key || "").toLowerCase() === id
                || ((entryFor(i.key) || {}).id || "").toLowerCase() === id);
            if (existing) existing.hidden = true;
            else items.push({ key: entry.id, pinned: false, windows: [], hidden: true });
        }
        // qBittorrent closed to the tray is not listed: its tray icon carries
        // the ring and the panel (TorrentsPanel). With a window it is a
        // normal dock app, ring and transfers in the preview included.
        return items;
    }

    function isTorrent(item) {
        if (!item) return false;
        return Torrents.matches(namesOf(entryFor(item.key), item.key)
            .concat((item.windows || []).map(w => keyOf(w))));
    }

    function playerEntry(player) {
        const ids = [player.desktopEntry, player.identity,
                     (player.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "")];
        for (const id of ids) {
            const entry = id ? entryFor(id) : null;
            if (entry) return entry;
        }
        return null;
    }

    function namesOf(entry, key) {
        return [key, entry && entry.id, entry && entry.name, entry && entry.startupClass]
            .filter(Boolean).map(s => (s + "").toLowerCase().replace(/\.desktop$/, ""));
    }

    function entryHasWindow(entry, key) {
        const names = namesOf(entry, key);
        return windows.some(w => {
            const k = keyOf(w);
            if (names.includes(k)) return true;
            const e = entryFor(k);
            return e && names.includes((e.id || "").toLowerCase());
        });
    }

    function activate(item, screenName) {
        if (item.windows.length === 0) {
            launch(item);
            return;
        }
        // Several windows: cycle through them; one: focus / minimise. A window
        // that lives on another output is only ever focused, never minimised:
        // clicking the dock here should not make it disappear over there.
        let target = item.windows[0];
        const activeIndex = item.windows.findIndex(w => w.active);
        if (item.windows.length > 1 && activeIndex >= 0)
            target = item.windows[(activeIndex + 1) % item.windows.length];
        const elsewhere = screenName && target.output !== screenName;
        Quickshell.execDetached([helper, elsewhere ? "show" : "activate", target.id]);
    }

    // Every name an MPRIS player goes by, lower case. Chromium-based browsers
    // add ".instance<pid>" to the bus name; the part before it names the app.
    function playerIds(player) {
        const bus = (player.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "");
        return [player.desktopEntry, player.identity, bus, bus.replace(/\.instance\d+$/, "")]
            .filter(Boolean).map(s => (s + "").toLowerCase());
    }

    // The MPRIS player behind a dock item, for the hover preview's media
    // controls: the one playing if several match, else the first.
    function playerFor(item) {
        if (!item) return null;
        const names = namesOf(entryFor(item.key), item.key)
            .concat((item.windows || []).map(w => keyOf(w)));
        const matches = Mpris.players.values.filter(p => playerIds(p).some(i => names.includes(i)));
        return matches.find(p => p.isPlaying) || matches[0] || null;
    }

    // An app that hides its window to the tray (limusic) is still running but
    // KWin lists no window for it. Relaunching only forwards to its single
    // instance, which never re-shows the hidden window; MPRIS Raise does.
    // Only used when the app has no window, so a browser that happens to be
    // playing media still opens a new window from the launcher.
    function raiseHidden(entry, key) {
        const names = namesOf(entry, key);
        if (names.length === 0 || entryHasWindow(entry, key)) return false;
        for (const player of Mpris.players.values) {
            if (!player.canRaise) continue;
            const ids = playerIds(player);
            if (ids.some(i => names.includes(i))) {
                player.raise();
                return true;
            }
        }
        return false;
    }

    function launch(item, forceNew) {
        const entry = entryFor(item.key);
        if (!forceNew && raiseHidden(entry, item.key)) return;
        // Through launch-here so the app gets its own scope instead of
        // living (and dying) inside Quickshell's service.
        if (entry) Quickshell.execDetached({
            command: ["/home/nxssie/.local/bin/launch-here"].concat(entry.command),
            workingDirectory: entry.workingDirectory
        });
    }

    // A desktop action ("New private window"...), through launch-here too.
    function runAction(entry, action) {
        if (!action || !action.command || action.command.length === 0) return;
        Quickshell.execDetached({
            command: ["/home/nxssie/.local/bin/launch-here"].concat(action.command),
            workingDirectory: entry ? entry.workingDirectory : ""
        });
    }

    function focus(win) {
        Quickshell.execDetached([helper, "show", win.id]);
    }

    // Bring a window to this desktop on that output: for windows that opened
    // on a screen another machine is showing.
    function moveTo(win, output) {
        Quickshell.execDetached([helper, "move", win.id, output]);
    }

    function close(win) {
        Quickshell.execDetached([helper, "close", win.id]);
    }

    // Drop items[from] at slot "to" of that same list (as the dock showed it).
    // Pinned apps keep to the pinned block; an unpinned app dropped with pin
    // set becomes pinned at that spot (to == pinned count: last).
    function move(items, from, to, pin) {
        const item = items[from];
        if (!item) return;
        const pinnedCount = items.filter(i => i.pinned).length;
        const pinKeys = items.filter(i => i.pinned).map(i => i.key);
        if (item.pinned) {
            pinKeys.splice(pinKeys.indexOf(item.key), 1);
            pinKeys.splice(Math.min(to, pinnedCount - 1), 0, item.key);
            savePinned(pinKeys);
        } else if (pin) {
            pinKeys.splice(to, 0, item.key);
            savePinned(pinKeys);
        } else {
            const loose = items.filter(i => !i.pinned).map(i => i.key);
            loose.splice(loose.indexOf(item.key), 1);
            loose.splice(to - pinnedCount, 0, item.key);
            unpinnedOrder = loose;
        }
    }

    function savePinned(next) {
        root.pinned = next;
        pinnedFile.setText(JSON.stringify(next, null, 2) + "\n");
    }

    function togglePin(item) {
        const entry = entryFor(item.key);
        // Keep the key the window actually reports. Swapping it for a resolved
        // desktop-entry id can leave the pin pointing at a key no window
        // matches: the icon then reads as stopped and a click launches a
        // second copy instead of focusing the running one.
        const key = item.key || (entry && entry.id) || "";
        if (!key) return;
        const lower = key.toLowerCase();
        const next = pinned.filter(p => p.toLowerCase() !== lower);
        if (next.length === pinned.length) next.push(key);
        // Deferred: pinning rebuilds the list, and destroying the delegate
        // under the pointer while its click is still being handled left the
        // release to land on whichever icon moved into that spot.
        Qt.callLater(() => {
            root.pinned = next;
            pinnedFile.setText(JSON.stringify(next, null, 2) + "\n");
        });
    }

    // qs ipc call dock open <app id>: what a dock click does, from a shortcut.
    IpcHandler {
        target: "dock"
        function open(key: string): void {
            const lower = key.toLowerCase();
            const item = root.itemsFor("").find(i => (i.key || "").toLowerCase() === lower)
                || { key: key, pinned: false, windows: [] };
            root.activate(item, "");
        }
        // The raw window list from KWin, for debugging what the dock sees.
        function windows(): string {
            return JSON.stringify(root.windows);
        }
        // Monitor under the pointer, as the KWin script last reported it.
        function cursorScreen(): string {
            return root.cursorScreen;
        }
        function primaryScreen(): string {
            return root.primaryScreen;
        }
        function items(): string {
            return JSON.stringify(root.itemsFor("").map(i => ({
                key: i.key, pinned: i.pinned, windows: i.windows.length, hidden: !!i.hidden,
                player: (root.playerFor(i) || {}).identity || "" })));
        }
    }

    // The owner's pins are local state (gitignored). Until the first pin or
    // reorder writes dock-pinned.json, the dock starts from Plasma's own
    // favourites (rice-plasma-favorites), else from the repo's default: the
    // terminal and the file manager.
    FileView {
        id: pinnedFile
        path: root.pinnedPath
        printErrors: false
        onLoaded: {
            try { root.pinned = JSON.parse(text()); } catch (e) { root.pinned = []; }
        }
        onLoadFailed: {
            plasmaFavourites.running = true;
            seedFallback.start();
        }
    }
    Process {
        id: plasmaFavourites
        command: [Quickshell.env("HOME") + "/.local/bin/rice-plasma-favorites"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = [];
                try { list = JSON.parse(text); } catch (e) {}
                if (Array.isArray(list) && list.length > 0) root.pinned = list;
                else root.useDefaultPins();
            }
        }
    }
    // The helper may be missing or fail to start, and then reports nothing.
    Timer {
        id: seedFallback
        interval: 3000
        onTriggered: if (root.pinned.length === 0) root.useDefaultPins()
    }
    FileView {
        id: defaultPinned
        path: Quickshell.shellPath("dock-pinned.default.json")
    }
    // A hot reload keeps a FileView's previous result for the same id; read
    // the disk again so a pins file created or removed meanwhile counts.
    Component.onCompleted: pinnedFile.reload()

    function useDefaultPins() {
        try { root.pinned = JSON.parse(defaultPinned.text()); } catch (e) { root.pinned = []; }
    }

    Process {
        id: bridge
        running: true
        command: [root.helper, "bridge"]
        // A window list (array), {"primaryScreen": name}, or {"cursorScreen": name} when the pointer
        // moves to another monitor.
        stdout: SplitParser {
            onRead: data => {
                let parsed;
                try { parsed = JSON.parse(data); } catch (e) { return; }
                if (Array.isArray(parsed)) root.windows = parsed;
                else if (parsed && typeof parsed.cursorScreen === "string") root.cursorScreen = parsed.cursorScreen;
                else if (parsed && typeof parsed.primaryScreen === "string") root.primaryScreen = parsed.primaryScreen;
            }
        }
        onExited: bridgeRestart.start()
    }
    Timer { id: bridgeRestart; interval: 3000; onTriggered: bridge.running = true }
}
