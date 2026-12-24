import QtQuick
import QtQuick.Layouts

// One free model in AiFreeModels: stripe, name, then plan and pills (which
// wrap, so a narrow card grows instead of clipping).
Rectangle {
    id: card
    required property var entry
    property color brand: Theme.textFaint
    // From OpenCode's status page while the model misbehaves, else null.
    property var trouble: null
    readonly property color stripe: entry.trains ? Theme.warn
        : entry.isNew ? Theme.accent : Theme.alpha(card.brand, 0.35)
    implicitHeight: body.implicitHeight + 20
    radius: Theme.radiusMedium
    color: Theme.alpha(Theme.black, 0.18)
    border.width: 1
    border.color: Theme.alpha(Theme.text, 0.05)

    Rectangle {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 8 }
        width: 3; radius: 1.5
        color: card.stripe
    }
    ColumnLayout {
        id: body
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                  leftMargin: 19; rightMargin: 10 }
        spacing: 5
        Text {
            Layout.fillWidth: true
            text: card.entry.name
            elide: Text.ElideRight
            color: Theme.text
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
        }
        Flow {
            Layout.fillWidth: true
            spacing: 4
            Rectangle {
                implicitWidth: planText.implicitWidth + 10
                implicitHeight: 16
                radius: 5
                color: Theme.alpha(card.brand, 0.12)
                Text {
                    id: planText
                    anchors.centerIn: parent
                    text: card.entry.plan.toUpperCase()
                    color: Theme.textDim
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption - 1
                    font.weight: Font.Bold; font.letterSpacing: 1.2
                }
            }
            Repeater {
                // Filled pills are warnings and news; outlined ones are notes.
                model: [
                    card.trouble ? {
                        label: card.trouble.level === "down" ? "DOWN"
                            : card.trouble.reason === "latency" ? "SLOW" : "FAILING",
                        tone: card.trouble.level === "down" ? Theme.critical : Theme.warn, filled: true
                    } : null,
                    card.entry.trains ? { label: "MAY TRAIN", tone: Theme.warn, filled: true } : null,
                    card.entry.isNew ? { label: "NEW", tone: Theme.accent, filled: true } : null,
                    card.entry.beta ? { label: "BETA", tone: Theme.textFaint, filled: false } : null,
                    card.entry.paidInGo ? { label: "PAID ON GO", tone: Theme.textFaint, filled: false } : null
                ].filter(p => p)
                Rectangle {
                    required property var modelData
                    implicitWidth: pillText.implicitWidth + 10
                    implicitHeight: 16
                    radius: 5
                    color: modelData.filled ? Theme.alpha(modelData.tone, 0.16) : "transparent"
                    border.width: modelData.filled ? 0 : 1
                    border.color: Theme.alpha(modelData.tone, 0.35)
                    Text {
                        id: pillText
                        anchors.centerIn: parent
                        text: parent.modelData.label
                        color: parent.modelData.tone
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption - 1
                        font.weight: Font.DemiBold; font.letterSpacing: 0.8
                    }
                }
            }
        }
    }
}
