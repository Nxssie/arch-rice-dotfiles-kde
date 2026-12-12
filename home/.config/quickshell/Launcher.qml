import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "Calculator.js" as Calculator

Item {
    id: launcher
    required property var shell

    // "Nothing is selected" is a real state. Pointing at a row highlights it,
    // leaving clears it, and the keyboard highlight only shows once you have
    // actually used the keyboard — so the pointer leaving does not snap the
    // highlight back onto the first row.
    property int hoverIndex: -1
    property bool keyboardMode: true
    property var clipboardEntries: []
    readonly property string thumbnailDirectory: Quickshell.env("HOME") + "/.cache/cliphist-thumbs"
    readonly property bool clipboardMode: shell.launcherMode === "clipboard"
    readonly property var currentResults: clipboardMode ? clipboardResults : applicationResults
    readonly property int activeIndex: hoverIndex >= 0 ? hoverIndex
        : keyboardMode ? currentResults.currentIndex : -1
    readonly property int resultCount: currentResults.count

    // Typing a sum ("12+3", "(200-35)/2", "1,5*4") turns the app list into a
    // calculator readout; Enter copies the result. calcMode switches on as soon
    // as the text looks like arithmetic, even half-typed, so "12+" never flips
    // into "run as shell command" on the way to "12+3".
    // Alt+Space opens the launcher straight into calculator mode
    // ("calculator"), where it stays a calculator whatever you type.
    readonly property bool calculatorOnly: shell.launcherMode === "calculator"
    readonly property bool calcMode: calculatorOnly
        || (!clipboardMode && Calculator.looksLikeExpression(applicationQuery.text))
    readonly property var calcResult: calcMode ? Calculator.evaluate(applicationQuery.text) : null

    readonly property bool commandFallback: !clipboardMode && !calcMode && applicationResults.count === 0
        && applicationQuery.text.trim().length > 0

    // Frecency score for one app, from the shared store on the shell (this
    // component is instantiated once per screen, so it cannot own the store):
    // each past launch contributes a weight that halves every half-life, so
    // what was opened this week outranks what was opened all last year.
    function appScore(entry, now) {
        const record = shell.launchHistory[entry.id];
        if (!record || !Array.isArray(record.launches)) return 0;

        return record.launches.reduce((score, timestamp) => {
            const age = Math.max(0, now - timestamp);
            return score + Math.pow(0.5, age / shell.launchHalfLifeMs);
        }, 0);
    }

    readonly property var filteredApplications: {
        // Keep the history revision as a dependency so a new launch immediately
        // reorders an open launcher.
        const revision = shell.launchHistoryRevision;
        const query = applicationQuery.text.toLowerCase();
        const now = Date.now();
        return DesktopEntries.applications.values
            .filter(entry => entry.name.toLowerCase().includes(query))
            .sort((left, right) => {
                const scoreDifference = appScore(right, now) - appScore(left, now);
                return scoreDifference || left.name.localeCompare(right.name);
            });
    }

    readonly property var filteredClipboard: {
        const query = applicationQuery.text.trim().toLowerCase();
        return clipboardEntries.filter(entry => entry.preview.toLowerCase().includes(query));
    }

    function refreshClipboard() {
        clipboardListProcess.running = false;
        clipboardThumbnailProcess.running = false;
        clipboardThumbnailProcess.running = true;
    }

    function prepare() {
        calcCopied = false;
        applicationQuery.text = "";
        hoverIndex = -1;
        keyboardMode = true;
        if (clipboardMode) refreshClipboard();
        Qt.callLater(applicationQuery.forceActiveFocus);
    }

    // Copying is invisible on its own, so the readout says "Copied" for a
    // beat before the launcher closes.
    property bool calcCopied: false
    function copyCalcResult() {
        if (!calcResult || calcCopied) return;
        Quickshell.execDetached(["wl-copy", "--", calcResult.text]);
        calcCopied = true;
        calcCopiedTimer.restart();
    }

    function activateCurrent() {
        if (calcMode) { copyCalcResult(); return; }
        const target = activeIndex >= 0 ? applicationResults.itemAtIndex(activeIndex) : null;
        if (clipboardMode) {
            const clipboardTarget = activeIndex >= 0 ? clipboardResults.itemAtIndex(activeIndex) : null;
            if (clipboardTarget) clipboardTarget.restore();
        } else if (target) {
            target.launch();
        } else if (commandFallback) {
            Quickshell.execDetached(["/home/nxssie/.local/bin/launch-here", "sh", "-lc", applicationQuery.text]);
            shell.closePanels();
        }
    }

    property bool closing: false
    // Like every transient surface: only the focused monitor's drawer shows.
    property bool presenting: true
    anchors.fill: parent
    visible: (shell.launcherOpen || closing) && presenting

    onVisibleChanged: {
        if (visible) prepare();
    }

    Connections {
        target: launcher.shell
        function onLauncherOpenChanged() {
            if (!launcher.shell.launcherOpen && launcher.visible) {
                launcher.closing = true;
                launcherCloseTimer.restart();
            }
        }
        function onLauncherModeChanged() {
            if (launcher.visible) launcher.prepare();
        }
    }

    Process {
        id: clipboardListProcess
        command: ["cliphist", "list", "-preview-width", "120"]
        stdout: StdioCollector {
            onStreamFinished: {
                const entries = [];
                for (const line of text.split("\n")) {
                    if (!line) continue;
                    const separator = line.indexOf("\t");
                    if (separator < 1) continue;
                    const id = line.slice(0, separator);
                    const preview = line.slice(separator + 1);

                    // cliphist has no structured output: an image is reported
                    // as "[[ binary data 5 MiB png 3320x2519 ]]", which is the
                    // only place the format and dimensions are available. Parse
                    // it here so the delegate deals in fields, not a string.
                    const image = /^\[\[ binary data (.+?) (\w+) (\d+)x(\d+) \]\]$/.exec(preview);
                    entries.push(image ? {
                        id: id,
                        preview: preview,
                        isImage: true,
                        imageSize: image[1],
                        imageFormat: image[2].toUpperCase(),
                        imageWidth: parseInt(image[3]),
                        imageHeight: parseInt(image[4]),
                        // Written by cliphist-thumbs, which the refresh below
                        // runs before this list is ever requested.
                        thumbnail: launcher.thumbnailDirectory + "/" + id + "." + image[2]
                    } : {
                        id: id,
                        preview: preview,
                        isImage: false
                    });
                }
                launcher.clipboardEntries = entries;
                clipboardResults.currentIndex = entries.length > 0 ? 0 : -1;
            }
        }
    }

    // Extracts image entries to files Qt can load. Incremental, so this only
    // does real work for clips copied since the last time the panel opened.
    // The list is refreshed on exit rather than in parallel: an entry whose
    // file does not exist yet would be cached by Qt as a permanent load
    // failure, and nothing would ask it to try again.
    Process {
        id: clipboardThumbnailProcess
        command: [Quickshell.env("HOME") + "/.local/bin/cliphist-thumbs"]
        onExited: clipboardListProcess.running = true
    }
    Timer {
        id: calcCopiedTimer
        interval: 550
        onTriggered: launcher.shell.closePanels()
    }
    Timer {
        id: launcherCloseTimer
        interval: Theme.durationEffectsSlow
        onTriggered: launcher.closing = false
    }

    // No dimming and no full-screen frost: this reads as a floating window.
    // The surface stays fully transparent outside the card, and the Hyprland
    // layer rule only blurs pixels above 0.5 alpha, so only the card frosts.
    MouseArea {
        anchors.fill: parent
        onClicked: launcher.shell.closePanels()
    }

    Surface {
        id: card
        width: 720
        // A short art band, then rows at the AI panel's scale.
        // The calculator only needs the input and one readout, so the card
        // contracts around them; the size change itself signals the mode.
        height: launcher.calcMode ? 372 : 620
        Behavior on height {
            NumberAnimation {
                duration: Theme.durationSpatialFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curveStandard
            }
        }
        anchors.centerIn: parent
        originX: width / 2
        originY: height / 2
        shown: launcher.shell.launcherOpen
        surfaceColor: Theme.surface

        // Clicks on the card must not fall through to the dismiss layer.
        MouseArea { anchors.fill: parent }

        // ---- Decorative region: the theme's art -------------------------------
        ClippingRectangle {
            id: art
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 1 }
            // A band, not a hero. At 196px the art was mostly empty gradient
            // and pushed the results a third of the way down the card.
            height: 120
            radius: Theme.radius - 1
            color: "transparent"
            opacity: launcher.calcMode ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.durationEffects } }

            Image {
                anchors.fill: parent
                source: Theme.art
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }

            // The art reads at full strength up top and only dissolves where
            // the list begins, so it's a deliberate region rather than a tint.
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    // A light veil at the top so the header labels stay legible
                    // on bright art; they disappeared on Catppuccin's pinks.
                    GradientStop { position: 0.0; color: Theme.alpha(Theme.surface, 0.38) }
                    GradientStop { position: 0.52; color: Theme.alpha(Theme.surface, 0.2) }
                    GradientStop { position: 0.8; color: Theme.alpha(Theme.surface, 0.72) }
                    GradientStop { position: 1.0; color: Theme.alpha(Theme.surface, 0.96) }
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 8
                Text {
                    text: launcher.clipboardMode ? Icons.clipboard : launcher.calcMode ? Icons.calculator : Icons.apps
                    font.family: Theme.fontIcon; font.pixelSize: 12
                    color: Theme.accent
                }
                Text {
                    text: launcher.clipboardMode ? "CLIPBOARD" : launcher.calcMode ? "CALCULATE" : "LAUNCH"
                    color: Theme.accentText
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: !launcher.calcMode
                    text: launcher.resultCount + (launcher.clipboardMode ? " items" : " apps")
                    color: Theme.alpha(Theme.text, 0.85)
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                }
            }

            // Search sits on the art, the way the old Rofi entry did.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 54
                Layout.topMargin: 22
                radius: Theme.radiusSmall
                color: Theme.alpha(Theme.base, 0.72)
                border.width: 1
                border.color: applicationQuery.activeFocus ? Theme.accent : Theme.alpha(Theme.border, 0.8)
                Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                Text {
                    id: searchGlyph
                    anchors { left: parent.left; leftMargin: 15; verticalCenter: parent.verticalCenter }
                    text: launcher.calcMode ? Icons.calculator : launcher.commandFallback ? Icons.terminal : Icons.search
                    font.family: Theme.fontIcon; font.pixelSize: 16
                    color: launcher.calcMode || launcher.commandFallback ? Theme.accent : Theme.textFaint
                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                }

                TextInput {
                    id: applicationQuery
                    anchors {
                        left: searchGlyph.right; leftMargin: 12
                        right: parent.right; rightMargin: 15
                        verticalCenter: parent.verticalCenter
                    }
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    font.family: launcher.calcMode ? Theme.fontMono : Theme.fontSans
                    font.pixelSize: launcher.calcMode ? Theme.fontHeading : Theme.fontTitle
                    clip: true
                    Keys.onEscapePressed: launcher.shell.closePanels()
                    Keys.onDownPressed: {
                        launcher.keyboardMode = true; launcher.hoverIndex = -1;
                        if (launcher.currentResults.count > 0)
                            launcher.currentResults.currentIndex =
                                Math.min(launcher.currentResults.currentIndex + 1, launcher.currentResults.count - 1);
                    }
                    Keys.onUpPressed: {
                        launcher.keyboardMode = true; launcher.hoverIndex = -1;
                        if (launcher.currentResults.count > 0)
                            launcher.currentResults.currentIndex = Math.max(launcher.currentResults.currentIndex - 1, 0);
                    }
                    Keys.onReturnPressed: launcher.activateCurrent()
                    onTextChanged: {
                        launcher.keyboardMode = true;
                        launcher.hoverIndex = -1;
                        launcher.currentResults.currentIndex = launcher.currentResults.count > 0 ? 0 : -1;
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !applicationQuery.text
                        text: launcher.clipboardMode ? "Search clipboard history"
                            : launcher.calculatorOnly ? "Type a sum, like 12*3+4"
                            : "Search apps, type a command, or a sum"
                        color: Theme.textFaint
                        font: applicationQuery.font
                    }
                }
            }

            ListView {
                id: applicationResults
                visible: !launcher.clipboardMode && !launcher.calcMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 3
                currentIndex: 0
                highlightMoveDuration: Theme.motionMicro
                model: ScriptModel {
                    values: launcher.filteredApplications
                }
                delegate: MouseArea {
                    id: entry
                    required property var modelData
                    required property int index
                    readonly property string iconSource: Quickshell.iconPath(modelData.icon, true)
                    width: ListView.view.width
                    height: 56
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    function launch() {
                        launcher.shell.recordLaunch(modelData);
                        if (DockState.raiseHidden(modelData, modelData.id)) {
                            launcher.shell.closePanels();
                            return;
                        }
                        // launch-here: windows open on this workspace even if you switch
                        // while the app loads.
                        Quickshell.execDetached({
                            command: ["/home/nxssie/.local/bin/launch-here"].concat(modelData.command),
                            workingDirectory: modelData.workingDirectory
                        });
                        launcher.shell.closePanels();
                    }
                    onClicked: launch()
                    onEntered: { launcher.hoverIndex = entry.index; launcher.keyboardMode = false; }
                    onExited: if (launcher.hoverIndex === entry.index) launcher.hoverIndex = -1

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusSmall
                        color: entry.index === launcher.activeIndex
                            ? Theme.alpha(Theme.surfaceHover, 0.95) : "transparent"
                        border.width: 1
                        border.color: entry.index === launcher.activeIndex
                            ? Theme.alpha(Theme.accent, 0.35) : "transparent"
                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                        Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                        Rectangle {
                            visible: entry.index === launcher.activeIndex
                            anchors { left: parent.left; leftMargin: 1; verticalCenter: parent.verticalCenter }
                            width: 2; height: 26; radius: 1
                            color: Theme.accent
                        }

                        IconImage {
                            visible: entry.iconSource.length > 0
                            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                            implicitSize: 30
                            source: entry.iconSource
                        }

                        // Iconless apps get a marker rather than a hole in
                        // the column.
                        Rectangle {
                            visible: entry.iconSource.length === 0
                            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                            width: 30; height: 30; radius: Theme.radiusSmall
                            color: Theme.alpha(Theme.accent, 0.1)
                            border.width: 1
                            border.color: Theme.alpha(Theme.accent, 0.22)
                            Text {
                                anchors.centerIn: parent
                                text: Icons.apps
                                font.family: Theme.fontIcon; font.pixelSize: 13
                                color: Theme.alpha(Theme.accent, 0.7)
                            }
                        }

                        Text {
                            id: entryLabel
                            anchors {
                                left: parent.left; leftMargin: 58
                                right: parent.right; rightMargin: 14
                                verticalCenter: parent.verticalCenter
                            }
                            text: entry.modelData.name
                            color: entry.index === launcher.activeIndex ? Theme.text : Theme.alpha(Theme.text, 0.82)
                            elide: Text.ElideRight
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontTitle
                        }
                    }
                }

                // Empty state (style book): icon badge, label, sub line.
                Column {
                    anchors.centerIn: parent
                    width: parent.width - 40
                    spacing: 10
                    visible: applicationResults.count === 0

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 44; height: 44; radius: Theme.radiusSmall
                        color: Theme.alpha(Theme.accent, 0.12)
                        border.width: 1; border.color: Theme.alpha(Theme.accent, 0.3)
                        Text {
                            anchors.centerIn: parent
                            text: launcher.commandFallback ? Icons.terminal : Icons.search
                            font.family: Theme.fontIcon; font.pixelSize: 18
                            color: Theme.accent
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: launcher.commandFallback ? "Run it as a command" : "Nothing by that name"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: launcher.commandFallback
                            ? "Enter runs “" + applicationQuery.text.trim() + "” in a shell"
                            : "Type something else, or a shell command"
                        color: Theme.textFaint
                        wrapMode: Text.Wrap
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                    }
                }
            }

            // Calculator readout: a recessed display, result right-aligned in
            // accent like a calculator screen. Click or Enter copies it.
            Rectangle {
                id: calcView
                visible: launcher.calcMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusSmall
                color: Theme.alpha(Theme.base, 0.55)
                border.width: 1
                border.color: launcher.calcCopied ? Theme.alpha(Theme.ok, 0.6) : Theme.alpha(Theme.border, 0.7)
                Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: launcher.calcResult ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: launcher.copyCalcResult()
                }

                Text {
                    anchors { left: parent.left; top: parent.top; margins: 16 }
                    text: "RESULT"
                    color: Theme.textFaint
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
                }

                Text {
                    anchors {
                        left: parent.left; leftMargin: 16
                        right: parent.right; rightMargin: 22
                        verticalCenter: parent.verticalCenter; verticalCenterOffset: -4
                    }
                    horizontalAlignment: Text.AlignRight
                    text: launcher.calcResult ? launcher.calcResult.text
                        : applicationQuery.text.trim().length === 0 ? "0" : "…"
                    color: launcher.calcResult ? Theme.accent : Theme.textFaint
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Theme.fontDisplay
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontHero
                    font.weight: Font.Medium
                }

                // Action chip: says what Enter will do, then confirms it did.
                Rectangle {
                    anchors { right: parent.right; bottom: parent.bottom; margins: 14 }
                    visible: launcher.calcResult !== null
                    height: 26
                    width: chipLabel.implicitWidth + 22
                    radius: 13
                    color: launcher.calcCopied ? Theme.alpha(Theme.ok, 0.18) : Theme.accentSoft
                    border.width: 1
                    border.color: launcher.calcCopied ? Theme.alpha(Theme.ok, 0.5) : Theme.alpha(Theme.accent, 0.35)
                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                    Text {
                        id: chipLabel
                        anchors.centerIn: parent
                        text: launcher.calcCopied ? Icons.check + "  Copied" : "↵  Copy"
                        color: launcher.calcCopied ? Theme.ok : Theme.accentText
                        font.family: Theme.fontIcon; font.pixelSize: Theme.fontLabel
                    }
                }

                Text {
                    anchors { left: parent.left; bottom: parent.bottom; margins: 16 }
                    visible: !launcher.calcResult
                    text: applicationQuery.text.trim().length === 0 ? "Type a sum" : "Keep typing"
                    color: Theme.textFaint
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                }
            }

            ListView {
                id: clipboardResults
                visible: launcher.clipboardMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 3
                currentIndex: 0
                highlightMoveDuration: Theme.motionMicro
                model: ScriptModel { values: launcher.filteredClipboard }

                delegate: MouseArea {
                    id: clipboardEntry
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    height: modelData.isImage ? 202 : 60
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor

                    function restore() {
                        Quickshell.execDetached([
                            "sh", "-c", "cliphist decode \"$1\" | wl-copy", "sh", modelData.id
                        ]);
                        launcher.shell.closePanels();
                    }

                    onClicked: restore()
                    onEntered: { launcher.hoverIndex = index; launcher.keyboardMode = false; }
                    onExited: if (launcher.hoverIndex === index) launcher.hoverIndex = -1

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusSmall
                        color: clipboardEntry.index === launcher.activeIndex
                            ? Theme.alpha(Theme.surfaceHover, 0.95) : "transparent"
                        border.width: 1
                        border.color: clipboardEntry.index === launcher.activeIndex
                            ? Theme.alpha(Theme.accent, 0.35) : "transparent"
                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                        Behavior on border.color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }

                        Rectangle {
                            visible: clipboardEntry.index === launcher.activeIndex
                            anchors { left: parent.left; leftMargin: 1; verticalCenter: parent.verticalCenter }
                            width: 2; height: 22; radius: 1
                            color: Theme.accent
                        }

                        // Text clips keep the icon; image clips show the image
                        // itself, which is the only way to tell two screenshots
                        // apart -- cliphist's own preview for both is the same
                        // "binary data" line with different numbers in it.
                        Text {
                            visible: !clipboardEntry.modelData.isImage
                            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                            text: Icons.clipboard
                            font.family: Theme.fontIcon; font.pixelSize: 13
                            color: Theme.alpha(Theme.accent, 0.8)
                        }

                        ClippingRectangle {
                            visible: clipboardEntry.modelData.isImage
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            // Landscape, not square: almost every image that
                            // reaches the clipboard here is a screenshot, and a
                            // square crop of a 16:9 grab is an unrecognisable
                            // sliver of its middle.
                            width: 312; height: 186
                            radius: Theme.radiusSmall - 2
                            color: Theme.alpha(Theme.text, 0.06)
                            border.width: 1
                            border.color: Theme.alpha(Theme.text, 0.12)

                            Image {
                                id: thumbnailImage
                                anchors.fill: parent
                                visible: status === Image.Ready
                                source: clipboardEntry.modelData.isImage
                                    ? "file://" + clipboardEntry.modelData.thumbnail : ""
                                // Clips run to several megapixels; decoding one
                                // at full size to fill 38px would stall the list
                                // on every scroll. sourceSize scales during the
                                // decode, asynchronous keeps it off the UI thread.
                                sourceSize.height: 372
                                asynchronous: true
                                cache: true
                                fillMode: Image.PreserveAspectCrop
                            }

                            // A clip copied since the last refresh has no file
                            // on disk yet. Say so with the format rather than
                            // leaving an empty hole in the row.
                            Text {
                                anchors.centerIn: parent
                                visible: parent.visible && thumbnailImage.status !== Image.Ready
                                text: clipboardEntry.modelData.imageFormat || ""
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                                font.weight: Font.Medium
                                color: Theme.alpha(Theme.text, 0.45)
                            }
                        }

                        Text {
                            anchors {
                                left: parent.left
                                leftMargin: clipboardEntry.modelData.isImage ? 336 : 48
                                right: parent.right; rightMargin: 14
                                verticalCenter: parent.verticalCenter
                            }
                            text: clipboardEntry.modelData.isImage
                                ? clipboardEntry.modelData.imageFormat + "  ·  "
                                    + clipboardEntry.modelData.imageWidth + "×"
                                    + clipboardEntry.modelData.imageHeight + "  ·  "
                                    + clipboardEntry.modelData.imageSize
                                : clipboardEntry.modelData.preview
                            color: clipboardEntry.index === launcher.activeIndex
                                ? Theme.text : Theme.alpha(Theme.text, 0.82)
                            elide: Text.ElideRight
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontTitle
                        }
                    }
                }

                Column {
                    anchors.centerIn: parent
                    width: parent.width - 40
                    spacing: 10
                    visible: clipboardResults.count === 0

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 44; height: 44; radius: Theme.radiusSmall
                        color: Theme.alpha(Theme.accent, 0.12)
                        border.width: 1; border.color: Theme.alpha(Theme.accent, 0.3)
                        Text {
                            anchors.centerIn: parent
                            text: Icons.clipboard
                            font.family: Theme.fontIcon; font.pixelSize: 18
                            color: Theme.accent
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: applicationQuery.text.length > 0 ? "No matching clips" : "Clipboard history is empty"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: applicationQuery.text.length > 0 ? "Try a different search" : "Copy text or an image to get started"
                        color: Theme.textFaint
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                    }
                }
            }

            // Keyboard contract, always visible.
            RowLayout {
                Layout.fillWidth: true
                spacing: 14
                Text {
                    visible: !launcher.calcMode
                    text: "↑↓  move"
                    color: Theme.textFaint; font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                }
                Text {
                    text: "↵  " + (launcher.clipboardMode || launcher.calcMode ? "copy"
                        : launcher.commandFallback ? "run" : "launch")
                    color: Theme.textFaint; font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                }
                Text {
                    text: "esc  close"
                    color: Theme.textFaint; font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: Theme.name
                    color: Theme.alpha(Theme.accent, 0.75)
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                }
            }
        }
    }
}
