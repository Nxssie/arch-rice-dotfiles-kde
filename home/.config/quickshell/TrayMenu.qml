import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

// A tray item's context menu, drawn by the shell as one more panel.
//
// Qt's native menu (QsMenuHandle.display) was used on KDE, but Quickshell
// creates that QMenu without WA_TranslucentBackground, so Breeze's rounded
// corners came out black (the bug KDE fixed for its own tray in 6.6.4), and
// it paints from the process's Qt palette rather than the theme. A Popover
// lives on the drawer surface, so there is no xdg_popup grab to fight KWin
// over, and it re-themes with every other panel. Submenus open in place
// with a back row, which keeps the panel a single card.
Popover {
    id: root

    open: shell.trayMenuOpen
    anchorItem: shell.trayMenuAnchor
    cardWidth: 280
    cardHeight: Math.min(list.implicitHeight + 16, 560)

    property var history: []
    property int selectedIndex: -1
    readonly property var entries: opener.children ? opener.children.values : []

    QsMenuOpener { id: opener }

    onEffectiveOpenChanged: {
        history = [];
        selectedIndex = -1;
        opener.menu = effectiveOpen ? shell.trayMenuHandle : null;
    }
    onOpened: Qt.callLater(() => list.forceActiveFocus())

    function enter(entry) {
        if (!entry || entry.isSeparator || !entry.enabled) return;
        if (entry.hasChildren) {
            history = history.concat([opener.menu]);
            opener.menu = entry;
            selectedIndex = -1;
        } else {
            entry.triggered();
            shell.closePanels();
        }
    }
    function back() {
        if (!history.length) return;
        opener.menu = history[history.length - 1];
        history = history.slice(0, -1);
        selectedIndex = -1;
    }
    function moveSelection(direction) {
        const count = entries.length;
        const start = selectedIndex < 0 ? (direction > 0 ? -1 : count) : selectedIndex;
        for (let step = 1; step <= count; step++) {
            const index = (start + direction * step + count) % count;
            if (!entries[index].isSeparator && entries[index].enabled) {
                selectedIndex = index;
                const row = rows.itemAt(index);
                if (row) {
                    if (row.y < scroll.contentY) scroll.contentY = row.y;
                    else if (row.y + row.height > scroll.contentY + scroll.height)
                        scroll.contentY = row.y + row.height - scroll.height;
                }
                return;
            }
        }
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        anchors.margins: 8
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: list
            width: parent.width
            spacing: 2
            focus: true
            Keys.onEscapePressed: root.history.length ? root.back() : root.shell.closePanels()
            Keys.onDownPressed: root.moveSelection(1)
            Keys.onUpPressed: root.moveSelection(-1)
            Keys.onRightPressed: {
                const entry = root.entries[root.selectedIndex];
                if (entry && entry.hasChildren) root.enter(entry);
            }
            Keys.onLeftPressed: root.back()
            Keys.onReturnPressed: root.enter(root.entries[root.selectedIndex])
            Keys.onEnterPressed: root.enter(root.entries[root.selectedIndex])

            // Back row, only inside a submenu.
            Rectangle {
                visible: root.history.length > 0
                width: parent.width
                height: 32
                radius: Theme.radiusSmall
                color: backArea.containsMouse ? Theme.surfaceHover : "transparent"
                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: Text.AlignVCenter
                    text: root.history.length && opener.menu ? "‹  " + opener.menu.text.replace(/&(.)/g, "$1") : ""
                    elide: Text.ElideRight
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fontLabel
                    font.weight: Font.Medium
                    color: Theme.textDim
                }
                MouseArea {
                    id: backArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.back()
                }
            }
            Rectangle {
                visible: root.history.length > 0
                x: 8
                width: parent.width - 16
                height: 1
                color: Theme.border
            }

            Repeater {
                id: rows
                model: opener.children
                Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool highlighted: root.selectedIndex === index && modelData.enabled
                    width: list.width
                    height: modelData.isSeparator ? 9 : 34
                    radius: Theme.radiusSmall
                    color: highlighted ? Theme.accentSoft : "transparent"
                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffectsFast } }

                    Rectangle {
                        visible: row.modelData.isSeparator
                        anchors.centerIn: parent
                        width: parent.width - 16
                        height: 1
                        color: Theme.border
                    }
                    RowLayout {
                        visible: !row.modelData.isSeparator
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8
                        opacity: row.modelData.enabled ? 1 : 0.45

                        Item {
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            visible: row.modelData.buttonType !== QsMenuButtonType.None || row.modelData.icon !== ""
                            IconImage {
                                anchors.fill: parent
                                visible: row.modelData.buttonType === QsMenuButtonType.None
                                source: row.modelData.icon
                            }
                            // Radio and check marks in the accent, drawn by
                            // us so they follow the theme.
                            Rectangle {
                                anchors.centerIn: parent
                                visible: row.modelData.buttonType === QsMenuButtonType.RadioButton
                                width: 14; height: 14; radius: 7
                                color: "transparent"
                                border.width: 1.5
                                border.color: row.modelData.checkState === Qt.Checked ? Theme.accent : Theme.textFaint
                                Rectangle {
                                    anchors.centerIn: parent
                                    visible: row.modelData.checkState === Qt.Checked
                                    width: 6; height: 6; radius: 3
                                    color: Theme.accent
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: row.modelData.buttonType === QsMenuButtonType.CheckBox
                                text: row.modelData.checkState === Qt.Checked ? "✓"
                                    : row.modelData.checkState === Qt.PartiallyChecked ? "−" : ""
                                color: Theme.accent
                                font.pixelSize: 13
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: row.modelData.text.replace(/&(.)/g, "$1")
                            elide: Text.ElideRight
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontBody
                            color: row.highlighted ? Theme.accentText : Theme.text
                        }
                        Text {
                            visible: row.modelData.hasChildren
                            text: "›"
                            color: Theme.textDim
                            font.pixelSize: 18
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !row.modelData.isSeparator && row.modelData.enabled
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.selectedIndex = row.index
                        onClicked: root.enter(row.modelData)
                    }
                }
            }
        }
    }
}
