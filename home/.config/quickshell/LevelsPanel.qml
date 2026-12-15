import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris

// Audio, in the AI panel's language. Output, input and every playing app are
// one row shape: a round glyph that mutes, the name with its level, and the
// shared Fader below (LevelHeading + Fader). When the output is the Nothing
// Ear, its card also carries the buds' batteries and noise mode. A muted
// app's icon greys out and takes a red strike.
Popover {
    id: levels
    required property var shellState

    // `isSink` is true for a stream an app is *playing* (it feeds the sink).
    // Not filtered on `audio`: binding is async and a stream briefly has null
    // audio; the delegate guards instead. The shell's own volume blip is
    // excluded by name, or it would flash a row in while you drag.
    readonly property var streams: Pipewire.nodes.values.filter(
        node => node.isStream && node.isSink && !levels.isFeedbackNode(node))

    // Matched on `name` first: the properties map is still empty at the
    // instant a node appears, and this list does not re-run to correct itself.
    function isFeedbackNode(node) {
        const tag = levels.shellState.feedbackStreamName;
        return node.name === tag
            || (node.properties ?? {})["application.name"] === tag
            // module-loopback plumbing (Cutout Cam's clean mic -> fx sink) is
            // not an app; muting it from here would only break the virtual mic.
            || /^output\.loopback-/.test(node.name || "");
    }

    readonly property var sinks: Pipewire.nodes.values.filter(
        node => node.isSink && !node.isStream)
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property string sinkName: sink
        ? (sink.description || sink.nickname || sink.name) : "No output device"

    // The buds' sink is named after their address (bluez_output.XX_XX_...).
    readonly property bool sinkIsEar: {
        if (!sink) return false;
        const mac = (EarState.state.mac || "").replace(/:/g, "_");
        return (mac.length > 0 && (sink.name || "").includes(mac))
            || sinkName.toLowerCase().includes("nothing");
    }

    // Streams name their icon inconsistently: Chromium browsers advertise
    // "brave-browser" while the installed icon is "brave-desktop". Try every
    // candidate, raw and via its desktop entry, and keep the first that
    // actually resolves; empty means the row falls back to a glyph.
    function resolveIcon(props, appName) {
        const hints = [props["application.icon-name"], props["application.process.binary"],
                       appName, props["application.id"]]
            .filter(hint => typeof hint === "string" && hint.length > 0);
        const candidates = [];
        for (const hint of hints) {
            const entry = DesktopEntries.heuristicLookup(hint);
            if (entry && entry.icon) candidates.push(entry.icon);
            candidates.push(hint, hint.toLowerCase());
        }
        for (const candidate of candidates) {
            const path = Quickshell.iconPath(candidate, true);
            if (path && path.length > 0) return path;
        }
        return "";
    }

    property bool outputPickerOpen: false
    property bool inputPickerOpen: false

    // Microphones. Matched on media.class so the camera's video source and
    // the outputs' monitor taps stay out of the list.
    readonly property var sources: Pipewire.nodes.values.filter(node => !node.isStream
        && ((node.properties ?? {})["media.class"] ?? "") === "Audio/Source")
    readonly property var source: Pipewire.defaultAudioSource
    readonly property string sourceName: source
        ? (source.description || source.nickname || source.name) : "No microphone"
    readonly property bool sourceMuted: source && source.audio ? source.audio.muted : false
    readonly property int sourcePercent: source && source.audio ? Math.round(source.audio.volume * 100) : 0
    readonly property bool earLive: sinkIsEar && EarState.connected
    property var bluetoothModes: []
    readonly property var activeBluetoothMode: bluetoothModes.find(mode => mode.active) || null

    function refreshBluetoothProfiles() {
        if (!bluetoothProfileProcess.running) bluetoothProfileProcess.running = true;
    }
    function setBluetoothMode(mode) {
        Quickshell.execDetached(["pactl", "set-card-profile", mode.card, mode.name]);
        refreshBluetoothProfiles();
    }

    open: shell.levelsOpen
    cardWidth: 600
    cardHeight: layout.implicitHeight + 40

    // Opened via `earbuds` IPC: arrive with the drawer already unfolded.
    onOpenChanged: {
        if (!open) return;
        refreshBluetoothProfiles();
        outputPickerOpen = shell.levelsExpand;
        inputPickerOpen = false;
        shell.levelsExpand = false;
    }

    // Pipewire only publishes node details while something is bound to them.
    PwObjectTracker { objects: Pipewire.nodes.values }

    // ---- Parts ------------------------------------------------------------

    component Tile: Platter {}

    component Caption: Text {
        color: Theme.textDim
        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
    }

    // A pill track holding equal segments; the active one lifts in accent.
    component Segment: Rectangle {
        id: segment
        property var options: []        // [{ key, label }]
        property string current: ""
        property int segmentHeight: 34
        signal picked(string key)
        implicitHeight: segmentHeight + 8
        radius: implicitHeight / 2
        color: Theme.alpha(Theme.black, 0.22)
        RowLayout {
            anchors.fill: parent
            anchors.margins: 4
            spacing: 4
            Repeater {
                model: segment.options
                Rectangle {
                    id: option
                    required property var modelData
                    readonly property bool active: segment.current === option.modelData.key
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: height / 2
                    color: option.active ? Theme.accent : "transparent"
                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                    Text {
                        anchors.centerIn: parent
                        text: option.modelData.label
                        color: option.active ? Theme.base : Theme.textDim
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                    }
                    StateLayer { onClicked: segment.picked(option.modelData.key) }
                }
            }
        }
    }

    // ---- Body -------------------------------------------------------------

    ColumnLayout {
        id: layout
        anchors.fill: parent
        anchors.margins: 18
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 6
            spacing: 8
            Text {
                text: Icons.volumeHigh
                font.family: Theme.fontIcon; font.pixelSize: 12
                color: Theme.accent
            }
            Text {
                text: "AUDIO"
                color: Theme.accentText
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Item { Layout.fillWidth: true }
            Text {
                text: levels.activeBluetoothMode
                    ? levels.activeBluetoothMode.description.toLowerCase() : ""
                color: Theme.textFaint
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
            }
        }

        // ---- Output card: device, its volume, and the picker ----
        // Output, input and every mixer row share one shape: a round glyph
        // that mutes, the name with its % on the right, the fader below.
        Tile {
            Layout.fillWidth: true
            Layout.preferredHeight: outputColumn.implicitHeight + (levels.earLive ? 28 : 0)

            ColumnLayout {
                id: outputColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 14
                anchors.rightMargin: 10
                spacing: 12

                // Same shape as the mic and mixer rows: mute glyph, name, fader.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: levels.earLive ? 48 : 76
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        radius: 20
                        color: levels.shellState.volumeMuted ? Theme.alpha(Theme.critical, 0.18) : Theme.accent
                        Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                        Text {
                            anchors.centerIn: parent
                            text: levels.sinkIsEar ? Icons.headphones
                                : Icons.volume(levels.shellState.volumePercent, levels.shellState.volumeMuted)
                            color: levels.shellState.volumeMuted ? Theme.critical : Theme.base
                            font.family: Theme.fontIcon; font.pixelSize: 16
                        }
                        StateLayer { onClicked: levels.shellState.adjustVolume("mute") }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        LevelHeading {
                            name: levels.sinkName
                            // Profile already sits in the header; the buds'
                            // line says what they are doing instead.
                            detail: {
                                if (levels.earLive && EarState.mode.length > 0)
                                    return EarState.mode === "nc" ? "NC · " + EarState.ncLevel
                                        : EarState.mode === "transparency" ? "transparency" : "noise control off";
                                return levels.activeBluetoothMode ? levels.activeBluetoothMode.description : "";
                            }
                            percent: levels.shellState.volumePercent
                            muted: levels.shellState.volumeMuted
                        }
                        Fader {
                            Layout.fillWidth: true
                            value: levels.shellState.volumePercent
                            muted: levels.shellState.volumeMuted
                            node: levels.open ? levels.sink : null
                            onMoved: value => levels.shellState.setVolume(value)
                        }
                    }

                    // Unfolds the earbuds' full controls (when they're the
                    // output) plus the other outputs and the Bluetooth profile.
                    Rectangle {
                        visible: levels.earLive || levels.sinks.length > 1 || levels.bluetoothModes.length > 0
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        radius: 15
                        color: levels.outputPickerOpen ? Theme.alpha(Theme.accent, 0.16) : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: Icons.chevron
                            rotation: levels.outputPickerOpen ? 270 : 90
                            color: levels.outputPickerOpen ? Theme.accent : Theme.textFaint
                            font.family: Theme.fontIcon; font.pixelSize: 10
                            Behavior on rotation { NumberAnimation { duration: Theme.motionMicro } }
                        }
                        StateLayer { onClicked: levels.outputPickerOpen = !levels.outputPickerOpen }
                    }
                }

                // The buds: both batteries, then the noise mode across the rest.
                RowLayout {
                    visible: levels.earLive
                    Layout.fillWidth: true
                    Layout.rightMargin: 40
                    spacing: 12

                    Repeater {
                        model: [
                            { "label": "L", "level": EarState.leftLevel },
                            { "label": "R", "level": EarState.rightLevel }
                        ]
                        RowLayout {
                            id: bud
                            required property var modelData
                            spacing: 6
                            Text {
                                text: bud.modelData.label
                                color: Theme.textFaint
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                            }
                            Item {
                                Layout.preferredWidth: 40
                                Layout.preferredHeight: 40
                                Ring {
                                    anchors.fill: parent
                                    value: bud.modelData.level >= 0 ? bud.modelData.level : null
                                    tone: bud.modelData.level >= 0 && bud.modelData.level <= 15 ? Theme.critical
                                        : bud.modelData.level >= 0 && bud.modelData.level <= 30 ? Theme.warn
                                        : Theme.accent
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: bud.modelData.level >= 0 ? bud.modelData.level : "—"
                                    color: Theme.text
                                    font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption; font.weight: Font.Bold
                                }
                            }
                        }
                    }

                    Segment {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        segmentHeight: 30
                        options: [
                            { "key": "nc", "label": "Noise cancelling" },
                            { "key": "transparency", "label": "Transparency" },
                            { "key": "off", "label": "Off" }
                        ]
                        current: EarState.mode
                        onPicked: key => EarState.setMode(key)
                    }
                }
            }
        }

        // ---- Picker (folded away by default) ----
        Tile {
            Layout.fillWidth: true
            Layout.preferredHeight: pickerColumn.implicitHeight + 20
            visible: levels.outputPickerOpen
            ColumnLayout {
                id: pickerColumn
                anchors.fill: parent
                anchors.margins: 12
                spacing: 2

                // ---- Earbuds: everything the phone app does ----
                ColumnLayout {
                    visible: levels.earLive
                    Layout.fillWidth: true
                    Layout.bottomMargin: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        visible: EarState.noiseCancelling
                        spacing: 10
                        Caption { text: "Strength"; Layout.preferredWidth: 92 }
                        Segment {
                            Layout.fillWidth: true
                            segmentHeight: 28
                            options: EarState.ncLevels.map(level => ({
                                "key": level, "label": level.charAt(0).toUpperCase() + level.slice(1) }))
                            current: EarState.anc
                            onPicked: key => EarState.setNcLevel(key)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Caption { text: "Equalizer"; Layout.preferredWidth: 92 }
                        Segment {
                            Layout.fillWidth: true
                            segmentHeight: 28
                            options: [
                                { "key": "balanced", "label": "Balanced" },
                                { "key": "bass", "label": "Bass" },
                                { "key": "treble", "label": "Treble" },
                                { "key": "voice", "label": "Voice" },
                                { "key": "custom", "label": "Custom" }
                            ]
                            current: EarState.eq
                            onPicked: key => EarState.setEq(key)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Caption { text: "Bass boost"; Layout.preferredWidth: 92 }
                        Segment {
                            Layout.fillWidth: true
                            segmentHeight: 28
                            options: [
                                { "key": "off", "label": "Off" },
                                { "key": "1", "label": "1" }, { "key": "2", "label": "2" },
                                { "key": "3", "label": "3" }, { "key": "4", "label": "4" },
                                { "key": "5", "label": "5" }
                            ]
                            current: EarState.bassEnabled ? String(EarState.bassLevel) : "off"
                            onPicked: key => key === "off"
                                ? EarState.setBass(false) : EarState.setBass(true, parseInt(key))
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 10
                        Text {
                            text: "Low latency"
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.Medium
                        }
                        Toggle {
                            checked: EarState.lowLatency
                            onToggled: EarState.setLowLatency(!EarState.lowLatency)
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "In-ear detection"
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.Medium
                        }
                        Toggle {
                            checked: EarState.inEar
                            onToggled: EarState.setInEar(!EarState.inEar)
                        }
                    }
                    Text {
                        visible: EarState.caseLevel >= 0 || EarState.firmware.length > 0
                        text: (EarState.caseLevel >= 0 ? "case " + EarState.caseLevel + "%" : "")
                            + (EarState.caseLevel >= 0 && EarState.firmware.length > 0 ? " · " : "")
                            + (EarState.firmware.length > 0 ? "fw " + EarState.firmware : "")
                        color: Theme.textFaint
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                    }
                    Rectangle {
                        visible: levels.sinks.length > 1 || levels.bluetoothModes.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        implicitHeight: 1
                        color: Theme.border
                    }
                }
                Repeater {
                    model: levels.sinks.length > 1 ? levels.sinks : []
                    Rectangle {
                        id: sinkRow
                        required property var modelData
                        readonly property bool active: Pipewire.defaultAudioSink === sinkRow.modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        radius: Theme.radiusMedium
                        color: sinkRow.active ? Theme.alpha(Theme.accent, 0.12) : "transparent"
                        Text {
                            anchors { left: parent.left; leftMargin: 10; right: sinkCheck.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            text: sinkRow.modelData.description || sinkRow.modelData.nickname || sinkRow.modelData.name
                            color: sinkRow.active ? Theme.accentText : Theme.textDim
                            elide: Text.ElideRight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                        }
                        Text {
                            id: sinkCheck
                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            visible: sinkRow.active
                            text: Icons.check
                            color: Theme.accent
                            font.family: Theme.fontIcon; font.pixelSize: 10
                        }
                        StateLayer {
                            onClicked: {
                                Pipewire.preferredDefaultAudioSink = sinkRow.modelData;
                                levels.outputPickerOpen = false;
                            }
                        }
                    }
                }
                // Codec-specific profiles collapsed into the two real choices.
                Segment {
                    visible: levels.bluetoothModes.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: levels.sinks.length > 1 ? 6 : 0
                    segmentHeight: 30
                    options: levels.bluetoothModes.map(mode => ({ "key": mode.name, "label": mode.description }))
                    current: levels.activeBluetoothMode ? levels.activeBluetoothMode.name : ""
                    onPicked: key => {
                        const mode = levels.bluetoothModes.find(candidate => candidate.name === key);
                        if (mode) levels.setBluetoothMode(mode);
                    }
                }
            }
        }

        // ---- Input card: the default microphone, its level, and the picker.
        // Clicking the mic glyph mutes it (red, struck, like the mixer).
        Tile {
            Layout.fillWidth: true
            Layout.preferredHeight: 76
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 10
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 40
                    radius: 20
                    color: levels.sourceMuted ? Theme.alpha(Theme.critical, 0.18) : Theme.accent
                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.motionMicro } }
                    Text {
                        anchors.centerIn: parent
                        text: levels.sourceMuted ? Icons.micOff : Icons.mic
                        color: levels.sourceMuted ? Theme.critical : Theme.base
                        font.family: Theme.fontIcon; font.pixelSize: 16
                    }
                    StateLayer {
                        onClicked: if (levels.source && levels.source.audio)
                            levels.source.audio.muted = !levels.source.audio.muted
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    LevelHeading {
                        name: levels.sourceName
                        percent: levels.sourcePercent
                        muted: levels.sourceMuted
                    }
                    Fader {
                        Layout.fillWidth: true
                        value: levels.sourcePercent
                        muted: levels.sourceMuted
                        node: levels.open ? levels.source : null
                        onMoved: value => {
                            if (levels.source && levels.source.audio)
                                levels.source.audio.volume = value / 100;
                        }
                    }
                }

                Rectangle {
                    visible: levels.sources.length > 1
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 15
                    color: levels.inputPickerOpen ? Theme.alpha(Theme.accent, 0.16) : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: Icons.chevron
                        rotation: levels.inputPickerOpen ? 270 : 90
                        color: levels.inputPickerOpen ? Theme.accent : Theme.textFaint
                        font.family: Theme.fontIcon; font.pixelSize: 10
                        Behavior on rotation { NumberAnimation { duration: Theme.motionMicro } }
                    }
                    StateLayer { onClicked: levels.inputPickerOpen = !levels.inputPickerOpen }
                }
            }
        }

        Tile {
            Layout.fillWidth: true
            Layout.preferredHeight: inputColumn.implicitHeight + 20
            visible: levels.inputPickerOpen
            ColumnLayout {
                id: inputColumn
                anchors.fill: parent
                anchors.margins: 12
                spacing: 2
                Repeater {
                    model: levels.sources
                    Rectangle {
                        id: sourceRow
                        required property var modelData
                        readonly property bool active: Pipewire.defaultAudioSource === sourceRow.modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        radius: Theme.radiusMedium
                        color: sourceRow.active ? Theme.alpha(Theme.accent, 0.12) : "transparent"
                        Text {
                            anchors { left: parent.left; leftMargin: 10; right: sourceCheck.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            text: sourceRow.modelData.description || sourceRow.modelData.nickname || sourceRow.modelData.name
                            color: sourceRow.active ? Theme.accentText : Theme.textDim
                            elide: Text.ElideRight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                        }
                        Text {
                            id: sourceCheck
                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            visible: sourceRow.active
                            text: Icons.check
                            color: Theme.accent
                            font.family: Theme.fontIcon; font.pixelSize: 10
                        }
                        StateLayer {
                            onClicked: {
                                Pipewire.preferredDefaultAudioSource = sourceRow.modelData;
                                levels.inputPickerOpen = false;
                            }
                        }
                    }
                }
            }
        }

        // ---- Screen brightness (laptop panel only) ----
        Tile {
            Layout.fillWidth: true
            Layout.preferredHeight: 76
            visible: levels.shellState.hasBacklight
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 12
                Rectangle {
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 40
                    radius: 20
                    color: Theme.accent
                    Text {
                        anchors.centerIn: parent
                        text: Icons.brightness
                        color: Theme.base
                        font.family: Theme.fontIcon; font.pixelSize: 16
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    LevelHeading {
                        name: "Brightness"
                        percent: levels.shellState.brightnessPercent
                    }
                    Fader {
                        Layout.fillWidth: true
                        value: levels.shellState.brightnessPercent
                        onMoved: value => levels.shellState.setBrightness(value)
                    }
                }
            }
        }

        // ---- Mixer: one row per playing app ----
        Tile {
            Layout.fillWidth: true
            Layout.preferredHeight: mixer.implicitHeight + 22
            visible: levels.streams.length > 0

            ColumnLayout {
                id: mixer
                anchors.fill: parent
                anchors.margins: 16
                anchors.leftMargin: 14
                anchors.topMargin: 12
                anchors.bottomMargin: 10
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 4
                    Caption { text: "Mixer"; color: Theme.text; font.pixelSize: Theme.fontBody }
                    Item { Layout.fillWidth: true }
                }

                Repeater {
                    model: levels.streams
                    delegate: Item {
                        id: stream
                        required property var modelData
                        readonly property var audio: stream.modelData.audio
                        readonly property var props: stream.modelData.properties || {}
                        readonly property string appName: props["application.name"]
                            || stream.modelData.description || stream.modelData.name || "Audio"
                        readonly property int percent: audio ? Math.round(audio.volume * 100) : 0
                        readonly property bool muted: !!(audio && audio.muted)
                        // Icon: what the stream says, else its desktop entry,
                        // else its binary name; empty falls back to a glyph.
                        readonly property string iconSource: levels.resolveIcon(props, appName)
                        // Backstop for the feedback-blip race: collapse once
                        // the properties arrive and identify it.
                        readonly property bool feedback: levels.isFeedbackNode(stream.modelData)
                        visible: !stream.feedback
                        Layout.fillWidth: true
                        Layout.preferredHeight: stream.feedback ? 0 : 58

                        function apply(next) {
                            if (stream.audio)
                                stream.audio.volume = Math.min(1, Math.max(0, next / 100));
                        }

                        RowLayout {
                            anchors.fill: parent
                            spacing: 12

                            // The icon is the mute switch.
                            Item {
                                Layout.preferredWidth: 40
                                Layout.preferredHeight: 40
                                Layout.alignment: Qt.AlignVCenter
                                Image {
                                    id: appIcon
                                    anchors.fill: parent
                                    visible: stream.iconSource.length > 0
                                    source: stream.iconSource
                                    sourceSize: Qt.size(72, 72)
                                    smooth: true
                                    opacity: stream.muted ? 0.4 : 1
                                    layer.enabled: stream.muted
                                    layer.effect: MultiEffect { saturation: -1 }
                                    Behavior on opacity { NumberAnimation { duration: Theme.durationEffects } }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    visible: stream.iconSource.length === 0
                                    radius: width / 2
                                    color: Theme.veil
                                    opacity: stream.muted ? 0.4 : 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: Icons.speaker
                                        color: stream.muted ? Theme.textDim : Theme.accent
                                        font.family: Theme.fontIcon; font.pixelSize: 16
                                    }
                                }
                                // Red strike, top right to bottom left, with a
                                // surface-coloured halo so it cuts the icon cleanly.
                                Rectangle {
                                    visible: stream.muted
                                    anchors.centerIn: parent
                                    width: 50; height: 7; radius: 3.5
                                    rotation: -45
                                    color: Theme.mix(Theme.bar, Theme.white, Theme.isLight ? 0 : 0.065)
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 48; height: 3; radius: 1.5
                                        color: Theme.critical
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (stream.audio) stream.audio.muted = !stream.audio.muted
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                LevelHeading {
                                    name: stream.appName
                                    percent: stream.percent
                                    muted: stream.muted
                                }
                                Fader {
                                    Layout.fillWidth: true
                                    value: stream.percent
                                    muted: stream.muted
                                    node: levels.open && !stream.feedback ? stream.modelData : null
                                    onMoved: value => stream.apply(value)
                                }
                            }
                        }
                    }
                }
            }
        }

        MediaControls { Layout.fillWidth: true }
    }

    Process {
        id: bluetoothProfileProcess
        command: ["pactl", "-f", "json", "list", "cards"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const cards = JSON.parse(text.trim() || "[]");
                    const modes = [];
                    for (const card of cards) {
                        if (!card.name || !card.name.startsWith("bluez_card.")) continue;
                        const available = Object.keys(card.profiles || {}).filter(name => {
                            const profile = card.profiles[name];
                            return name !== "off" && profile.available && profile.sinks > 0;
                        });
                        const a2dp = available.filter(name => name.startsWith("a2dp-"));
                        const headset = available.filter(name => name.startsWith("headset-head-unit"));
                        const best = names => names.sort((left, right) =>
                            card.profiles[right].priority - card.profiles[left].priority)[0];
                        if (a2dp.length > 0) modes.push({
                            "card": card.name,
                            "name": best(a2dp),
                            "description": "Headphones",
                            "active": (card.active_profile || "").startsWith("a2dp-")
                        });
                        if (headset.length > 0) modes.push({
                            "card": card.name,
                            "name": best(headset),
                            "description": "Headset (mic)",
                            "active": (card.active_profile || "").startsWith("headset-head-unit")
                        });
                    }
                    levels.bluetoothModes = modes;
                } catch (error) {
                    levels.bluetoothModes = [];
                }
            }
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: levels.open
        onTriggered: levels.refreshBluetoothProfiles()
    }
}
