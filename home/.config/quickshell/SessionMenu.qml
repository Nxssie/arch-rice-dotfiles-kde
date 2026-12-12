import QtQuick
import QtQuick.Layouts
import Quickshell

// Ending a session is not the same kind of act as checking the volume, so it
// does not get the same kind of surface. This rises as a centred card and dims
// everything else: shutdown and reboot deserve a moment of "this is a real
// choice" that a small popover under a bar button never gives them. (It used
// to be a full-height sheet on the right edge, which also swallowed half the
// bar while it was up.)
Item {
    id: menu

    required property var shellState
    property var shell
    // Accepted because the drawer passes them to every panel; this surface owns
    // its own shape rather than borrowing the shared one.
    property var host: null
    property int border: 12
    // Unused: this panel anchors to the screen edge, not to its bar button.
    property Item anchorItem: null

    readonly property bool open: shell.sessionOpen
    // Same presenting contract as Popover: only the focused monitor's drawer
    // shows the menu, so the dim + slide-in exist once, not once per screen.
    property bool presenting: true
    readonly property bool effectiveOpen: open && presenting
    readonly property int panelWidth: 460

    property int selected: -1
    // Hover and keyboard selection are different things, and "nothing is
    // selected" is a real state: leaving the menu with the pointer should not
    // snap the highlight back onto the first row.
    property int hovered: -1
    readonly property int highlighted: hovered >= 0 ? hovered : selected

    readonly property var actions: [
        { "label": "Lock", "hint": "Secure this session", "action": "lock", "glyph": Icons.lock, "danger": false },
        { "label": "Suspend", "hint": "Sleep until you're back", "action": "suspend", "glyph": Icons.moon, "danger": false },
        { "label": "Log out", "hint": "End the Plasma session", "action": "logout", "glyph": Icons.signOut, "danger": true },
        { "label": "Restart", "hint": "Reboot the machine", "action": "restart", "glyph": Icons.restart, "danger": true },
        { "label": "Power off", "hint": "Shut down completely", "action": "poweroff", "glyph": Icons.power, "danger": true }
    ]

    function run(index) {
        const chosen = actions[index];
        if (!chosen) return;
        shell.closePanels();
        shellState.runSessionAction(chosen.action);
    }

    anchors.fill: parent
    visible: opacity > 0.001
    opacity: menu.effectiveOpen ? 1 : 0
    Behavior on opacity {
        NumberAnimation {
            duration: Theme.durationEffects
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEffects
        }
    }

    onEffectiveOpenChanged: {
        if (!effectiveOpen) return;
        selected = -1;
        hovered = -1;
        shellState.refreshIdle();
        Qt.callLater(keys.forceActiveFocus);
    }

    // The dimming is the point, not decoration: it takes the rest of the
    // desktop out of play so the only thing to attend to is the choice.
    Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.base, 0.72)
    }

    MouseArea {
        anchors.fill: parent
        enabled: menu.effectiveOpen
        onClicked: menu.shell.closePanels()
    }

    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: menu.shell.closePanels()
        Keys.onDownPressed: menu.selected = Math.min(menu.selected + 1, menu.actions.length - 1)
        Keys.onUpPressed: menu.selected = Math.max(menu.selected - 1, 0)
        Keys.onReturnPressed: if (menu.highlighted >= 0) menu.run(menu.highlighted)
    }

    Surface {
        id: panel
        anchors.centerIn: parent
        width: menu.panelWidth
        height: sessionColumn.implicitHeight + 44
        shown: menu.effectiveOpen
        originY: height / 2
        elevation: 18
        surfaceColor: Theme.alpha(Theme.bar, 0.97)

        // Clicks on the panel must not fall through to the dismiss layer.
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: sessionColumn
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: Icons.power
                    font.family: Theme.fontIcon; font.pixelSize: 12
                    color: Theme.accent
                }
                Text {
                    text: "SESSION"
                    color: Theme.accentText
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
                }
            }


            ColumnLayout {
                Layout.fillWidth: true
                spacing: 7

                Repeater {
                    model: menu.actions
                    Rectangle {
                        id: option
                        required property var modelData
                        required property int index
                        readonly property bool current: menu.highlighted === option.index

                        Layout.fillWidth: true
                        Layout.preferredHeight: 78
                        // A wider gap where the safe actions end and the ones
                        // that close the session begin.
                        Layout.topMargin: option.index > 0 && option.modelData.danger
                            && !menu.actions[option.index - 1].danger ? 12 : 0
                        radius: Theme.radiusSmall
                        color: option.current ? Theme.alpha(Theme.surfaceHover, 0.95) : Theme.card
                        border.width: 1
                        border.color: option.current
                            ? (option.modelData.danger ? Theme.alpha(Theme.critical, 0.6) : Theme.alpha(Theme.accent, 0.45))
                            : Theme.alpha(Theme.border, 0.6)
                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                        Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                        Rectangle {
                            id: actionGlyph
                            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                            width: 48; height: 48
                            radius: Theme.radiusTiny
                            color: option.current
                                ? Theme.alpha(option.modelData.danger ? Theme.critical : Theme.accent, 0.16)
                                : option.modelData.danger ? Theme.alpha(Theme.critical, 0.08)
                                : Theme.alpha(Theme.base, 0.6)
                            Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                            Text {
                                anchors.centerIn: parent
                                text: option.modelData.glyph
                                font.family: Theme.fontIcon; font.pixelSize: 21
                                // Destructive actions carry the critical tone even at
                                // rest, so Power off never reads like Lock.
                                color: option.modelData.danger
                                     ? (option.current ? Theme.critical : Theme.alpha(Theme.critical, 0.75))
                                     : option.current ? Theme.accent : Theme.textDim
                                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                            }
                        }
                        Column {
                            anchors {
                                left: actionGlyph.right; leftMargin: 16
                                right: parent.right; rightMargin: 15
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 2
                            Text {
                                text: option.modelData.label
                                color: option.modelData.danger && option.current ? Theme.critical : Theme.text
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontHeading; font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                text: option.modelData.hint
                                color: Theme.textFaint
                                elide: Text.ElideRight
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: menu.hovered = option.index
                            onExited: if (menu.hovered === option.index) menu.hovered = -1
                            onClicked: menu.run(option.index)
                        }
                    }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 4
                text: "↑↓ move   ↵ confirm   esc close"
                color: Theme.alpha(Theme.textFaint, 0.8)
                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.letterSpacing: 0.8
            }
        }
    }
}
