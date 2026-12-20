import QtQuick

// qBittorrent's unfinished torrents, for the dock's hover preview: overall
// speeds with a stop/start-all button, then one row per torrent (name, bar,
// percent and time left) with its own stop/start button.
Column {
    id: list
    spacing: 2
    visible: Torrents.reachable

    readonly property bool anyActive: Torrents.active > 0

    component RoundButton: Rectangle {
        property string glyph: ""
        signal triggered()
        width: 26; height: 26
        radius: 13
        color: buttonMouse.containsMouse ? Theme.surfaceRaised : "transparent"
        Text {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: parent.glyph === Icons.play ? 1 : 0
            text: parent.glyph
            color: buttonMouse.containsMouse ? Theme.text : Theme.textDim
            font.family: Theme.fontIcon; font.pixelSize: 11
        }
        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.triggered()
        }
    }

    // ↓ 45 MB/s · ↑ 1.2 MB/s                       [stop/start all]
    Item {
        width: list.width
        height: 30
        Text {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            text: Torrents.torrents.length === 0 ? "Nothing downloading"
                : "↓ " + Torrents.speed(Torrents.dl) + "   ↑ " + Torrents.speed(Torrents.up)
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.fontLabel
            font.weight: Font.Medium
            font.features: { "tnum": 1 }
        }
        RoundButton {
            visible: Torrents.torrents.length > 0
            anchors.right: parent.right
            anchors.rightMargin: 5
            anchors.verticalCenter: parent.verticalCenter
            glyph: list.anyActive ? Icons.pause : Icons.play
            onTriggered: list.anyActive ? Torrents.stop("all") : Torrents.start("all")
        }
    }

    Repeater {
        model: Torrents.torrents
        Item {
            id: torrentRow
            required property var modelData
            width: list.width
            height: 44

            Text {
                id: torrentName
                x: 8
                y: 5
                width: parent.width - x - toggle.width - 14
                text: torrentRow.modelData.name
                elide: Text.ElideRight
                color: torrentRow.modelData.stopped ? Theme.textDim : Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.fontBody
            }
            Rectangle {
                id: track
                x: 8
                anchors.top: torrentName.bottom
                anchors.topMargin: 5
                width: torrentName.width - readout.implicitWidth - 10
                height: 4
                radius: 2
                color: Theme.alpha(Theme.black, 0.28)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, torrentRow.modelData.progress))
                    height: parent.height
                    radius: 2
                    color: torrentRow.modelData.stopped ? Theme.textDim : Theme.accent
                    Behavior on width { NumberAnimation { duration: Theme.durationSpatial; easing.type: Easing.OutCubic } }
                }
            }
            Text {
                id: readout
                anchors.right: torrentName.right
                anchors.verticalCenter: track.verticalCenter
                text: {
                    const row = torrentRow.modelData;
                    const percent = Math.floor(row.progress * 100) + "%";
                    if (row.stopped) return percent + " · stopped";
                    const left = Torrents.eta(row.eta);
                    return left ? percent + " · " + left : percent;
                }
                color: Theme.textDim
                font.family: Theme.fontSans
                font.pixelSize: Theme.fontCaption
                font.features: { "tnum": 1 }
            }
            RoundButton {
                id: toggle
                anchors.right: parent.right
                anchors.rightMargin: 5
                anchors.verticalCenter: parent.verticalCenter
                glyph: torrentRow.modelData.stopped ? Icons.play : Icons.pause
                onTriggered: torrentRow.modelData.stopped
                    ? Torrents.start(torrentRow.modelData.hash)
                    : Torrents.stop(torrentRow.modelData.hash)
            }
        }
    }
}
