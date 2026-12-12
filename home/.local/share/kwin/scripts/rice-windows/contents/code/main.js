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
            output: w.output ? w.output.name : ""
        }));
    callDBus("org.rice.Windows", "/", "org.rice.Windows", "Update", JSON.stringify(list));
}
function watch(w) {
    w.captionChanged.connect(publish);
    w.minimizedChanged.connect(publish);
    w.outputChanged.connect(publish);
}
workspace.windowList().forEach(watch);
workspace.windowAdded.connect(w => { watch(w); publish(); });
workspace.windowRemoved.connect(publish);
workspace.windowActivated.connect(publish);
publish();
