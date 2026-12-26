// Sends the taskbar-worthy window list to org.rice.Windows (the dock bridge)
// whenever anything relevant changes.
function publish() {
    const active = workspace.activeWindow;
    const list = workspace.windowList()
        .filter(w => w.normalWindow && !w.skipTaskbar)
        .map(w => ({
            id: w.internalId.toString(),
            appId: w.resourceClass || "",
            desktopFile: w.desktopFileName || "",
            title: w.caption || "",
            active: w === active,
            minimized: w.minimized,
            fullScreen: w.fullScreen,
            output: w.output ? w.output.name : ""
        }));
    callDBus("org.rice.Windows", "/", "org.rice.Windows", "Update", JSON.stringify(list));
}
// Windows that ask to stay on top through a call Wayland has no protocol for
// (GTK3 / Tauri set_always_on_top is a no-op there), so KWin never hears it.
// Matched by class and title: limusic's card / reduced card mini player.
const KEEP_ABOVE = [
    { cls: /^limusic-app$/i, title: /Mini Player/i }
];
function keepAbove(w) {
    if (KEEP_ABOVE.some(r => r.cls.test(w.resourceClass || "") && r.title.test(w.caption || "")))
        w.keepAbove = true;
}
function watch(w) {
    keepAbove(w);
    w.captionChanged.connect(() => keepAbove(w));
    w.captionChanged.connect(publish);
    w.minimizedChanged.connect(publish);
    w.fullScreenChanged.connect(publish);
    w.outputChanged.connect(publish);
}
// The monitor under the cursor, sent only when it changes: where keyboard
// shortcuts open the shell's panels (KWin's own "active screen").
let cursorScreen = "";
function publishScreen() {
    const output = workspace.screenAt(workspace.cursorPos);
    const name = output ? output.name : "";
    if (name === cursorScreen) return;
    cursorScreen = name;
    callDBus("org.rice.Windows", "/", "org.rice.Windows", "Screen", name);
}
// The primary monitor set in System Settings: where the shell shows toasts.
function publishPrimary() {
    const first = workspace.screenOrder[0];
    callDBus("org.rice.Windows", "/", "org.rice.Windows", "Primary", first ? first.name : "");
}
workspace.screenOrderChanged.connect(publishPrimary);
workspace.cursorPosChanged.connect(publishScreen);
workspace.screensChanged.connect(() => { cursorScreen = ""; publishScreen(); });

workspace.windowList().forEach(watch);
workspace.windowAdded.connect(w => { watch(w); publish(); });
workspace.windowRemoved.connect(publish);
workspace.windowActivated.connect(publish);
publish();
publishScreen();
publishPrimary();
