import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris

// Whatever is playing, wherever it is playing. MPRIS means this covers a
// browser tab, Spotify, a video player — anything that publishes controls.
// Cover art, one-line title, artist · app, a thin progress line, transport.
Platter {
    id: media

    readonly property var players: Mpris.players.values
    // Prefer something actually playing; otherwise the first that exists, so
    // a paused player is still reachable. Overridable for design galleries.
    property var player: {
        for (const candidate of players)
            if (candidate.isPlaying) return candidate;
        return players.length > 0 ? players[0] : null;
    }

    // Browsers publish a social post's whole text as the title (newlines
    // included), which used to wrap the card out of the panel. One line,
    // whitespace collapsed; elide handles the length.
    function oneLine(text) {
        return (text || "").replace(/\s+/g, " ").trim();
    }

    readonly property string title: oneLine(player ? player.trackTitle : "")
    readonly property string subtitle: player
        ? [oneLine(player.trackArtist), oneLine(player.identity)]
            .filter(part => part.length > 0).join(" · ")
        : ""
    readonly property string artUrl: player ? (player.trackArtUrl || "") : ""
    readonly property bool hasProgress: !!player && player.lengthSupported
        && player.positionSupported && player.length > 0
    readonly property real progress: hasProgress
        ? Math.min(1, Math.max(0, player.position / player.length)) : 0

    // Hidden when the player has nothing to show. A browser tab publishes MPRIS
    // controls with no metadata at all, and "Unknown track" with three bare
    // buttons was the weakest row in the panel.
    visible: title.length > 0
    implicitHeight: 76

    // MPRIS does not push position; ask for it while it can change.
    Timer {
        interval: 1000
        repeat: true
        running: media.visible && media.hasProgress && media.player.isPlaying
        onTriggered: media.player.positionChanged()
    }

    component TransportButton: Rectangle {
        property string glyph: ""
        property bool enabled: true
        property bool primary: false
        signal triggered()
        width: primary ? 40 : 32; height: width
        radius: width / 2
        color: primary ? Theme.accent : "transparent"
        opacity: enabled ? 1 : 0.35
        Text {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: parent.glyph === Icons.play ? 1 : 0
            text: parent.glyph
            font.family: Theme.fontIcon; font.pixelSize: parent.primary ? 15 : 14
            color: parent.primary ? Theme.base : Theme.textDim
        }
        StateLayer {
            enabled: parent.enabled
            onClicked: parent.triggered()
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 12

        // Cover art, or a music glyph tile when the player sends none.
        Rectangle {
            Layout.preferredWidth: 52
            Layout.preferredHeight: 52
            radius: Theme.radiusSmall
            color: Theme.veil
            Text {
                anchors.centerIn: parent
                visible: art.status !== Image.Ready
                text: Icons.music
                color: Theme.accent
                font.family: Theme.fontIcon; font.pixelSize: 18
            }
            Image {
                id: art
                anchors.fill: parent
                source: media.artUrl
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(104, 104)
                asynchronous: true
                smooth: true
                visible: status === Image.Ready
                // `clip` cuts a rectangle and ignores the radius; mask the
                // art with the tile's rounded shape instead.
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: artMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }
            }
            Rectangle {
                id: artMask
                anchors.fill: parent
                radius: Theme.radiusSmall
                visible: false
                layer.enabled: true
                layer.smooth: true
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2
            Text {
                Layout.fillWidth: true
                text: media.title
                color: Theme.text
                elide: Text.ElideRight
                maximumLineCount: 1
                wrapMode: Text.NoWrap
                font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.DemiBold
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: media.subtitle
                color: Theme.textDim
                elide: Text.ElideRight
                maximumLineCount: 1
                wrapMode: Text.NoWrap
                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 6
                Layout.preferredHeight: 3
                visible: media.hasProgress
                radius: 1.5
                color: Theme.alpha(Theme.black, 0.28)
                Rectangle {
                    width: parent.width * media.progress
                    height: parent.height
                    radius: parent.radius
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: 900 } }
                }
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignVCenter
            spacing: 2
            TransportButton {
                glyph: Icons.previous
                enabled: media.player ? media.player.canGoPrevious : false
                onTriggered: media.player.previous()
            }
            TransportButton {
                primary: true
                glyph: media.player && media.player.isPlaying ? Icons.pause : Icons.play
                enabled: media.player ? media.player.canTogglePlaying : false
                onTriggered: media.player.togglePlaying()
            }
            TransportButton {
                glyph: Icons.next
                enabled: media.player ? media.player.canGoNext : false
                onTriggered: media.player.next()
            }
        }
    }
}
