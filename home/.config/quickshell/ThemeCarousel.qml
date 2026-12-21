import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

// Themes shown as what they actually look like. The old picker was a list of
// names with a colour swatch, which tells you nothing about the wallpaper you
// are about to be looking at all day.
//
// Bottom-anchored rather than unfolded from the bar: this is a full-width
// browse, not a panel belonging to a bar button, so it does not borrow the
// shared drawer shape.
Item {
    id: carousel

    property var shell
    readonly property bool open: shell.themeCarouselOpen
    // Like every transient surface: only the focused monitor's drawer shows.
    property bool presenting: true
    readonly property bool effectiveOpen: open && presenting

    // Selected sits centred and larger; neighbours stay legible beside it.
    readonly property int cardWidth: 224
    readonly property int cardHeight: 132
    readonly property real selectedScale: 1.34

    property var themes: []

    // How long the pointer has to rest on a card before hover selects it.
    // The strip keeps the selection centred, so selecting the instant the
    // pointer crossed a card's edge meant any drift dragged the whole strip
    // along with it. Pausing to look at a card is intent; passing over it
    // is not.
    readonly property int hoverSettleMs: 250

    anchors.fill: parent
    visible: opacity > 0.001
    opacity: carousel.effectiveOpen ? 1 : 0
    Behavior on opacity {
        NumberAnimation {
            duration: Theme.durationEffects
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEffects
        }
    }

    // Scan at startup rather than on first open. The list drives the delegates,
    // the delegates load the wallpapers, so deferring the scan meant the first
    // open sat there decoding seven images while you watched.
    Component.onCompleted: themeList.running = true

    // Warms the pixmap cache in the background so the first open is already
    // populated. Same source and sourceSize as the delegates, or it is a
    // different cache key and buys nothing.
    Repeater {
        model: carousel.themes
        delegate: Image {
            required property var modelData
            source: "file://" + Theme.themeRoot + "/" + modelData + "/wallpaper.png"
            sourceSize.width: 480
            asynchronous: true
            cache: true
            visible: false
            width: 1; height: 1
        }
    }

    onEffectiveOpenChanged: {
        if (!effectiveOpen) return;
        // Rescan too: themes added or removed since startup would otherwise
        // only show up after a shell restart. Unchanged lists are ignored
        // below, so the delegates are not rebuilt on every open.
        themeList.running = true;
        Qt.callLater(() => {
            keys.forceActiveFocus();
            // Start on what is already applied, so the carousel opens on the
            // theme you are looking at rather than at the alphabetical start.
            const current = carousel.themes.findIndex(entry => entry === Theme.name);
            if (current >= 0) strip.currentIndex = current;
        });
    }

    Process {
        id: themeList
        command: ["sh", "-c", "ls -1 " + Theme.themeRoot]
        stdout: StdioCollector {
            onStreamFinished: {
                const names = text.trim().split("\n").filter(line => line.length > 0);
                if (names.join("\n") === carousel.themes.join("\n")) return;
                carousel.themes = names;
                const current = names.indexOf(Theme.name);
                strip.currentIndex = current >= 0 ? current : 0;
            }
        }
    }

    property real wheelAccum: 0
    function step(wheel) {
        const delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x;
        wheelAccum += delta;
        while (wheelAccum <= -120) { strip.incrementCurrentIndex(); wheelAccum += 120; }
        while (wheelAccum >= 120) { strip.decrementCurrentIndex(); wheelAccum -= 120; }
    }

    function apply(name) {
        applyTheme.command = [Theme.themeRoot + "/../switch-theme.sh", name];
        applyTheme.running = true;
        carousel.shell.closePanels();
    }

    Process { id: applyTheme }

    // The strip sits directly on the desktop, so without this the labels are
    // unreadable against a busy wallpaper and the thumbnails compete with the
    // full-size version of themselves. Darkest at the bottom, where the strip
    // is, and clear at the top so you can still see what you are choosing for.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.alpha(Theme.base, 0.25) }
            GradientStop { position: 0.45; color: Theme.alpha(Theme.base, 0.55) }
            GradientStop { position: 1.0; color: Theme.alpha(Theme.base, 0.88) }
        }
    }

    // Dismiss on outside click, like every other surface in the shell.
    // The wheel steps through themes from anywhere on screen: one notch, one
    // theme. Touchpads send many small deltas, so they are summed into notches.
    MouseArea {
        anchors.fill: parent
        enabled: carousel.effectiveOpen
        onClicked: carousel.shell.closePanels()
        onWheel: wheel => carousel.step(wheel)
    }

    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: carousel.shell.closePanels()
        Keys.onLeftPressed: strip.decrementCurrentIndex()
        Keys.onRightPressed: strip.incrementCurrentIndex()
        Keys.onReturnPressed: {
            if (carousel.themes.length > 0)
                carousel.apply(carousel.themes[strip.currentIndex]);
        }
    }

    // The strip itself. Sliding upward on open reads as "coming from the
    // bottom edge" rather than fading in on top of the desktop.
    Item {
        id: dock
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: carousel.effectiveOpen ? 34 : -40
        }
        height: carousel.cardHeight * carousel.selectedScale + 78

        Behavior on anchors.bottomMargin {
            NumberAnimation {
                duration: Theme.durationSpatial
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveSpatial
            }
        }

        ListView {
            id: strip
            anchors.fill: parent
            orientation: ListView.Horizontal
            // Driven by the wheel, keys and hover rather than flicked, so a
            // wheel notch moves exactly one theme instead of scrolling freely.
            interactive: false
            model: carousel.themes
            spacing: 20
            // Keeps the selection pinned to the centre of the screen, so
            // choosing moves the strip rather than moving the selection.
            preferredHighlightBegin: (width - carousel.cardWidth * carousel.selectedScale) / 2
            preferredHighlightEnd: (width + carousel.cardWidth * carousel.selectedScale) / 2
            highlightRangeMode: ListView.StrictlyEnforceRange
            highlightMoveDuration: Theme.durationSpatial
            snapMode: ListView.SnapToItem
            leftMargin: (width - carousel.cardWidth * carousel.selectedScale) / 2
            rightMargin: leftMargin

            delegate: Item {
                id: card
                required property var modelData
                required property int index
                readonly property bool selected: strip.currentIndex === card.index

                width: carousel.cardWidth * (selected ? carousel.selectedScale : 1)
                height: dock.height
                Behavior on width {
                    NumberAnimation {
                        duration: Theme.durationSpatial
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveSpatial
                    }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: 11

                    ClippingRectangle {
                        width: card.width
                        height: carousel.cardHeight * (card.selected ? carousel.selectedScale : 1)
                        radius: Theme.radiusSmall
                        color: Theme.alpha(Theme.base, 0.85)
                        border.width: card.selected ? 2 : 1
                        border.color: card.selected
                            ? Theme.accent : Theme.alpha(Theme.border, 0.7)
                        Behavior on height {
                            NumberAnimation {
                                duration: Theme.durationSpatial
                                easing.type: Easing.Bezier
                                easing.bezierCurve: Theme.curveSpatial
                            }
                        }
                        Behavior on border.color { enabled: !Theme.switching;
                            ColorAnimation { duration: Theme.durationEffects }
                        }

                        Image {
                            anchors.fill: parent
                            source: "file://" + Theme.themeRoot + "/" + card.modelData + "/wallpaper.png"
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            // Thumbnails, not full-resolution wallpapers: seven
                            // 4K images decoded at full size would stall the
                            // open every time.
                            sourceSize.width: 480
                            opacity: card.selected ? 1 : 0.62
                            Behavior on opacity {
                                NumberAnimation { duration: Theme.durationEffects }
                            }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: card.modelData
                        color: card.selected ? Theme.text : Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: card.selected ? 14 : 12
                        font.weight: card.selected ? Font.Medium : Font.Normal
                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: card.modelData === Theme.name
                        text: "applied"
                        color: Theme.accent
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                        font.letterSpacing: 1.2
                    }
                }

                MouseArea {
                    id: cardMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // Hovering selects once the pointer settles, so the strip
                    // still previews under the pointer and a click is always
                    // applying what you are looking at — while a pointer merely
                    // drifting across the strip selects nothing and the strip
                    // stays put. The timer restarts on every move, so only a
                    // genuinely resting pointer ever gets to move the strip.
                    onEntered: settle.restart()
                    onPositionChanged: settle.restart()
                    onExited: settle.stop()
                    onClicked: carousel.apply(card.modelData)
                    onWheel: wheel => carousel.step(wheel)

                    Timer {
                        id: settle
                        interval: carousel.hoverSettleMs
                        onTriggered: {
                            if (cardMouse.containsMouse)
                                strip.currentIndex = card.index;
                        }
                    }
                }
            }
        }
    }
}
