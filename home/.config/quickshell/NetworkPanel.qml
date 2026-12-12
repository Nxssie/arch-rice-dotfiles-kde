import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io

// theseus (desktop): wired network, no Wi-Fi card. The panel answers "what
// is this machine talking to": the cable, the VPN, and Bluetooth devices.
// There is no Wi-Fi list in this desktop variant.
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

    cardWidth: 420
    cardHeight: Math.ceil(column.implicitHeight + 36)

    onOpened: {
        // Still needed for the VPN list; the Wi-Fi half of the scan finds
        // no radio on this machine and returns at once.
        shellState.refreshNetworks();
        wiredProcess.running = true;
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
                                    : "Off"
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
