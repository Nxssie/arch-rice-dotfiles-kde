import QtQuick

// Now playing over a game, as a tab hanging from the screen's top edge: the
// same fused shape as the OSD and the panels drop out of the bar. This item
// sizes the tab (MiniPlayer hands tabWidth/tabHeight to a ShellShape) and
// draws the contents on top. When it shows and for how long is shell.qml's
// (peekMiniPlayer); the player it shows is MediaControls' pick (the one
// playing, else the first).
Item {
    id: tab
    required property var shell
    property string screenName: ""
    property int barHeight: 0

    readonly property bool shown: shell.miniPlayerOpen
        && shell.miniPlayerScreen === screenName
        && media.title.length > 0

    readonly property int openWidth: 420
    readonly property int openHeight: 84
    // Retracts into roughly the clock's footprint, like the OSD.
    readonly property int closedWidth: 120

    property real tabWidth: shown ? openWidth : closedWidth
    property real tabHeight: shown ? openHeight : 0
    Behavior on tabHeight {
        NumberAnimation {
            duration: tab.shown ? Theme.durationSpatial : Theme.durationSpatialFast
            easing.type: tab.shown ? Easing.Bezier : Easing.InCubic
            easing.bezierCurve: Theme.curveSpatial
        }
    }
    Behavior on tabWidth {
        NumberAnimation {
            duration: tab.shown ? Theme.durationSpatial : Theme.durationSpatialFast
            easing.type: tab.shown ? Easing.Bezier : Easing.InCubic
            easing.bezierCurve: Theme.curveSpatial
        }
    }

    // The clickable part, for the host's input mask.
    readonly property alias box: box

    anchors.fill: parent

    Item {
        id: box
        x: (tab.width - tab.tabWidth) / 2
        y: tab.barHeight
        width: tab.tabWidth
        height: Math.max(0, tab.tabHeight)
        clip: true
        visible: height > 1

        // Hovered keeps it up (shell.qml's hide timer waits for this).
        HoverHandler {
            onHoveredChanged: if (tab.shown || !hovered) tab.shell.miniPlayerHovered = hovered
        }

        Item {
            width: tab.openWidth
            height: tab.openHeight
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            opacity: tab.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.motionMicro } }

            MediaControls {
                id: media
                anchors { fill: parent; leftMargin: 10; rightMargin: 10; bottomMargin: 4 }
                // Straight onto the shape, like the OSD: no tile of its own.
                color: "transparent"
                edge: false
            }
        }
    }
}
