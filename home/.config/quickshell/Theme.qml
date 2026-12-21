pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Semantic token layer for the Hyperion shell.
//
// Structure (radii, spacing, motion, typography roles) is fixed and mirrors
// the owner's design style book (summarised in the guide, «El estilo»). Colour is derived from whichever
// theme-switcher theme is currently linked, so the shell re-tints with the
// wallpaper instead of fighting it.
Singleton {
    id: root

    readonly property string themeRoot: "/home/nxssie/.config/theme-switcher/themes"
    // switch-theme.sh links the active kitty.conf here and records its name.
    readonly property string currentRoot: "/home/nxssie/.config/theme-switcher/current"
    property string name: ""

    // A theme switch is a cut, not a crossfade: every colour Behavior in the
    // shell is gated on this, so icons and text change in the same frame. The
    // bar and frame instead wipe across (ShellShape), timed like awww's
    // wallpaper wipe, and aboutToSwitch fires while the old colours are still
    // readable so the shape can capture them.
    property bool switching: false
    property bool loaded: false
    signal aboutToSwitch()
    Timer { id: switchingDone; interval: 120; onTriggered: root.switching = false }

    // ---- Raw palette, read from the active theme's kitty colours ----------
    // (seedAccent/seedAccentDeep come from the theme's palette.conf when it
    // has one — each theme's designed accent, not a guess from ANSI slots.)
    // Neutral charcoal defaults, so a missing theme never flashes RedDark.
    property color seedBase: "#18181b"
    property color seedText: "#d4d4d8"
    property color seedAccent: "#8b8b96"
    property color seedAccentDeep: "#6b6b76"

    readonly property color black: "#000000"
    readonly property color white: "#ffffff"

    // Qt.color() matters: callers pass literals like "#43c792", and reading
    // .r off a bare JS string yields undefined, which silently produces an
    // invalid colour that renders as nothing.
    function mix(fromColor, toColor, amount) {
        const from = Qt.color(fromColor);
        const to = Qt.color(toColor);
        return Qt.rgba(
            from.r + (to.r - from.r) * amount,
            from.g + (to.g - from.g) * amount,
            from.b + (to.b - from.b) * amount,
            1);
    }

    function alpha(sourceColor, value) {
        const source = Qt.color(sourceColor);
        return Qt.rgba(source.r, source.g, source.b, value);
    }

    function lumaOf(sourceColor) {
        const c = Qt.color(sourceColor);
        return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
    }

    // ---- Surfaces --------------------------------------------------------
    // Every panel picks one of these; nothing invents its own colour. Dark
    // themes layer upward from the terminal background toward the text
    // colour; a light theme layers the other way, with the page the lightest
    // tone and cards dipping slightly darker, so each token has both
    // derivations.
    readonly property real seedLuma: 0.299 * seedBase.r + 0.587 * seedBase.g + 0.114 * seedBase.b
    readonly property bool isLight: seedLuma > 0.5

    // Light surfaces lift toward a faintly accent-tinted white rather than pure
    // white, so the chrome keeps the palette's colour instead of going clinical.
    readonly property color lightTint: mix(white, seedAccent, 0.08)

    // Dark themes lift their surfaces toward the text colour — that is what
    // the hand-tuned palettes these themes shipped with did (#2c1810→#3c2314,
    // #1e1e2e→#313244, #1a2a1a→#2d3b2d). Sinking toward black instead reads
    // as mud and buries the palette's hue, so lift, never sink.
    readonly property color base: isLight ? seedBase : mix(seedBase, seedText, 0.06)
    readonly property color bar: isLight ? mix(seedBase, lightTint, 0.86) : mix(seedBase, seedText, 0.09)
    readonly property color surface: isLight ? mix(seedBase, lightTint, 0.93) : mix(seedBase, seedText, 0.13)
    readonly property color surfaceRaised: isLight ? mix(seedBase, lightTint, 0.68) : mix(seedBase, seedText, 0.21)
    readonly property color surfaceHover: isLight ? mix(seedBase, black, 0.07) : mix(seedBase, seedText, 0.28)
    readonly property color scrim: isLight
        ? alpha(mix(seedBase, black, 0.45), 0.4)
        : alpha(mix(seedBase, black, 0.78), 0.55)

    // A grouped block inside a panel. It lifts a step off the chrome (which is
    // the bar tone) instead of dipping toward the terminal background, and its
    // edge is a whisper: the fill already does the grouping, and a 0.7 border
    // on every block stacked into boxes inside boxes.
    readonly property color card: alpha(surface, isLight ? 0.7 : 0.6)
    readonly property color cardBorder: alpha(isLight ? mix(seedBase, black, 0.11) : mix(seedBase, seedText, 0.24), 0.35)

    readonly property color border: isLight ? mix(seedBase, black, 0.11) : mix(seedBase, seedText, 0.24)
    readonly property color borderStrong: isLight ? mix(seedBase, black, 0.26) : mix(seedBase, seedText, 0.38)

    // ---- Text ------------------------------------------------------------
    // Dim/faint mix against the *surface* they sit on, not the raw terminal
    // background — surfaces are lifted, and mixing toward the base left faint
    // text below 3:1 on some palettes (CyberPunk measured 1.9:1).
    readonly property color text: isLight ? mix(seedText, black, 0.08) : mix(seedText, white, 0.34)
    // One step down from full text: body copy that has to stay readable at a
    // glance without competing with the title above it.
    readonly property color textSoft: mix(text, surface, 0.16)
    // Light themes mix less: the same ratio on a near-white surface left faint
    // glyphs (local model, docker at 0) and meter tracks barely visible.
    readonly property color textDim: isLight ? mix(text, surface, 0.26) : mix(text, surface, 0.32)
    readonly property color textFaint: isLight ? mix(text, surface, 0.38) : mix(text, surface, 0.50)

    // ---- Accent and status ----------------------------------------------
    readonly property color accent: seedAccent
    readonly property color accentDeep: seedAccentDeep
    readonly property color accentSoft: alpha(seedAccent, isLight ? 0.14 : 0.16)
    readonly property color accentText: isLight ? mix(seedAccent, black, 0.42) : mix(seedAccent, white, 0.72)
    // The hand-tuned palettes put deep-dark text on the accent (Catppuccin:
    // #1e1e2e on #cba6f7, RedDark: #1a0d0d on #dd6666), and mid-luminance
    // accents need it too — white on #aa66ff or #4aa8e0 barely clears 2:1.
    readonly property color onAccent: lumaOf(seedAccent) > 0.45
        ? (isLight ? mix(seedText, black, 0.40) : mix(seedBase, black, 0.72))
        : white

    // A toggle's thumb on the accent track. onAccent is right for text, but
    // as a solid shape on lavender it read as a hole punched in the switch.
    readonly property color switchKnob: isLight ? white : mix(white, seedAccent, 0.1)

    readonly property color ok: mix("#43c792", seedBase, 0.12)
    readonly property color warn: mix("#e0a54a", seedBase, 0.12)
    readonly property color critical: mix("#e2564f", seedBase, 0.08)

    // ---- Shape -----------------------------------------------------------
    // A desktop shell is not the web app: it can afford to be rounder and
    // softer than the browser style book allows.
    readonly property int radiusTiny: 6
    readonly property int radiusSmall: 9
    readonly property int radiusMedium: 13
    readonly property int radius: 18
    readonly property int radiusLarge: 22
    // Platters: the borderless translucent tiles panels are built from
    // (macOS Control Center language). A veil over the panel, not a fill.
    readonly property int radiusPlatter: 18
    readonly property color platter: isLight ? alpha(black, 0.05) : alpha(white, 0.065)
    // The platter as an opaque colour, for cut-outs drawn over one.
    readonly property color platterSolid: isLight ? mix(bar, black, 0.05) : mix(bar, white, 0.065)
    readonly property color platterEdge: isLight ? alpha(white, 0.5) : alpha(white, 0.07)
    readonly property color veil: isLight ? alpha(black, 0.08) : alpha(white, 0.12)

    // ---- Meters ----------------------------------------------------------
    // Every progress bar in the shell is the same instrument, so it gets one
    // thickness and one radius wherever it appears — a 4px bar next to an 8px
    // bar reads as two different components doing the same job.
    readonly property int meterHeight: 6
    readonly property int meterRadius: 3

    // ---- Motion ----------------------------------------------------------
    // The web style book's 120/160ms is right for a browser, where surfaces
    // are already on screen. A shell surface has to travel, so the shell uses
    // a two-family model: "effects" for things that only fade or tint, and
    // "spatial" for anything that moves or resizes. Spatial curves overshoot
    // slightly (control points above 1), which is what reads as momentum
    // rather than a snap.
    readonly property var curveStandard: [0.2, 0, 0, 1, 1, 1]
    readonly property var curveEmphasized: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82, 0.25, 1, 1, 1]
    readonly property var curveSpatial: [0.38, 1.21, 0.22, 1, 1, 1]
    readonly property var curveSpatialFast: [0.42, 1.67, 0.21, 0.9, 1, 1]
    readonly property var curveEffects: [0.34, 0.8, 0.34, 1, 1, 1]

    readonly property int durationEffectsFast: 150
    readonly property int durationEffects: 200
    readonly property int durationEffectsSlow: 300
    readonly property int durationSpatialFast: 320
    readonly property int durationSpatial: 420

    // Kept so existing call sites stay honest about which family they mean.
    readonly property int motionMicro: durationEffects
    readonly property int motionSurface: durationSpatial

    // ---- Typography ------------------------------------------------------
    readonly property string fontSans: "Hanken Grotesk"
    readonly property string fontMono: "IBM Plex Mono"
    readonly property string fontIcon: "JetBrainsMono Nerd Font"

    // One type scale for every text role. Fourteen ad-hoc sizes, a third of
    // them 9-10px, made panels read as assembled rather than designed and blurred
    // at 1080p. Nothing smaller than caption; icons keep their own sizes.
    readonly property int fontCaption: 11   // section labels, hints, meta
    readonly property int fontLabel: 12     // secondary rows, readouts
    readonly property int fontBody: 13     // primary rows
    readonly property int fontTitle: 15    // card titles, clock
    readonly property int fontHeading: 18  // panel headings, big numbers
    readonly property int fontDisplay: 28  // hero figures
    readonly property int fontHero: 60     // the weather temperature

    // ---- Decorative art per theme (launcher band, settings coin) ----------
    readonly property var artByTheme: ({
        "Catppuccin": "/home/nxssie/Pictures/wallpapers/catppuccin/art.webp",
        "CatppuccinLatte": "/home/nxssie/Pictures/wallpapers/latte/art.webp",
        "Everforest": "/home/nxssie/Pictures/wallpapers/everforest/art.webp",
        "Gruvbox": "/home/nxssie/Pictures/wallpapers/gruvbox/art.webp",
        "Kanagawa": "/home/nxssie/Pictures/wallpapers/kanagawa/art.webp",
        "Nord": "/home/nxssie/Pictures/wallpapers/nord/art.webp",
        "RosePine": "/home/nxssie/Pictures/wallpapers/rosepine/art.webp",
        "RosePineDawn": "/home/nxssie/Pictures/wallpapers/rosepinedawn/art.webp",
        "TokyoNight": "/home/nxssie/Pictures/wallpapers/tokyonight/art.webp",
        "YoRHa": "/home/nxssie/Pictures/wallpapers/yorha/art.webp"
    })
    readonly property url art: artByTheme[name] ? "file://" + artByTheme[name] : ""
    readonly property url wallpaper: name ? "file://" + themeRoot + "/" + name + "/wallpaper.png" : ""

    // finalize=false paints the colours but leaves `loaded` false, so the
    // async read that follows still settles the name without a switch wipe.
    function applyThemeText(payload, finalize) {
        const colors = {};
        const palette = {};
        let themeName = root.name;
        for (const line of payload.split("\n")) {
            const trimmed = line.trim();
            if (trimmed.startsWith("HYPERION_THEME=")) {
                themeName = trimmed.slice("HYPERION_THEME=".length);
                continue;
            }
            // Lines from the theme's optional palette.conf are prefixed so a
            // key like "accent" cannot collide with kitty slot names.
            const isPalette = trimmed.startsWith("PALETTE ");
            const body = isPalette ? trimmed.slice("PALETTE ".length) : trimmed;
            const match = body.match(/^(\w+)\s+(#[0-9a-fA-F]{6})$/);
            if (match) (isPalette ? palette : colors)[match[1]] = match[2];
        }
        if (!colors.background) return false;

        const accent = palette.accent || pickAccent(colors);
        if (root.loaded && (themeName !== root.name || colors.background !== String(root.seedBase))) {
            root.aboutToSwitch();
            root.switching = true;
            switchingDone.restart();
        }
        if (finalize !== false) root.loaded = true;
        if (themeName) root.name = themeName;
        root.seedBase = colors.background;
        root.seedText = colors.foreground || colors.color7 || "#e6e6e6";
        root.seedAccent = accent;
        // accentDeep stays in the accent's own hue family; the cursor is not
        // that (BlueDark's cursor is indigo next to a steel-blue accent).
        root.seedAccentDeep = palette.accentDeep || mix(accent, black, 0.22);
        return true;
    }

    function prefixPalette(text) {
        return (text || "").split("\n").map(line => {
            const trimmed = line.trim();
            return trimmed ? "PALETTE " + trimmed : "";
        }).join("\n");
    }

    // Read the active theme synchronously before the first frame paints, so
    // the shell never flashes the fallback palette on startup or reload.
    // current/name is only trusted when that theme's kitty.conf matches the
    // linked one; otherwise paint the colours and let themeProcess resolve it.
    function loadSynchronously() {
        const kittyText = kittyThemeFile.text();
        if (!kittyText) return false;

        const savedName = currentNameFile.text().trim();
        if (savedName) {
            themeKittyCheckFile.path = root.themeRoot + "/" + savedName + "/kitty.conf";
            if (themeKittyCheckFile.text() === kittyText) {
                paletteFile.path = root.themeRoot + "/" + savedName + "/palette.conf";
                return applyThemeText("HYPERION_THEME=" + savedName + "\n" + kittyText
                    + "\n" + prefixPalette(paletteFile.text()), true);
            }
        }
        applyThemeText(kittyText, false);
        return false;
    }

    Component.onCompleted: if (!loadSynchronously()) themeProcess.running = true

    FileView {
        id: kittyThemeFile
        path: root.currentRoot + "/kitty.conf"
        preload: false
        blockLoading: true
        blockWrites: true
        printErrors: false
    }
    FileView {
        id: currentNameFile
        path: root.currentRoot + "/name"
        preload: false
        blockLoading: true
        blockWrites: true
        printErrors: false
    }
    FileView {
        id: themeKittyCheckFile
        preload: false
        blockLoading: true
        blockWrites: true
        printErrors: false
    }
    FileView {
        id: paletteFile
        preload: false
        blockLoading: true
        blockWrites: true
        printErrors: false
    }

    // color1/color9 are the ANSI red slots and are red in almost every palette,
    // so using them as the accent made every theme look red. The cursor colour
    // is what these themes actually set to their signature hue — except where
    // it is a near-white (Catppuccin), which would wash out, so fall back to
    // the first candidate with real colour in it.
    function pickAccent(colors) {
        const candidates = [colors.cursor, colors.color4, colors.color6,
                            colors.color9, colors.color1];
        for (const candidate of candidates) {
            if (!candidate) continue;
            const value = Qt.color(candidate);
            const high = Math.max(value.r, value.g, value.b);
            const low = Math.min(value.r, value.g, value.b);
            const saturation = high > 0 ? (high - low) / high : 0;
            if (saturation >= 0.35 && (high + low) / 2 <= 0.85) return candidate;
        }
        return colors.cursor || colors.color9 || "#6fb0d2";
    }

    function reload() {
        if (!themeProcess.running) themeProcess.running = true;
    }

    Process {
        id: themeProcess
        running: false
        command: ["sh", "-c",
            "p=$(readlink -f \"$HOME/.config/theme-switcher/current/kitty.conf\" 2>/dev/null); " +
            "[ -f \"$p\" ] || p=\"" + root.themeRoot + "/Catppuccin/kitty.conf\"; " +
            "d=$(dirname \"$p\"); " +
            "echo \"HYPERION_THEME=$(basename \"$d\")\"; cat \"$p\"; " +
            "{ [ -f \"$d/palette.conf\" ] && sed 's/^/PALETTE /' \"$d/palette.conf\"; } || true"]
        stdout: StdioCollector { onStreamFinished: root.applyThemeText(text, true) }
    }

    // The theme switcher relinks files and pokes each client; this is our poke.
    IpcHandler {
        target: "theme"
        function reload(): void { root.reload(); }
    }
}
