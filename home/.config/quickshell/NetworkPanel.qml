import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io

// The panel answers "what is this machine talking to": the cable, Wi-Fi
// (only where there is a Wi-Fi card: the T480, not theseus), the VPN, and
// Bluetooth devices. On a Wi-Fi machine the Ethernet row shows only while a
// cable is connected.
Popover {
    id: network
    required property var shellState

    open: shell.networkOpen
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var btDevices: adapter
        ? adapter.devices.values.filter(device => device.bonded || device.connected)
        : []

    // Whatever the adapter can see that is not ours yet. Only meaningful
    // while scanning, which is why the panel runs a scan while it is open.
    readonly property var btAvailable: adapter
        ? adapter.devices.values.filter(device => !device.bonded && !device.paired)
        : []

    // The device a tap-to-pair row is working on, so the connect that follows
    // a successful pairing only happens for pairings we started ourselves.
    property var pendingPair: null

    // First ethernet device as nmcli sees it: { device, state, connection, ip, speed }.
    property var wired: null

    // Secured network waiting for its password (inline prompt).
    property var pendingNetwork: null

    Connections {
        target: network.shellState
        function onNetworkPasswordRetryChanged() {
            const retry = network.shellState.networkPasswordRetry;
            if (!retry) return;
            network.pendingNetwork = retry;
            Qt.callLater(passwordField.forceActiveFocus);
        }
    }

    function activate(item) {
        if (item.active) {
            shellState.disconnectNetwork(item);
            return;
        }
        if (item.secure && !item.saved) {
            pendingNetwork = item;
            Qt.callLater(passwordField.forceActiveFocus);
            return;
        }
        shellState.connectNetwork(item, "");
    }

    cardWidth: 420
    cardHeight: Math.ceil(column.implicitHeight + 36)

    onOpened: {
        pendingNetwork = null;
        // VPN list and, where there is a radio, the Wi-Fi scan.
        shellState.refreshNetworks();
        wiredProcess.running = true;
        peripheralsProcess.running = LocalTools.has("peripheral-battery");
        // Pairing needs discovery, so the scan starts with the panel and
        // stops with it rather than running as a background habit.
        if (adapter && adapter.enabled) adapter.discovering = true;
    }

    onOpenChanged: {
        if (!open && adapter) adapter.discovering = false;
        if (!open) { nordPickerOpen = false; nordQuery.text = ""; }
    }

    // NordVPN server picker, unfolded under its VPN row.
    property bool nordPickerOpen: false
    function toggleNordPicker() {
        nordPickerOpen = !nordPickerOpen;
        if (nordPickerOpen) {
            shellState.loadNordCountries();
            nordQuery.text = "";
            nordQuery.forceActiveFocus();
        }
    }
    readonly property var nordChoices: {
        const needle = nordQuery.text.trim().toLowerCase().replace(/ /g, "_");
        const countries = shellState.nordCountries
            .filter(country => !needle || country.toLowerCase().indexOf(needle) >= 0);
        return needle ? countries : [""].concat(countries);
    }
    function pickNord(country) {
        nordPickerOpen = false;
        shellState.connectNord(country);
    }

    // Read the peripheral batteries once up front, so the first open after a
    // shell (re)load already has the Devices section instead of growing into
    // it. One drawer per screen: only the screen that shows panels reads, so
    // four headsetcontrol calls do not race for the same receiver.
    Component.onCompleted: if (presenting) peripheralsProcess.running = LocalTools.has("peripheral-battery")
    onPresentingChanged: if (presenting && peripherals.length === 0)
        peripheralsProcess.running = LocalTools.has("peripheral-battery")

    Process {
        id: wiredProcess
        command: ["sh", "-c",
            "nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device | while IFS=: read -r dev type state conn; do " +
                "[ \"$type\" = ethernet ] || continue; " +
                "ip=$(ip -4 -o addr show dev \"$dev\" | awk '{print $4}' | head -n1); " +
                "speed=$(cat /sys/class/net/\"$dev\"/speed 2>/dev/null); " +
                "printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$dev\" \"$state\" \"$conn\" \"$ip\" \"$speed\"; break; " +
            "done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const fields = text.trim().split("\t");
                network.wired = fields[0] ? {
                    "device": fields[0],
                    "state": fields[1] || "",
                    "connection": fields[2] || "",
                    "ip": (fields[3] || "").split("/")[0],
                    "speed": parseInt(fields[4]) || 0
                } : null;
            }
        }
    }

    // Wireless desk peripherals on their own USB receivers (not Bluetooth):
    // Razer mouse and HyperX headset, from peripheral-battery.
    // [{ kind, name, percent, charging }]; percent -1 = off/asleep.
    property var peripherals: []

    Process {
        id: peripheralsProcess
        command: ["sh", "-c", "\"$HOME/.local/bin/peripheral-battery\""]
        stdout: StdioCollector {
            onStreamFinished: {
                network.peripherals = text.trim().split("\n")
                    .map(line => line.split("\t"))
                    .filter(fields => fields.length >= 4)
                    .map(fields => ({
                        "kind": fields[0],
                        "name": fields[1].replace(/^(Razer|HyperX) /, ""),
                        "percent": parseInt(fields[2]),
                        "charging": fields[3] === "1"
                    }));
            }
        }
    }

    function peripheralDetail(item) {
        if (item.percent < 0) return item.kind === "mouse" ? "Asleep" : "Off";
        return item.percent + "%" + (item.charging ? " · charging" : "");
    }

    function peripheralColor(item) {
        if (item.percent < 0) return Theme.textDim;
        if (item.charging) return Theme.accentText;
        if (item.percent <= 10) return Theme.critical;
        if (item.percent <= 30) return Theme.warn;
        return Theme.accentText;
    }

    readonly property bool wiredUp: wired !== null && wired.state === "connected"

    function wiredDetail() {
        if (!wired) return "No ethernet device";
        if (!wiredUp) return wired.state === "unavailable" ? "Cable unplugged" : "Disconnected";
        const speed = wired.speed >= 1000 ? (wired.speed / 1000) + " Gb/s"
            : wired.speed > 0 ? wired.speed + " Mb/s" : "";
        return [wired.ip, speed].filter(part => part).join(" · ");
    }

    // Clicking the Ethernet card copies the IP; the detail line says so briefly.
    property bool ipCopied: false
    function copyIp() {
        if (!wiredUp || !wired.ip) return;
        Quickshell.execDetached(["wl-copy", "--", wired.ip]);
        ipCopied = true;
        ipCopiedTimer.restart();
    }
    Timer { id: ipCopiedTimer; interval: 1200; onTriggered: network.ipCopied = false }

    // Display names for VPN connections: { "nm-connection-name": "Label" }.
    readonly property var vpnLabels: ({})
    function vpnLabel(name) { return vpnLabels[name] || name; }

    function toggleScan() {
        if (!adapter) return;
        adapter.discovering = !adapter.discovering;
    }

    // A second tap while pairing means "never mind": BlueZ has no timeout
    // from this side, so the cancel is the only way out of a stuck attempt.
    function pairDevice(device) {
        if (!adapter || !adapter.enabled) return;
        if (device.pairing) {
            device.cancelPair();
            pendingPair = null;
            return;
        }
        pendingPair = device;
        device.pair();
    }

    // Pairing has no completion signal here, only properties that settle:
    // paired turns true, pairing turns false. Both lists watch for it, and
    // whichever still holds the device when it settles finishes the job —
    // trust, so the device may reconnect on its own, then connect.
    function maybeFinishPair(device) {
        if (pendingPair !== device || device.pairing) return;
        pendingPair = null;
        if (device.paired) {
            device.trusted = true;
            device.connect();
        }
    }

    function btStatus(device) {
        if (device.connected)
            return device.batteryAvailable
                ? Math.round(device.battery * 100) + "%" : "Connected";
        if (device.pairing) return "Pairing…";
        if (device.state === BluetoothDeviceState.Connecting) return "Connecting…";
        if (device.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…";
        if (device.paired || device.bonded) return "Tap to connect";
        return "Tap to pair";
    }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 12

        // ---- Network: the cable and the VPN on top of it -------------------
        PanelHeader {
            Layout.fillWidth: true
            glyph: Icons.plug
            glyphActive: network.wiredUp
            label: "NETWORK"
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: wiredRow.implicitHeight + 12
            visible: !network.shellState.hasWifi || network.wiredUp
            radius: Theme.radiusPlatter
            color: Theme.platter

            Item {
                id: wiredRow
                anchors { fill: parent; margins: 6 }
                implicitHeight: 50

                MouseArea {
                    anchors.fill: parent
                    enabled: network.wiredUp && !!network.wired.ip
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: network.copyIp()
                }

                Rectangle {
                    id: wiredChip
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    width: 34; height: 34; radius: 17
                    color: network.wiredUp ? Theme.accent : Theme.veil
                    Text {
                        anchors.centerIn: parent
                        text: Icons.plug
                        color: network.wiredUp ? Theme.base : Theme.text
                        font.family: Theme.fontIcon; font.pixelSize: 14
                    }
                }
                Column {
                    anchors {
                        left: wiredChip.right; leftMargin: 12
                        right: parent.right; rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 1
                    Text {
                        width: parent.width
                        text: network.wiredUp ? "Ethernet" : "Ethernet · offline"
                        color: Theme.text
                        elide: Text.ElideRight
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                    }
                    Text {
                        width: parent.width
                        text: network.ipCopied ? "Copied " + network.wired.ip : network.wiredDetail()
                        color: network.wiredUp ? Theme.accentText : Theme.textDim
                        elide: Text.ElideRight
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                    }
                }
            }
        }


        // ---- Wi-Fi (machines with a radio) ---------------------------------
        PanelHeader {
            Layout.fillWidth: true
            Layout.topMargin: 6
            visible: network.shellState.hasWifi
            glyph: network.shellState.wifiEnabled ? Icons.wifi : Icons.wifiOff
            glyphActive: network.shellState.wifiEnabled
            label: "WI-FI"

            Rectangle {
                implicitWidth: 40; implicitHeight: 22
                radius: 11
                color: network.shellState.wifiEnabled ? Theme.accent : Theme.veil
                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                Rectangle {
                    width: 18; height: 18; radius: 9
                    y: 2
                    x: network.shellState.wifiEnabled ? parent.width - width - 2 : 2
                    color: Theme.switchKnob
                    Behavior on x {
                        NumberAnimation {
                            duration: Theme.durationEffects
                            easing.type: Easing.Bezier
                            easing.bezierCurve: Theme.curveSpatial
                        }
                    }
                }
                StateLayer { onClicked: network.shellState.toggleWifi() }
            }
        }

        // Password prompt, inline, only for a secured network we don't know.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 52
            visible: network.shellState.hasWifi && network.pendingNetwork !== null
            radius: Theme.radiusPlatter
            color: Theme.platter
            border.width: passwordField.activeFocus ? 1 : 0
            border.color: Theme.accent
            Text {
                id: passwordGlyph
                anchors { left: parent.left; leftMargin: 13; verticalCenter: parent.verticalCenter }
                text: Icons.lock
                font.family: Theme.fontIcon; font.pixelSize: 15
                color: Theme.alpha(Theme.accent, 0.85)
            }
            TextInput {
                id: passwordField
                anchors {
                    left: passwordGlyph.right; leftMargin: 11
                    right: parent.right; rightMargin: 13
                    verticalCenter: parent.verticalCenter
                }
                height: parent.height
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.text
                echoMode: TextInput.Password
                passwordCharacter: "•"
                font.family: Theme.fontMono; font.pixelSize: Theme.fontTitle
                clip: true
                Keys.onEscapePressed: network.pendingNetwork = null
                onAccepted: {
                    network.shellState.connectNetwork(network.pendingNetwork, text);
                    text = "";
                    network.pendingNetwork = null;
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !passwordField.text
                    text: network.pendingNetwork ? "Password for " + network.pendingNetwork.ssid : ""
                    color: Theme.textFaint
                    font: passwordField.font
                    elide: Text.ElideRight
                    width: passwordField.width
                }
            }
        }

        // One shared surface; the rows are state, not more boxes. Five rows
        // tall at most, the rest scrolls.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: network.shellState.networkList.length > 0
                ? Math.min(wifiList.contentHeight, 5 * 54 + 4 * 2) + 12 : 64
            visible: network.shellState.hasWifi
            radius: Theme.radiusPlatter
            color: Theme.platter

            ListView {
                id: wifiList
                anchors { fill: parent; margins: 6 }
                clip: true
                spacing: 2
                visible: network.shellState.networkList.length > 0
                model: network.shellState.networkList

                delegate: Rectangle {
                    id: wifiRow
                    required property var modelData
                    width: ListView.view.width
                    height: 54
                    radius: Theme.radiusMedium
                    color: "transparent"

                    Rectangle {
                        id: wifiChip
                        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                        width: 34; height: 34; radius: 17
                        color: wifiRow.modelData.active ? Theme.accent : Theme.veil
                        opacity: wifiRow.modelData.inRange || wifiRow.modelData.active ? 1 : 0.5
                        WifiGlyph {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -1
                            size: 18
                            signal: wifiRow.modelData.inRange ? Math.max(1, wifiRow.modelData.signal) : 0
                            color: wifiRow.modelData.active ? Theme.base : Theme.text
                        }
                    }
                    Column {
                        anchors {
                            left: wifiChip.right; leftMargin: 12
                            right: wifiLock.left; rightMargin: 10
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: 1
                        Text {
                            width: parent.width
                            text: wifiRow.modelData.ssid
                            color: Theme.text
                            elide: Text.ElideRight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }
                        Text {
                            text: wifiRow.modelData.active ? "Connected"
                                : !wifiRow.modelData.inRange ? "Saved · out of range"
                                : wifiRow.modelData.saved ? "Saved" : "Not saved"
                            color: wifiRow.modelData.active ? Theme.accentText : Theme.textDim
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                        }
                    }
                    Text {
                        id: wifiLock
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        visible: wifiRow.modelData.secure
                        text: Icons.lock
                        color: Theme.textFaint
                        font.family: Theme.fontIcon; font.pixelSize: 11
                    }
                    StateLayer { onClicked: network.activate(wifiRow.modelData) }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: network.shellState.networkList.length === 0
                text: network.shellState.wifiEnabled ? "Looking for networks…" : "Wi-Fi is off"
                color: Theme.textDim
                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
            }
        }

        // VPN changes the network path, so it sits with the cable rather than
        // with the separate Bluetooth radio controls.
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                text: Icons.shield
                font.family: Theme.fontIcon; font.pixelSize: 14
                color: network.shellState.vpnList.some(vpn => vpn.active)
                    ? Theme.accent : Theme.textFaint
            }
            Text {
                text: "VPN"
                color: Theme.text
                font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
            }
            Item { Layout.fillWidth: true }
            Text {
                visible: network.shellState.vpnList.length === 0
                text: "None configured"
                color: Theme.textFaint
                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: vpnList.implicitHeight + 12
            visible: network.shellState.vpnList.length > 0
            radius: Theme.radiusPlatter
            color: Theme.platter

            ColumnLayout {
                id: vpnList
                anchors.fill: parent
                anchors.margins: 6
                spacing: 2
                Repeater {
                    model: network.shellState.vpnList
                    Rectangle {
                        id: vpnRow
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 50
                        radius: Theme.radiusMedium
                        color: "transparent"
                        RoundToggle {
                            id: vpnChip
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            glyph: Icons.shield
                            on: vpnRow.modelData.active
                            onClicked: network.shellState.toggleVpn(vpnRow.modelData)
                        }
                        Column {
                            anchors { left: vpnChip.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            spacing: 1
                            Text {
                                text: network.vpnLabel(vpnRow.modelData.name)
                                color: Theme.text
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                            }
                            Text {
                                text: vpnRow.modelData.active
                                    ? (vpnRow.modelData.detail ? "Connected · " + vpnRow.modelData.detail : "Connected")
                                    : (vpnRow.modelData.detail || "Off")
                                color: vpnRow.modelData.active ? Theme.accentText : Theme.textDim
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                            }
                        }
                        StateLayer { onClicked: network.shellState.toggleVpn(vpnRow.modelData) }

                        // Server choice only exists for NordVPN; NM profiles
                        // carry their server inside the profile.
                        Rectangle {
                            id: nordChevron
                            visible: vpnRow.modelData.kind === "nordvpn"
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            width: 30; height: 30; radius: 15
                            color: network.nordPickerOpen ? Theme.veil : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: Icons.chevron
                                rotation: network.nordPickerOpen ? 90 : 0
                                Behavior on rotation { NumberAnimation { duration: Theme.motionMicro } }
                                color: Theme.textDim
                                font.family: Theme.fontIcon; font.pixelSize: 12
                            }
                            StateLayer { radius: 15; onClicked: network.toggleNordPicker() }
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6; Layout.rightMargin: 6; Layout.bottomMargin: 4
                    visible: network.nordPickerOpen
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        radius: Theme.radiusSmall
                        color: Theme.alpha(Theme.base, 0.72)
                        border.width: 1
                        border.color: nordQuery.activeFocus ? Theme.accent : Theme.alpha(Theme.border, 0.8)

                        Text {
                            id: nordSearchGlyph
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            text: Icons.search
                            font.family: Theme.fontIcon; font.pixelSize: 13
                            color: Theme.textFaint
                        }
                        TextInput {
                            id: nordQuery
                            anchors {
                                left: nordSearchGlyph.right; leftMargin: 10
                                right: parent.right; rightMargin: 12
                                verticalCenter: parent.verticalCenter
                            }
                            height: parent.height
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel + 1
                            clip: true
                            Keys.onEscapePressed: {
                                if (nordQuery.text.length > 0) nordQuery.text = "";
                                else network.nordPickerOpen = false;
                            }
                            Keys.onReturnPressed: if (network.nordChoices.length > 0) network.pickNord(network.nordChoices[0])
                            Keys.onEnterPressed: if (network.nordChoices.length > 0) network.pickNord(network.nordChoices[0])
                            onTextChanged: nordServerList.positionViewAtBeginning()
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !nordQuery.text
                                text: "Search country"
                                color: Theme.textFaint
                                font: nordQuery.font
                            }
                        }
                    }

                    ListView {
                        id: nordServerList
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(contentHeight, 34 * 7)
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: network.nordChoices
                        delegate: Rectangle {
                            id: nordChoice
                            required property var modelData
                            readonly property bool current: modelData.length > 0
                                && network.shellState.vpnList.some(vpn => vpn.kind === "nordvpn"
                                    && vpn.country.replace(/ /g, "_") === modelData)
                            width: ListView.view.width
                            height: 34
                            radius: Theme.radiusSmall
                            color: "transparent"
                            Text {
                                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                text: nordChoice.modelData.length > 0
                                    ? nordChoice.modelData.replace(/_/g, " ") : "Fastest server"
                                color: nordChoice.current ? Theme.accentText : Theme.text
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel + 1
                                font.weight: nordChoice.modelData.length > 0 ? Font.Normal : Font.DemiBold
                            }
                            Text {
                                visible: nordChoice.current
                                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                text: Icons.check
                                color: Theme.accent
                                font.family: Theme.fontIcon; font.pixelSize: 12
                            }
                            StateLayer { radius: Theme.radiusSmall; onClicked: network.pickNord(nordChoice.modelData) }
                        }
                    }

                    Text {
                        visible: network.shellState.nordCountries.length === 0
                        text: "Loading countries…"
                        color: Theme.textFaint
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                    }
                }
            }
        }

        // ---- Devices: own receivers, so they are not in the Bluetooth list --
        PanelHeader {
            Layout.fillWidth: true
            Layout.topMargin: 6
            visible: network.peripherals.length > 0
            glyph: Icons.mouse
            glyphActive: network.peripherals.some(item => item.percent >= 0)
            label: "DEVICES"
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: peripheralList.implicitHeight + 12
            visible: network.peripherals.length > 0
            radius: Theme.radiusPlatter
            color: Theme.platter

            ColumnLayout {
                id: peripheralList
                anchors { fill: parent; margins: 6 }
                spacing: 2

                Repeater {
                    model: network.peripherals
                    Item {
                        id: peripheral
                        required property var modelData
                        readonly property bool awake: modelData.percent >= 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 50

                        Rectangle {
                            id: peripheralChip
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            width: 34; height: 34; radius: 17
                            color: peripheral.awake ? Theme.accent : Theme.veil
                            Text {
                                anchors.centerIn: parent
                                text: peripheral.modelData.kind === "headset" ? Icons.headphones : Icons.mouse
                                color: peripheral.awake ? Theme.base : Theme.text
                                font.family: Theme.fontIcon
                                font.pixelSize: peripheral.modelData.kind === "headset" ? 14 : 16
                            }
                        }
                        Column {
                            anchors {
                                left: peripheralChip.right; leftMargin: 12
                                right: peripheralBattery.left; rightMargin: 12
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 1
                            Text {
                                width: parent.width
                                text: peripheral.modelData.name
                                color: Theme.text
                                elide: Text.ElideRight
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                text: network.peripheralDetail(peripheral.modelData)
                                color: network.peripheralColor(peripheral.modelData)
                                elide: Text.ElideRight
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                            }
                        }
                        Text {
                            id: peripheralBattery
                            anchors { right: parent.right; rightMargin: 13; verticalCenter: parent.verticalCenter }
                            visible: peripheral.awake
                            text: Icons.battery(Math.max(0, peripheral.modelData.percent))
                            color: network.peripheralColor(peripheral.modelData)
                            font.family: Theme.fontIcon; font.pixelSize: 16
                        }
                    }
                }
            }
        }

        // ---- Bluetooth ------------------------------------------------------
        PanelHeader {
            Layout.fillWidth: true
            Layout.topMargin: 6
            glyph: Icons.bluetooth
            glyphActive: network.adapter !== null && network.adapter.enabled
            label: "BLUETOOTH"

            // Discovery is a mode, not a guess: the glyph spins while the
            // adapter is scanning, and the same button stops it.
            Rectangle {
                visible: network.adapter !== null
                implicitWidth: 24; implicitHeight: 24
                radius: 12
                color: Theme.veil
                Text {
                    anchors.centerIn: parent
                    text: network.adapter && network.adapter.discovering
                        ? Icons.spinner : Icons.search
                    font.family: Theme.fontIcon; font.pixelSize: 11
                    color: network.adapter && network.adapter.discovering
                        ? Theme.accent : Theme.textDim
                    RotationAnimation on rotation {
                        running: network.adapter !== null && network.adapter.discovering
                        from: 0; to: 360; duration: 1100; loops: Animation.Infinite
                    }
                }
                StateLayer {
                    radius: 12
                    onClicked: network.toggleScan()
                }
            }

            Rectangle {
                visible: network.adapter !== null
                implicitWidth: 40; implicitHeight: 22
                radius: 11
                color: network.adapter && network.adapter.enabled ? Theme.accent : Theme.veil
                Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }
                Rectangle {
                    width: 18; height: 18; radius: 9
                    y: 2
                    x: network.adapter && network.adapter.enabled ? parent.width - width - 2 : 2
                    color: Theme.switchKnob
                    Behavior on x {
                        NumberAnimation {
                            duration: Theme.durationEffects
                            easing.type: Easing.Bezier
                            easing.bezierCurve: Theme.curveSpatial
                        }
                    }
                }
                StateLayer {
                    onClicked: if (network.adapter)
                        network.adapter.enabled = !network.adapter.enabled
                }
            }
        }

        // No adapter means no bluez service: one message with the way out,
        // instead of empty lists that look like they are still loading.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 64
            visible: network.adapter === null
            radius: Theme.radiusPlatter
            color: Theme.platter
            Column {
                anchors { left: parent.left; right: parent.right; leftMargin: 16; rightMargin: 16; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text {
                    text: "Bluetooth isn't available"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Medium
                }
                Text {
                    width: parent.width
                    text: "No adapter found. Install and start bluez to pair devices."
                    color: Theme.textDim
                    wrapMode: Text.Wrap
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
                }
            }
        }

        // The paired devices are one group and share one surface. A connected
        // device still tints, because that is state rather than grouping.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: btList.implicitHeight + 12
            visible: network.btDevices.length > 0
            radius: Theme.radiusPlatter
            color: Theme.platter

        ColumnLayout {
            id: btList
            anchors.fill: parent
            anchors.margins: 6
            spacing: 2

            Repeater {
                model: network.btDevices
                Rectangle {
                    id: device
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: Theme.radiusMedium
                    color: deviceState.containsMouse ? Theme.alpha(Theme.white, Theme.isLight ? 0.4 : 0.05) : "transparent"

                    Rectangle {
                        id: deviceChip
                        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                        width: 34; height: 34; radius: 17
                        color: device.modelData.connected ? Theme.accent : Theme.veil
                        Text {
                            anchors.centerIn: parent
                            text: /audio|head|ear|bud/i.test(device.modelData.icon || device.modelData.name || "") ? Icons.headphones : Icons.bluetooth
                            color: device.modelData.connected ? Theme.base : Theme.text
                            font.family: Theme.fontIcon; font.pixelSize: 14
                        }
                    }
                    Text {
                        anchors { left: deviceChip.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                        width: parent.width - 150
                        text: device.modelData.name || device.modelData.deviceName || device.modelData.address
                        color: Theme.text
                        elide: Text.ElideRight
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                    }

                    // The status line yields its place on hover: the row keeps
                    // one right edge, and forgetting never competes with it.
                    Text {
                        anchors { right: parent.right; rightMargin: 13; verticalCenter: parent.verticalCenter }
                        text: network.btStatus(device.modelData)
                        color: device.modelData.connected
                            || device.modelData.pairing ? Theme.accentText : Theme.textDim
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                        opacity: deviceState.containsMouse ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: Theme.motionMicro } }
                    }
                    Text {
                        anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                        text: Icons.close
                        font.family: Theme.fontIcon; font.pixelSize: 14
                        color: forgetHover.containsMouse ? Theme.accent : Theme.textDim
                        opacity: deviceState.containsMouse ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: Theme.motionMicro } }
                        MouseArea {
                            id: forgetHover
                            anchors.fill: parent
                            anchors.margins: -8
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: device.modelData.forget()
                        }
                    }

                    StateLayer {
                        id: deviceState
                        radius: Theme.radiusMedium
                        onClicked: device.modelData.connected
                            ? device.modelData.disconnect() : device.modelData.connect()
                    }

                    // A pairing started in the other list settles while the
                    // device already sits in this one; whoever sees it first
                    // finishes it.
                    Connections {
                        target: device.modelData
                        function onPairingChanged() { network.maybeFinishPair(device.modelData) }
                        function onPairedChanged() { network.maybeFinishPair(device.modelData) }
                    }
                    Component.onCompleted: network.maybeFinishPair(device.modelData)
                }
            }
        }
        }

        Text {
            Layout.fillWidth: true
            visible: network.adapter !== null && network.btDevices.length === 0
            text: network.adapter && network.adapter.enabled ? "No paired devices" : "Bluetooth is off"
            color: Theme.textFaint
            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel
        }

        // What the scan sees sits under what is bonded: same section,
        // different question. Only exists when there is an adapter to scan.
        RowLayout {
            Layout.fillWidth: true
            visible: network.adapter !== null
            spacing: 8
            Text {
                text: Icons.search
                font.family: Theme.fontIcon; font.pixelSize: 14
                color: network.adapter && network.adapter.discovering
                    ? Theme.accent : Theme.textFaint
            }
            Text {
                text: "Nearby"
                color: Theme.text
                font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
            }
            Item { Layout.fillWidth: true }
            Text {
                visible: network.btAvailable.length > 0
                text: network.btAvailable.length
                color: Theme.textFaint
                font.family: Theme.fontMono; font.pixelSize: Theme.fontLabel
            }
        }

        // The only list here that grows without bound, so it gets a fixed
        // height and scrolls within it.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 200
            visible: network.adapter !== null
            radius: Theme.radiusPlatter
            color: Theme.platter

        ListView {
            id: availableList
            anchors.fill: parent
            anchors.margins: 6
            clip: true
            spacing: 2
            model: network.btAvailable

            delegate: Rectangle {
                id: nearby
                required property var modelData
                width: ListView.view.width
                height: 50
                radius: Theme.radiusMedium
                color: nearbyState.containsMouse ? Theme.alpha(Theme.white, Theme.isLight ? 0.4 : 0.05) : "transparent"

                Rectangle {
                    id: nearbyChip
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    width: 34; height: 34; radius: 17
                    color: Theme.veil
                    Text {
                        anchors.centerIn: parent
                        text: Icons.bluetooth
                        color: Theme.textDim
                        font.family: Theme.fontIcon; font.pixelSize: 14
                    }
                }
                Text {
                    anchors { left: nearbyChip.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    width: parent.width - 150
                    text: nearby.modelData.name || nearby.modelData.deviceName || nearby.modelData.address
                    color: Theme.text
                    elide: Text.ElideRight
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                }
                Text {
                    anchors { right: parent.right; rightMargin: 13; verticalCenter: parent.verticalCenter }
                    text: network.btStatus(nearby.modelData)
                    color: nearby.modelData.pairing ? Theme.accentText : Theme.textDim
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                }
                StateLayer {
                    id: nearbyState
                    radius: Theme.radiusMedium
                    onClicked: network.pairDevice(nearby.modelData)
                }
                Connections {
                    target: nearby.modelData
                    function onPairingChanged() { network.maybeFinishPair(nearby.modelData) }
                    function onPairedChanged() { network.maybeFinishPair(nearby.modelData) }
                }
            }

            Column {
                anchors.centerIn: parent
                width: parent.width - 40
                spacing: 10
                visible: network.btAvailable.length === 0

                Rectangle {
                    visible: network.adapter && network.adapter.discovering
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 48; height: 48; radius: 24
                    color: Theme.alpha(Theme.accent, 0.16)
                    Text {
                        anchors.centerIn: parent
                        text: Icons.bluetooth
                        font.family: Theme.fontIcon; font.pixelSize: 18
                        color: Theme.alpha(Theme.accent, 0.8)
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: network.adapter && !network.adapter.enabled ? "Bluetooth is off"
                        : network.adapter && network.adapter.discovering ? "Searching for devices"
                        : "Not scanning"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Medium
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: network.adapter && network.adapter.enabled
                        && network.adapter.discovering
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "Put the device in pairing mode"
                    color: Theme.textFaint
                    wrapMode: Text.Wrap
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                }
            }
        }
        }
    }
}
