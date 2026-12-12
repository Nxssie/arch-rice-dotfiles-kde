import QtQuick
import QtQuick.Layouts
import Quickshell

// Docker containers, nested under their compose project. The flat list could
// not answer the one question that matters before pruning: how long has this
// project been down? A project header states it, so a month-old pile reads as
// such without opening anything. Stopped projects also get a down action, but
// it takes a second click and volumes are a separate, explicit choice.
Popover {
    id: containers
    required property var shellState

    open: shell.containersOpen
    cardWidth: 440
    cardHeight: Math.ceil(Math.min(column.implicitHeight, 600) + 36)

    // Which project is waiting on the confirmation footer. Empty = none.
    property string pendingKey: ""
    // Per-project expansion. Missing entries fall back to "running projects
    // are open, stopped ones are folded", which is the useful default: the
    // running stack shows its services, the dead ones show only their age.
    property var expanded: ({})

    readonly property var rows: shellState.dockerContainers
    readonly property var groups: shellState.dockerGroups
    readonly property int staleCount: groups.filter(group => group.stale).length
    readonly property var pendingGroup: groups.find(group => group.key === pendingKey) || null

    onOpened: {
        shellState.dockerError = "";
        shellState.refreshDocker();
    }
    onEffectiveOpenChanged: if (!effectiveOpen) pendingKey = ""

    function isExpanded(group) {
        const known = expanded[group.key];
        return known === undefined ? group.running > 0 : known;
    }
    function toggleGroup(key) {
        const group = groups.find(candidate => candidate.key === key);
        const open = group ? isExpanded(group) : false;
        expanded = Object.assign({}, expanded, { [key]: !open });
    }
    function stoppedIds(group) {
        return group.containers.filter(container => container.state !== "running"
            && container.state !== "paused" && container.state !== "restarting")
            .map(container => container.id);
    }
    function confirmDown(volumes) {
        if (!pendingGroup) return;
        if (pendingGroup.compose) {
            shellState.dockerProjectDown(
                pendingGroup.name, pendingGroup.dir, pendingGroup.configFiles, volumes);
        } else {
            shellState.dockerRemoveContainers(stoppedIds(pendingGroup));
        }
        pendingKey = "";
    }

    function tone(state) {
        return state === "running" ? Theme.ok
            : state === "restarting" || state === "paused" || state === "created" ? Theme.warn
            : state === "dead" ? Theme.critical : Theme.textFaint;
    }

    // Compact on purpose: "4mo", not "4 months". The header already competes
    // with the project name and the container count for one 440px line.
    function since(ms) {
        const day = 24 * 60 * 60 * 1000;
        const days = Math.floor(ms / day);
        if (days >= 365) return Math.floor(days / 365) + "y";
        if (days >= 30) return Math.floor(days / 30) + "mo";
        if (days >= 1) return days + "d";
        const hours = Math.floor(ms / (60 * 60 * 1000));
        if (hours >= 1) return hours + "h";
        return Math.max(1, Math.floor(ms / 60000)) + "m";
    }
    function groupColor(group) {
        if (group.running > 0) return Theme.ok;
        if (group.stale) return Theme.critical;
        return group.idleMs >= 7 * 24 * 60 * 60 * 1000 ? Theme.warn : Theme.textFaint;
    }
    function groupMeta(group) {
        const noun = group.total === 1 ? "container" : "containers";
        if (group.running > 0) return group.running + " running · " + group.total + " " + noun;
        return group.total + " " + noun + " · idle " + since(group.idleMs);
    }
    function removeTitle(group) {
        if (!group) return "";
        if (group.compose) return "Remove " + group.name + "?";
        return group.stopped === 1 ? "Remove leftover container?"
                                   : "Remove " + group.stopped + " leftover containers?";
    }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 10

        // ---- Header: count ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Text {
                text: "\uf308"   // docker
                color: containers.shellState.dockerRunning > 0 ? Theme.accent : Theme.textDim
                font.family: Theme.fontIcon; font.pixelSize: 26
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: "Containers"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontHeading; font.weight: Font.Bold
                }
                Text {
                    text: containers.shellState.dockerRunning + " running · " + containers.rows.length + " total"
                        + (containers.staleCount > 0 ? " · " + containers.staleCount + " stale" : "")
                    color: containers.staleCount > 0 ? Theme.critical : Theme.textDim
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                }
            }
        }

        Text {
            visible: containers.shellState.dockerError !== ""
            Layout.fillWidth: true
            text: containers.shellState.dockerError
            color: Theme.critical
            wrapMode: Text.Wrap
            font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
        }

        Text {
            visible: containers.rows.length === 0
            text: "No containers"
            color: Theme.textDim
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
        }

        // ---- Projects, containers nested underneath ----
        Flickable {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(list.implicitHeight, 470)
            contentHeight: list.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            visible: containers.rows.length > 0

            Column {
                id: list
                width: parent.width
                spacing: 6

                Repeater {
                    model: containers.groups

                    Column {
                        id: groupBlock
                        required property var modelData
                        width: list.width
                        spacing: 4

                        // Project header. The click target is underneath the
                        // row so the trash button on top still gets its own
                        // clicks; everything else toggles the group.
                        Platter {
                            id: groupCard
                            width: groupBlock.width
                            height: 42

                            StateLayer {
                                onClicked: containers.toggleGroup(groupBlock.modelData.key)
                            }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 12; rightMargin: 6 }
                                spacing: 8

                                Text {
                                    text: Icons.chevron
                                    color: Theme.textDim
                                    rotation: containers.isExpanded(groupBlock.modelData) ? 90 : 0
                                    font.family: Theme.fontIcon; font.pixelSize: 10
                                    Behavior on rotation {
                                        NumberAnimation {
                                            duration: Theme.durationEffectsFast
                                            easing.type: Easing.Bezier
                                            easing.bezierCurve: Theme.curveEffects
                                        }
                                    }
                                }
                                Rectangle {
                                    width: 8; height: 8; radius: 4
                                    color: containers.groupColor(groupBlock.modelData)
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: groupBlock.modelData.name
                                        color: Theme.text
                                        font.family: Theme.fontMono
                                        font.pixelSize: Theme.fontLabel
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: containers.groupMeta(groupBlock.modelData)
                                        color: groupBlock.modelData.stale ? Theme.critical : Theme.textFaint
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                                    }
                                }
                                // Down, only for a stopped compose project:
                                // running containers are stopped one by one,
                                // so a misclick cannot take a live stack down.
                                Rectangle {
                                    visible: groupBlock.modelData.stoppable
                                    width: 28; height: 28; radius: Theme.radiusSmall
                                    color: "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: Icons.trash
                                        color: containers.pendingKey === groupBlock.modelData.key
                                            ? Theme.critical : Theme.textDim
                                        font.family: Theme.fontIcon; font.pixelSize: 12
                                    }
                                    StateLayer {
                                        onClicked: containers.pendingKey = groupBlock.modelData.key
                                    }
                                }
                            }
                        }

                        // Services. The project header already names the
                        // project, so rows show the service instead of the
                        // generated container name.
                        Repeater {
                            model: containers.isExpanded(groupBlock.modelData)
                                ? groupBlock.modelData.containers : []

                            Platter {
                                id: row
                                required property var modelData
                                readonly property bool running: modelData.state === "running"
                                width: groupBlock.width - 12
                                x: 12
                                height: 46

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 14; rightMargin: 8 }
                                    spacing: 10
                                    Rectangle {
                                        width: 8; height: 8; radius: 4
                                        color: containers.tone(row.modelData.state)
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: row.modelData.service || row.modelData.name
                                            color: row.running ? Theme.text : Theme.textDim
                                            font.family: Theme.fontMono
                                            font.pixelSize: Theme.fontLabel
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: row.modelData.status
                                            color: Theme.textFaint
                                            font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                                        }
                                    }
                                    // Restart (running only), then start/stop.
                                    Rectangle {
                                        visible: row.running
                                        width: 30; height: 30; radius: Theme.radiusSmall
                                        color: "transparent"
                                        Text {
                                            anchors.centerIn: parent
                                            text: Icons.restart
                                            color: Theme.textDim
                                            font.family: Theme.fontIcon; font.pixelSize: 12
                                        }
                                        StateLayer { onClicked: containers.shellState.dockerAction("restart", row.modelData.id) }
                                    }
                                    Rectangle {
                                        width: 30; height: 30; radius: Theme.radiusSmall
                                        color: "transparent"
                                        Text {
                                            anchors.centerIn: parent
                                            text: row.running ? "\uf04d" : Icons.play   // stop / play
                                            color: row.running ? Theme.critical : Theme.ok
                                            font.family: Theme.fontIcon; font.pixelSize: 12
                                        }
                                        StateLayer {
                                            onClicked: containers.shellState.dockerAction(
                                                row.running ? "stop" : "start", row.modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- Prune confirmation ----
        Platter {
            id: confirmCard
            visible: containers.pendingGroup !== null
            Layout.fillWidth: true
            implicitHeight: confirmColumn.implicitHeight + 22

            ColumnLayout {
                id: confirmColumn
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: containers.removeTitle(containers.pendingGroup)
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: containers.pendingGroup
                                ? containers.groupMeta(containers.pendingGroup) : ""
                            color: Theme.textFaint
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                        }
                    }

                    Rectangle {
                        implicitWidth: 48; implicitHeight: 26; radius: Theme.radiusSmall
                        color: Theme.accentSoft
                        Text {
                            anchors.centerIn: parent
                            text: containers.pendingGroup && containers.pendingGroup.compose
                                ? "down" : "remove"
                            color: Theme.accentText
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                            font.weight: Font.DemiBold
                        }
                        StateLayer { onClicked: containers.confirmDown(false) }
                    }
                    Rectangle {
                        visible: containers.pendingGroup !== null && containers.pendingGroup.compose
                        implicitWidth: 68; implicitHeight: 26; radius: Theme.radiusSmall
                        color: Theme.alpha(Theme.critical, 0.18)
                        Text {
                            anchors.centerIn: parent
                            text: "down +vols"
                            color: Theme.critical
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                            font.weight: Font.DemiBold
                        }
                        StateLayer { onClicked: containers.confirmDown(true) }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 26; radius: Theme.radiusSmall
                        color: "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: Icons.close
                            color: Theme.textDim
                            font.family: Theme.fontIcon; font.pixelSize: 10
                        }
                        StateLayer { onClicked: containers.pendingKey = "" }
                    }
                }
            }
        }
    }
}
