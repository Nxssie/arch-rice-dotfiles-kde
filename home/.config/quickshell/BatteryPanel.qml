import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Every peripheral that reports a level, the one about to die first. The bar
// carries the same numbers, one per device; this is where the full names and
// the exact charge live.
Popover {
    id: batteries
    required property var shellState

    open: shell.batteryOpen
    cardWidth: 400
    cardHeight: Math.ceil(Math.min(column.implicitHeight, 520) + 36)

    // Opening the panel is the one moment a cached level is worth re-reading.
    onOpened: DeviceBattery.refreshFresh()

    readonly property var rows: DeviceBattery.ranked

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 12

        PanelHeader {
            Layout.fillWidth: true
            glyph: Icons.battery(100)
            glyphActive: batteries.rows.length > 0
            label: "DEVICES"
            Text {
                text: batteries.rows.length === 1 ? "1 device" : batteries.rows.length + " devices"
                color: Theme.textDim
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
            }
        }

        Text {
            visible: batteries.rows.length === 0
            text: "Nothing is reporting a battery level"
            color: Theme.textDim
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
        }

        Column {
            id: list
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            spacing: 6

            Repeater {
                model: batteries.rows
                Platter {
                    id: row
                    required property var modelData
                    width: list.width
                    height: 56

                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 14 }
                        spacing: 12

                        // The kind glyph while there is one; the battery shape
                        // itself otherwise, so a generic device still reads.
                        Text {
                            readonly property string glyph: DeviceBattery.kindGlyph(row.modelData.kind)
                            text: glyph.length > 0 ? glyph : Icons.battery(row.modelData.percent)
                            color: row.modelData.charging ? Theme.accentText
                                : DeviceBattery.tone(row.modelData.percent)
                            font.family: Theme.fontIcon; font.pixelSize: 17
                            Layout.preferredWidth: 22
                            horizontalAlignment: Text.AlignHCenter
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: row.modelData.name
                                color: Theme.text
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }

                            // A slim meter: the number answers "how much",
                            // the bar answers "how does that look".
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.meterHeight
                                Layout.maximumWidth: 180
                                radius: Theme.meterRadius
                                color: Theme.veil
                                Rectangle {
                                    // Unknown level: a faint full bar rather than a made-up one.
                                    opacity: DeviceBattery.known(row.modelData) ? 1 : 0.3
                                    width: Math.max(0, parent.width * (DeviceBattery.known(row.modelData) ? row.modelData.percent : 100) / 100)
                                    height: parent.height
                                    radius: parent.radius
                                    color: row.modelData.charging ? Theme.accent : DeviceBattery.tone(row.modelData.percent)
                                    Behavior on width { NumberAnimation { duration: Theme.durationEffectsSlow; easing.type: Easing.OutCubic } }
                                }
                            }
                        }

                        ColumnLayout {
                            spacing: 2
                            Layout.alignment: Qt.AlignVCenter
                            Text {
                                Layout.alignment: Qt.AlignRight
                                readonly property bool known: DeviceBattery.known(row.modelData)
                                text: known ? row.modelData.percent + "%" : Icons.bolt
                                color: row.modelData.charging ? Theme.accentText
                                    : DeviceBattery.tone(row.modelData.percent)
                                font.family: known ? Theme.fontMono : Theme.fontIcon
                                font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: DeviceBattery.detail(row.modelData)
                                color: Theme.textFaint
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                            }
                        }
                    }
                }
            }
        }

        // Xbox Wireless Adapter: start pairing from here, since the adapter
        // (and its button) sits behind the PC.
        Platter {
            Layout.fillWidth: true
            Layout.preferredHeight: 56
            visible: batteries.xbox.present

            RowLayout {
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                spacing: 12

                Text {
                    text: Icons.gamepad
                    color: batteries.xbox.pairing ? Theme.accentText : Theme.textDim
                    font.family: Theme.fontIcon; font.pixelSize: 17
                    Layout.preferredWidth: 22
                    horizontalAlignment: Text.AlignHCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: "Xbox Wireless Adapter"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: batteries.xboxError ? batteries.xboxError
                            : batteries.xbox.pairing ? "Hold the controller's pair button"
                            : batteries.xbox.clients === 1 ? "1 controller connected"
                            : batteries.xbox.clients + " controllers connected"
                        color: batteries.xboxError ? Theme.critical : Theme.textFaint
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                    }
                }

                HeaderButton {
                    label: batteries.xbox.pairing ? "Cancel" : "Pair"
                    active: batteries.xbox.pairing
                    onTriggered: batteries.setXboxPairing(!batteries.xbox.pairing)
                }
            }
        }
    }

    readonly property string xboxPair: Quickshell.env("HOME") + "/.local/bin/xbox-pair"
    property var xbox: ({ present: false, pairing: false, clients: 0 })
    property string xboxError: ""

    function setXboxPairing(on) {
        xboxError = "";
        xboxCommand.command = [xboxPair, on ? "start" : "stop"];
        xboxCommand.running = true;
    }

    Process {
        id: xboxStatus
        command: [batteries.xboxPair, "status"]
        stdout: SplitParser {
            onRead: data => { try { batteries.xbox = JSON.parse(data); } catch (e) {} }
        }
    }
    Process {
        id: xboxCommand
        stderr: StdioCollector { id: xboxStderr }
        onExited: code => {
            if (code !== 0)
                batteries.xboxError = code === 2 ? "Adapter not found"
                    : "No permission to pair (udev rule missing)";
            xboxStatus.running = true;
        }
    }
    // Pairing lasts until a controller pairs or the adapter times out, so
    // poll fast while it is on; otherwise only while the panel is open.
    Timer {
        interval: batteries.xbox.pairing ? 1000 : 4000
        running: batteries.open
        repeat: true
        triggeredOnStart: true
        onTriggered: xboxStatus.running = true
    }
}
