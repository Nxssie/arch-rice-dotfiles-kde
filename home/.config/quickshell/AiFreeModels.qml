import QtQuick
import QtQuick.Layouts

// OpenCode's promotional free models as a grid of small cards, Go first (no
// quota spent), then Zen (no balance spent). The stripe and pills say what
// matters: amber for models that may train on your prompts, accent for new
// ones; a Zen freebie whose regular version is on Go says so, since picking
// it there would spend the quota for nothing.
Rectangle {
    id: free
    readonly property var go: (Hyperion.aiFreeModels && Hyperion.aiFreeModels.go) || []
    readonly property var zen: (Hyperion.aiFreeModels && Hyperion.aiFreeModels.zen) || []
    readonly property var models: go.map(m => Object.assign({ plan: "Go" }, m))
        .concat(zen.map(m => Object.assign({ plan: "Zen" }, m)))
    readonly property int trainCount: models.filter(m => m.trains).length
    readonly property int newCount: models.filter(m => m.isNew).length
    readonly property color brand: Brand.colorOf("OpenCode Go")
    // Plans whose free quota OpenCode is refusing: [{ plan, since, resetsAt }].
    readonly property var limits: {
        const l = (Hyperion.aiFreeModels && Hyperion.aiFreeModels.limits) || {};
        return [["Go", l.go], ["Zen", l.zen]].filter(e => e[1])
            .map(e => Object.assign({ plan: e[0] }, e[1]));
    }
    // Status page trouble for one model: { level, reason } or null.
    function troubleOf(entry) {
        const m = (Hyperion.aiStatus && Hyperion.aiStatus.models) || {};
        return (m[entry.plan.toLowerCase()] || {})[entry.id] || null;
    }
    function limited(plan) { return limits.some(l => l.plan === plan); }
    visible: models.length > 0
    implicitHeight: visible ? column.implicitHeight + 32 : 0
    radius: Theme.radiusPlatter
    color: Theme.platter

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Text {
                textFormat: Text.StyledText
                text: "Free models <font color='" + Theme.textDim + "'>· OpenCode</font>"
                color: Theme.text
                font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
            }
            Item { Layout.fillWidth: true }
            Row {
                spacing: 5
                visible: free.trainCount > 0
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 5; height: 5; radius: 2.5; color: Theme.warn }
                Text {
                    text: free.trainCount + " may use your data"
                    color: Theme.textDim
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                }
            }
            Row {
                spacing: 5
                visible: free.newCount > 0
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 5; height: 5; radius: 2.5; color: Theme.accent }
                Text {
                    text: free.newCount + " new"
                    color: Theme.textDim
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                }
            }
        }
        // No API reports the free allowance: this comes from the 429 OpenCode
        // stored when it refused a free model, and lifts at its Retry-After.
        Repeater {
            model: free.limits
            Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: limitText.implicitHeight + 14
                radius: 8
                color: Theme.alpha(Theme.warn, 0.12)
                border.width: 1
                border.color: Theme.alpha(Theme.warn, 0.35)
                Text {
                    id: limitText
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                    readonly property string hhmm: modelData.resetsAt
                        ? Qt.formatTime(new Date(modelData.resetsAt), "HH:mm") : ""
                    text: modelData.plan + " free limit reached"
                        + (hhmm ? " · back at " + hhmm
                                : " at " + Qt.formatTime(new Date(modelData.since), "HH:mm"))
                    color: Theme.text
                    elide: Text.ElideRight
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                }
            }
        }
        GridLayout {
            Layout.fillWidth: true
            // As many columns as fit, then evened out so no row ends with
            // a lone card (11 models in 5 columns -> 4).
            readonly property int fit: Math.max(1, Math.floor((free.width - 32 + 8) / 220))
            columns: Math.ceil(free.models.length / Math.ceil(free.models.length / fit))
            columnSpacing: 8
            rowSpacing: 8
            Repeater {
                model: free.models
                AiFreeModelCard {
                    required property var modelData
                    entry: modelData
                    brand: free.brand
                    trouble: free.troubleOf(modelData)
                    opacity: free.limited(modelData.plan) ? 0.45 : 1
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                }
            }
        }
    }
}
