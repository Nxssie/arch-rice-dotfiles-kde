import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications

Popover {
    id: center
    required property var shellState

    open: shell.notificationsOpen
    cardWidth: 540
    // Full height down the right edge (it opens with a right-click on the gear, or
    // Super+N, and attaches to the right corner): the history gets the whole
    // column instead of a box that grows and then scrolls.
    // It runs past the frame's bottom edge so the shape fuses with it, like
    // it does with the right edge; the contents step in by the frame there.
    cardHeight: height - shapeY

    property bool menuOpen: false

    // Day labels need a clock that moves past midnight while the centre is
    // open; it only ticks while open.
    property double now: Date.now()
    Timer {
        interval: 60000
        running: center.open
        repeat: true
        triggeredOnStart: true
        onTriggered: center.now = Date.now()
    }

    // Newest first, each with its arrival time and day label. Notifications
    // that predate arrival stamping (at = 0) sink to the bottom as "EARLIER".
    readonly property var entries: {
        const list = center.shellState.trackedNotifications.values.slice().reverse();
        const rows = list.map(n => ({ notification: n, at: center.shellState.notificationArrival(n) }));
        rows.sort((x, y) => y.at - x.at);
        let previous = null;
        return rows.map((row, index) => {
            const day = center.dayLabel(row.at);
            const entry = { notification: row.notification, at: row.at, day: day,
                            firstOfDay: day !== previous, index: index };
            previous = day;
            return entry;
        });
    }
    function dayLabel(ms) {
        if (!ms) return "EARLIER";
        const today = new Date(center.now); today.setHours(0, 0, 0, 0);
        if (ms >= today.getTime()) return "TODAY";
        if (ms >= today.getTime() - 86400000) return "YESTERDAY";
        return Qt.formatDate(new Date(ms), "d MMM").toUpperCase();
    }

    // Browsers put the sending site on the body's first line
    // ("app.slack.com\n\n¿Qué pasa…"): lift it into the meta line.
    function splitOrigin(body) {
        const m = body.match(/^([a-z0-9-]+(\.[a-z0-9-]+)+)\s*\n+([\s\S]*)$/i);
        return m ? { origin: m[1], body: m[3].trim() } : { origin: "", body: body };
    }

    function iconFor(n) { return NotificationIcons.iconFor(n); }

    // Four durations, asked in one place: the menu under the header button,
    // (the bar's gear right-click opens the centre itself).
    readonly property var quietOptions: [
        { "label": "30 minutes", "minutes": 30 },
        { "label": "1 hour", "minutes": 60 },
        { "label": "2 hours", "minutes": 120 },
        { "label": "Until reboot", "minutes": 0 }
    ]

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        anchors.topMargin: 28
        anchors.bottomMargin: 18 + center.border
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                text: center.shellState.doNotDisturb ? Icons.bellOff : Icons.bell
                font.family: Theme.fontIcon; font.pixelSize: 12
                color: Theme.accent
            }
            Text {
                text: "NOTIFICATIONS"
                color: Theme.accentText
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Text {
                visible: center.shellState.notificationCount > 0
                text: center.shellState.notificationCount
                color: Theme.textFaint
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
            }
            Item { Layout.fillWidth: true }
            HeaderButton {
                label: center.shellState.doNotDisturb ? "Quiet on" : "Quiet"
                active: center.shellState.doNotDisturb
                onTriggered: center.menuOpen = !center.menuOpen
            }
            HeaderButton {
                visible: center.shellState.notificationCount > 0
                label: "Clear all"
                onTriggered: center.shellState.dismissAllNotifications()
            }
        }

        // What Quiet actually promises, stated plainly.
        Text {
            Layout.fillWidth: true
            visible: center.shellState.doNotDisturb
            text: "Quiet " + center.shellState.quietRemaining
                + " — nothing pops up except critical alerts, but everything still lands here."
            color: Theme.textFaint
            wrapMode: Text.Wrap
            font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
        }

        ListView {
            id: notificationList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            model: center.entries

            // A C3 tile: a platter
            // per notification under a day label. The app icon sits in the
            // gutter; the meta line opens with the arrival time, then the
            // sender and the site a browser notification came from.
            delegate: Column {
                id: item
                required property var modelData
                readonly property var notification: item.modelData.notification
                readonly property bool critical: item.notification.urgency === NotificationUrgency.Critical
                readonly property bool appMuted: center.shellState.notificationAppMuted(item.notification)
                readonly property var text: center.splitOrigin(item.notification.body || "")
                width: ListView.view.width
                spacing: 8
                topPadding: item.modelData.firstOfDay && item.modelData.index > 0 ? 8 : 0

                Text {
                    visible: item.modelData.firstOfDay
                    text: item.modelData.day
                    color: Theme.textFaint
                    leftPadding: 2
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
                }

                Platter {
                    id: tile
                    width: parent.width
                    height: tileContent.implicitHeight + 28
                    color: item.critical ? Theme.alpha(Theme.critical, 0.10)
                         : tileHover.hovered ? Theme.alpha(Theme.text, 0.095) : Theme.platter
                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                    HoverHandler { id: tileHover }

                    Rectangle {
                        visible: item.critical
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 14; bottomMargin: 14 }
                        width: 3; radius: 1.5
                        color: Theme.critical
                    }

                    // App icon, or the sender's initial when it has none.
                    Item {
                        id: appIcon
                        readonly property string path: center.iconFor(item.notification)
                        x: 16; y: 15
                        width: 30; height: 30
                        IconImage {
                            id: iconImage
                            anchors.fill: parent
                            visible: appIcon.path !== "" && status !== Image.Error
                            source: appIcon.path
                            implicitSize: 30
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: !iconImage.visible
                            radius: 10
                            color: Theme.alpha(Theme.accent, 0.16)
                            Text {
                                anchors.centerIn: parent
                                text: (item.notification.appName || "?").trim().charAt(0).toUpperCase()
                                color: Theme.accentText
                                font.family: Theme.fontSans; font.pixelSize: 15; font.weight: Font.Bold
                            }
                        }
                    }

                    Column {
                        id: tileContent
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 64; rightMargin: 16; topMargin: 14 }
                        spacing: 3

                        RowLayout {
                            width: parent.width
                            height: 18
                            spacing: 7
                            Text {
                                visible: item.modelData.at > 0
                                text: Qt.formatTime(new Date(item.modelData.at), "HH:mm")
                                color: item.critical ? Theme.critical : Theme.text
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }
                            Text {
                                visible: item.modelData.at > 0
                                text: "·"
                                color: Theme.textFaint
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                            }
                            Text {
                                Layout.fillWidth: true
                                text: (item.notification.appName || "Notification")
                                    + (item.text.origin ? "  ·  " + item.text.origin : "")
                                color: Theme.textDim
                                elide: Text.ElideRight
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                            }
                            // A muted sender stays marked while the tile rests.
                            Text {
                                visible: item.appMuted && !tileHover.hovered
                                text: Icons.bellOff
                                color: Theme.textFaint
                                font.family: Theme.fontIcon; font.pixelSize: 11
                            }
                            Row {
                                spacing: 2
                                visible: tileHover.hovered
                                Layout.topMargin: -6; Layout.bottomMargin: -6
                                Rectangle {
                                    width: 26; height: 26; radius: Theme.radiusTiny
                                    color: muteHover.containsMouse ? Theme.alpha(Theme.text, 0.08) : "transparent"
                                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: item.appMuted ? Icons.bellOff : Icons.bell
                                        color: item.appMuted ? Theme.accent : Theme.textDim
                                        font.family: Theme.fontIcon; font.pixelSize: 13
                                    }
                                    MouseArea {
                                        id: muteHover
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: center.shellState.toggleNotificationAppMuted(item.notification)
                                    }
                                }
                                Rectangle {
                                    width: 26; height: 26; radius: Theme.radiusTiny
                                    color: dismissHover.containsMouse ? Theme.alpha(Theme.text, 0.08) : "transparent"
                                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                                    Text {
                                        anchors.centerIn: parent; text: "×"
                                        color: dismissHover.containsMouse ? Theme.text : Theme.textDim
                                        font.pixelSize: 18
                                    }
                                    MouseArea {
                                        id: dismissHover
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: item.notification.dismiss()
                                    }
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            topPadding: 1
                            text: item.notification.summary
                            color: Theme.text
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            topPadding: 1
                            visible: text.length > 0
                            text: item.text.body
                            color: Theme.textSoft
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                        }
                        Row {
                            visible: actionRepeater.count > 0
                            topPadding: 6
                            spacing: 8
                            Repeater {
                                id: actionRepeater
                                model: center.shellState.buttonActions(item.notification)
                                Rectangle {
                                    id: action
                                    required property var modelData
                                    width: actionText.implicitWidth + 26
                                    height: 32
                                    radius: Theme.radiusSmall
                                    color: actionHover.containsMouse ? Theme.alpha(Theme.accent, 0.22) : Theme.veil
                                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                                    Text {
                                        id: actionText
                                        anchors.centerIn: parent
                                        text: action.modelData.text
                                        color: actionHover.containsMouse ? Theme.accentText : Theme.text
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                                    }
                                    MouseArea {
                                        id: actionHover
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: action.modelData.invoke()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Style book §11: a deliberate empty state, not a blank panel.
            Column {
                anchors.centerIn: parent
                width: parent.width - 40
                spacing: 10
                visible: center.shellState.notificationCount === 0

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 56; height: 56; radius: Theme.radiusMedium
                    color: Theme.alpha(Theme.accent, 0.1)
                    border.width: 1; border.color: Theme.alpha(Theme.accent, 0.25)
                    Text {
                        anchors.centerIn: parent
                        text: center.shellState.doNotDisturb ? Icons.bellOff : Icons.bell
                        font.family: Theme.fontIcon; font.pixelSize: 24
                        color: Theme.alpha(Theme.accent, 0.8)
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: center.shellState.doNotDisturb ? "All quiet, on purpose" : "Nothing needs you"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontHeading; font.weight: Font.DemiBold
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "Anything that arrives will wait for you here"
                    color: Theme.textFaint
                    wrapMode: Text.Wrap
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                }
            }
        }
    }

    // The quiet menu. A context menu, not a row of chips: it drops from the
    // header button, ticks the option
    // in force, and dismisses on any click elsewhere.
    MouseArea {
        z: 40
        anchors.fill: parent
        visible: center.menuOpen
        onClicked: center.menuOpen = false
    }

    Rectangle {
        id: quietMenu
        z: 41
        visible: center.menuOpen
        x: parent.width - width - 18
        y: 54
        width: 244
        height: menuColumn.implicitHeight + 16
        radius: Theme.radiusSmall
        color: Theme.alpha(Theme.base, 0.97)
        border.width: 1
        border.color: Theme.alpha(Theme.border, 0.8)

        ColumnLayout {
            id: menuColumn
            anchors.fill: parent
            anchors.margins: 8
            spacing: 2

            Text {
                Layout.leftMargin: 8
                Layout.bottomMargin: 2
                text: "QUIET FOR"
                color: Theme.textFaint
                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.letterSpacing: 1
            }

            Repeater {
                model: center.quietOptions
                Rectangle {
                    id: option
                    required property var modelData
                    readonly property bool chosen: center.shellState.doNotDisturb
                        && center.shellState.quietFor === option.modelData.minutes

                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: Theme.radiusTiny
                    color: optionHover.containsMouse
                        ? Theme.alpha(Theme.surfaceHover, 0.95) : "transparent"
                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8; anchors.rightMargin: 8
                        Text {
                            text: option.modelData.label
                            color: option.chosen ? Theme.accentText : Theme.textDim
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            visible: option.chosen
                            text: Icons.check
                            font.family: Theme.fontIcon; font.pixelSize: 13
                            color: Theme.accent
                        }
                    }

                    MouseArea {
                        id: optionHover
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            center.shellState.setQuiet(option.modelData.minutes);
                            center.menuOpen = false;
                        }
                    }
                }
            }

            // The way back out, offered only while quiet is on.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                Layout.topMargin: 4; Layout.bottomMargin: 4
                visible: center.shellState.doNotDisturb
                color: Theme.cardBorder
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 42
                radius: Theme.radiusTiny
                visible: center.shellState.doNotDisturb
                color: offHover.containsMouse
                    ? Theme.alpha(Theme.surfaceHover, 0.95) : "transparent"
                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                Text {
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    text: "Turn off quiet"
                    color: Theme.textDim
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                }
                MouseArea {
                    id: offHover
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        center.shellState.clearQuiet();
                        center.menuOpen = false;
                    }
                }
            }
        }
    }

    // The bar's bell right-click lands here.
    Connections {
        target: center.shellState
        function onQuietMenuRequested() { center.menuOpen = true }
    }
}
