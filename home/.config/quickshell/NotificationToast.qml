import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications

// Toast stack: the newest notification lands in the corner and older ones
// shift up, up to shellState.toastLimit. Entries are {notification, createdAt,
// expiresAt} wrappers whose deadline was fixed on arrival, so an entry moving
// between slots never restarts its clock — and a toast timing out only clears
// the toast; the record in the notification centre stays until dismissed.
//
// These are the centre's cards at the centre's density, so a notification does
// not change size as it moves between the two. The differences are structural:
// the dismiss affordance is the header's × rather than a full button, and the
// action row exists only when the notification carries actions — an alert with
// nothing to do is three lines, not a card with an empty button bar.
Item {
    id: root
    required property var shellState
    // Only the designated screen (primary while connected, else focused)
    // renders the stack, so one notification no longer pops up per monitor.
    property bool presenting: true
    visible: presenting

    width: 380
    height: stack.implicitHeight

    // Bottom right: panels open from the bar along the top edge, and a toast
    // landing on top of an open panel looked broken. The 40px gutter keeps the
    // card's 1px border and its shadow clear of the screen edge and of the
    // window border behind it; 22 read as glued to the corner.
    anchors { bottom: parent.bottom; right: parent.right; bottomMargin: 40; rightMargin: 40 }

    Column {
        id: stack
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        spacing: 8

        Repeater {
            model: root.shellState.toastLimit

            delegate: Item {
                id: toast

                // Reversed mapping so slot 0 (the TOP row) shows the oldest
                // entry: fresh notifications land in the corner and push the
                // rest upward.
                readonly property int slotIndex: root.shellState.toastLimit - 1 - index
                readonly property var entry: root.shellState.toastEntries.length > slotIndex
                    ? root.shellState.toastEntries[slotIndex] : null
                readonly property var notification: entry ? entry.notification : null
                readonly property bool critical: notification
                    && notification.urgency === NotificationUrgency.Critical
                // Sticky toasts (expiresAt Infinity) have no lifetime to drain.
                readonly property bool timed: entry !== null
                    && isFinite(entry.expiresAt) && isFinite(entry.createdAt)

                width: parent.width
                height: entry ? toastContent.implicitHeight + 26 : 0
                visible: height > 1
                Behavior on height {
                    NumberAnimation {
                        duration: Theme.durationEffects
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveEffects
                    }
                }

                // 1 → 0 across the toast's life, driving the drain line.
                property real life: 1
                NumberAnimation {
                    id: lifeAnim
                    target: toast
                    property: "life"
                    to: 0
                    easing.type: Easing.Linear
                }

                onEntryChanged: {
                    // Toast lifetime. Sticky entries (deadline Infinity, e.g.
                    // notify-send -t 0) never fire this and wait for a dismiss.
                    if (entry && isFinite(entry.expiresAt)) {
                        expiryTimer.interval = Math.max(100, entry.expiresAt - Date.now());
                        expiryTimer.restart();
                    } else {
                        expiryTimer.stop();
                    }

                    // Recompute the drain from whatever remains, so an entry
                    // promoted into this slot keeps counting down rather than
                    // restarting a full lifetime.
                    if (entry && isFinite(entry.expiresAt) && timed) {
                        const total = entry.expiresAt - entry.createdAt;
                        const remaining = Math.max(0, entry.expiresAt - Date.now());
                        life = total > 0 ? remaining / total : 0;
                        lifeAnim.stop();
                        lifeAnim.duration = remaining;
                        lifeAnim.start();
                    } else {
                        lifeAnim.stop();
                    }
                }

                Timer {
                    id: expiryTimer
                    onTriggered: if (toast.entry) root.shellState.removeToastEntry(toast.entry)
                }

                // Dismissing from the notification centre should also pull
                // its toast off the stack.
                Connections {
                    target: toast.notification
                    function onClosed(reason) { root.shellState.removeToastEntry(toast.entry) }
                }

                readonly property var buttons: root.shellState.buttonActions(toast.notification)

                Surface {
                    anchors.fill: parent
                    shown: toast.entry !== null

                    // Clicking the toast itself runs its default action, then
                    // clears the toast. Declared first so the × and the action
                    // buttons, drawn later, take their own clicks.
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.shellState.activateNotification(toast.notification);
                            root.shellState.removeToastEntry(toast.entry);
                        }
                    }
                    radius: Theme.radiusMedium
                    originX: width - 40
                    originY: height
                    borderColor: toast.critical ? Theme.critical : Theme.border
                    elevation: 10

                    // Critical notifications get an unmistakable edge, not just a border.
                    Rectangle {
                        visible: toast.critical
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 6 }
                        anchors.leftMargin: 1
                        width: 3
                        radius: 1.5
                        color: Theme.critical
                    }

                    // Lifetime drain. Hugs the bottom edge, inset past the
                    // rounded corners, and empties toward the timeout — the
                    // toast's own clock made visible instead of a surprise.
                    Rectangle {
                        visible: toast.timed && toast.entry !== null
                        anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 1 }
                        anchors.leftMargin: parent.radius
                        height: 2
                        radius: 1
                        color: Theme.alpha(Theme.accent, toast.critical ? 0.85 : 0.5)
                        width: Math.max(0, (parent.width - parent.radius * 2) * toast.life)
                    }

                    Column {
                        id: toastContent
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 13 }
                        spacing: 6

                        Row {
                            width: parent.width
                            height: 18
                            spacing: 8
                            // App icon (same lookup as the centre); the bell
                            // only when the sender has none, "!" when critical.
                            Item {
                                id: toastIcon
                                readonly property string path: toast.critical ? ""
                                    : NotificationIcons.iconFor(toast.notification)
                                width: 16
                                height: parent.height
                                IconImage {
                                    id: toastIconImage
                                    anchors.centerIn: parent
                                    implicitSize: 16
                                    visible: toastIcon.path !== "" && status !== Image.Error
                                    source: toastIcon.path
                                }
                                Text {
                                    anchors.fill: parent
                                    visible: !toastIconImage.visible
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: toast.critical ? "!" : Icons.bell
                                    font.family: toast.critical ? Theme.fontMono : Theme.fontIcon
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: toast.critical ? Theme.critical : Theme.alpha(Theme.accent, 0.8)
                                }
                            }
                            Text {
                                width: parent.width - toastIcon.width - closeButton.width - 16
                                height: parent.height
                                verticalAlignment: Text.AlignVCenter
                                text: toast.notification ? (toast.notification.appName || "Notification") : ""
                                color: toast.critical ? Theme.critical : Theme.textFaint
                                elide: Text.ElideRight
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 0.6
                            }
                            Rectangle {
                                id: closeButton
                                width: 18; height: 18
                                radius: Theme.radiusTiny
                                color: closeHover.containsMouse
                                    ? Theme.alpha(Theme.surfaceHover, 0.9) : "transparent"
                                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                                Text {
                                    anchors.centerIn: parent; text: "×"
                                    color: closeHover.containsMouse ? Theme.text : Theme.textFaint
                                    font.pixelSize: 13
                                }
                                MouseArea {
                                    id: closeHover
                                    anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        // closed() also removes the entry; this
                                        // just covers a server that never sends it.
                                        if (toast.notification) toast.notification.dismiss();
                                        root.shellState.removeToastEntry(toast.entry);
                                    }
                                }
                            }
                        }
                        Text {
                            width: parent.width
                            text: toast.notification ? toast.notification.summary : ""
                            color: Theme.text
                            wrapMode: Text.Wrap
                            lineHeight: 1.12
                            lineHeightMode: Text.ProportionalHeight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            visible: text.length > 0
                            text: toast.notification ? toast.notification.body : ""
                            color: Theme.textSoft
                            wrapMode: Text.Wrap
                            lineHeight: 1.15
                            lineHeightMode: Text.ProportionalHeight
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                        }
                        Row {
                            id: actionRow
                            spacing: 6
                            // Only when there is something to do — the empty
                            // button bar was the single biggest source of
                            // height on action-less notifications.
                            visible: toast.buttons.length > 0
                            Repeater {
                                model: toast.buttons
                                Rectangle {
                                    required property var modelData
                                    width: toastActionText.implicitWidth + 20
                                    height: 26
                                    radius: Theme.radiusSmall
                                    color: actionHover.containsMouse
                                        ? Theme.alpha(Theme.accent, 0.2) : Theme.alpha(Theme.surfaceRaised, 0.9)
                                    border.width: 1
                                    border.color: Theme.alpha(Theme.accent, actionHover.containsMouse ? 0.55 : 0.28)
                                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                                    Text {
                                        id: toastActionText
                                        anchors.centerIn: parent
                                        text: parent.modelData.text
                                        color: Theme.accentText
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption
                                    }
                                    MouseArea {
                                        id: actionHover
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            parent.modelData.invoke();
                                            root.shellState.removeToastEntry(toast.entry);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
