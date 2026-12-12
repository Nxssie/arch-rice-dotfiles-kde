import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Cheat sheet for every bound global shortcut (KWin, Plasma, apps, the rice's
// own .desktop launchers). Same centred-card language as the session menu,
// plus search: type part of a name, a group or a key ("meta+shift") to narrow.
// Enter (or a click) triggers the highlighted shortcut through kglobalaccel,
// so it doubles as a "run that thing I can't remember the keys for".
// Data comes from ~/.local/bin/rice-shortcuts, re-read on every open, so a
// shortcut changed in System Settings shows up without a reload.
Item {
    id: sheet

    property var shell
    property var shellState: null
    property var host: null
    property int border: 12
    property Item anchorItem: null

    readonly property bool open: shell.shortcutsOpen
    property bool presenting: true
    readonly property bool effectiveOpen: open && presenting
    readonly property int panelWidth: 640
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/rice-shortcuts"

    property var shortcuts: []
    property bool loading: false
    property int selected: -1
    property int hovered: -1
    property bool keyboardMode: true
    readonly property int highlighted: hovered >= 0 ? hovered : keyboardMode ? selected : -1

    // Every token must appear somewhere in label, group or keys.
    readonly property var matches: {
        const tokens = query.text.toLowerCase().split(/\s+/).filter(t => t.length > 0);
        if (tokens.length === 0) return shortcuts;
        return shortcuts.filter(entry => {
            const hay = (entry.label + " " + entry.group + " " + entry.keys.join(" ")).toLowerCase();
            return tokens.every(token => hay.includes(token));
        });
    }

    // Flattened with group headers; headers are never selectable.
    readonly property var rows: {
        const out = [];
        let group = null;
        for (const entry of matches) {
            if (entry.group !== group) {
                group = entry.group;
                out.push({ "header": true, "group": group });
            }
            out.push(Object.assign({ "header": false }, entry));
        }
        return out;
    }

    function firstItem() {
        for (let i = 0; i < rows.length; i++) if (!rows[i].header) return i;
        return -1;
    }

    function step(direction) {
        keyboardMode = true;
        hovered = -1;
        let i = selected < 0 ? (direction > 0 ? -1 : rows.length) : selected;
        for (i += direction; i >= 0 && i < rows.length; i += direction) {
            if (!rows[i].header) { selected = i; list.positionViewAtIndex(i, ListView.Contain); return; }
        }
    }

    // Close first so the shortcut acts on the desktop, not on this overlay.
    function run(index) {
        const entry = rows[index];
        if (!entry || entry.header) return;
        pending = [entry.component, entry.action];
        shell.closePanels();
        runLater.restart();
    }
    property var pending: null
    Timer {
        id: runLater
        interval: 160
        onTriggered: if (sheet.pending) {
            Quickshell.execDetached([sheet.helper, "run", sheet.pending[0], sheet.pending[1]]);
            sheet.pending = null;
        }
    }

    // "Meta+Shift+R" -> ["Meta", "Shift", "R"]; a literal plus key survives.
    function caps(sequence) {
        if (sequence.endsWith("++")) return sequence.slice(0, -2).split("+").concat(["+"]);
        return sequence.split("+");
    }

    Process {
        id: loader
        command: [sheet.helper, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { sheet.shortcuts = JSON.parse(text); } catch (e) { sheet.shortcuts = []; }
                sheet.loading = false;
                sheet.selected = sheet.firstItem();
            }
        }
    }

    anchors.fill: parent
    visible: opacity > 0.001
    opacity: sheet.effectiveOpen ? 1 : 0
    Behavior on opacity {
        NumberAnimation {
            duration: Theme.durationEffects
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEffects
        }
    }

    onEffectiveOpenChanged: {
        if (!effectiveOpen) return;
        query.text = "";
        hovered = -1;
        keyboardMode = true;
        selected = firstItem();
        list.positionViewAtBeginning();
        loading = true;
        loader.running = true;
        Qt.callLater(query.forceActiveFocus);
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.base, 0.72)
    }

    MouseArea {
        anchors.fill: parent
        enabled: sheet.effectiveOpen
        onClicked: sheet.shell.closePanels()
    }

    Surface {
        id: panel
        anchors.centerIn: parent
        width: Math.min(sheet.panelWidth, parent.width - 48)
        height: Math.min(680, parent.height * 0.78)
        shown: sheet.effectiveOpen
        originY: height / 2
        elevation: 18
        surfaceColor: Theme.alpha(Theme.bar, 0.97)

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: Icons.keyboard
                    font.family: Theme.fontIcon; font.pixelSize: 12
                    color: Theme.accent
                }
                Text {
                    text: "SHORTCUTS"
                    color: Theme.accentText
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: sheet.loading && sheet.shortcuts.length === 0 ? "loading"
                        : sheet.matches.length + (sheet.matches.length === 1 ? " shortcut" : " shortcuts")
                    color: Theme.alpha(Theme.text, 0.85)
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 48
                radius: Theme.radiusSmall
                color: Theme.alpha(Theme.base, 0.72)
                border.width: 1
                border.color: query.activeFocus ? Theme.accent : Theme.alpha(Theme.border, 0.8)
                Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                Text {
                    id: searchGlyph
                    anchors { left: parent.left; leftMargin: 15; verticalCenter: parent.verticalCenter }
                    text: Icons.search
                    font.family: Theme.fontIcon; font.pixelSize: 15
                    color: Theme.textFaint
                }

                TextInput {
                    id: query
                    anchors {
                        left: searchGlyph.right; leftMargin: 12
                        right: parent.right; rightMargin: 15
                        verticalCenter: parent.verticalCenter
                    }
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle
                    clip: true
                    Keys.onEscapePressed: {
                        if (query.text.length > 0) query.text = "";
                        else sheet.shell.closePanels();
                    }
                    Keys.onDownPressed: sheet.step(1)
                    Keys.onUpPressed: sheet.step(-1)
                    Keys.onReturnPressed: if (sheet.highlighted >= 0) sheet.run(sheet.highlighted)
                    Keys.onEnterPressed: if (sheet.highlighted >= 0) sheet.run(sheet.highlighted)
                    onTextChanged: {
                        sheet.hovered = -1;
                        sheet.keyboardMode = true;
                        sheet.selected = sheet.firstItem();
                        list.positionViewAtBeginning();
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !query.text
                        text: "Search by name, group or keys"
                        color: Theme.textFaint
                        font: query.font
                    }
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: ScriptModel { values: sheet.rows }

                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool current: !modelData.header && sheet.highlighted === index
                    width: ListView.view.width
                    height: modelData.header ? 34 : 40

                    Text {
                        visible: row.modelData.header
                        anchors { left: parent.left; leftMargin: 4; bottom: parent.bottom; bottomMargin: 6 }
                        text: row.modelData.header ? row.modelData.group.toUpperCase() : ""
                        color: Theme.textFaint
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.2
                    }

                    Rectangle {
                        visible: !row.modelData.header
                        anchors.fill: parent
                        radius: Theme.radiusSmall
                        color: row.current ? Theme.alpha(Theme.surfaceHover, 0.95) : "transparent"
                        border.width: 1
                        border.color: row.current ? Theme.alpha(Theme.accent, 0.35) : "transparent"
                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                        Rectangle {
                            visible: row.current
                            anchors { left: parent.left; leftMargin: 1; verticalCenter: parent.verticalCenter }
                            width: 2; height: 20; radius: 1
                            color: Theme.accent
                        }

                        Text {
                            anchors {
                                left: parent.left; leftMargin: 12
                                right: keyRow.left; rightMargin: 12
                                verticalCenter: parent.verticalCenter
                            }
                            text: row.modelData.label || ""
                            elide: Text.ElideRight
                            color: row.current ? Theme.text : Theme.textSoft
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                        }

                        // One cluster per alternative sequence, "or" between them.
                        Row {
                            id: keyRow
                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            Repeater {
                                model: row.modelData.header ? [] : row.modelData.keys
                                Row {
                                    id: sequence
                                    required property string modelData
                                    required property int index
                                    spacing: 4
                                    Text {
                                        visible: sequence.index > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "or"
                                        color: Theme.textFaint
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                                    }
                                    Repeater {
                                        model: sheet.caps(sequence.modelData)
                                        Rectangle {
                                            required property string modelData
                                            width: Math.max(24, capText.implicitWidth + 14)
                                            height: 24
                                            radius: Theme.radiusTiny
                                            color: Theme.alpha(Theme.base, 0.7)
                                            border.width: 1
                                            border.color: Theme.alpha(Theme.borderStrong, 0.7)
                                            Text {
                                                id: capText
                                                anchors.centerIn: parent
                                                text: parent.modelData
                                                color: Theme.text
                                                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: { sheet.hovered = row.index; sheet.keyboardMode = false; }
                            onExited: if (sheet.hovered === row.index) sheet.hovered = -1
                            onClicked: sheet.run(row.index)
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: !sheet.loading && sheet.rows.length === 0
                    text: "No shortcut matches"
                    color: Theme.textFaint
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "↑↓ move   ↵ run   esc clear / close"
                color: Theme.alpha(Theme.textFaint, 0.8)
                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.letterSpacing: 0.8
            }
        }
    }
}
