import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

// Settings: the switches that have no other home in the bar, in the macOS
// Control Center language: borderless translucent platters, round icon
// toggles. The circle always toggles; the rest of a platter opens that tool's
// own window where it has one (Cutout Cam's web UI, the Hex window, the theme
// carousel). You and the session buttons sit quietly at the foot; power opens
// the centred session card rather than acting here.
Popover {
    id: settings
    required property var shellState

    open: shell.settingsOpen
    cardWidth: 430
    cardHeight: layout.implicitHeight + 36

    onOpenChanged: {
        Services.watching = open;
        if (open) { Services.refresh(); identity.running = true; settings.shellState.refreshIdle(); }
    }

    property string hostName: ""
    property string upTime: ""

    Process {
        id: identity
        command: ["sh", "-c", "cat /etc/hostname; uptime -p | sed 's/^up //; s/ hours\\?/h/; s/ minutes\\?/m/; s/,//g'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                settings.hostName = lines[0] || "";
                settings.upTime = lines[1] || "";
            }
        }
    }

    readonly property string camSubtitle: {
        if (!Services.camActive) return "Off";
        if (Services.camWaiting) return "Waiting for camera";
        if (Services.camInUse) return "In use · " + Services.camUsers[0];
        if (Services.camPaused) return "Paused";
        const modes = { blur: "Blur", image: "Image", color: "Colour", mask: "Mask", none: "No effect", transparent: "Transparent" };
        return (modes[Services.camMode] ?? "On") + " · ready";
    }

    // ---- Parts ------------------------------------------------------------

    // ---- Layout -------------------------------------------------------------

    ColumnLayout {
        id: layout
        anchors.fill: parent
        anchors.margins: 18
        spacing: 10

        // The same header every panel opens with.
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            spacing: 8
            Text {
                text: Icons.gear
                font.family: Theme.fontIcon; font.pixelSize: 12
                color: Theme.accent
            }
            Text {
                text: "SETTINGS"
                color: Theme.accentText
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Item { Layout.fillWidth: true }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 10
            rowSpacing: 10
            uniformCellWidths: true

            SettingsPlatter {
                visible: LocalTools.has("cutout-cam-panel")
                glyph: Icons.camera
                title: "Cutout Cam"
                subtitle: settings.camSubtitle
                on: Services.camActive
                opens: true
                onToggled: Services.setCam(!Services.camActive)
                onOpened: { settings.shell.closePanels(); Services.openCam(); }
            }
            SettingsPlatter {
                visible: LocalTools.has("hex")
                glyph: Icons.mic
                title: "Dictation"
                subtitle: Services.hexActive ? (Services.hexHotkey || "On") : "Off"
                on: Services.hexActive
                opens: true
                onToggled: Services.setHex(!Services.hexActive)
                onOpened: { settings.shell.closePanels(); Services.openHex(); }
            }
            SettingsPlatter {
                glyph: Icons.moon
                title: "Do not disturb"
                subtitle: settings.shellState.doNotDisturb
                    ? (settings.shellState.quietRemaining || "On") : "Off"
                on: settings.shellState.doNotDisturb
                onToggled: settings.shellState.doNotDisturb
                    ? settings.shellState.clearQuiet() : settings.shellState.setQuiet(0)
            }
            SettingsPlatter {
                glyph: Icons.coffee
                title: "Stay awake"
                subtitle: settings.shellState.stayAwake ? "Screens stay on" : "Off · screens off 6m"
                on: settings.shellState.stayAwake
                onToggled: settings.shellState.setStayAwake(!settings.shellState.stayAwake)
            }
            SettingsPlatter {
                Layout.columnSpan: LocalTools.has("cutout-cam-panel") === LocalTools.has("hex") ? 2 : 1
                glyph: Icons.lock
                title: "Auto-lock"
                subtitle: settings.shellState.autoLock ? "After 5m idle" : "Off"
                on: settings.shellState.autoLock
                onToggled: settings.shellState.setAutoLock(!settings.shellState.autoLock)
            }
        }

        // Theme: a picker, so the whole platter opens the carousel.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 62
            radius: Theme.radiusPlatter
            color: Theme.platter
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 14 }
                height: 1
                color: Theme.platterEdge
            }
            StateLayer { radius: parent.radius; onClicked: settings.shell.toggleThemePicker() }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 13
                spacing: 11
                RoundToggle {
                    glyph: Icons.palette
                    onClicked: settings.shell.toggleThemePicker()
                }
                Column {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Theme"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                    }
                    Text {
                        text: Theme.name
                        color: Theme.textDim
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                    }
                }
                // The wallpaper, then the palette, as overlapping coins.
                Row {
                    spacing: -6
                    ClippingRectangle {
                        width: 24; height: 24; radius: 12
                        color: Theme.surface
                        border.width: 2
                        border.color: Theme.bar
                        Image {
                            anchors.fill: parent
                            source: Theme.art
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(64, 64)
                            asynchronous: true
                        }
                    }
                    Repeater {
                        model: [Theme.accent, Theme.ok, Theme.warn, Theme.critical]
                        Rectangle {
                            required property var modelData
                            width: 24; height: 24; radius: 12
                            color: modelData
                            border.width: 2
                            border.color: Theme.bar
                        }
                    }
                }
                Text {
                    text: Icons.chevron
                    color: Theme.textFaint
                    font.family: Theme.fontIcon; font.pixelSize: 9
                }
            }
        }

        // You, and the session buttons.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 2
            Layout.topMargin: 2
            spacing: 10
            ClippingRectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                radius: 16
                color: Theme.alpha(Theme.accent, 0.25)
                Image {
                    id: face
                    anchors.fill: parent
                    source: LocalTools.has("face") ? "file://" + Quickshell.env("HOME") + "/.face" : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(96, 96)
                    smooth: true; mipmap: true
                    cache: false
                }
                Text {
                    anchors.centerIn: parent
                    visible: face.status !== Image.Ready
                    text: (Quickshell.env("USER") || "?").charAt(0).toUpperCase()
                    color: Theme.accent
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Black
                }
            }
            Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    text: Quickshell.env("USER") || ""
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                }
                Text {
                    text: settings.hostName + (settings.upTime ? " · up " + settings.upTime : "")
                    color: Theme.textDim
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                }
            }
            // The full settings window (stats, startup, DNS, system):
            // the owner's control-center app (not included).
            RoundToggle {
                diameter: 32
                visible: LocalTools.has("control-center")
                glyph: Icons.gear
                onClicked: {
                    settings.shell.closePanels();
                    Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/control-center"]);
                }
            }
            RoundToggle {
                diameter: 32
                glyph: Icons.moon
                onClicked: { settings.shell.closePanels(); settings.shellState.runSessionAction("suspend"); }
            }
            RoundToggle {
                diameter: 32
                glyph: Icons.lock
                onClicked: { settings.shell.closePanels(); settings.shellState.runSessionAction("lock"); }
            }
            RoundToggle {
                diameter: 32
                glyph: Icons.power
                tint: Theme.mix(Theme.critical, Theme.white, 0.45)
                onClicked: settings.shell.toggleSession()
            }
        }
    }
}
