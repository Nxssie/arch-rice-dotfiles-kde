pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Services.UPower

// Batteries of everything that is not the machine: mouse, keyboard, headset,
// earbuds, controller. Two sources, because neither one sees all of them:
//
//   UPower          Bluetooth peripherals and HID++ mice/keyboards -- anything
//                   the kernel publishes as a power supply.
//   device-battery  the devices that speak a vendor protocol over USB and
//                   never reach the kernel's power class (headsetcontrol,
//                   openrazer).
//
// Bluetooth devices are read twice on purpose: some (the Nothing Ear buds)
// only carry a Battery1 property on the BlueZ side, which UPower does not
// always mirror. Duplicates collapse in `devices`.
Singleton {
    id: root

    // From ~/.local/bin/device-battery; empty while nothing is installed.
    property var vendorDevices: []
    property bool loaded: false
    // A read that skips the script's cache, used when the panel opens.
    property bool fresh: false

    readonly property var upowerDevices: {
        const list = [];
        const devices = UPower.devices ? UPower.devices.values : [];
        for (const device of devices) {
            // Percentage 0 is what a device reports when it cannot tell us.
            if (!device.isPresent || !(device.percentage > 0)) continue;
            list.push({
                "id": "upower:" + device.nativePath,
                "name": device.model || "Battery",
                "kind": root.kindOfType(device.type, device.model),
                // Quickshell gives percentage as a 0-1 fraction, not 0-100.
                "percent": Math.round(device.percentage * 100),
                "charging": device.state === UPowerDeviceState.Charging,
                "source": "upower"
            });
        }
        return list;
    }

    readonly property var bluetoothDevices: {
        const list = [];
        const devices = Bluetooth.devices ? Bluetooth.devices.values : [];
        for (const device of devices) {
            if (!device.connected || !device.batteryAvailable) continue;
            const percent = Math.round(device.battery * 100);
            if (!(percent > 0)) continue;
            list.push({
                "id": "bluetooth:" + device.address,
                "name": device.name || device.alias || "Bluetooth device",
                "kind": root.kindOfName(device.name || device.alias),
                "percent": percent,
                "charging": false,
                "source": "bluez"
            });
        }
        return list;
    }

    readonly property var devices: {
        const seen = ({});
        const list = [];
        const all = root.upowerDevices.concat(root.bluetoothDevices, root.vendorDevices);
        for (const device of all) {
            const key = device.name.toLowerCase() + "@" + device.percent;
            if (seen[key]) continue;
            seen[key] = true;
            list.push(device);
        }
        return list;
    }

    // Most urgent first: the one about to die is the one worth the pixels.
    // A level we cannot know (a headset on its charger) is not urgent.
    readonly property var ranked: root.devices.slice().sort((left, right) => root.urgency(left) - root.urgency(right))

    function known(device) {
        return device.levelKnown !== false;
    }

    function urgency(device) {
        return root.known(device) ? device.percent : 101;
    }
    readonly property var lowest: root.ranked.length > 0 ? root.ranked[0] : null

    function kindOfType(type, name) {
        if (type === UPowerDeviceType.Mouse) return "mouse";
        if (type === UPowerDeviceType.Keyboard) return "keyboard";
        if (type === UPowerDeviceType.Headset) return "headset";
        if (type === UPowerDeviceType.GamingInput) return "gamepad";
        if (type === UPowerDeviceType.Touchpad) return "touchpad";
        return root.kindOfName(name);
    }

    function kindOfName(name) {
        const text = (name || "").toLowerCase();
        if (/head|buds|earbud|airpod|arctis|virtuoso|cloud|nova/.test(text)) return "headset";
        if (/mouse/.test(text)) return "mouse";
        if (/keyboard|keychron/.test(text)) return "keyboard";
        if (/gamepad|controller|xbox|dualsense|dualshock/.test(text)) return "gamepad";
        return "device";
    }

    // The battery glyph already carries the level, so the kind glyph is only
    // used where the shape says something the battery cannot.
    function kindGlyph(kind) {
        switch (kind) {
        case "mouse": return Icons.mouse;
        case "keyboard": return Icons.keyboard;
        case "headset": return Icons.headphones;
        case "gamepad": return Icons.gamepad;
        default: return "";
        }
    }

    function tone(percent) {
        return percent <= 10 ? Theme.critical : percent <= 25 ? Theme.warn : Theme.text;
    }

    function detail(device) {
        const kind = device.kind === "device" ? "Battery" : device.kind.charAt(0).toUpperCase() + device.kind.slice(1);
        // Short on purpose: this column takes width from the device name, and
        // the glyph on the left already says what kind of device it is.
        return device.charging ? "Charging" : kind;
    }

    function refresh() {
        if (!probe.running) probe.running = true;
    }

    // The panel calls this: the script's answer is fine for the bar, but
    // opening the panel is the one moment a stale number is worth waiting for.
    function refreshFresh() {
        if (probe.running) return;
        root.fresh = true;
        probe.running = true;
    }

    Process {
        id: probe
        command: [Quickshell.env("HOME") + "/.local/bin/device-battery"]
            .concat(root.fresh ? ["--force"] : [])
        stdout: StdioCollector {
            onStreamFinished: {
                root.fresh = false;
                try {
                    root.vendorDevices = JSON.parse(this.text).devices || [];
                } catch (error) {
                    root.vendorDevices = [];
                }
                root.loaded = true;
            }
        }
    }

    Timer {
        // A query keeps the headset's radio up for a moment, so this is a slow
        // poll; the panel forces a fresh read when it opens.
        interval: 120000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
