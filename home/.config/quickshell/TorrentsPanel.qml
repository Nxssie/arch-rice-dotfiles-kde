import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray

// qBittorrent, opened from its tray icon: one ring tile per unfinished
// torrent (the AI Usage language: big ring, % in the middle, name and key
// rows under it), speeds and stop/start-all in the heading. Data: Torrents.
Popover {
    id: panel
    required property var shellState

    open: shell.torrentsOpen
    readonly property var torrents: Torrents.torrents
    readonly property int columns: Math.max(2, Math.min(4, torrents.length))
    readonly property int tileWidth: 172
    readonly property int tileSpacing: 10
    readonly property int ringSize: 104

    cardWidth: Math.max(460, columns * tileWidth + (columns - 1) * tileSpacing + 36)
    cardHeight: Math.ceil(column.implicitHeight + 36)

    // The tray item is how qBittorrent's window comes back (Activate).
    function showWindow() {
        const item = SystemTray.items.values.find(i => /qbittorrent/i.test(i.id + " " + i.title));
        if (item) item.activate();
        else Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/launch-here", "qbittorrent"]);
        shell.closePanels();
    }

    function stateLabel(row) {
        if (row.stopped) return "stopped";
        if (/^stalled/.test(row.state)) return "stalled";
        if (/^queued/.test(row.state)) return "queued";
        if (/^checking/.test(row.state)) return "checking";
        if (row.state === "metaDL") return "metadata";
        if (/^error|^missing/.test(row.state)) return "error";
        return "";
    }

    component Glyph: Text {
        font.family: Theme.fontIcon
        color: Theme.textDim
    }

    component Tile: Rectangle {
        id: tile
        required property var modelData
        readonly property real percent: Math.max(0, Math.min(100, modelData.progress * 100))
        readonly property string note: panel.stateLabel(modelData)
        readonly property color tone: modelData.stopped ? Theme.textDim
            : note === "error" ? Theme.critical
            : note === "stalled" ? Theme.warn : Theme.accent

        implicitWidth: panel.tileWidth
        implicitHeight: tileColumn.implicitHeight + 22
        radius: Theme.radiusPlatter
        color: Theme.platter

        ColumnLayout {
            id: tileColumn
            anchors.top: parent.top
            anchors.topMargin: 12
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 20
            spacing: 6

            Item {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: panel.ringSize
                Layout.preferredHeight: panel.ringSize
                Ring {
                    anchors.fill: parent
                    value: tile.percent
                    tone: tile.tone
                    glow: !tile.modelData.stopped
                }
                Text {
                    anchors.centerIn: parent
                    text: Math.floor(tile.percent) + "%"
                    color: tile.modelData.stopped ? Theme.textDim : Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 22
                    font.weight: Font.ExtraBold
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.preferredHeight: 2 * Theme.fontLabel + 6
                text: tile.modelData.name
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 2
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignTop
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.fontLabel
                font.weight: Font.DemiBold
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Theme.border
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: tile.note || ("↓ " + Torrents.speed(tile.modelData.dlspeed))
                        color: tile.note ? tile.tone : Theme.textSoft
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontCaption
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: tile.modelData.stopped ? "" : (Torrents.eta(tile.modelData.eta) || "—")
                        color: Theme.textFaint
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontCaption
                    }
                }
                Rectangle {
                    width: 28; height: 28; radius: Theme.radiusSmall
                    color: "transparent"
                    Glyph {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: tile.modelData.stopped ? 1 : 0
                        text: tile.modelData.stopped ? Icons.play : Icons.pause
                        color: tile.modelData.stopped ? Theme.ok : Theme.textDim
                        font.pixelSize: 11
                    }
                    StateLayer {
                        onClicked: tile.modelData.stopped
                            ? Torrents.start(tile.modelData.hash)
                            : Torrents.stop(tile.modelData.hash)
                    }
                }
            }
        }
    }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Glyph {
                text: "\uf019"   // download
                font.pixelSize: 12
                color: Theme.accent
            }
            Text {
                text: "QBITTORRENT · ↓ " + Torrents.speed(Torrents.dl).toUpperCase()
                    + " · ↑ " + Torrents.speed(Torrents.up).toUpperCase()
                color: Theme.accentText
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Item { Layout.fillWidth: true }
            HeaderButton {
                visible: panel.torrents.length > 0
                label: Torrents.active > 0 ? "Pause all" : "Resume all"
                onTriggered: Torrents.active > 0 ? Torrents.stop("all") : Torrents.start("all")
            }
            HeaderButton {
                label: "Open"
                onTriggered: panel.showWindow()
            }
        }

        Text {
            visible: !Torrents.reachable
            Layout.fillWidth: true
            text: Torrents.running ? "The Web UI is not answering (127.0.0.1:8080)." : "qBittorrent is not running."
            color: Theme.warn
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
        }
        Text {
            visible: Torrents.reachable && panel.torrents.length === 0
            Layout.fillWidth: true
            text: "Nothing downloading."
            color: Theme.textDim
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
        }

        GridLayout {
            visible: panel.torrents.length > 0
            Layout.alignment: Qt.AlignHCenter
            columns: panel.columns
            columnSpacing: panel.tileSpacing
            rowSpacing: panel.tileSpacing
            Repeater {
                model: panel.torrents
                Tile {}
            }
        }
    }
}
