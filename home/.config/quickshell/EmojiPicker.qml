pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import "Emoji.js" as Emoji

Item {
    id: picker
    required property var shell
    readonly property var store: shell.emojiStore
    readonly property var groups: [
        [ -1, "Frecuentes", Icons.clock ], [ 0, "Caras y emociones", Icons.smile ],
        [ 1, "Personas y gestos", Icons.hand ], [ 3, "Animales y naturaleza", Icons.paw ],
        [ 4, "Comida y bebida", Icons.cutlery ], [ 5, "Viajes y lugares", Icons.plane ],
        [ 6, "Actividades", Icons.football ], [ 7, "Objetos", Icons.bulb ],
        [ 8, "Símbolos", Icons.heart ], [ 9, "Banderas", Icons.flag ]
    ]
    readonly property int columns: 8
    readonly property int cell: 38
    readonly property int rows: 4
    property int category: 0
    property int hoverGroup: -1
    property int hovered: -1
    property bool tones: false
    property int toneIndex: store.skin
    readonly property bool searching: query.text.trim().length > 0
    readonly property var results: {
        const all = store.catalogue;
        if (searching) return Emoji.search(all, query.text, store.history, Date.now());
        if (category === 0) return Emoji.frequent(all, store.history, Date.now());
        return all.filter(entry => entry.group === groups[category][0]);
    }
    readonly property int selected: hovered >= 0 ? hovered : grid.currentIndex
    readonly property string heading: {
        if (tones || skinButton.containsMouse) return "Tono de piel";
        if (hoverGroup >= 0) return groups[hoverGroup][1];
        if (searching) return "Resultados";
        if (category === 0 && !Object.keys(store.history).length) return "Sugeridos";
        return groups[category][1];
    }

    function choose(index, copyOnly) {
        const entry = results[index];
        if (!entry || !shell.emojiOpen) return;
        store.choose(entry, shell.emojiTarget, copyOnly);
        shell.closePanels();
    }

    function selectGroup(index) {
        tones = false;
        category = (index + groups.length) % groups.length;
        query.clear();
        query.forceActiveFocus();
        resetGrid();
    }

    function selectTone(index) {
        store.skin = index;
        store.save();
        tones = false;
        query.forceActiveFocus();
    }

    function resetGrid() {
        hovered = -1;
        grid.currentIndex = results.length ? 0 : -1;
        grid.positionViewAtBeginning();
    }

    function moveTo(index) {
        hovered = -1;
        if (results.length === 0) return;
        grid.currentIndex = Math.max(0, Math.min(results.length - 1, index));
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
    }

    function handleKey(event) {
        const key = event.key;
        const ctrl = event.modifiers & Qt.ControlModifier;
        const shift = event.modifiers & Qt.ShiftModifier;
        const enter = key === Qt.Key_Return || key === Qt.Key_Enter;
        if (key === Qt.Key_Escape) {
            if (tones) tones = false;
            else shell.closePanels();
        } else if (ctrl && key === Qt.Key_T) {
            toneIndex = store.skin;
            tones = !tones;
        } else if (tones && (key === Qt.Key_Left || key === Qt.Key_Right)) {
            toneIndex = (toneIndex + (key === Qt.Key_Left ? 5 : 1)) % 6;
        } else if (tones && enter) {
            selectTone(toneIndex);
        } else if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
            selectGroup(category + ((shift || key === Qt.Key_Backtab) ? -1 : 1));
        } else if (enter) {
            if (!event.isAutoRepeat) choose(selected, !!ctrl);
        } else if (!ctrl && !shift && key === Qt.Key_Left) {
            moveTo(selected - 1);
        } else if (!ctrl && !shift && key === Qt.Key_Right) {
            moveTo(selected + 1);
        } else if (key === Qt.Key_Down || key === Qt.Key_Up) {
            moveTo(selected + (key === Qt.Key_Up ? -columns : columns));
        } else if (key === Qt.Key_PageUp || key === Qt.Key_PageDown) {
            moveTo(selected + (key === Qt.Key_PageUp ? -1 : 1) * columns * rows);
        } else {
            return;
        }
        event.accepted = true;
    }

    onResultsChanged: Qt.callLater(resetGrid)
    Component.onCompleted: {
        query.forceActiveFocus();
        card.shown = true;
    }

    // Only the card is painted. The transparent area catches dismissal.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: picker.shell.closePanels()
    }

    Surface {
        id: card
        readonly property point pos: picker.shell.emojiOrigin
        readonly property bool atPointer: pos.x >= 0 && pos.y >= 0
            && pos.x < picker.width && pos.y < picker.height
        // Flip up or left at the screen edges, keeping the bar clear.
        readonly property bool above: pos.y + height + 32 > picker.height
        readonly property bool leftOfPointer: pos.x + width + 32 > picker.width
        width: picker.columns * picker.cell + 24
        height: grid.y + grid.height + 10
        x: atPointer ? Math.max(16, leftOfPointer ? pos.x - width - 10 : pos.x + 10)
                     : Math.round((picker.width - width) / 2)
        y: atPointer ? Math.max(60, above ? pos.y - height - 12 : pos.y + 16)
                     : Math.round((picker.height - height) / 2)
        originX: atPointer ? (leftOfPointer ? width : 0) : width / 2
        originY: atPointer ? (above ? height : 0) : height / 2
        shown: false
        elevation: 10
        borderColor: Theme.borderStrong

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: picker.tones = false
        }

        Rectangle {
            id: searchBar
            x: 12; y: 12; width: parent.width - 66; height: 34
            radius: Theme.radiusSmall
            color: Theme.base
            border.width: 1
            border.color: picker.searching ? Theme.accent : Theme.border

            Text {
                x: 11; anchors.verticalCenter: parent.verticalCenter
                text: Icons.search
                color: Theme.textDim
                font.family: Theme.fontIcon; font.pixelSize: 13
            }

            TextInput {
                id: query
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                anchors.leftMargin: 33; anchors.rightMargin: 30
                font.family: Theme.fontSans; font.pixelSize: 14
                color: Theme.text
                selectionColor: Theme.accent
                selectedTextColor: Theme.onAccent
                clip: true
                focus: true
                selectByMouse: true
                maximumLength: 80
                Accessible.name: "Buscar emoji"
                Keys.onPressed: event => picker.handleKey(event)
                onTextEdited: picker.tones = false
                Text {
                    anchors.fill: parent
                    visible: !query.text && !query.preeditText
                    text: "Buscar emoji"
                    color: Theme.textDim
                    font: query.font
                }
            }

            MouseArea {
                anchors.right: parent.right
                width: 30; height: parent.height
                visible: query.text.length > 0
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: query.clear()
                Text {
                    anchors.centerIn: parent
                    text: Icons.close
                    color: parent.containsMouse ? Theme.text : Theme.textDim
                    font.family: Theme.fontIcon; font.pixelSize: 12
                }
            }
        }

        MouseArea {
            id: skinButton
            anchors { right: parent.right; rightMargin: 12; top: searchBar.top }
            width: 36; height: searchBar.height
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            Accessible.role: Accessible.Button
            Accessible.name: "Tono de piel"
            onClicked: {
                picker.toneIndex = picker.store.skin;
                picker.tones = !picker.tones;
            }
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusSmall
                color: picker.tones ? Theme.accentSoft : skinButton.containsMouse ? Theme.surfaceHover : Theme.platter
                Text {
                    anchors.centerIn: parent
                    text: Emoji.display({glyph: "👋", pattern: "👋@"}, picker.store.skin)
                    font.family: "Noto Color Emoji"; font.pixelSize: 18
                }
            }
        }

        Row {
            id: tabs
            x: 12; y: 52; width: parent.width - 24; height: 30
            Repeater {
                model: picker.tones ? 6 : picker.groups.length
                delegate: MouseArea {
                    id: tab
                    required property int index
                    readonly property bool current: picker.tones ? picker.toneIndex === index
                        : !picker.searching && picker.category === index
                    width: tabs.width / (picker.tones ? 6 : picker.groups.length)
                    height: tabs.height
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    Accessible.role: Accessible.Button
                    Accessible.name: picker.tones ? "Tono " + index : picker.groups[index][1]
                    onEntered: if (!picker.tones) picker.hoverGroup = index
                    onExited: if (picker.hoverGroup === index) picker.hoverGroup = -1
                    onClicked: picker.tones ? picker.selectTone(index) : picker.selectGroup(index)
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 1
                        radius: Theme.radiusSmall
                        color: tab.current ? Theme.accentSoft : tab.containsMouse ? Theme.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: picker.tones ? Emoji.display({glyph: "👋", pattern: "👋@"}, tab.index)
                                               : picker.groups[tab.index][2]
                            font.family: picker.tones ? "Noto Color Emoji" : Theme.fontIcon
                            font.pixelSize: picker.tones ? 19 : 15
                            color: tab.current ? Theme.accentText : tab.containsMouse ? Theme.text : Theme.textDim
                        }
                    }
                }
            }
        }

        Text {
            id: sectionTitle
            x: 16; y: 87; height: 20
            verticalAlignment: Text.AlignVCenter
            text: picker.heading
            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.Bold
            color: Theme.text
        }
        Text {
            anchors { left: sectionTitle.right; leftMargin: 8; right: parent.right; rightMargin: 16; verticalCenter: sectionTitle.verticalCenter }
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: picker.tones ? "" : picker.hovered >= 0 || grid.currentIndex > 0 || picker.searching
                ? (picker.results[picker.selected]?.label ?? "") : LocalTools.has("emoji-insert") ? "Clic derecho para copiar" : "Enter para copiar"
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
            color: Theme.textDim
        }

        GridView {
            id: grid
            x: 12; y: 111
            width: picker.columns * picker.cell
            height: picker.rows * picker.cell
            cellWidth: picker.cell; cellHeight: picker.cell
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            model: picker.results
            ScrollBar.vertical: ScrollBar {
                parent: grid.parent
                visible: grid.contentHeight > grid.height
                x: grid.x + grid.width + 2; y: grid.y
                width: 5; height: grid.height
                padding: 1
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle { radius: 2; color: Theme.borderStrong }
            }
            delegate: MouseArea {
                id: tile
                required property int index
                required property var modelData
                readonly property bool selected: picker.selected === index
                width: picker.cell; height: picker.cell
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                Accessible.role: Accessible.Button
                Accessible.name: modelData.label
                onPositionChanged: picker.hovered = index
                onEntered: picker.hovered = index
                onExited: if (picker.hovered === index) picker.hovered = -1
                onClicked: mouse => picker.choose(index, mouse.button === Qt.RightButton)
                Rectangle {
                    anchors.fill: parent; anchors.margins: 1
                    radius: Theme.radiusSmall
                    color: tile.selected ? Theme.accentSoft : "transparent"
                    border.width: tile.selected ? 1 : 0
                    border.color: Theme.alpha(Theme.accent, 0.6)
                }
                Text {
                    anchors.centerIn: parent
                    text: Emoji.display(tile.modelData, picker.store.skin)
                    textFormat: Text.PlainText
                    font.family: "Noto Color Emoji"; font.pixelSize: 25
                    scale: tile.pressed ? 0.9 : tile.containsMouse ? 1.09 : 1
                    Behavior on scale { NumberAnimation { duration: 85 } }
                }
            }
        }

        Text {
            anchors.centerIn: grid
            visible: !grid.count
            text: picker.store.failed ? "No se pudo cargar el catálogo" :
                  !picker.store.catalogue.length ? "Cargando…" : "Sin resultados"
            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
            color: Theme.textDim
        }
    }
}
