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
        return DesktopEntries.byId(key) || DesktopEntries.heuristicLookup(key);
    }

    // Pinned apps first (always shown, and always reporting every window they
    // have, whichever output it lives on), then running unpinned apps for this
    // screen. Pinned state has to be global: a window on the other monitor is
    // still running, and clicking the icon here has to reach it instead of
    // launching a second copy.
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
            // Unpinned apps stay per screen: each dock lists its own windows.
            if (screenName && win.output !== screenName) continue;
            item = { key: key, pinned: false, windows: [win] };
            byKey[key] = item;
            items.push(item);
        }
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
        return items;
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
            const ids = [player.desktopEntry, player.identity,
                         (player.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "")]
                .filter(Boolean).map(s => (s + "").toLowerCase());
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

    function close(win) {
        Quickshell.execDetached([helper, "close", win.id]);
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
        function items(): string {
            return JSON.stringify(root.itemsFor("").map(i => ({
                key: i.key, pinned: i.pinned, windows: i.windows.length, hidden: !!i.hidden })));
        }
    }

    FileView {
        id: pinnedFile
        path: root.pinnedPath
        onLoaded: {
            try { root.pinned = JSON.parse(text()); } catch (e) { root.pinned = []; }
        }
    }

    Process {
        id: bridge
        running: true
        command: [root.helper, "bridge"]
        stdout: SplitParser {
            onRead: data => {
                try { root.windows = JSON.parse(data); } catch (e) {}
            }
        }
        onExited: bridgeRestart.start()
    }
    Timer { id: bridgeRestart; interval: 3000; onTriggered: bridge.running = true }
}
