pragma Singleton

import QtQuick
import Quickshell

// Nerd Font glyphs are the desktop stand-in for Hyperion's Phosphor set
// (style book): one icon family, no mixing. Written as codepoints so
// the file survives copying through shells and editors.
Singleton {
    readonly property string arch: "\uf303"
    readonly property string apps: "\uf00a"
    readonly property string search: "\uf002"
    readonly property string terminal: "\uf120"
    readonly property string clipboard: "\uf0c5"
    readonly property string palette: "\uf1fc"
    readonly property string calendar: "\uf073"
    readonly property string bell: "\uf0f3"
    readonly property string bellOff: "\uf1f6"
    readonly property string power: "\uf011"
    readonly property string lock: "\uf023"
    readonly property string moon: "\uf186"
    readonly property string signOut: "\uf08b"
    readonly property string restart: "\uf021"
    readonly property string wifi: "\uf1eb"
    readonly property string wifiOff: "\uf05e"
    readonly property string volumeHigh: "\uf028"
    readonly property string volumeLow: "\uf027"
    readonly property string volumeMute: "\uf026"
    readonly property string brightness: "\uf185"
    readonly property string mic: "\uf130"
    readonly property string camera: "\uf03d"
    readonly property string coffee: "\uf0f4"
    readonly property string micOff: "\uf131"
    readonly property string keyboard: "\uf11c"
    readonly property string language: "\uf1ab"
    readonly property string cpu: "\uf2db"
    readonly property string memory: "\uf1c0"
    readonly property string bolt: "\uf0e7"
    readonly property string leaf: "\uf06c"
    readonly property string scale: "\uf24e"
    readonly property string caps: "\uf062"
    readonly property string shield: "\uf132"
    readonly property string gear: "\uf013"
    readonly property string check: "\uf00c"
    readonly property string chevron: "\uf054"
    readonly property string plug: "\uf1e6"
    readonly property string mouse: "\uf87c"   // nf-md-mouse (Nerd Fonts v2 MDI)
    readonly property string play: "\uf04b"
    readonly property string pause: "\uf04c"
    readonly property string next: "\uf051"
    readonly property string previous: "\uf048"
    readonly property string music: "\uf001"
    readonly property string bluetooth: "\uf293"
    readonly property string close: "\uf00d"
    readonly property string trash: "\uf1f8"
    readonly property string spinner: "\uf110"
    readonly property string speaker: "\uf028"
    readonly property string headphones: "\uf025"
    readonly property string mouse: "󰍽"   // nf-md-mouse (U+F037D); the old \uf8cc is gone from Nerd Fonts v3
    readonly property string gamepad: "\uf11b"
    readonly property string spark: "\uf0e7"
    readonly property string asterisk: "\uf069"
    readonly property string brain: "\uf5dc"
    readonly property string chart: "\uf080"
    readonly property string calculator: "\uf1ec"
    // Material Design glyphs live above U+FFFF, out of reach of "\uXXXX".
    readonly property string localModel: String.fromCodePoint(0xf06a9)   // robot
    readonly property string code: "\ue7a3"
    readonly property string rocket: "\uf135"
    readonly property string clock: "\uf017"
    readonly property string smile: "\uf118"
    readonly property string hand: "\uf256"
    readonly property string paw: "\uf1b0"
    readonly property string cutlery: "\uf0f5"
    readonly property string plane: "\uf072"
    readonly property string football: "\uf1e3"
    readonly property string bulb: "\uf0eb"
    readonly property string heart: "\uf004"
    readonly property string flag: "\uf024"
    readonly property string info: "\uf05a"

    readonly property var batterySteps: ["\uf244", "\uf243", "\uf242", "\uf241", "\uf240"]

    function battery(percent) {
        const index = Math.min(4, Math.max(0, Math.round(percent / 25)));
        return batterySteps[index];
    }

    function volume(percent, muted) {
        if (muted) return volumeMute;
        return percent > 45 ? volumeHigh : volumeLow;
    }
}
