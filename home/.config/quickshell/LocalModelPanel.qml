import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Local model: an LLM server on the GPU, behind owner-specific systemd units.
// systemd holds a socket on 127.0.0.1:18747; the first request loads the
// engine (~10 GB of VRAM) and it unloads itself after 10 idle minutes. This
// panel only talks to systemd, never to the endpoint: a probe would count as
// a request and wake the model.
// Exception: while the engine is already loaded and the panel is open, it
// reads /metrics from the engine port (18746) directly. That bypasses the
// socket proxy on 18747, so it never wakes the model nor resets its 10-minute
// idle timer.
Popover {
    id: localModel
    required property var shellState

    open: shell.localModelOpen
    cardWidth: 400
    cardHeight: Math.ceil(column.implicitHeight + 36)

    onOpened: { shellState.refreshLocalModel(); shellState.refreshLocalModelName(); }

    readonly property string state: shellState.localModelState
    readonly property bool enabled: shellState.localModelEnabled

    // One word and one short line per state; nothing else on the card.
    readonly property var stateInfo: ({
        "loaded":    { "label": "Loaded",    "tone": Theme.ok,       "detail": "" },
        "loading":   { "label": "Loading",   "tone": Theme.warn,     "detail": shellState.localModelName + " · reading weights into VRAM" },
        "unloading": { "label": "Unloading", "tone": Theme.warn,     "detail": shellState.localModelName + " · freeing the GPU" },
        "standby":   { "label": "Standby",   "tone": Theme.text,     "detail": shellState.localModelName + " · loads on demand" },
        "failed":    { "label": "Failed",    "tone": Theme.critical, "detail": shellState.localModelName + " · see engine.log" },
        "off":       { "label": "Off",       "tone": Theme.textDim,  "detail": shellState.localModelName + " · switched off" }
    })
    readonly property var info: stateInfo[state] || stateInfo.off
    readonly property bool loaded: state === "loaded"
    readonly property color glyphTone: loaded ? Theme.ok
        : state === "loading" || state === "unloading" ? Theme.warn
        : state === "failed" ? Theme.critical : Theme.textDim

    function gigabytes(mebibytes) { return (mebibytes / 1024).toFixed(1); }

    // ---- Live metrics (engine /metrics on 18746, only while open + loaded) ----
    property var live: null      // metrics.live
    property var last: null      // metrics.requests[0]: the last finished turn
    property var prefillHistory: []     // metrics.history: one value a second, last 60 s
    property var generationHistory: []
    readonly property bool polling: effectiveOpen && loaded
    onPollingChanged: if (!polling) { live = null; last = null; prefillHistory = []; generationHistory = []; }
    Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running: localModel.polling
        onTriggered: if (!metricsProcess.running) metricsProcess.running = true
    }
    Process {
        id: metricsProcess
        command: ["sh", "-c", "curl --noproxy '*' -fsS -m 1 http://127.0.0.1:18746/metrics"
                  + " | jq -c '{live, last: .requests[0], pf: .history.prefill_tok_s_mean, gen: .history.tok_s}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!localModel.polling) return;
                try {
                    const m = JSON.parse(text);
                    localModel.live = m.live || null;
                    localModel.last = m.last || null;
                    localModel.prefillHistory = m.pf || [];
                    localModel.generationHistory = m.gen || [];
                } catch (e) { localModel.live = null; }
            }
        }
    }
    readonly property string liveState: live ? (live.state || "idle") : ""
    readonly property bool reading: liveState === "reading"
    readonly property bool generating: liveState === "generating"

    function num(n) { return n === null || n === undefined ? "–" : Number(n).toLocaleString(Qt.locale("en_US"), "f", 0); }
    function rate(n) { return n === null || n === undefined || n <= 0 ? "–" : Number(n).toFixed(1); }
    function kilo(n) {
        if (n === null || n === undefined) return "–";
        return n < 1000 ? String(n) : (n / 1000).toFixed(1) + "k";
    }
    function duration(s) {
        if (s === null || s === undefined || !isFinite(s)) return "";
        s = Math.round(s);
        return s < 60 ? s + " s" : Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }
    readonly property real readFraction: reading && live.prompt_total ? live.prompt_read / live.prompt_total : 0
    readonly property string readEta: reading && live.prefill_tok_s_mean > 0 && live.prompt_total
        ? duration((live.prompt_total - live.prompt_read) / live.prefill_tok_s_mean) : ""

    property bool urlCopied: false
    function copyUrl() {
        Quickshell.execDetached(["wl-copy", "--", shellState.localModelUrl]);
        urlCopied = true;
        urlCopiedTimer.restart();
    }
    Timer { id: urlCopiedTimer; interval: 1200; onTriggered: localModel.urlCopied = false }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 12

        // ---- State tile: the whole tile is the state, the switch sits on it ----
        Platter {
            Layout.fillWidth: true
            Layout.preferredHeight: 96
            color: localModel.loaded ? Theme.alpha(Theme.ok, 0.12) : Theme.platter
            Behavior on color { ColorAnimation { duration: Theme.durationEffects } }

            RowLayout {
                anchors { fill: parent; leftMargin: 20; rightMargin: 18 }
                spacing: 16
                Text {
                    text: Icons.localModel
                    color: localModel.glyphTone
                    font.family: Theme.fontIcon; font.pixelSize: 34
                    Behavior on color { ColorAnimation { duration: Theme.durationEffects } }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: localModel.info.label
                        color: localModel.info.tone
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontHeading + 2; font.weight: Font.Bold
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: localModel.loaded && localModel.shellState.gpuAvailable
                            ? localModel.shellState.localModelName + " · " + localModel.gigabytes(localModel.shellState.gpuMemoryUsed) + " GB VRAM"
                            : localModel.info.detail
                        color: Theme.textDim
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                    }
                }
                Toggle {
                    checked: localModel.enabled
                    onToggled: localModel.shellState.setLocalModelEnabled(!localModel.enabled)
                }
            }
        }

        // ---- Rates: Prefill and Generation side by side, each with the
        // engine's last 60 s. The phase running is lit; the other shows the
        // last turn's figure, dimmed. Idle: both dimmed, last turn's figures.
        RowLayout {
            visible: localModel.polling && localModel.live !== null
            Layout.fillWidth: true
            spacing: 10

            LocalModelRate {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                label: "Prefill"
                tone: Theme.warn
                active: localModel.reading
                samples: localModel.prefillHistory
                rate: localModel.reading ? (localModel.live.prefill_tok_s_mean || -1)
                    : localModel.last ? (localModel.last.prefill_tok_s || -1) : -1
                progress: localModel.reading && localModel.live.prompt_total ? localModel.readFraction : -1
                footer: localModel.reading
                    ? (localModel.live.prompt_total
                        ? localModel.kilo(localModel.live.prompt_read) + " / " + localModel.kilo(localModel.live.prompt_total)
                          + (localModel.readEta ? " · " + localModel.readEta + " left" : "")
                        : localModel.kilo(localModel.live.prompt_tokens) + " tok")
                    : localModel.last
                        ? localModel.kilo(localModel.last.prompt_tokens) + " tok · " + localModel.kilo(localModel.last.reused) + " reused"
                        : "no turns yet"
            }
            LocalModelRate {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                label: "Generation"
                tone: Theme.ok
                active: localModel.generating
                samples: localModel.generationHistory
                rate: localModel.generating ? (localModel.live.tok_s || -1)
                    : localModel.last ? (localModel.last.decode_tok_s || -1) : -1
                footer: localModel.generating
                    ? localModel.num(localModel.live.generated) + " tok written"
                    : localModel.last
                        ? (localModel.last.finish === "cancel" ? "cancelled" : "last turn · " + localModel.num(localModel.last.output_tokens) + " tok")
                        : "no turns yet"
            }
        }

        // ---- Endpoint (click to copy), and Unload while it holds the GPU ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Platter {
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: localModel.copyUrl()
                }
                RowLayout {
                    anchors { fill: parent; leftMargin: 16; rightMargin: 14 }
                    spacing: 8
                    Text {
                        text: "API"
                        color: Theme.textDim
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: localModel.urlCopied ? "Copied" : localModel.shellState.localModelUrl.replace(/^https?:\/\//, "")
                        color: localModel.urlCopied ? Theme.ok : Theme.accentText
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
                    }
                    Text {
                        text: localModel.urlCopied ? "\uf00c" : "\uf0c5"   // check / copy
                        color: localModel.urlCopied ? Theme.ok : Theme.textFaint
                        font.family: Theme.fontIcon; font.pixelSize: 11
                    }
                }
            }
            Platter {
                visible: localModel.loaded || localModel.state === "loading"
                Layout.preferredWidth: unloadLabel.implicitWidth + 32
                Layout.preferredHeight: 46
                Text {
                    id: unloadLabel
                    anchors.centerIn: parent
                    text: "Unload"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                }
                StateLayer { onClicked: localModel.shellState.unloadLocalModel() }
            }
        }
    }
}
