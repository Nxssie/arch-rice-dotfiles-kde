import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower

// The machine at a glance. CPU is
// the first hero: a load ring and a big temperature, RAM as a thick bar
// underneath. The second hero is what this machine has: the GPU (theseus,
// NVIDIA: load, temperature, VRAM) or the battery (laptop: charge ring, draw,
// the two packs), plus the power profile row on a laptop. Then the disk, and
// the last ten minutes of load. Every thing keeps one colour across rings,
// bars and graph, so nothing needs a legend to be told apart.
Popover {
    id: system
    required property var shellState

    open: shell.systemOpen
    cardWidth: 620
    cardHeight: layout.implicitHeight + 36

    readonly property color cpuTone: Theme.accent
    readonly property color gpuTone: "#5fc48a"
    readonly property color memoryTone: "#b08ee8"
    readonly property color diskTone: "#e3b363"

    // Amber from 70 °C, red from 85 °C; below that a temperature is not news.
    function temperatureTone(celsius) {
        return celsius >= 85 ? Theme.critical : celsius >= 70 ? Theme.warn : Theme.text;
    }
    function gigabytes(mebibytes) { return (mebibytes / 1024).toFixed(1); }

    readonly property int batteryPercent: shellState.batteryPercent
    readonly property color batteryTone: shellState.batteryCharging ? Theme.ok
        : batteryPercent >= 0 && batteryPercent <= 15 ? Theme.critical
        : batteryPercent >= 0 && batteryPercent <= 30 ? Theme.warn : Theme.accent
    readonly property var cellInternal: shellState.batteryCells.find(cell => cell.name === "BAT0") || null
    readonly property var cellExternal: shellState.batteryCells.find(cell => cell.name === "BAT1") || null

    // ---- Parts ------------------------------------------------------------

    // (MeterBar.qml is the thick rounded bar used for memory and disk.)

    // CPU or GPU: ring with the load, the temperature big beside it.
    component Hero: Platter {
        id: hero
        property string label: ""
        property string model: ""
        property color tone: Theme.accent
        property var load: null          // % or null when unknown
        property int temperature: -1
        property string extra: ""
        property string memoryLabel: ""
        property string memoryFigure: ""
        property real memoryValue: 0
        property color memoryTone: Theme.accent
        // Inline components cannot see the panel's id, so the tone rule
        // is repeated here rather than called on `system`.
        readonly property color temperatureTone: temperature >= 85 ? Theme.critical
            : temperature >= 70 ? Theme.warn : Theme.text
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.preferredHeight: heroColumn.implicitHeight + 32

        ColumnLayout {
            id: heroColumn
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    width: 8; height: 8; radius: 4
                    color: hero.tone
                }
                Text {
                    text: hero.label
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Bold
                }
                Text {
                    Layout.fillWidth: true
                    text: hero.model
                    elide: Text.ElideRight
                    color: Theme.textFaint
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                Item {
                    Layout.preferredWidth: 96; Layout.preferredHeight: 96
                    Ring {
                        anchors.fill: parent
                        value: hero.load
                        tone: hero.tone
                        thickness: 9
                        glow: true
                    }
                    Text {
                        anchors.centerIn: parent
                        textFormat: Text.RichText
                        text: hero.load === null ? "--"
                            : hero.load + "<span style='font-size:13px; color:" + Theme.textDim + "'>%</span>"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: 26; font.weight: Font.ExtraBold
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Row {
                        spacing: 5
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: ""   // thermometer
                            color: Theme.textDim
                            font.family: Theme.fontIcon; font.pixelSize: Theme.fontCaption
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "TEMP"
                            color: Theme.textDim
                            font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1
                        }
                    }
                    Text {
                        textFormat: Text.RichText
                        text: hero.temperature < 0 ? "--"
                            : hero.temperature + "<span style='font-size:16px'>°C</span>"
                        color: hero.temperatureTone
                        font.family: Theme.fontSans; font.pixelSize: 34; font.weight: Font.ExtraBold
                        Behavior on color { ColorAnimation { duration: Theme.durationEffects } }
                    }
                    Text {
                        text: hero.extra
                        color: Theme.textFaint
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 7
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: hero.memoryLabel
                        color: Theme.textDim
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: hero.memoryFigure
                        color: Theme.text
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                    }
                }
                MeterBar { Layout.fillWidth: true; value: hero.memoryValue; tone: hero.memoryTone }
            }
        }
    }

    // ---- Body -------------------------------------------------------------

    ColumnLayout {
        id: layout
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            spacing: 8
            Text {
                text: Icons.cpu
                font.family: Theme.fontIcon; font.pixelSize: 12
                color: Theme.accent
            }
            Text {
                text: "SYSTEM"
                color: Theme.accentText
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Item { Layout.fillWidth: true }
            Text {
                text: system.shellState.uptime.length > 0 ? "up " + system.shellState.uptime : ""
                color: Theme.textFaint
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Hero {
                label: "CPU"
                model: system.shellState.cpuModel
                tone: system.cpuTone
                load: system.shellState.cpuPercent
                temperature: system.shellState.cpuTemperature
                extra: {
                    const load = (system.shellState.loadAverage || "").trim().split(/\s+/);
                    return load.length >= 1 && load[0] ? "load " + load[0] : "";
                }
                memoryLabel: "RAM"
                memoryFigure: system.shellState.memoryTotalGb > 0
                    ? system.shellState.memoryUsedGb.toFixed(1) + " / " + Math.round(system.shellState.memoryTotalGb) + " GB" : "--"
                memoryValue: system.shellState.memoryPercent
                memoryTone: system.memoryTone
            }
            Hero {
                visible: system.shellState.hasGpu
                label: "GPU"
                model: system.shellState.gpuName
                tone: system.gpuTone
                load: system.shellState.gpuAvailable ? system.shellState.gpuPercent : null
                temperature: system.shellState.gpuAvailable ? system.shellState.gpuTemperature : -1
                extra: system.shellState.gpuAvailable ? Math.round(system.shellState.gpuPower) + " W" : ""
                memoryLabel: "VRAM"
                memoryFigure: system.shellState.gpuAvailable
                    ? system.gigabytes(system.shellState.gpuMemoryUsed) + " / "
                      + Math.round(system.shellState.gpuMemoryTotal / 1024) + " GB" : "--"
                memoryValue: system.shellState.gpuMemoryPercent
                memoryTone: system.memoryTone
            }

            // Laptop: the battery in the GPU's place. Ring = charge, the big
            // figure = watts flowing (draw or charge rate), then the packs.
            Platter {
                id: batteryHero
                visible: system.shellState.hasSystemBattery
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                Layout.preferredHeight: batteryColumn.implicitHeight + 32

                ColumnLayout {
                    id: batteryColumn
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            width: 8; height: 8; radius: 4
                            color: system.batteryTone
                        }
                        Text {
                            text: "Battery"
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Bold
                        }
                        Text {
                            Layout.fillWidth: true
                            text: {
                                const runtime = system.shellState.batteryRuntimeText();
                                if (system.shellState.acOnline && !system.shellState.batteryCharging)
                                    return system.batteryPercent >= 100 || system.shellState.batteryStatus === "Full"
                                        ? "full" : "plugged in";
                                return runtime || (system.shellState.batteryStatus || "").toLowerCase();
                            }
                            elide: Text.ElideRight
                            color: Theme.textFaint
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16
                        Item {
                            Layout.preferredWidth: 96; Layout.preferredHeight: 96
                            Ring {
                                anchors.fill: parent
                                value: system.batteryPercent >= 0 ? system.batteryPercent : null
                                tone: system.batteryTone
                                thickness: 9
                                glow: true
                            }
                            Text {
                                anchors.centerIn: parent
                                textFormat: Text.RichText
                                text: system.batteryPercent < 0 ? "--"
                                    : system.batteryPercent + "<span style='font-size:13px; color:" + Theme.textDim + "'>%</span>"
                                color: Theme.text
                                font.family: Theme.fontSans; font.pixelSize: 26; font.weight: Font.ExtraBold
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                text: system.shellState.batteryCharging ? "CHARGE" : "DRAW"
                                color: Theme.textDim
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1
                            }
                            Text {
                                textFormat: Text.RichText
                                text: system.shellState.batteryPower > 0
                                    ? (system.shellState.batteryPower / 1000000).toFixed(1) + "<span style='font-size:16px'> W</span>"
                                    : "--"
                                color: Theme.text
                                font.family: Theme.fontSans; font.pixelSize: 34; font.weight: Font.ExtraBold
                            }
                            Text {
                                text: !system.shellState.batteryCharging && system.shellState.batteryPowerBaseline >= 0
                                    ? system.shellState.batteryPowerBaseline.toFixed(1) + " W base" : ""
                                color: Theme.textFaint
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                            }
                        }
                    }

                    // The two packs (T480: internal BAT0, removable BAT1).
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Repeater {
                            model: [
                                { "label": "External", "cell": system.cellExternal },
                                { "label": "Internal", "cell": system.cellInternal }
                            ].filter(entry => entry.cell !== null)
                            ColumnLayout {
                                id: pack
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: 7
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: pack.modelData.label
                                        color: Theme.textDim
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: pack.modelData.cell.percent + "%"
                                        color: Theme.text
                                        font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                                    }
                                }
                                MeterBar { Layout.fillWidth: true; value: pack.modelData.cell.percent; tone: system.batteryTone }
                            }
                        }
                    }
                }
            }
        }

        // ---- Power profile (laptop): one segmented control ----
        // PowerProfiles.profile reads correctly but assigning to it does
        // nothing, so the write goes over D-Bus via shellState. Only works
        // from the seat session (polkit), not from a shell restarted over SSH.
        // In a Loader: touching PowerProfiles starts the power-profiles
        // client, which only warns on a machine without one (theseus).
        Loader {
            Layout.fillWidth: true
            active: system.shellState.hasSystemBattery
            visible: active
            sourceComponent: RowLayout {
                visible: PowerProfiles.hasPerformanceProfile || PowerProfiles.profile !== undefined
                spacing: 10
                Repeater {
                    model: [
                        { "label": "Saver", "glyph": Icons.leaf, "value": PowerProfile.PowerSaver, "id": "power-saver" },
                        { "label": "Balanced", "glyph": Icons.scale, "value": PowerProfile.Balanced, "id": "balanced" },
                        { "label": "Performance", "glyph": Icons.bolt, "value": PowerProfile.Performance, "id": "performance" }
                    ]
                    Platter {
                        id: profileChip
                        required property var modelData
                        readonly property bool active: PowerProfiles.profile === profileChip.modelData.value
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 50
                        StateLayer {
                            radius: profileChip.radius
                            onClicked: system.shellState.setPowerProfile(profileChip.modelData.id, true)
                        }
                        Row {
                            anchors.centerIn: parent
                            spacing: 10
                            RoundToggle {
                                anchors.verticalCenter: parent.verticalCenter
                                diameter: 30
                                glyph: profileChip.modelData.glyph
                                on: profileChip.active
                                onClicked: system.shellState.setPowerProfile(profileChip.modelData.id, true)
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: profileChip.modelData.label
                                color: profileChip.active ? Theme.text : Theme.textDim
                                font.family: Theme.fontSans; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                        }
                    }
                }
            }
        }

        // ---- Disk ----
        Platter {
            Layout.fillWidth: true
            Layout.preferredHeight: 52
            RowLayout {
                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                spacing: 12
                Text {
                    text: ""   // hdd
                    color: system.diskTone
                    font.family: Theme.fontIcon; font.pixelSize: 14
                }
                Text {
                    text: "Disk"
                    color: Theme.textDim
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                }
                MeterBar {
                    Layout.fillWidth: true
                    value: system.shellState.diskPercent
                    tone: system.diskTone
                }
                Text {
                    text: (system.shellState.diskDetail || "--").replace(/G\b/g, "").replace(" of ", " / ") + " GB"
                    color: Theme.text
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                }
                Row {
                    visible: system.shellState.diskTemperature >= 0
                    spacing: 4
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: ""
                        color: Theme.textDim
                        font.family: Theme.fontIcon; font.pixelSize: 12
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: system.shellState.diskTemperature + "°"
                        color: system.temperatureTone(system.shellState.diskTemperature)
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                    }
                }
            }
        }

        // ---- Fans: profile, what is driving them, and each one's speed ----
        Platter {
            id: fansPlatter
            readonly property var fans: system.shellState.fans
            // The pick shows at once; the service confirms it within 2 s.
            property string picked: ""
            readonly property string profile: picked || (fans ? fans.profile : "")
            onFansChanged: if (fans && fans.profile === picked) picked = ""
            visible: fans !== null
            Layout.fillWidth: true
            Layout.preferredHeight: fansColumn.implicitHeight + 28
            Timer {
                interval: 2000; repeat: true; triggeredOnStart: true
                running: system.effectiveOpen
                onTriggered: system.shellState.refreshFans()
            }
            Timer { id: pickTimeout; interval: 6000; onTriggered: fansPlatter.picked = "" }

            ColumnLayout {
                id: fansColumn
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "Fans"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: {
                            const f = fansPlatter.fans;
                            if (!f) return "";
                            if (f.error) return "sensor lost, safe speed";
                            if (f.profile === "max") return "fixed at full speed";
                            return f.driver ? "following " + f.driver + ", " + f.temps[f.driver] + "°" : "at their lowest";
                        }
                        color: fansPlatter.fans && fansPlatter.fans.error ? Theme.warn : Theme.textFaint
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                    }
                    Repeater {
                        model: ["quiet", "cool", "max"]
                        HeaderButton {
                            required property string modelData
                            label: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                            active: fansPlatter.profile === modelData
                            onTriggered: {
                                fansPlatter.picked = modelData;
                                pickTimeout.restart();
                                system.shellState.setFanProfile(modelData);
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14
                    Repeater {
                        // By count, not by the array: that is new on every poll and
                        // would rebuild the cells, refilling the bars from zero.
                        model: fansPlatter.fans ? fansPlatter.fans.fans.length : 0
                        ColumnLayout {
                            id: fanCell
                            required property int index
                            readonly property var fan: (fansPlatter.fans && fansPlatter.fans.fans[index])
                                || { name: "", percent: 0, rpm: null }
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            spacing: 6
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: fanCell.fan.name
                                    color: Theme.textDim
                                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                                }
                                Text {
                                    text: fanCell.fan.percent + "%"
                                    color: Theme.textFaint
                                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                                }
                            }
                            MeterBar {
                                Layout.fillWidth: true
                                implicitHeight: 6
                                value: fanCell.fan.percent
                                tone: fanCell.fan.name === "GPU" ? system.gpuTone : Theme.accent
                            }
                            Text {
                                text: fanCell.fan.rpm === null ? "--"
                                    : fanCell.fan.rpm === 0 ? "stopped" : fanCell.fan.rpm + " rpm"
                                color: Theme.text
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                            }
                        }
                    }
                }
            }
        }

        // ---- Load graph: CPU (and GPU), last 10 min ----
        Platter {
            Layout.fillWidth: true
            Layout.preferredHeight: 140

            RowLayout {
                id: graphHeader
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 8
                Text {
                    text: "Last 10 min"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                Rectangle { width: 12; height: 4; radius: 2; color: system.cpuTone; Layout.alignment: Qt.AlignVCenter }
                Text {
                    text: "CPU"
                    color: Theme.textDim
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                }
                Rectangle { visible: system.shellState.hasGpu; width: 12; height: 4; radius: 2; color: system.gpuTone; Layout.alignment: Qt.AlignVCenter; Layout.leftMargin: 6 }
                Text {
                    visible: system.shellState.hasGpu
                    text: "GPU"
                    color: Theme.textDim
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
                }
            }

            Canvas {
                id: loadGraph
                anchors { left: parent.left; right: parent.right; top: graphHeader.bottom; bottom: parent.bottom }
                anchors.margins: 14
                anchors.topMargin: 10

                // 240 raw samples of 2.5 s jitter like a saw blade. Average
                // them into buckets of 6 (15 s) and draw a curve through the
                // midpoints: the shape of the last ten minutes, not the noise.
                readonly property int bucket: 6
                function averaged(samples) {
                    const points = [];
                    const offset = 240 - samples.length;
                    for (let start = 0; start < samples.length; start += bucket) {
                        const slice = samples.slice(start, start + bucket);
                        const mean = slice.reduce((sum, value) => sum + value, 0) / slice.length;
                        const middle = offset + start + (slice.length - 1) / 2;
                        points.push({ x: width * middle / 239, y: height - Math.min(100, mean) / 100 * (height - 2) - 1 });
                    }
                    return points;
                }
                function trace(context, points) {
                    context.moveTo(points[0].x, points[0].y);
                    for (let index = 1; index < points.length - 1; index++) {
                        const midX = (points[index].x + points[index + 1].x) / 2;
                        const midY = (points[index].y + points[index + 1].y) / 2;
                        context.quadraticCurveTo(points[index].x, points[index].y, midX, midY);
                    }
                    const last = points[points.length - 1];
                    context.lineTo(last.x, last.y);
                }
                function plot(context, samples, tone) {
                    if (samples.length < bucket * 2) return;
                    const points = averaged(samples);
                    context.beginPath();
                    trace(context, points);
                    context.lineTo(points[points.length - 1].x, height);
                    context.lineTo(points[0].x, height);
                    context.closePath();
                    const fill = context.createLinearGradient(0, 0, 0, height);
                    fill.addColorStop(0, Theme.alpha(tone, 0.32));
                    fill.addColorStop(1, Theme.alpha(tone, 0.02));
                    context.fillStyle = fill;
                    context.fill();
                    context.beginPath();
                    trace(context, points);
                    context.strokeStyle = tone;
                    context.lineWidth = 2.2;
                    context.lineJoin = "round";
                    context.lineCap = "round";
                    context.stroke();
                }
                onPaint: {
                    const context = getContext("2d");
                    context.clearRect(0, 0, width, height);
                    plot(context, system.shellState.gpuHistory, system.gpuTone);
                    plot(context, system.shellState.cpuHistory, system.cpuTone);
                }
                Connections {
                    target: system.shellState
                    function onCpuHistoryChanged() { if (system.open) loadGraph.requestPaint(); }
                    function onGpuHistoryChanged() { if (system.open) loadGraph.requestPaint(); }
                }
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
            }
        }
    }
    onOpenChanged: if (open) loadGraph.requestPaint()
}
