import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Scope {
    id: root

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property string time: clock.date.toLocaleString(Qt.locale(), "HH:mm")
    readonly property string date: clock.date.toLocaleString(Qt.locale(), "d MMMM yyyy")
    readonly property string dayName: clock.date.toLocaleString(Qt.locale(), "dddd")

    // Named once here and read by LevelsPanel's stream filter, so the tag and
    // the thing filtering on it cannot drift apart.
    readonly property string feedbackStreamName: "hyperion-osd"

    property int volumePercent: 0
    property bool volumeMuted: false
    property int brightnessPercent: 0

    property string networkSsid: ""
    property int networkSignal: 0
    readonly property bool networkOnline: networkSsid.length > 0

    property bool wifiEnabled: true
    property var networkList: []
    property var vpnList: []
    // NordVPN's country list, as the CLI spells them (underscores for spaces).
    // Fetched once, the first time the server picker asks for it.
    property var nordCountries: []
    property bool networkBusy: false
    // What we were trying to do, kept only so a failure can say so.
    property string networkIntent: ""

    // Quiet hours: everything is still recorded, only the interruption stops.
    // A duration is the honest form of this — "quiet forever" is how you miss
    // things a week later — so the untimed case is only there when chosen.
    property bool doNotDisturb: false
    property double quietUntil: 0
    // Which preset was picked, purely so the quiet menu can tick its own row.
    property int quietFor: -1
    // The bar's bell asks for the quiet menu with a right-click; the centre
    // answers it.
    signal quietMenuRequested()

    readonly property string quietRemaining: {
        if (!doNotDisturb) return "";
        if (quietUntil <= 0) return "until reboot";
        const minutes = Math.ceil((quietUntil - quietTick.now) / 60000);
        if (minutes <= 0) return "";
        if (minutes < 60) return minutes + "m left";
        return Math.floor(minutes / 60) + "h " + (minutes % 60) + "m left";
    }

    function setQuiet(minutes) {
        doNotDisturb = true;
        quietFor = minutes;
        quietUntil = minutes > 0 ? Date.now() + minutes * 60000 : 0;
    }

    function clearQuiet() {
        doNotDisturb = false;
        quietUntil = 0;
        quietFor = -1;
    }

    Timer {
        id: quietTick
        property double now: Date.now()
        interval: 20000
        running: root.doNotDisturb && root.quietUntil > 0
        repeat: true
        onTriggered: {
            now = Date.now();
            if (root.quietUntil > 0 && now >= root.quietUntil) root.clearQuiet();
        }
    }

    // The idle daemon's two persisted choices, read back from it rather than
    // guessed so they survive restarts of either process: stayAwake keeps the
    // screens on (and blocks idle suspend); autoLock locks after 5 min idle.
    property bool stayAwake: false
    property bool autoLock: true

    readonly property string idlePath: "/home/nxssie/.config/quickshell-idle"

    property string cpu: "--"
    property string memory: "--"
    property int cpuPercent: 0
    property int memoryPercent: 0
    property string memoryDetail: ""
    property real memoryUsedGb: 0
    property real memoryTotalGb: 0
    property int diskPercent: 0
    property string diskDetail: ""
    property string uptime: ""
    property string loadAverage: ""
    property string batteryStatus: ""
    // Two physical cells; the headline number is the energy-weighted
    // aggregate, not an average of the two percentages.
    property int batteryInternal: -1
    property int batteryExternal: -1
    property int batteryPercent: -1
    // Values are in micro watt-hours / micro watts, matching power_supply.
    property var batteryCells: []
    property real batteryEnergyNow: -1
    property real batteryEnergyFull: -1
    property real batteryPower: -1
    property int batteryTimeSeconds: -1
    property var batteryHistory: []
    // Processor load, one sample per metrics tick (2.5 s): ten minutes.
    property var cpuHistory: []
    property var batteryChargeHistory: []
    // A ten-minute EMA is steady enough to be useful while still following a
    // real change in workload. The timestamp prevents yesterday's workload
    // from becoming today's estimate after a long shutdown.
    property real batteryPowerBaseline: -1
    property int batteryBaselineSamples: 0
    readonly property string batteryBaselinePath: "/home/nxssie/.cache/quickshell/battery-power-baseline"
    property bool acOnline: false
    property string batteryPreferredProfile: "balanced"
    property bool powerProfilePreferenceLoaded: false
    property bool batteryObserved: false
    property bool powerPolicyInitialized: false
    property bool lowBatteryOverride: false
    property int brightnessBeforeLowBattery: -1
    readonly property string powerProfilePath: "/home/nxssie/.cache/quickshell/battery-power-profile"
    // Plugged in is not the same as charging: a full battery on AC reports
    // "Not charging", and the bar should not claim otherwise.
    readonly property bool batteryCharging: batteryStatus === "Charging"

    function batteryEnergyText(value) {
        return value >= 0 ? (value / 1000000).toFixed(1) + " Wh" : "--";
    }

    function batteryTimeText(seconds) {
        if (seconds < 0) return "calculating";
        const minutes = Math.max(1, Math.round(seconds / 60));
        return Math.floor(minutes / 60) + "h " + (minutes % 60) + "m";
    }

    function batteryRuntimeText() {
        if (batteryCharging)
            return batteryTimeSeconds >= 0
                ? batteryTimeText(batteryTimeSeconds) + " to full" : "calculating charge time";
        const power = batteryPowerBaseline;
        if (power <= 0 || batteryEnergyNow < 0 || batteryEnergyFull < 0) return "";
        const energy = batteryEnergyNow / 1000000;
        const seconds = Math.floor(energy * 3600 / power);
        return batteryTimeText(seconds) + " left";
    }

    function addBatterySample(watts) {
        if (watts <= 0 || (batteryStatus !== "Charging" && batteryStatus !== "Discharging")) return;
        const samples = (batteryCharging ? batteryChargeHistory : batteryHistory).slice();
        samples.push(watts);
        if (samples.length > 72) samples.shift();
        if (batteryCharging) {
            batteryChargeHistory = samples;
            return;
        }
        batteryHistory = samples;
        const alpha = 1 - Math.exp(-2.5 / 600);
        batteryPowerBaseline = batteryPowerBaseline > 0
            ? batteryPowerBaseline + alpha * (watts - batteryPowerBaseline) : watts;
        batteryBaselineSamples++;
    }

    function setPowerProfile(profile, rememberOnBattery) {
        if (profile !== "performance" && profile !== "balanced" && profile !== "power-saver") return;
        if (rememberOnBattery && !acOnline && !lowBatteryOverride) {
            batteryPreferredProfile = profile;
            if (!powerProfileSave.running) {
                powerProfileSave.command = ["sh", "-c",
                    "mkdir -p /home/nxssie/.cache/quickshell; printf '%s\\n' \"$1\" > /home/nxssie/.cache/quickshell/battery-power-profile",
                    "quickshell", profile];
                powerProfileSave.running = true;
            }
        }
        if (powerProfileWrite.running) return;
        powerProfileWrite.command = ["busctl", "--system", "call",
            "net.hadess.PowerProfiles", "/net/hadess/PowerProfiles",
            "org.freedesktop.DBus.Properties", "Set", "ssv",
            "net.hadess.PowerProfiles", "ActiveProfile", "s", profile];
        powerProfileWrite.running = true;
    }

    function updatePowerPolicy(previousAc) {
        if (!batteryObserved || !powerProfilePreferenceLoaded) return;

        if (!acOnline && batteryPercent >= 0 && batteryPercent <= 15) {
            if (!lowBatteryOverride) {
                lowBatteryOverride = true;
                brightnessBeforeLowBattery = brightnessPercent;
                if (brightnessPercent > 25) setBrightness(25);
                setPowerProfile("power-saver", false);
            }
            return;
        }

        if (lowBatteryOverride) {
            if (!acOnline && batteryPercent < 20) return;
            lowBatteryOverride = false;
            if (brightnessBeforeLowBattery > 25 && brightnessPercent === 25)
                setBrightness(brightnessBeforeLowBattery);
            brightnessBeforeLowBattery = -1;
            setPowerProfile(acOnline ? "performance" : batteryPreferredProfile, false);
            powerPolicyInitialized = true;
            return;
        }

        if (!powerPolicyInitialized || previousAc !== acOnline) {
            setPowerProfile(acOnline ? "performance" : batteryPreferredProfile, false);
            powerPolicyInitialized = true;
        }
    }

    property string capsLockState: ""
    property int keyboardBrightnessLevel: -1

    property string osdKind: ""
    property string osdValue: ""
    property string osdIcon: ""
    property int osdPercent: 0
    property bool osdVisible: false

    // ---- Toasts ---------------------------------------------------------
    // On-screen toasts, newest first, as {notification, createdAt, expiresAt}
    // entries. The deadline is fixed when the toast arrives so it survives the
    // entry shifting between stack slots, and a toast clearing never dismisses
    // the notification — that is the centre's job. createdAt lets the toast
    // draw its drain line from the same clock.
    property var toastEntries: []
    property int toastLimit: 3
    property var mutedNotificationApps: ({})
    property bool notificationMuteSavePending: false
    readonly property string notificationMutePath: "/home/nxssie/.local/state/quickshell/muted-notification-apps.json"

    // How long a toast stays up. expireTimeout is the client's request in ms
    // (0 = stay until dismissed, negative/unset = server's choice). Without
    // the floor everything would flash by — notify-send's implicit request
    // is 5s — so short asks are raised instead of honored.
    function toastDurationFor(notification) {
        const critical = notification.urgency === NotificationUrgency.Critical;
        const floor = critical ? 10000 : 6000;
        const standard = critical ? 15000
            : notification.urgency === NotificationUrgency.Low ? 6000 : 8000;
        const requested = notification.expireTimeout;
        if (requested === 0) return Infinity;
        return Math.max(requested > 0 ? requested : standard, floor);
    }

    function removeToastEntry(entry) {
        toastEntries = toastEntries.filter(current => current !== entry);
    }

    function notificationAppKey(notification) {
        const desktopEntry = (notification.desktopEntry || "").trim().toLowerCase();
        if (desktopEntry.length > 0) return "desktop:" + desktopEntry;
        return "app:" + (notification.appName || "Notification").trim().toLowerCase();
    }

    function notificationAppMuted(notification) {
        return mutedNotificationApps[notificationAppKey(notification)] === true;
    }

    function saveMutedNotificationApps() {
        notificationMuteSavePending = true;
        if (notificationMuteSave.running) return;
        notificationMuteSavePending = false;
        notificationMuteSave.command = ["sh", "-c",
            "mkdir -p /home/nxssie/.local/state/quickshell; printf '%s\\n' \"$1\" > /home/nxssie/.local/state/quickshell/muted-notification-apps.json",
            "quickshell", JSON.stringify(mutedNotificationApps)];
        notificationMuteSave.running = true;
    }

    function setNotificationAppMuted(notification, muted) {
        const key = notificationAppKey(notification);
        const next = {};
        for (const current of Object.keys(mutedNotificationApps)) next[current] = true;
        if (muted) next[key] = true; else delete next[key];
        mutedNotificationApps = next;
        if (muted)
            toastEntries = toastEntries.filter(entry => notificationAppKey(entry.notification) !== key
                || entry.notification.urgency === NotificationUrgency.Critical);
        saveMutedNotificationApps();
    }

    function toggleNotificationAppMuted(notification) {
        setNotificationAppMuted(notification, !notificationAppMuted(notification));
    }

    property real previousCpuIdle: 0
    property real previousCpuTotal: 0

    property alias trackedNotifications: notificationServer.trackedNotifications
    readonly property int notificationCount: trackedNotifications.values.length

    // New mail is announced by ~/.local/bin/mail-notify (mail-notify.service)
    // under Thunderbird's name, so it works with Thunderbird closed. The
    // bar's mail shortcut is optional; its dot shows while such a
    // notification is pending, and opening mail clears them.
    readonly property var mailNotifications: trackedNotifications.values.filter(n => isMailNotification(n))
    function isMailNotification(notification) {
        return /thunderbird/i.test((notification.desktopEntry || "") + " " + (notification.appName || ""));
    }
    // KDE: no mail-toggle script; drive Thunderbird through the dock's
    // window list. Click focuses it (or minimises it if already focused),
    // launching it when it is not running; pending mail always just shows it.
    function thunderbirdItem() {
        const windows = DockState.windows.filter(w => /thunderbird/i.test(w.appId + " " + w.desktopFile));
        return { key: "org.mozilla.Thunderbird", pinned: false, windows: windows };
    }
    function toggleMail() {
        if (mailNotifications.length > 0) openMail();
        else DockState.activate(thunderbirdItem());
    }
    function openMail() {
        const item = thunderbirdItem();
        if (item.windows.length === 0) DockState.launch(item);
        else Quickshell.execDetached([DockState.helper, "show", item.windows[0].id]);
        for (const notification of mailNotifications.slice()) notification.dismiss();
    }

    function runCommand(command) {
        Quickshell.execDetached(command);
    }

    function runSessionAction(action) {
        if (action === "lock") Quickshell.execDetached(["loginctl", "lock-session"]);
        else if (action === "suspend") Quickshell.execDetached(["systemctl", "suspend"]);
        else if (action === "logout") Quickshell.execDetached(["busctl", "--user", "call", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", "logout"]);
        else if (action === "restart") Quickshell.execDetached(["systemctl", "reboot"]);
        else if (action === "poweroff") Quickshell.execDetached(["systemctl", "poweroff"]);
    }

    function showOsd(kind, value, percent, icon) {
        osdKind = kind;
        osdValue = value;
        osdPercent = percent;
        osdIcon = icon;
        osdVisible = true;
        osdTimer.restart();
    }

    // Like setVolume, this updates the local value before the process even
    // starts: wpctl is a fire-and-forget write, and the OSD reading its own
    // stale property until the 120ms refresh lands is what made spamming a
    // key feel dead — every repeat just re-armed that timer, so the number
    // sat frozen for as long as you kept pressing. The refresh still runs
    // afterward to reconcile with whatever wpctl actually landed on.
    function adjustVolume(action) {
        if (action === "up") {
            volumePercent = Math.min(100, volumePercent + 5);
            runCommand(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"]);
        } else if (action === "down") {
            volumePercent = Math.max(0, volumePercent - 5);
            runCommand(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"]);
        } else if (action === "mute") {
            volumeMuted = !volumeMuted;
            runCommand(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
        }
        showOsd("Volume", volumeMuted ? "Muted" : volumePercent + "%", volumePercent,
                Icons.volume(volumePercent, volumeMuted));
        metricRefreshTimer.restart();
    }

    function setVolume(percent) {
        runCommand(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (percent / 100).toFixed(2)]);
        volumePercent = percent;
        metricRefreshTimer.restart();
        // Only the panel slider blips. The keyboard keys deliberately do not:
        // they land in adjustVolume and are their own feedback already.
        if (!volumeMuted) volumeFeedbackTimer.restart();
    }

    function setBrightness(percent) {
        if (!hasBacklight) return;
        runCommand(["brightnessctl", "-c", "backlight", "set", Math.max(1, percent) + "%"]);
        brightnessPercent = percent;
        metricRefreshTimer.restart();
    }

    // Same reasoning as adjustVolume: reflect the step locally instead of
    // waiting on the refresh round-trip.
    function adjustBrightness(action) {
        if (!hasBacklight) return;
        if (action === "up") {
            brightnessPercent = Math.min(100, brightnessPercent + 5);
            runCommand(["brightnessctl", "-c", "backlight", "set", "+5%"]);
        } else if (action === "down") {
            brightnessPercent = Math.max(0, brightnessPercent - 5);
            runCommand(["brightnessctl", "-c", "backlight", "set", "5%-"]);
        }
        showOsd("Brightness", brightnessPercent + "%", brightnessPercent, Icons.brightness);
        metricRefreshTimer.restart();
    }

    // The spec's "default" action is what clicking the notification itself
    // does; it is not a button. Chromium labels it "Activate" and kitty sends
    // it with no label at all, so rendering it gave a stray or empty button.
    // Chromium's "settings" action is browser boilerplate on every site
    // notification, so it is dropped too.
    function buttonActions(notification) {
        if (!notification || !notification.actions) return [];
        return notification.actions.filter(action => action.identifier !== "default"
            && action.identifier !== "settings"
            && (action.text ?? "").trim().length > 0);
    }

    // Clicking the body: run the default action if there is one (focuses the
    // tab or the kitty window that sent it).
    function activateNotification(notification) {
        if (!notification || !notification.actions) return false;
        const fallback = notification.actions.find(action => action.identifier === "default");
        if (!fallback) return false;
        fallback.invoke();
        return true;
    }

    // Arrival time per notification id (ms), for the centre's timestamps.
    // The freedesktop spec carries no timestamp, so the shell stamps it; the
    // map is a PersistentProperties so the times survive shell reloads
    // along with the carried-over notifications. Pruned to live ids on add.
    PersistentProperties {
        id: notificationClock
        reloadableId: "notificationArrivals"
        // A string, not a var: a JS object cannot cross into the new engine.
        property string arrivalsJson: "{}"
    }
    readonly property var notificationArrivals: JSON.parse(notificationClock.arrivalsJson)
    function notificationArrival(notification) {
        return notification ? (notificationArrivals[notification.id] || 0) : 0;
    }

    function addNotification(notification) {
        notification.tracked = true;
        const arrivals = {};
        for (const live of trackedNotifications.values) {
            const at = notificationArrivals[live.id];
            if (at) arrivals[live.id] = at;
        }
        if (!arrivals[notification.id] && !notification.lastGeneration)
            arrivals[notification.id] = Date.now();
        notificationClock.arrivalsJson = JSON.stringify(arrivals);
        // Quickshell re-emits carried-over notifications after a reload. Keep
        // them in the centre, but do not show them as fresh toasts.
        if (notification.lastGeneration) return;
        // Do Not Disturb suppresses the toast, never the record, and never
        // a critical notification.
        if ((!doNotDisturb && !notificationAppMuted(notification))
                || notification.urgency === NotificationUrgency.Critical) {
            const now = Date.now();
            const entry = {
                notification: notification,
                createdAt: now,
                expiresAt: now + toastDurationFor(notification)
            };
            toastEntries = [entry, ...toastEntries].slice(0, toastLimit);
        }
    }

    function refreshIdle() {
        if (!idleStateProcess.running) idleStateProcess.running = true;
    }

    function setStayAwake(enabled) {
        stayAwake = enabled;
        runCommand(["qs", "--path", idlePath, "ipc", "call", "idle",
                    "setStayAwake", enabled ? "true" : "false"]);
        idleRefresh.restart();
    }

    function setAutoLock(enabled) {
        autoLock = enabled;
        runCommand(["qs", "--path", idlePath, "ipc", "call", "idle",
                    "setAutoLock", enabled ? "true" : "false"]);
        idleRefresh.restart();
    }

    function dismissAllNotifications() {
        const pending = trackedNotifications.values.slice();
        for (const notification of pending) notification.dismiss();
        toastEntries = [];
    }

    // ---- Network -------------------------------------------------------
    // NetworkManager does the work; the panel only ever calls these.

    function refreshNetworks() {
        if (!networkScanProcess.running) {
            networkBusy = true;
            networkScanProcess.running = true;
        }
    }

    // nmcli -t escapes literal colons as "\\:", so a naive split corrupts any
    // SSID or connection name containing one.
    function splitNmcli(line) {
        const parts = [];
        let current = "";
        for (let index = 0; index < line.length; index++) {
            const character = line[index];
            if (character === "\\" && index + 1 < line.length) {
                current += line[index + 1];
                index++;
            } else if (character === ":") {
                parts.push(current);
                current = "";
            } else {
                current += character;
            }
        }
        parts.push(current);
        return parts;
    }

    function applyNetworkScan(payload) {
        const accessPoints = [];
        // Map a radio SSID to its profile UUID. Profile names are user-editable
        // and do not have to match the SSID they connect to.
        const saved = {};
        const vpnKinds = {};
        const activeNames = {};
        let nord = null;
        let warp = null;
        let tailscale = null;
        let section = "";

        for (const line of payload.split("\n")) {
            if (line.startsWith("#WIFI")) { wifiEnabled = line.indexOf("enabled") >= 0; continue; }
            if (line.startsWith("#")) {
                section = line.trim();
                if (section === "#NORD") nord = {};
                if (section === "#WARP") warp = {};
                if (section === "#TAILSCALE") tailscale = "";
                continue;
            }
            if (!line.trim()) continue;
            if (section === "#TAILSCALE") {
                // `tailscale status --json`, parsed once the scan is done.
                tailscale += line + "\n";
                continue;
            }
            if (section === "#WARP") {
                // "Status update: Connected", then "Network: healthy" or
                // "Reason: ..." depending on the state.
                const match = line.match(/^\s*([A-Za-z ]+?):\s*(.*)$/);
                if (match) warp[match[1].trim()] = match[2].trim();
                continue;
            }
            if (section === "#NORD") {
                // The CLI prefixes its output with spinner frames and \r.
                const match = line.replace(/^.*\r/, "").match(/^\s*([A-Za-z ]+?):\s*(.*)$/);
                if (match) nord[match[1].trim()] = match[2].trim();
                continue;
            }
            const fields = splitNmcli(line);

            if (section === "#APS") {
                if (!fields[1]) continue;
                accessPoints.push({
                    "active": fields[0] === "yes",
                    "ssid": fields[1],
                    "signal": parseInt(fields[2]) || 0,
                    "secure": (fields[3] || "").trim().length > 0,
                    "saved": false,
                    "inRange": true
                });
            } else if (section === "#CONNECTIONS") {
                if (!fields[0]) continue;
                if ((fields[1] || "").match(/vpn|wireguard/)) vpnKinds[fields[0]] = fields[1];
            } else if (section === "#SAVED") {
                if (fields[0] && fields[1]) saved[fields[1]] = fields[0];
            } else if (section === "#ACTIVE") {
                if (fields[0]) activeNames[fields[0]] = true;
            }
        }

        // One row per SSID, keeping the strongest sighting of each.
        const bySsid = {};
        for (const point of accessPoints) {
            point.connectionUuid = saved[point.ssid] || "";
            point.saved = point.connectionUuid.length > 0;
            const existing = bySsid[point.ssid];
            if (!existing || point.signal > existing.signal || point.active) bySsid[point.ssid] = point;
        }
        // A network you have joined before should still be listed when it is
        // out of range, otherwise the list looks empty whenever you are away
        // from home and there is nothing to click to reconnect.
        for (const name of Object.keys(saved)) {
            if (bySsid[name]) continue;
            bySsid[name] = {
                "active": false, "ssid": name, "signal": -1,
                "secure": true, "saved": true, "inRange": false,
                "connectionUuid": saved[name]
            };
        }
        const networks = Object.keys(bySsid).map(key => bySsid[key]);
        // Strongest first, but whatever we are on stays pinned to the top.
        networks.sort((left, right) => (right.active - left.active)
            || (right.inRange - left.inRange) || (right.signal - left.signal));

        vpnList = Object.keys(vpnKinds).map(name => ({
            "name": name,
            "kind": vpnKinds[name],
            "active": activeNames[name] === true
        }));
        if (nord !== null) {
            const connected = (nord["Status"] || "") === "Connected";
            const place = [nord["City"], nord["Country"]].filter(part => part).join(", ");
            vpnList = [{
                "name": "NordVPN",
                "kind": "nordvpn",
                "active": connected,
                "detail": connected ? (place || nord["Server"] || "") : "",
                "country": connected ? (nord["Country"] || "") : ""
            }].concat(vpnList);
        }
        if (warp !== null) {
            const status = warp["Status update"] || "";
            vpnList = [{
                "name": "Cloudflare WARP",
                "kind": "warp",
                "active": status === "Connected"
            }].concat(vpnList);
        }
        if (tailscale !== null) {
            let state = {};
            try { state = JSON.parse(tailscale); } catch (error) {}
            const running = state.BackendState === "Running";
            const peers = Object.values(state.Peer || {});
            const online = peers.filter(peer => peer.Online).length;
            const exitNode = peers.find(peer => peer.ExitNode);
            const address = (state.TailscaleIPs || []).find(ip => ip.indexOf(":") < 0) || "";
            const parts = [address, online + " online"];
            if (exitNode) parts.push("via " + exitNode.HostName);
            vpnList = [{
                "name": "Tailscale",
                "kind": "tailscale",
                "active": running,
                "detail": running ? parts.filter(part => part).join(" · ")
                        : state.BackendState === "NeedsLogin" ? "Needs login" : ""
            }].concat(vpnList);
        }
        networkList = networks;
        networkBusy = false;
    }

    function runNetworkAction(args, intent, temporaryConnection, network) {
        networkBusy = true;
        networkIntent = intent;
        networkTemporaryConnection = temporaryConnection || "";
        networkActionNetwork = network || null;
        networkPasswordRetry = null;
        networkActionError = "";
        networkActionOutput = "";
        networkActionProcess.command = args;
        networkActionProcess.running = true;
    }

    property string networkActionError: ""
    property string networkActionOutput: ""
    property var networkActionNetwork: null
    property var networkPasswordRetry: null
    // `nmcli device wifi connect` creates a connection profile before it knows
    // whether a new network's password works. Remove that profile on failure
    // so a bad attempt does not make the AP look saved.
    property string networkTemporaryConnection: ""

    function toggleWifi() {
        runNetworkAction(["nmcli", "radio", "wifi", wifiEnabled ? "off" : "on"],
                         wifiEnabled ? "Turning Wi-Fi off" : "Turning Wi-Fi on");
    }

    function connectNetwork(network, password) {
        if (network.saved && !password)
            runNetworkAction(["nmcli", "connection", "up", "uuid", network.connectionUuid],
                             "Connecting to " + network.ssid, "", network);
        else if (password)
            runNetworkAction(["nmcli", "device", "wifi", "connect", network.ssid, "password", password],
                               "Connecting to " + network.ssid,
                               network.saved ? "" : network.ssid, network);
        else
            runNetworkAction(["nmcli", "device", "wifi", "connect", network.ssid],
                               "Connecting to " + network.ssid,
                               network.saved ? "" : network.ssid, network);
    }

    function disconnectNetwork(network) {
        runNetworkAction(["nmcli", "connection", "down", "id", network.ssid],
                         "Disconnecting from " + network.ssid);
    }

    // Shell prefix that takes WARP down before NordVPN comes up.
    readonly property string dropWarp:
        "command -v warp-cli >/dev/null 2>&1 && warp-cli --accept-tos status 2>/dev/null " +
        "| grep -q 'Status update: Connected' && warp-cli --accept-tos disconnect >/dev/null; "

    function toggleVpn(vpn) {
        if (vpn.kind === "nordvpn") {
            runNetworkAction(vpn.active ? ["nordvpn", "disconnect"]
                                        : ["sh", "-c", dropWarp + "nordvpn connect"],
                             (vpn.active ? "Disconnecting " : "Connecting ") + vpn.name);
            return;
        }
        if (vpn.kind === "warp") {
            // A fresh install has no registration; create it on first use.
            // NordVPN and WARP both claim the default route, so one at a time.
            runNetworkAction(vpn.active ? ["warp-cli", "--accept-tos", "disconnect"]
                : ["sh", "-c",
                   "warp-cli --accept-tos registration show >/dev/null 2>&1 " +
                   "|| warp-cli --accept-tos registration new || exit 1; " +
                   "command -v nordvpn >/dev/null 2>&1 && nordvpn status 2>/dev/null " +
                   "| grep -q 'Status: Connected' && nordvpn disconnect >/dev/null; " +
                   "warp-cli --accept-tos connect || exit 1; " +
                   // connect returns at once while the tunnel is still
                   // "Connecting"; wait for it so the refresh shows it on.
                   "for i in $(seq 30); do " +
                       "warp-cli --accept-tos status | grep -q 'Status update: Connected' && exit 0; " +
                       "sleep 0.5; " +
                   "done; " +
                   "warp-cli --accept-tos status | tail -1; exit 1"],
                (vpn.active ? "Disconnecting " : "Connecting ") + vpn.name);
            return;
        }
        if (vpn.kind === "tailscale") {
            // A mesh, not a default route (unless an exit node is set), so it
            // coexists with NordVPN and WARP. Plain `up` keeps the saved prefs;
            // the timeout stops it hanging on a login it cannot show.
            runNetworkAction(["tailscale", vpn.active ? "down" : "up"].concat(vpn.active ? [] : ["--timeout=20s"]),
                             (vpn.active ? "Disconnecting " : "Connecting ") + vpn.name);
            return;
        }
        runNetworkAction(["nmcli", "connection", vpn.active ? "down" : "up", "id", vpn.name],
                         (vpn.active ? "Stopping " : "Starting ") + vpn.name);
    }

    // An empty target means "let NordVPN pick the fastest server". Connecting
    // while already connected switches server without a disconnect first.
    function connectNord(target) {
        const args = ["sh", "-c", dropWarp + "exec nordvpn connect \"$@\"", "sh"];
        if (target) args.push(target);
        runNetworkAction(args, "Connecting NordVPN" + (target ? " to " + target.replace(/_/g, " ") : ""));
    }

    function loadNordCountries() {
        if (nordCountries.length === 0 && !nordCountriesProcess.running)
            nordCountriesProcess.running = true;
    }

    Process {
        id: nordCountriesProcess
        command: ["nordvpn", "countries"]
        stdout: StdioCollector {
            onStreamFinished: root.nordCountries = text.split(/[\s,]+/)
                .map(entry => entry.replace(/^.*\r/, "").trim())
                .filter(entry => /^[A-Za-z_]+$/.test(entry))
                .sort()
        }
    }

    function updateCapsLock(value) {
        const nextState = value.trim() === "1" ? "On" : "Off";
        if (capsLockState !== "" && nextState !== capsLockState)
            showOsd("Caps Lock", nextState, nextState === "On" ? 100 : 0, Icons.caps);
        capsLockState = nextState;
    }

    function updateKeyboardBrightness(value) {
        const nextLevel = parseInt(value.trim());
        if (isNaN(nextLevel) || nextLevel < 0) return;
        if (keyboardBrightnessLevel >= 0 && nextLevel !== keyboardBrightnessLevel) {
            const percent = Math.min(100, nextLevel * 50);
            showOsd("Keyboard Backlight", nextLevel === 0 ? "Off" : percent + "%",
                    percent, Icons.keyboard);
        }
        keyboardBrightnessLevel = nextLevel;
    }

    function refreshMetrics() {
        if (!volumeProcess.running) volumeProcess.running = true;
        if (hasBacklight && !brightnessProcess.running) brightnessProcess.running = true;
        if (!networkProcess.running) networkProcess.running = true;
        cpuStat.reload();
        memoryInfo.reload();
        if (!temperatureProcess.running) temperatureProcess.running = true;
        if (!batteryProcess.running) batteryProcess.running = true;
    }

    function updateCpu(stat) {
        const fields = stat.split("\n")[0].trim().split(/\s+/).slice(1).map(Number);
        const total = fields.reduce((sum, value) => sum + value, 0);
        const idle = fields[3] + fields[4];
        if (previousCpuTotal > 0 && total > previousCpuTotal) {
            cpuPercent = Math.round((1 - (idle - previousCpuIdle) / (total - previousCpuTotal)) * 100);
            cpu = cpuPercent + "%";
            const history = cpuHistory.slice();
            history.push(cpuPercent);
            if (history.length > 240) history.shift();
            cpuHistory = history;
        }
        previousCpuIdle = idle;
        previousCpuTotal = total;
    }

    NotificationServer {
        id: notificationServer
        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: false
        actionsSupported: true
        imageSupported: true
        onNotification: notification => root.addNotification(notification)
    }

    Process {
        command: ["sh", "-c", "cat /home/nxssie/.local/state/quickshell/muted-notification-apps.json 2>/dev/null || printf '{}\\n'"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const saved = JSON.parse(text.trim() || "{}");
                    root.mutedNotificationApps = saved && typeof saved === "object" ? saved : {};
                } catch (error) {
                    root.mutedNotificationApps = {};
                }
            }
        }
    }

    Process {
        id: notificationMuteSave
        onExited: if (root.notificationMuteSavePending) Qt.callLater(root.saveMutedNotificationApps)
    }

    IpcHandler {
        target: "osd"
        function volume(action: string): void { root.adjustVolume(action); }
        function brightness(action: string): void { root.adjustBrightness(action); }
        function keyboard(layout: string): void {
            const labels = { es: "Español", ja: "日本語" };
            root.showOsd("Keyboard", labels[layout] ?? layout, 0, Icons.language);
        }
    }

    // Discover LED paths on hotplug without spawning utilities on every tick.
    Process {
        id: findLeds
        command: ["sh", "-c", `
            for led in /sys/class/leds/*::capslock/brightness /sys/class/leds/*::kbd_backlight/brightness; do
                if [ -r "$led" ]; then echo "$led"; fi
            done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const paths = text.trim().split("\n");
                const caps = paths.filter(p => p.includes("::capslock/"));
                if (caps.join() !== root.capsPaths.join()) root.capsPaths = caps;
                keyboardLed.path = paths.find(p => p.includes("::kbd_backlight/")) || "";
            }
        }
    }
    property var capsPaths: []
    Timer {
        interval: 15000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: if (!findLeds.running) findLeds.running = true
    }
    Instantiator {
        id: capsLeds
        model: root.capsPaths
        delegate: FileView {
            required property string modelData
            path: modelData
            printErrors: false
        }
    }
    FileView {
        id: keyboardLed
        printErrors: false
        onLoaded: root.updateKeyboardBrightness(text())
    }
    Timer {
        interval: 300; repeat: true
        running: capsLeds.count > 0 || keyboardLed.path !== ""
        onTriggered: {
            let active = false;
            for (let i = 0; i < capsLeds.count; i++) {
                const led = capsLeds.objectAt(i);
                led.reload();
                if (led.text().trim() === "1") active = true;
            }
            if (capsLeds.count) root.updateCapsLock(active ? "1" : "0");
            if (keyboardLed.path) keyboardLed.reload();
        }
    }

    Process {
        id: volumeProcess
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        stdout: StdioCollector {
            onStreamFinished: {
                const match = text.match(/Volume:\s*([\d.]+)/);
                root.volumeMuted = text.includes("MUTED");
                if (match) root.volumePercent = Math.round(Number(match[1]) * 100);
                if (root.osdKind === "Volume" && root.osdVisible) {
                    root.osdValue = root.volumeMuted ? "Muted" : root.volumePercent + "%";
                    root.osdPercent = root.volumePercent;
                    root.osdIcon = Icons.volume(root.volumePercent, root.volumeMuted);
                }
            }
        }
    }

    Process {
        id: brightnessProcess
        command: ["brightnessctl", "-c", "backlight", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const percent = parseInt((text.trim().split(",")[3] || "").replace("%", ""));
                if (!isNaN(percent)) root.brightnessPercent = percent;
                if (root.osdKind === "Brightness" && root.osdVisible) {
                    root.osdValue = root.brightnessPercent + "%";
                    root.osdPercent = root.brightnessPercent;
                }
            }
        }
    }

    Process {
        id: networkProcess
        command: ["nmcli", "-t", "-f", "ACTIVE,SSID,SIGNAL", "dev", "wifi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.trim().split("\n").find(entry => entry.startsWith("yes:"));
                const fields = line ? line.split(":") : [];
                root.networkSsid = fields.length > 2 ? fields[1] : "";
                root.networkSignal = fields.length > 2 ? parseInt(fields[2]) || 0 : 0;
            }
        }
    }

    Process {
        id: idleStateProcess
        command: ["qs", "--path", root.idlePath, "ipc", "call", "idle", "state"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const state = JSON.parse(text.trim());
                    root.stayAwake = state.stayAwake === true;
                    root.autoLock = state.autoLock !== false;
                } catch (error) {}
            }
        }
    }

    Timer { id: idleRefresh; interval: 400; onTriggered: root.refreshIdle() }
    // The idle daemon starts beside this shell at login; read its saved
    // state once it has had a moment to come up.
    Timer { interval: 3000; running: true; onTriggered: root.refreshIdle() }

    Process {
        id: networkScanProcess
        command: ["sh", "-c",
            "echo \"#WIFI $(nmcli radio wifi)\"; " +
            "nmcli device wifi rescan >/dev/null 2>&1; " +
            "echo '#APS'; nmcli -t -f ACTIVE,SSID,SIGNAL,SECURITY device wifi list; " +
            "echo '#CONNECTIONS'; nmcli -t -f NAME,TYPE connection show; " +
            "echo '#SAVED'; nmcli -t -f UUID,TYPE connection show | while IFS=: read -r uuid type; do " +
                "[ \"$type\" = '802-11-wireless' ] || continue; " +
                "ssid=$(nmcli -g 802-11-wireless.ssid connection show uuid \"$uuid\" 2>/dev/null); " +
                "[ -n \"$ssid\" ] && printf '%s:%s\\n' \"$uuid\" \"$ssid\"; " +
            "done; " +
            "echo '#ACTIVE'; nmcli -t -f NAME connection show --active; " +
            // NordVPN runs its own daemon and tunnel outside NetworkManager,
            // so its state only exists in its own CLI.
            "command -v nordvpn >/dev/null 2>&1 && { echo '#NORD'; nordvpn status 2>/dev/null; }; " +
            // Same for Cloudflare WARP (warp-svc).
            "command -v warp-cli >/dev/null 2>&1 && { echo '#WARP'; warp-cli --accept-tos status 2>/dev/null; }; " +
            // And Tailscale (tailscaled); needs the user set as its operator.
            "command -v tailscale >/dev/null 2>&1 && { echo '#TAILSCALE'; tailscale status --json 2>/dev/null; }"]
        stdout: StdioCollector { onStreamFinished: root.applyNetworkScan(text) }
    }

    Process {
        id: networkActionProcess
        // nordvpn reports failures on stdout, not stderr.
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split(/[\r\n]/).map(line => line.trim()).filter(line => line.length > 1);
                root.networkActionOutput = lines.length > 0 ? lines[lines.length - 1] : "";
            }
        }
        stderr: StdioCollector {
            onStreamFinished: root.networkActionError = text.trim().split("\n")[0]
        }
        // Progress is not worth a line of text that pushes the whole list
        // down and back; only a failure is worth interrupting for, and the
        // shell already owns a perfectly good place to say so.
        onExited: exitCode => {
            root.networkBusy = false;
            const temporaryConnection = root.networkTemporaryConnection;
            const actionNetwork = root.networkActionNetwork;
            root.networkTemporaryConnection = "";
            root.networkActionNetwork = null;
            if (exitCode !== 0) {
                if (actionNetwork && actionNetwork.secure && root.networkActionError.includes("no secrets"))
                    root.networkPasswordRetry = actionNetwork;
                else
                    Quickshell.execDetached([
                        "notify-send", "-u", "critical", "-a", "Network",
                        root.networkIntent.length > 0 ? root.networkIntent + " failed" : "Network action failed",
                        root.networkActionError.length > 0 ? root.networkActionError
                            : root.networkActionOutput.length > 0 ? root.networkActionOutput
                            : networkActionProcess.command[0] + " exited with " + exitCode
                    ]);
                if (temporaryConnection.length > 0)
                    Quickshell.execDetached(["nmcli", "connection", "delete", "id", temporaryConnection]);
            }
            root.refreshMetrics();
            root.refreshNetworks();
            connectivityRecheck.running = true;
        }
    }

    // A route change (VPN up or down, new network) can leave NetworkManager's
    // last check at "limited" for a while; ask it to check again right away.
    Process {
        id: connectivityRecheck
        command: ["sh", "-c", "sleep 1; nmcli -t networking connectivity check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const state = text.trim();
                if (state.length > 0) root.nmConnectivity = state;
            }
        }
    }

    FileView {
        id: cpuStat
        path: "/proc/stat"
        onLoaded: root.updateCpu(text())
    }

    FileView {
        id: memoryInfo
        path: "/proc/meminfo"
        onLoaded: {
            const contents = text();
            const total = Number((contents.match(/MemTotal:\s+(\d+)/) || [])[1]);
            const available = Number((contents.match(/MemAvailable:\s+(\d+)/) || [])[1]);
            if (total) {
                root.memoryPercent = Math.round((1 - available / total) * 100);
                root.memory = root.memoryPercent + "%";
                const usedGb = (total - available) / 1048576;
                root.memoryDetail = usedGb.toFixed(1) + " of " + (total / 1048576).toFixed(0) + " GB";
                root.memoryUsedGb = usedGb;
                root.memoryTotalGb = total / 1048576;
            } else {
                root.memory = "--";
            }
        }
    }

    Process {
        id: batteryProcess
        command: ["sh", "-c",
            "energy=0; full=0; charge_rate=0; discharge_rate=0; status=Unknown; ac=0; " +
            "for dir in /sys/class/power_supply/*; do [ -d \"$dir\" ] || continue; " +
            // scope=Device = a peripheral's battery (mouse, headset): not the machine's.
            "[ \"$(cat \"$dir/scope\" 2>/dev/null)\" = Device ] && continue; " +
            "type=$(cat \"$dir/type\" 2>/dev/null); " +
            "if [ \"$type\" != Battery ]; then [ \"$(cat \"$dir/online\" 2>/dev/null)\" = 1 ] && ac=1; continue; fi; " +
            "[ \"$(cat \"$dir/present\" 2>/dev/null || echo 1)\" = 1 ] || continue; name=${dir##*/}; " +
            "pct=$(cat \"$dir/capacity\" 2>/dev/null || echo -1); now=$(cat \"$dir/energy_now\" 2>/dev/null || echo 0); max=$(cat \"$dir/energy_full\" 2>/dev/null || echo 0); " +
            "watts=$(cat \"$dir/power_now\" 2>/dev/null || echo 0); [ \"$watts\" -lt 0 ] && watts=$((-watts)); " +
            "if [ \"$watts\" -le 0 ]; then current=$(cat \"$dir/current_now\" 2>/dev/null || echo 0); voltage=$(cat \"$dir/voltage_now\" 2>/dev/null || echo 0); watts=$((current * voltage / 1000000)); fi; " +
            "cellstatus=$(cat \"$dir/status\" 2>/dev/null || echo Unknown); " +
            "[ \"$cellstatus\" = Charging ] && charge_rate=$((charge_rate + watts)); [ \"$cellstatus\" = Discharging ] && discharge_rate=$((discharge_rate + watts)); [ \"$status\" = Unknown ] && status=\"$cellstatus\"; " +
            "echo \"CELL|$name|$pct|$now|$max|$watts|$cellstatus\"; energy=$((energy + now)); full=$((full + max)); done; " +
            "[ \"$full\" -gt 0 ] && pct=$((energy * 100 / full)) || pct=-1; " +
            "flow=$((charge_rate - discharge_rate)); if [ \"$flow\" -gt 0 ]; then status=Charging; rate=$flow; elif [ \"$flow\" -lt 0 ]; then status=Discharging; rate=$((-flow)); else rate=0; fi; " +
            "time=-1; [ \"$rate\" -gt 0 ] && [ \"$status\" = Discharging ] && time=$((energy * 3600 / rate)); " +
            "[ \"$rate\" -gt 0 ] && [ \"$status\" = Charging ] && time=$(((full - energy) * 3600 / rate)); " +
            "echo \"SUMMARY|$pct|$energy|$full|$rate|$time|$status|$ac\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const previousAc = root.acOnline;
                const cells = [];
                root.batteryInternal = -1;
                root.batteryExternal = -1;
                root.batteryPercent = -1;
                root.batteryEnergyNow = -1;
                root.batteryEnergyFull = -1;
                root.batteryPower = -1;
                root.batteryTimeSeconds = -1;
                root.batteryStatus = "";
                root.acOnline = false;
                for (const line of text.trim().split("\n")) {
                    const parts = line.trim().split("|");
                    if (parts[0] === "CELL") {
                        const cell = { name: parts[1], percent: parseInt(parts[2]), energy: Number(parts[3]), full: Number(parts[4]), power: Number(parts[5]), status: parts[6] };
                        cells.push(cell);
                        if (cell.name === "BAT0") root.batteryInternal = cell.percent;
                        if (cell.name === "BAT1") root.batteryExternal = cell.percent;
                    } else if (parts[0] === "SUMMARY") {
                        root.batteryPercent = parseInt(parts[1]);
                        root.batteryEnergyNow = Number(parts[2]);
                        root.batteryEnergyFull = Number(parts[3]);
                        root.batteryPower = Number(parts[4]);
                        root.batteryTimeSeconds = parseInt(parts[5]);
                        root.batteryStatus = parts[6];
                        root.acOnline = parts[7] === "1";
                    }
                }
                root.batteryCells = cells;
                if (cells.length === 0) root.batteryStatus = "No battery";
                root.batteryObserved = cells.length > 0;
                root.addBatterySample(root.batteryPower / 1000000);
                root.updatePowerPolicy(previousAc);
            }
        }
    }

    Process { id: powerProfileWrite }
    Process { id: powerProfileSave }

    Process {
        command: ["sh", "-c", "cat /home/nxssie/.cache/quickshell/battery-power-profile 2>/dev/null || printf 'balanced\\n'"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const profile = text.trim();
                if (profile === "performance" || profile === "balanced" || profile === "power-saver")
                    root.batteryPreferredProfile = profile;
                root.powerProfilePreferenceLoaded = true;
                root.updatePowerPolicy(root.acOnline);
            }
        }
    }

    Process {
        id: batteryBaselineLoad
        command: ["cat", root.batteryBaselinePath]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|");
                const watts = Number(parts[0]);
                const savedAt = Number(parts[1]);
                const age = Date.now() - savedAt;
                if (watts > 0 && watts < 100 && age >= 0 && age < 21600000)
                    root.batteryPowerBaseline = watts;
            }
        }
    }

    Process { id: batteryBaselineSave }

    function saveBatteryBaseline() {
        if (batteryPowerBaseline <= 0 || batteryBaselineSave.running) return;
        batteryBaselineSave.command = ["sh", "-c",
            "mkdir -p /home/nxssie/.cache/quickshell; printf '%s\\n' \"$1\" > /home/nxssie/.cache/quickshell/battery-power-baseline",
            "quickshell", batteryPowerBaseline + "|" + Date.now()];
        batteryBaselineSave.running = true;
    }

    // Disk, uptime and load move slowly; they don't belong on the 2.5s loop.
    Process {
        id: hostProcess
        running: true
        command: ["sh", "-c",
            "df -h --output=target,pcent,used,size / | tail -1; " +
            "cat /proc/loadavg; uptime -p"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const disk = (lines[0] || "").trim().split(/\s+/);
                if (disk.length >= 4) {
                    root.diskPercent = parseInt(disk[1]) || 0;
                    root.diskDetail = disk[2] + " of " + disk[3];
                }
                const load = (lines[1] || "").trim().split(/\s+/);
                if (load.length >= 3) root.loadAverage = load[0] + "  " + load[1] + "  " + load[2];
                root.uptime = (lines[2] || "").replace("up ", "").trim();
            }
        }
    }

    Timer {
        interval: 30000; running: true; repeat: true
        onTriggered: { if (!hostProcess.running) hostProcess.running = true; }
    }

    Timer { id: metricRefreshTimer; interval: 120; onTriggered: root.refreshMetrics() }

    // A blip through the sink you just moved, so the slider's level is audible
    // and not only a number. The 70ms delay is load-bearing: wpctl is spawned
    // fire-and-forget, so playing immediately would sound at the *previous*
    // level. Restarting rather than starting collapses a drag into one blip at
    // the level you let go on, instead of one per pixel of travel.
    //
    // Tagged on both node.name and application.name because LevelsPanel has to
    // filter it out on whichever lands first: the properties map is populated
    // asynchronously after the node appears, so a filter reading only that map
    // misses a brand-new node and the blip flickers into the very panel you are
    // dragging in.
    Timer {
        id: volumeFeedbackTimer
        interval: 70
        onTriggered: root.runCommand([
            "pw-play", "-P", "{ node.name = " + root.feedbackStreamName
                + " application.name = " + root.feedbackStreamName + " }",
            "--media-role=Notification",
            "/usr/share/sounds/freedesktop/stereo/audio-volume-change.oga"
        ])
    }
    Timer { id: osdTimer; interval: 2200; onTriggered: root.osdVisible = false }
    Timer { interval: 2500; running: true; repeat: true; onTriggered: root.refreshMetrics() }
    Timer { interval: 60000; running: true; repeat: true; onTriggered: root.saveBatteryBaseline() }

    // ---- Hardware: which parts this machine has -----------------------------
    // One tree for both machines: theseus (desktop: GPU, local model, cable)
    // and knossos (ThinkPad T480: batteries, Wi-Fi, backlight). Read once at
    // start; the bar and panels show only what exists here.
    //   hasSystemBattery: a Battery power_supply whose scope is not "Device"
    //                     (wireless mice/headsets expose Device batteries).
    property bool hasSystemBattery: false
    property bool hasWifi: false
    property bool hasBacklight: false
    property bool hasGpu: false
    property bool hasLocalModel: false
    property bool hardwareKnown: false
    // Short CPU name for the System panel: "Ryzen 5 3600", "Core i5-8250U".
    property string cpuModel: ""
    Process {
        id: hardwareProcess
        running: true
        command: ["sh", "-c",
            "bat=0; for d in /sys/class/power_supply/*; do [ \"$(cat \"$d/type\" 2>/dev/null)\" = Battery ] || continue; " +
            "[ \"$(cat \"$d/scope\" 2>/dev/null)\" = Device ] || bat=1; done; " +
            "wifi=0; for n in /sys/class/net/*; do [ -d \"$n/wireless\" ] && wifi=1; done; " +
            "bl=0; for b in /sys/class/backlight/*; do [ -e \"$b\" ] && bl=1; done; " +
            // AMD GPU, read from amdgpu sysfs (see gpuProcess).
            "nv=0; for c in /sys/class/drm/card*/device/gpu_busy_percent; do [ -f \"$c\" ] && nv=1; done; " +
            "lm=0; [ -e \"$HOME/.config/systemd/user/tintero-qwen4.socket\" ] && lm=1; " +
            "echo \"$bat $wifi $bl $nv $lm\"; grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2-"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const flags = lines[0].split(" ");
                root.cpuModel = (lines[1] || "")
                    .replace(/\((R|TM)\)/g, "").replace(/\s+CPU\s+@.*$/, "")
                    .replace(/\s+\d+-Core Processor$/, "").replace(/^\s*(AMD|Intel)\s+/, "").trim();
                root.hasSystemBattery = flags[0] === "1";
                root.hasWifi = flags[1] === "1";
                root.hasBacklight = flags[2] === "1";
                root.hasGpu = flags[3] === "1";
                root.hasLocalModel = flags[4] === "1";
                root.hardwareKnown = true;
            }
        }
    }

    // ---- Connectivity, GPU, updates, local model ---------------------------

    // NetworkManager's own Internet check (NCSI-style: it fetches
    // ping.archlinux.org/nm-check.txt every 60 s and on every network change).
    // Reading the result is a local query. full | limited | portal | none |
    // unknown.
    // NetworkManager runs its check bound to the physical device. With
    // NordVPN up, its firewall drops anything that leaves outside the tunnel,
    // so NM reports "limited" while the Internet works through the VPN. When
    // NM says limited/none, fetch the same URL ourselves (routed normally,
    // tunnel included) and trust that instead; re-asked at most once a minute.
    property string nmConnectivity: "unknown"
    property bool probeOnline: false
    property double probeAt: 0
    readonly property string connectivity:
        (nmConnectivity === "limited" || nmConnectivity === "none") && probeOnline ? "full" : nmConnectivity
    onNmConnectivityChanged: {
        if (nmConnectivity === "limited" || nmConnectivity === "none") probeConnectivity(true);
        else probeOnline = false;
    }
    function probeConnectivity(force) {
        if (connectivityProbe.running) return;
        if (!force && Date.now() - probeAt < 60000) return;
        probeAt = Date.now();
        connectivityProbe.running = true;
    }
    Process {
        id: connectivityProbe
        command: ["curl", "-s", "-m", "5", "-o", "/dev/null", "-w", "%{http_code}",
                  "http://ping.archlinux.org/nm-check.txt"]
        stdout: StdioCollector { onStreamFinished: root.probeOnline = text.trim() === "200" }
    }
    Process {
        id: connectivityProcess
        command: ["nmcli", "-t", "networking", "connectivity"]
        stdout: StdioCollector {
            onStreamFinished: {
                const state = text.trim();
                root.nmConnectivity = state.length > 0 ? state : "unknown";
                if (root.nmConnectivity === "limited" || root.nmConnectivity === "none")
                    root.probeConnectivity(false);
            }
        }
    }
    Timer {
        interval: 5000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: if (!connectivityProcess.running) connectivityProcess.running = true
    }

    // Temperatures, in whole °C; -1 until read or when the sensor is missing.
    // hwmon numbers are not stable across boots, so sensors are found by name:
    // k10temp's Tctl for the Ryzen (theseus), coretemp's Package for the
    // Intel (T480). The disk is the one holding /, the same the panel shows the
    // space of, looked up each time: with two NVMe drives any other is wrong.
    property int cpuTemperature: -1
    property int diskTemperature: -1
    Process {
        id: temperatureProcess
        command: ["sh", "-c",
            "for h in /sys/class/hwmon/hwmon*; do case $(cat \"$h/name\" 2>/dev/null) in " +
            "k10temp|coretemp) printf 'cpu %s\\n' \"$(cat \"$h/temp1_input\")\" ;; " +
            "esac; done; " +
            "src=$(findmnt -no SOURCE / | sed 's/\\[.*//'); " +
            "disk=$(lsblk -nslo NAME,TYPE \"$src\" | awk '$2==\"disk\" {print $1; exit}'); " +
            // NVMe hangs its hwmon off the controller, SATA (drivetemp) off hwmon/.
            "for t in /sys/class/block/$disk/device/hwmon*/temp1_input /sys/class/block/$disk/device/hwmon/hwmon*/temp1_input; do " +
            "[ -f \"$t\" ] && { printf 'disk %s\\n' \"$(cat \"$t\")\"; break; }; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of text.trim().split("\n")) {
                    const [sensor, milli] = line.split(" ");
                    const celsius = Math.round(parseInt(milli) / 1000);
                    if (isNaN(celsius)) continue;
                    if (sensor === "cpu") root.cpuTemperature = celsius;
                    else if (sensor === "disk") root.diskTemperature = celsius;
                }
            }
        }
    }

    // Case fans: the state fan-curve.service publishes (fans/ in the repo), or
    // null without it. Only polled while the System panel is open.
    property var fans: null
    function refreshFans() { if (!fansProcess.running) fansProcess.running = true; }
    function setFanProfile(name) {
        fanProfileProcess.command = ["sh", "-c", "printf '%s\\n' \"$1\" > /var/lib/fan-curve/profile", "sh", name];
        fanProfileProcess.running = true;
    }
    Process {
        id: fansProcess
        command: ["cat", "/run/fan-curve/status.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.fans = JSON.parse(text); } catch (error) { root.fans = null; }
            }
        }
    }
    Process { id: fanProfileProcess }

    // GPU, from amdgpu sysfs. One long-lived loop printing a CSV line every 2.5 s,
    // instead of spawning it on every metrics tick.
    property bool gpuAvailable: false
    property int gpuPercent: 0
    property real gpuMemoryUsed: 0      // MiB
    property real gpuMemoryTotal: 0     // MiB
    readonly property int gpuMemoryPercent: gpuMemoryTotal > 0 ? Math.round(gpuMemoryUsed / gpuMemoryTotal * 100) : 0
    property string gpuName: ""
    property int gpuTemperature: 0
    property real gpuPower: 0           // W
    property var gpuHistory: []
    Process {
        id: gpuProcess
        running: root.hasGpu
        // One CSV line every 2.5 s:
        // util %, VRAM used MiB, VRAM total MiB, edge temp C, power W, name.
        // The name is the marketing one from libdrm's amdgpu.ids, matched by
        // PCI device id and revision (Navi 48 c0 = 9070 XT, c3 = 9070...).
        command: ["sh", "-c",
            "d=''; for c in /sys/class/drm/card*/device; do [ -f \"$c/gpu_busy_percent\" ] && { d=$c; break; }; done; " +
            "[ -n \"$d\" ] || exit 1; h=$(ls -d \"$d\"/hwmon/hwmon* | head -n1); " +
            "id=$(sed 's/^0x//' \"$d/device\" | tr a-f A-F); rev=$(sed 's/^0x//' \"$d/revision\" | tr a-f A-F); " +
            "n=$(awk -F'\\t' -v k=\"$id,\" -v r=\"$rev,\" '$1==k && $2==r {print $3; exit}' /usr/share/libdrm/amdgpu.ids 2>/dev/null | tr -d ,); " +
            "while :; do " +
            "u=$(cat \"$d/gpu_busy_percent\"); mu=$(cat \"$d/mem_info_vram_used\"); mt=$(cat \"$d/mem_info_vram_total\"); " +
            "t=$(cat \"$h/temp1_input\"); p=$(cat \"$h/power1_average\" 2>/dev/null || cat \"$h/power1_input\" 2>/dev/null || echo 0); " +
            "echo \"$u, $((mu/1048576)), $((mt/1048576)), $((t/1000)), $((p/1000000)), $n\"; sleep 2.5; done"]
        stdout: SplitParser {
            onRead: line => {
                const values = line.split(",");
                const fields = values.slice(0, 5).map(field => parseFloat(field));
                if (values[5]) root.gpuName = values[5].trim().replace(/^(NVIDIA (GeForce )?|AMD (Radeon )?)/, "");
                if (fields.length < 5 || fields.some(field => isNaN(field))) return;
                root.gpuAvailable = true;
                root.gpuPercent = Math.round(fields[0]);
                root.gpuMemoryUsed = fields[1];
                root.gpuMemoryTotal = fields[2];
                root.gpuTemperature = Math.round(fields[3]);
                root.gpuPower = fields[4];
                const history = root.gpuHistory.slice();
                history.push(root.gpuPercent);
                if (history.length > 240) history.shift();
                root.gpuHistory = history;
            }
        }
        // Driver reloads and suspend can kill it; come back on our own.
        onExited: gpuRestart.restart()
    }
    Timer { id: gpuRestart; interval: 10000; onTriggered: if (root.hasGpu) gpuProcess.running = true }

    // Pending updates via update-guard (not included): checkupdates (throwaway copy of the sync DBs,
    // never -Sy on the real ones) + yay -Qua, plus days since the last full
    // upgrade and action-required Arch news. The badge only shows once an
    // update is due (7 days, or such news), so it does not invite
    // updating several times a day. -1 means not known yet.
    property int updatesRepo: -1
    property int updatesAur: -1
    readonly property int updatesTotal: Math.max(0, updatesRepo) + Math.max(0, updatesAur)
    property bool updatesDue: false
    property real updatesDays: -1
    property var updatesNews: []
    property bool updating: false
    function refreshUpdates() { if (!updatesProcess.running) updatesProcess.running = true; }
    Process {
        id: updatesProcess
        // No update-guard here: paru for the AUR count, always "due" so the
        // badge shows whenever something is pending.
        command: LocalTools.has("update-guard")
            ? [Quickshell.env("HOME") + "/.local/bin/update-guard", "status"]
            : ["sh", "-c", `
                repo=$(checkupdates 2>/dev/null | wc -l)
                aur=$(paru -Qua 2>/dev/null | wc -l)
                printf '{"repo":%s,"aur":%s,"due":true,"days":null}' "$repo" "$aur"`]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const s = JSON.parse(text);
                    root.updatesRepo = s.repo;
                    root.updatesAur = s.aur;
                    root.updatesDue = !!s.due;
                    root.updatesDays = s.days === null ? -1 : s.days;
                    root.updatesNews = s.news || [];
                } catch (e) {}
            }
        }
    }
    Timer { interval: 90000; running: true; onTriggered: root.refreshUpdates() }
    Timer { interval: 3600000; running: true; repeat: true; onTriggered: root.refreshUpdates() }
    // A terminal running yay; the count is refreshed when it closes.
    function runUpdates() {
        if (updateProcess.running) return;
        updating = true;
        updateProcess.running = true;
    }
    Process {
        id: updateProcess
        command: ["ghostty", "--title=System update", "-e", "sh", "-c",
                  (LocalTools.has("update-guard") ? '"$HOME/.local/bin/update-guard" run' : "paru")
                  + "; echo; printf 'Done. Press Enter to close.'; read _"]
        onExited: { root.updating = false; root.refreshUpdates(); }
    }

    // Local model: an LLM server behind a systemd socket. Polling systemd never touches the socket, so it never
    // wakes the model; probing the HTTP endpoint would.
    readonly property string localModelUrl: "http://127.0.0.1:18747/v1"
    // Named after the GGUF the engine's config points at, without the quant and
    // shard suffixes: "Qwen4-35B-A3B-Cyber".
    property string localModelName: "Local model"
    Process {
        id: localModelNameProcess
        running: root.hasLocalModel
        command: ["sh", "-c",
            "u=tintero-qwen4-engine.service; d=$(systemctl --user show $u -p WorkingDirectory --value); " +
            "c=$(systemctl --user show $u -p ExecStart --value | sed -n 's/.*--config \\([^ ;]*\\).*/\\1/p'); " +
            "cd \"$d\" && jq -r '.args as $a | $a[($a | index(\"--model\")) + 1]' \"$c\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const name = text.trim().split("/").pop().replace(/\.gguf$/i, "").replace(/-\d+-of-\d+$/, "")
                    .replace(/-(GSQ|RCO|UD|I?Q\d|BF16|F16).*$/i, "");
                if (name && name !== "null") root.localModelName = name;
            }
        }
    }
    property bool localModelEnabled: false    // socket enabled at login
    property string localModelSocket: "inactive"
    property string localModelEngine: "inactive"  // systemd ActiveState
    readonly property string localModelState:
        localModelEngine === "active" ? "loaded"
        : localModelEngine === "activating" ? "loading"
        : localModelEngine === "deactivating" ? "unloading"
        : localModelEngine === "failed" ? "failed"
        : localModelSocket === "active" ? "standby" : "off"
    function refreshLocalModelName() { localModelNameProcess.running = true; }
    function refreshLocalModel() { if (!localModelProcess.running) localModelProcess.running = true; }
    Process {
        id: localModelProcess
        command: ["sh", "-c", "systemctl --user is-active tintero-qwen4.socket tintero-qwen4-engine.service; "
                  + "systemctl --user is-enabled tintero-qwen4.socket"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                root.localModelSocket = lines[0] || "inactive";
                root.localModelEngine = lines[1] || "inactive";
                root.localModelEnabled = lines[2] === "enabled";
            }
        }
    }
    Timer {
        interval: 3000; running: root.hasLocalModel; repeat: true; triggeredOnStart: true
        onTriggered: root.refreshLocalModel()
    }
    // Off: nobody can wake it (socket disabled and stopped, engine unloaded).
    // On: the socket listens again; the model loads on the first request.
    function setLocalModelEnabled(enabled) {
        localModelEnabled = enabled;
        localModelActionProcess.command = enabled
            ? ["systemctl", "--user", "enable", "--now", "tintero-qwen4.socket"]
            : ["sh", "-c", "systemctl --user disable --now tintero-qwen4.socket; "
               + "systemctl --user stop tintero-qwen4.service tintero-qwen4-engine.service"];
        localModelActionProcess.running = true;
    }
    // Frees the VRAM now instead of after the 10-minute idle timeout. The
    // socket keeps listening, so the next request loads it again.
    function unloadLocalModel() {
        localModelActionProcess.command = ["systemctl", "--user", "stop",
            "tintero-qwen4.service", "tintero-qwen4-engine.service"];
        localModelActionProcess.running = true;
    }
    Process {
        id: localModelActionProcess
        onExited: root.refreshLocalModel()
    }

    // Hex (voice dictation): the bar shows a mic only while it records or
    // transcribes. `hex status --json` asks the running app over its socket
    // (~20 ms) and exits 3 when Hex is not running; it never launches it.
    // Polled fast while Hex runs so a hold-to-talk press shows up at once,
    // slowly otherwise.
    property bool hexRunning: false
    property string hexCapture: "idle"     // idle | recording | transcribing ...
    property string hexRecording: ""       // what records: "dictation", ...
    property int hexPending: 0             // dictations still transcribing
    property bool hexMeeting: false        // a meeting is being recorded
    readonly property bool hexBusy: hexCapture !== "idle" || hexPending > 0 || hexMeeting
    Process {
        id: hexStatusProcess
        command: ["hex", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const status = JSON.parse(text);
                    const capture = status.capture || {};
                    root.hexCapture = capture.state || "idle";
                    root.hexRecording = capture.recording || "";
                    root.hexPending = capture.pending_jobs || 0;
                    root.hexMeeting = !!status.meeting && status.meeting.state !== "idle";
                } catch (e) {
                    root.hexCapture = "idle";
                }
            }
        }
        onExited: exitCode => {
            root.hexRunning = exitCode === 0;
            if (!root.hexRunning) {
                root.hexCapture = "idle";
                root.hexPending = 0;
                root.hexMeeting = false;
            }
        }
    }
    Timer {
        interval: root.hexRunning ? 400 : 5000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: if (!hexStatusProcess.running) hexStatusProcess.running = true
    }
    // Click on the bar mic: finish what is recording. Right click: discard a
    // dictation (a meeting has no cancel, only stop).
    function hexStop() {
        hexActionProcess.command = hexMeeting && hexRecording !== "dictation"
            ? ["hex", "meetings", "stop"] : ["hex", "dictation", "stop"];
        hexActionProcess.running = true;
    }
    function hexCancel() {
        hexActionProcess.command = ["hex", "dictation", "cancel"];
        hexActionProcess.running = true;
    }
    Process {
        id: hexActionProcess
        onExited: if (!hexStatusProcess.running) hexStatusProcess.running = true
    }

    // Docker: the bar block only exists while the daemon is up. Polls
    // systemd first so a stopped daemon is never socket-activated by us.
    // Two sections in one call: `docker ps` for the human status line, and
    // `docker inspect` for the timestamps, since `docker ps` has no
    // FinishedAt field. The sections are joined on the 12-character id.
    property bool dockerActive: false
    property var dockerContainers: []   // [{id, name, image, state, status, project, service, dir, configFiles, since}]
    property string dockerError: ""
    readonly property int dockerRunning: dockerContainers.filter(c => c.state === "running").length
    function refreshDocker() { if (!dockerProcess.running) dockerProcess.running = true; }

    function dockerTime(value) {
        if (!value || value.indexOf("0001-") === 0) return 0;
        // Go timestamps carry nanoseconds; Date.parse is happier with milliseconds.
        const parsed = Date.parse(value.replace(/(\.\d{3})\d+/, "$1"));
        return isNaN(parsed) ? 0 : parsed;
    }

    // Compose projects with their containers nested underneath. A project is
    // idle from the last moment any of its containers stopped: that is what
    // answers "how long since I last used this" and what makes it safe to
    // prune. Standalone containers get their own group: there is no compose
    // project to take down, but they can still be removed outright.
    readonly property var dockerGroups: {
        const now = Date.now();
        const groups = new Map();
        for (const container of dockerContainers) {
            const key = container.project ? "p:" + container.project : "standalone";
            let group = groups.get(key);
            if (!group) {
                group = {
                    key: key,
                    name: container.project || "No compose",
                    compose: container.project !== "",
                    containers: [],
                    running: 0,
                    dir: "",
                    configFiles: "",
                    since: 0
                };
                groups.set(key, group);
            }
            group.containers.push(container);
            if (container.state === "running" || container.state === "paused"
                    || container.state === "restarting") group.running++;
            if (!group.dir && container.dir) group.dir = container.dir;
            if (!group.configFiles && container.configFiles) group.configFiles = container.configFiles;
            if (container.since > group.since) group.since = container.since;
        }
        const result = Array.from(groups.values());
        for (const group of result) {
            group.total = group.containers.length;
            group.stopped = group.containers.filter(container =>
                container.state !== "running" && container.state !== "paused"
                && container.state !== "restarting").length;
            group.idleMs = group.running > 0 ? 0 : Math.max(0, now - (group.since || now));
            group.stale = group.idleMs >= 30 * 24 * 60 * 60 * 1000;
            // A compose project can only be downed as a whole, and only when
            // we know where its compose file lives. A standalone leftover
            // container just needs rm, so it can be pruned even when another
            // container in the same group is still running.
            group.stoppable = group.compose
                ? group.running === 0 && (group.dir !== "" || group.configFiles !== "")
                : group.stopped > 0;
        }
        // Running first, then whatever has been stopped the longest: the top
        // of the list is what you came here to clean up.
        result.sort((a, b) => (b.running > 0) - (a.running > 0)
                    || b.idleMs - a.idleMs
                    || a.name.localeCompare(b.name));
        return result;
    }

    Process {
        id: dockerProcess
        command: ["sh", "-c", "systemctl is-active --quiet docker.service || exit 3; "
                  + "docker ps -a --format 'P\\t{{.ID}}\\t{{.Names}}\\t{{.Image}}\\t{{.State}}\\t{{.Status}}\\t"
                  + "{{.Label \"com.docker.compose.project\"}}'; "
                  + "ids=$(docker ps -aq); "
                  // docker inspect does not expand "\t" in --format the way docker ps
                  // does, so these are real tabs from the QML string escape.
                  + "[ -n \"$ids\" ] && docker inspect --format 'I\t{{slice .Id 0 12}}\t{{.State.FinishedAt}}\t"
                  + "{{.State.StartedAt}}\t{{.Created}}\t"
                  + "{{index .Config.Labels \"com.docker.compose.project.working_dir\"}}\t"
                  + "{{index .Config.Labels \"com.docker.compose.project.config_files\"}}\t"
                  + "{{index .Config.Labels \"com.docker.compose.service\"}}' $ids; true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const listed = [];
                const details = ({});
                for (const line of text.split("\n")) {
                    if (!line.trim()) continue;
                    const f = line.split("\t");
                    if (f[0] === "P") {
                        listed.push({ id: f[1], name: f[2] || "", image: f[3] || "",
                                     state: f[4] || "", status: f[5] || "", project: f[6] || "" });
                    } else if (f[0] === "I") {
                        details[f[1]] = {
                            finishedAt: f[2] || "", created: f[4] || "",
                            dir: f[5] || "", configFiles: f[6] || "", service: f[7] || ""
                        };
                    }
                }
                const clean = value => !value || value === "<no value>" ? "" : value;
                const active = state => state === "running" || state === "paused"
                    || state === "restarting";
                for (const row of listed) {
                    const detail = details[row.id] || {};
                    let since = root.dockerTime(detail.finishedAt);
                    if (!since) since = root.dockerTime(detail.created);
                    row.service = clean(detail.service);
                    row.dir = clean(detail.dir);
                    row.configFiles = clean(detail.configFiles);
                    row.since = active(row.state) ? 0 : since;
                }
                listed.sort((a, b) => (a.state === "running" ? 0 : 1) - (b.state === "running" ? 0 : 1)
                                      || a.project.localeCompare(b.project) || a.name.localeCompare(b.name));
                root.dockerContainers = listed;
            }
        }
        onExited: exitCode => {
            root.dockerActive = exitCode === 0;
            if (!root.dockerActive) root.dockerContainers = [];
        }
    }
    Timer {
        interval: 5000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refreshDocker()
    }
    // start / stop / restart one container, then refresh.
    function dockerAction(action, id) {
        root.dockerError = "";
        dockerActionProcess.command = ["docker", action, id];
        dockerActionProcess.running = true;
    }
    // `docker compose down` for a project. Compose finds a project by its
    // labels, so it works from any cwd, but it still needs the config files
    // that defined it for interpolation and service definitions. Volumes are
    // opt-in: they are the one part that cannot be recovered.
    function dockerProjectDown(project, dir, configFiles, volumes) {
        const command = ["docker", "compose"];
        if (dir) command.push("--project-directory", dir);
        for (const file of (configFiles || "").split(",")) {
            if (file.trim()) command.push("-f", file.trim());
        }
        command.push("-p", project, "down");
        if (volumes) command.push("--volumes");
        root.dockerError = "";
        dockerActionProcess.command = command;
        dockerActionProcess.running = true;
    }
    // Containers with no compose project behind them. No --force: the panel
    // only offers this for a group where nothing is running.
    function dockerRemoveContainers(ids) {
        if (!ids || ids.length === 0) return;
        root.dockerError = "";
        dockerActionProcess.command = ["docker", "rm"].concat(ids);
        dockerActionProcess.running = true;
    }
    Process {
        id: dockerActionProcess
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim()) root.dockerError = text.trim();
            }
        }
        onExited: root.refreshDocker()
    }
}
