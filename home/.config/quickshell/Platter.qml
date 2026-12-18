import QtQuick

// The shell's tile: a borderless translucent platter with a faint glass edge
// along the top (macOS Control Center language). Every panel builds from it.
Rectangle {
    // Off for content laid straight onto the shell shape (the media tab).
    property bool edge: true
    radius: Theme.radiusPlatter
    color: Theme.platter
    Rectangle {
        visible: parent.edge
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: parent.radius * 0.8; rightMargin: parent.radius * 0.8 }
        height: 1
        color: Theme.platterEdge
    }
}
