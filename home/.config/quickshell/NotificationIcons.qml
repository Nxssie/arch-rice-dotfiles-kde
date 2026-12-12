pragma Singleton

import QtQuick
import Quickshell

// Shared by the notification centre and the toasts.
Singleton {
    // The sender's icon: its own appIcon, else its image (notify-send -i
    // sends the "image-path" hint, not app_icon), each a name, path or URL;
    // else its desktop entry's icon, else a guess from the app name. "" → none.
    // Theme names resolve through Plasma's platform theme (the KDE icon theme).
    function iconFor(n) {
        if (!n) return "";
        const own = (n.appIcon || "").trim();
        const image = (n.image || "").trim();
        for (const src of [own, image]) {
            if (src.startsWith("/")) return "file://" + src;
            if (src.indexOf("://") > 0) return src;
        }
        const entry = n.desktopEntry ? DesktopEntries.byId(n.desktopEntry) : null;
        const names = [own, image, entry ? entry.icon : "", n.desktopEntry || "",
                       (n.appName || "").trim().toLowerCase().replace(/\s+/g, "-")];
        for (const name of names) {
            if (!name) continue;
            const path = Quickshell.iconPath(name, true);
            if (path) return path;
        }
        return "";
    }
}
