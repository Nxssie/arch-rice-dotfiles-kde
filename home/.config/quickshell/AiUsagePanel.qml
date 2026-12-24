import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import "AiUsagePace.js" as Pace

Popover {
    id: usage
    required property var shellState

    readonly property var providers: Hyperion.aiProviders
    property double now: Date.now()

    // Every provider gets a ring tile, main plans first.
    readonly property var preferredOrder: ["claude", "codex", "gemini", "claude (antigravity)", "opencode go", "glm", "nan"]
    readonly property var orderedProviders: providers
        .map((provider, index) => ({ provider, index }))
        .sort((a, b) => rankOf(a) - rankOf(b) || a.index - b.index)
        .map(entry => entry.provider)
    // A third "mo" key row appears on every tile (dimmed where absent) as
    // soon as any provider reports a month, so tiles stay the same shape.
    readonly property bool anyMonthly: orderedProviders.some(p => !!windowFor(p, "monthly"))
    // Pay-as-you-go balances (OpenCode Zen): a key row, never a ring.
    readonly property bool anyCredits: orderedProviders.some(p => !!creditOf(p))

    // One row: widen past six columns when an extra provider shows up.
    readonly property int columns: Math.max(6, orderedProviders.length)
    readonly property int tileSpacing: 10
    readonly property int ringSize: 112

    // Everything under the heading scrolls together, so on a short screen
    // the graph and free models never squeeze the provider tiles away.
    readonly property int chromeHeight: 36 + heading.implicitHeight + 12
    readonly property int naturalHeight: chromeHeight + content.implicitHeight

    open: shell.aiOpen
    centred: true
    cardWidth: Math.min(190 * columns, Math.max(0, width - border * 2))
    cardHeight: Math.min(naturalHeight, Math.max(0, height - barHeight - border * 2))
    onOpened: {
        now = Date.now();
        if (now - Hyperion.aiSpendLoadedAt > 60000) Hyperion.refreshAiSpend();
    }

    Timer {
        interval: 30000
        running: usage.effectiveOpen
        repeat: true
        onTriggered: usage.now = Date.now()
    }

    function nameOf(provider) { return (provider.name || "").toLowerCase(); }

    function rankOf(entry) {
        const index = preferredOrder.indexOf(nameOf(entry.provider));
        return index < 0 ? preferredOrder.length : index;
    }

    function slotOf(window) {
        const label = (window.label || "").toLowerCase();
        if (label === "monthly" || window.windowSeconds === 2592000) return "monthly";
        if (label === "weekly" || label === "7 days" || window.windowSeconds === 604800) return "weekly";
        if (label === "5 hours" || window.windowSeconds === 18000) return "short";
        return null;
    }

    function windowFor(provider, key) {
        return (provider.windows || []).find(window => slotOf(window) === key) || null;
    }

    function creditOf(provider) {
        return (provider.credits || [])[0] || null;
    }

    // No provider tells us the balance, so the spend leads: $0.17, $14.2,
    // $142; the configured budget follows as "/ $20". Plain % used when the
    // cap isn't in dollars.
    function money(v) {
        return "$" + (v >= 100 ? Math.round(v) : v.toFixed(v >= 10 ? 1 : 2));
    }
    function dollarCap(credit) {
        return credit && credit.unit === "$" && credit.limit > 0;
    }
    function creditText(credit) {
        if (!credit) return "—";
        if (!dollarCap(credit)) return Math.round(credit.usedPercent) + "%";
        return money(credit.limit * credit.usedPercent / 100);
    }
    function creditCap(credit) {
        return dollarCap(credit) ? "/ " + money(credit.limit).replace(/\.0+$/, "") : "";
    }

    // Service status, from the providers' public status pages.
    readonly property var issues: (Hyperion.aiStatus && Hyperion.aiStatus.issues) || []
    function statusOf(provider) {
        const all = (Hyperion.aiStatus && Hyperion.aiStatus.providers) || {};
        return all[provider.name] || null;
    }
    function statusTone(level) {
        return level === "ok" ? Theme.ok : level === "degraded" ? Theme.warn
            : level === "down" ? Theme.critical : Theme.textFaint;
    }
    function issueText(issue) {
        const reasons = { errors: "errors", upstream: "upstream errors", latency: "slow responses", availability: "unavailable" };
        const what = (reasons[issue.reason] || issue.reason || (issue.level === "down" ? "outage" : "degraded"))
            + (issue.models.length ? " in " + issue.models.join(", ") : "");
        const minutes = Math.floor((now - new Date(issue.since || "").getTime()) / 60000);
        const age = !(minutes >= 1) ? "" : minutes < 60 ? minutes + "m"
            : minutes < 1440 ? Math.floor(minutes / 60) + "h" : Math.floor(minutes / 1440) + "d";
        return issue.service + " · " + what + (age ? " · for " + age : "");
    }
    // launch-here: a browser started from here must outlive the shell.
    function openPage(url) {
        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/launch-here", "xdg-open", url]);
        shell.closePanels();
    }

    readonly property var slotShort: ({ short: "5 h", weekly: "Week", monthly: "Month" })

    // Outer ring: the long window (week, else month). Inner ring: always 5h.
    // One window → one ring, and it's the thick outer one: a lone 5h (GLM)
    // moves out, and a missing inner window draws no empty track.
    function outerOf(provider) {
        return windowFor(provider, "weekly") || windowFor(provider, "monthly")
            || windowFor(provider, "short");
    }
    function innerOf(provider) {
        const outer = outerOf(provider);
        return outer && slotOf(outer) === "short" ? null : windowFor(provider, "short");
    }

    // Compact so the key's columns stay fixed: 45m, 1h30, 23h, 4d17h, 6d.
    function compactReset(window) {
        const target = new Date(window && window.resetsAt || "").getTime();
        if (!isFinite(target)) return "—";
        const minutes = Math.ceil((target - now) / 60000);
        if (minutes <= 0) return "now";
        if (minutes < 60) return minutes + "m";
        if (minutes < 600) {
            const m = minutes % 60;
            return Math.floor(minutes / 60) + "h" + (m ? String(m).padStart(2, "0") : "");
        }
        const hours = Math.round(minutes / 60);
        if (hours < 24) return hours + "h";
        const d = Math.floor(hours / 24), h = hours % 24;
        return d + "d" + (h && d < 10 ? h + "h" : "");
    }

    function remainingOf(window) {
        if (!window || typeof window.usedPercent !== "number" || !isFinite(window.usedPercent)) return null;
        return Math.round(Math.max(0, Math.min(100, 100 - window.usedPercent)));
    }

    function paceOf(window) {
        return window ? Pace.paceMarkerPercent(window.windowSeconds, window.resetsAt, now) : null;
    }

    function ringTone(remaining) {
        if (remaining === null) return Theme.textFaint;
        if (remaining <= 10) return Theme.critical;
        if (remaining <= 30) return Theme.warn;
        return Theme.accent;
    }
    function textTone(remaining) {
        return remaining !== null && remaining <= 30 ? ringTone(remaining) : Theme.text;
    }

    component Glyph: Text {
        color: Theme.accentText
        font.family: Theme.fontIcon
        font.pixelSize: 16
    }

    component Label: Text {
        color: Theme.textDim
        font.family: Theme.fontSans
        font.pixelSize: Theme.fontBody
        elide: Text.ElideRight
    }

    // One circular gauge: dark track, arc for % left, red pace tick.
    component Arc: Item {
        id: arc
        property var remaining: null
        property var pace: null
        property real radius: 40
        property real thickness: 10
        property color tone: Theme.accent
        property real sweep: remaining === null ? 0 : 360 * remaining / 100
        Behavior on sweep { NumberAnimation { duration: Theme.durationSpatial; easing.type: Easing.OutCubic } }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: Theme.alpha(Theme.black, 0.28)
                strokeWidth: arc.thickness
                PathAngleArc {
                    centerX: arc.width / 2; centerY: arc.height / 2
                    radiusX: arc.radius; radiusY: arc.radius
                    startAngle: 0; sweepAngle: 360
                }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: arc.sweep > 0 ? arc.tone : "transparent"
                strokeWidth: arc.thickness
                capStyle: arc.sweep >= 359.5 ? ShapePath.FlatCap : ShapePath.RoundCap
                PathAngleArc {
                    centerX: arc.width / 2; centerY: arc.height / 2
                    radiusX: arc.radius; radiusY: arc.radius
                    startAngle: -90; sweepAngle: Math.max(0.01, arc.sweep)
                }
            }
        }
        Item {
            visible: arc.pace !== null
            anchors.fill: parent
            rotation: 360 * (arc.pace === null ? 0 : arc.pace) / 100
            Rectangle {
                width: 3; height: arc.thickness + 5; radius: 1.5
                x: arc.width / 2 - width / 2
                y: arc.height / 2 - arc.radius - height / 2
                color: Theme.critical
            }
        }
    }

    // A legend line: stroke swatch, window, % left, reset. Fixed column
    // widths so every tile's key lines up into the same square block.
    component KeyRow: RowLayout {
        id: keyRow
        property string slot: ""
        property var windowData: null
        property real swatchHeight: 5
        property color swatchColor: Theme.accent
        property string valueText: ""
        property string trailText: ""
        readonly property var remaining: usage.remainingOf(windowData)
        readonly property real fade: windowData ? 1 : 0.4
        spacing: 6
        Rectangle {
            Layout.preferredWidth: 14; Layout.preferredHeight: keyRow.swatchHeight
            Layout.alignment: Qt.AlignVCenter
            radius: 2; color: keyRow.swatchColor; opacity: keyRow.fade
        }
        Text {
            Layout.preferredWidth: 40
            text: keyRow.slot
            color: Theme.textDim; opacity: keyRow.fade
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
        }
        Text {
            Layout.preferredWidth: 36
            horizontalAlignment: Text.AlignRight
            text: !keyRow.windowData ? "—" : keyRow.valueText || (keyRow.remaining === null ? "?" : keyRow.remaining + "%")
            color: usage.textTone(keyRow.remaining); opacity: keyRow.fade
            font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
        }
        Text {
            Layout.preferredWidth: 48
            horizontalAlignment: Text.AlignRight
            text: !keyRow.windowData ? "—" : keyRow.trailText || usage.compactReset(keyRow.windowData)
            color: Theme.textDim; opacity: keyRow.fade
            font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
        }
    }

    component Tile: Rectangle {
        id: tile
        required property var provider
        readonly property var outer: usage.outerOf(provider)
        readonly property var inner: usage.innerOf(provider)
        readonly property var outerLeft: usage.remainingOf(outer)
        readonly property var innerLeft: usage.remainingOf(inner)
        readonly property bool failing: provider.status && provider.status !== "ok"
        // Centre number: the outer window, or 5h when that's all there is.
        readonly property var headline: outer ? outerLeft : innerLeft
        // Month row: shown unless the month already sits on the outer ring.
        readonly property var month: outer && usage.slotOf(outer) === "monthly" ? null : usage.windowFor(provider, "monthly")
        // Identity: the provider's own colour on the ring, glow and key.
        readonly property color brand: Brand.colorOf(provider.name)
        readonly property bool monoBrand: ["codex", "opencode-go", "glm"].includes(Brand.keyOf(provider.name))
        // A white outer ring needs a dimmer inner one to stay two rings; a
        // coloured one gets a pale tint of itself (light blue, peach).
        readonly property color innerTone: monoBrand ? Theme.textDim : Theme.mix(brand, Theme.text, 0.55)
        // Third window (OpenCode Go: 5h + week + month): the month gets a
        // thin outermost ring and the other two step inwards.
        readonly property bool threeRings: month !== null && inner !== null
        readonly property color monthTone: monoBrand ? Theme.alpha(Theme.text, 0.45) : Theme.mix(brand, Theme.textDim, 0.5)

        implicitHeight: tileColumn.implicitHeight + 22
        radius: Theme.radiusPlatter
        color: Theme.platter

        // Soft wash of the brand colour from the top edge.
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.alpha(tile.brand, tile.monoBrand ? 0.08 : 0.2) }
                GradientStop { position: 0.55; color: Theme.alpha(tile.brand, 0) }
            }
        }

        // Service status; a hollow dot means the status page can't be read.
        Rectangle {
            readonly property var service: usage.statusOf(tile.provider)
            readonly property color tone: usage.statusTone(service ? service.level : "")
            visible: service !== null
            anchors { top: parent.top; right: parent.right; margins: 12 }
            width: 8; height: 8; radius: 4
            color: service && service.level !== "unknown" ? tone : "transparent"
            border.width: 1
            border.color: tone
        }

        ColumnLayout {
            id: tileColumn
            anchors.top: parent.top
            anchors.topMargin: 12
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 20
            spacing: 6

            Item {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: usage.ringSize
                Layout.preferredHeight: usage.ringSize
                Arc {
                    visible: tile.threeRings
                    anchors.fill: parent
                    radius: usage.ringSize * 0.465
                    thickness: usage.ringSize * 0.032
                    remaining: usage.remainingOf(tile.month)
                    pace: usage.paceOf(tile.month)
                    tone: tile.monthTone
                }
                Arc {
                    anchors.fill: parent
                    radius: usage.ringSize * (tile.threeRings ? 0.37 : 0.42)
                    thickness: usage.ringSize * (tile.threeRings ? 0.08 : 0.092)
                    remaining: tile.outerLeft
                    pace: usage.paceOf(tile.outer)
                    tone: tile.brand
                }
                Arc {
                    visible: tile.inner !== null
                    anchors.fill: parent
                    radius: usage.ringSize * (tile.threeRings ? 0.255 : 0.285)
                    thickness: usage.ringSize * (tile.threeRings ? 0.038 : 0.042)
                    remaining: tile.innerLeft
                    pace: usage.paceOf(tile.inner)
                    tone: tile.innerTone
                }
                Text {
                    anchors.centerIn: parent
                    text: tile.headline === null ? "—" : tile.headline + "%"
                    color: usage.textTone(tile.headline)
                    font.family: Theme.fontSans
                    font.pixelSize: tile.headline !== null && tile.headline >= 100 ? 18 : 22
                    font.weight: Font.ExtraBold
                }
            }

            Row {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: tileColumn.width
                spacing: 7
                ProviderIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    providerId: Brand.keyOf(tile.provider.name)
                    size: 15
                    color: tile.brand
                    cutColor: Theme.platterSolid
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    // The plan when the source knows it ("OpenCode Go Plus").
                    text: tile.provider.displayName || tile.provider.name
                    color: Theme.text
                    font.pixelSize: Theme.fontTitle - 1
                    font.weight: Font.Bold
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 1
                implicitHeight: 1
                color: Theme.border
            }

            ColumnLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 1
                spacing: 3
                visible: !tile.failing || tile.outer !== null || tile.inner !== null
                KeyRow {
                    slot: tile.outer ? usage.slotShort[usage.slotOf(tile.outer)] : usage.slotShort.weekly
                    windowData: tile.outer
                    swatchHeight: 5
                    swatchColor: tile.brand
                }
                KeyRow {
                    slot: tile.outer && usage.slotOf(tile.outer) === "short" ? usage.slotShort.weekly : usage.slotShort.short
                    windowData: tile.inner
                    swatchHeight: 2.5
                    swatchColor: tile.innerTone
                }
                KeyRow {
                    visible: usage.anyMonthly
                    slot: usage.slotShort.monthly
                    windowData: tile.month
                    swatchHeight: tile.threeRings ? 2 : 0
                    swatchColor: tile.monthTone
                }
                KeyRow {
                    readonly property var credit: usage.creditOf(tile.provider)
                    // Space kept so tiles line up; only drawn where there's a balance.
                    visible: usage.anyCredits
                    opacity: credit ? 1 : 0
                    slot: credit ? credit.label : "Credit"
                    windowData: credit
                    valueText: usage.creditText(credit)
                    trailText: usage.creditCap(credit)
                    swatchHeight: 0
                }
            }
            Label {
                visible: tile.failing && tile.outer === null && tile.inner === null
                Layout.fillWidth: true
                Layout.preferredHeight: 35
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: tile.provider.error || tile.provider.status || "no data"
                color: Theme.warn
                font.pixelSize: Theme.fontLabel
            }
        }
    }

    // The shared ShellShape owns the surface and its connection to the bar.
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 12

        RowLayout {
            id: heading
            Layout.fillWidth: true
            spacing: 8
            Glyph {
                text: Icons.chart
                font.pixelSize: 12
                color: Theme.accent
            }
            Text {
                text: "AI USAGE · % LEFT · RESETS IN"
                color: Theme.accentText
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Item { Layout.fillWidth: true }
            Rectangle { width: 3; height: 11; radius: 1; color: Theme.critical }
            Text {
                text: "EVEN PACE"
                color: Theme.textFaint
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Item { implicitWidth: 6 }
            // The same header button as Notifications, so it reads as an action.
            HeaderButton {
                label: Hyperion.degraded ? "Offline" : "Refresh"
                enabled: !Hyperion.degraded
                opacity: enabled ? 1 : 0.6
                onTriggered: Hyperion.refreshAiUsage()
            }
        }

        Flickable {
            id: scroller
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: content.implicitHeight
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: content
                width: scroller.width
                spacing: 12

                GridLayout {
                    visible: usage.providers.length > 0
                    Layout.fillWidth: true
                    columns: usage.columns
                    columnSpacing: usage.tileSpacing
                    rowSpacing: usage.tileSpacing
                    Repeater {
                        model: usage.orderedProviders
                        Tile {
                            required property var modelData
                            provider: modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: implicitHeight
                        }
                    }
                }

                // Only while something is wrong: one card, a line per issue; a
                // click on a line opens its status page.
                Rectangle {
                    id: issueCard
                    readonly property color tone: usage.statusTone(
                        usage.issues.some(i => i.level === "down") ? "down" : "degraded")
                    visible: usage.issues.length > 0
                    Layout.fillWidth: true
                    implicitHeight: issueColumn.implicitHeight + 8
                    radius: 8
                    color: Theme.alpha(tone, 0.12)
                    border.width: 1
                    border.color: Theme.alpha(tone, 0.35)
                    Column {
                        id: issueColumn
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                        Repeater {
                            model: usage.issues
                            Rectangle {
                                id: issueRow
                                required property var modelData
                                readonly property color tone: usage.statusTone(modelData.level)
                                width: issueColumn.width
                                height: issueLabel.implicitHeight + 6
                                radius: 5
                                color: Theme.alpha(tone, issueHover.hovered ? 0.16 : 0)
                                Rectangle {
                                    id: issueDot
                                    anchors { left: parent.left; leftMargin: 7; verticalCenter: parent.verticalCenter }
                                    width: 5; height: 5; radius: 2.5
                                    color: issueRow.tone
                                }
                                Label {
                                    id: issueLabel
                                    anchors { left: issueDot.right; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 7; rightMargin: 7 }
                                    text: usage.issueText(issueRow.modelData)
                                    textFormat: Text.PlainText
                                    color: Theme.text
                                    font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                                }
                                HoverHandler { id: issueHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: usage.openPage(issueRow.modelData.url) }
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: usage.providers.length === 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 180
                    spacing: 8
                    Item { Layout.fillHeight: true }
                    Glyph { Layout.alignment: Qt.AlignHCenter; text: Icons.brain; font.pixelSize: 28 }
                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: Hyperion.degraded ? "Can't reach Hyperion" : "No usage yet"
                        color: Theme.text; font.pixelSize: Theme.fontTitle
                    }
                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: Hyperion.degraded ? (Hyperion.lastError || "Retrying quietly") : "Providers are still warming up"
                    }
                    Item { Layout.fillHeight: true }
                }

                AiTokenGraph {
                    id: tokenGraph
                    Layout.fillWidth: true
                    Layout.preferredHeight: implicitHeight
                    now: usage.now
                }

                AiFreeModels {
                    Layout.fillWidth: true
                    Layout.preferredHeight: implicitHeight
                }
            }
        }
    }
}
