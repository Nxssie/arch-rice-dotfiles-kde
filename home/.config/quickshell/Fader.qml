import QtQuick
import Quickshell.Services.Pipewire

// The one level control: a thick pill track filled in accent with a knob mark
// at the end. Used by output volume, input gain, every mixer row and the OSD,
// so volume looks the same wherever it shows up. Click to jump, drag to
// scrub, scroll to nudge; `interactive: false` makes it a read-only meter.
// Give it a PipeWire `node` and a darker band inside the fill follows that
// node's live peak level (the "sound shadow"), never past the set level;
// null turns the meter off.
Item {
    id: fader

    property int value: 0
    property bool muted: false
    property bool interactive: true
    property int step: 5
    // Node whose live level drives the shadow inside the fill. Only set it
    // while the fader is on screen: each meter is a PipeWire capture stream.
    property var node: null

    // 0..1 on a -60..0 dBFS scale, so quiet speech still moves it.
    readonly property real level: {
        if (!meter.enabled || fader.muted) return 0;
        const peak = meter.peak;
        if (!(peak > 0)) return 0;
        return Math.max(0, Math.min(1, 1 + (20 * Math.log10(peak)) / 60));
    }
    // Windows-style peak meter: jumps up instantly, falls back smoothly.
    property real shownLevel: 0
    onLevelChanged: if (level > shownLevel) shownLevel = level
    Timer {
        interval: 16
        repeat: true
        running: fader.shownLevel > 0.001
        onTriggered: {
            const target = fader.level;
            const next = fader.shownLevel + (target - fader.shownLevel) * 0.08;
            fader.shownLevel = next < 0.001 ? 0 : Math.max(target, next);
        }
    }

    PwNodePeakMonitor {
        id: meter
        node: fader.node
        enabled: fader.node !== null && fader.node !== undefined && fader.visible
    }

    signal moved(int value)

    implicitHeight: 14

    function valueAt(x) {
        return Math.round(Math.min(100, Math.max(0, x / track.width * 100)));
    }

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: fader.height
        radius: height / 2
        color: Theme.alpha(Theme.black, 0.28)

        Rectangle {
            width: Math.max(parent.height, parent.width * Math.min(1, Math.max(0, fader.value / 100)))
            height: parent.height
            radius: parent.radius
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: fader.muted ? Theme.surfaceRaised : Theme.accentDeep }
                GradientStop { position: 1; color: fader.muted ? Theme.surfaceRaised : Theme.accent }
            }
            Behavior on width { NumberAnimation { duration: Theme.motionMicro; easing.type: Easing.OutCubic } }

            // Sound shadow: how much of the set level is actually sounding.
            Rectangle {
                visible: fader.shownLevel > 0.002
                width: Math.max(parent.height, parent.width * fader.shownLevel)
                height: parent.height
                radius: parent.radius
                color: Theme.alpha(Theme.black, 0.22)
            }

            Rectangle {
                anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
                width: 4; height: Math.max(4, parent.height - 6); radius: 2
                color: fader.muted ? Theme.textFaint : Theme.switchKnob
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.topMargin: -8; anchors.bottomMargin: -8
        enabled: fader.interactive
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => fader.moved(fader.valueAt(mouse.x))
        onPositionChanged: mouse => { if (pressed) fader.moved(fader.valueAt(mouse.x)); }
        onWheel: wheel => fader.moved(Math.min(100, Math.max(0,
            fader.value + (wheel.angleDelta.y > 0 ? fader.step : -fader.step))))
    }
}
