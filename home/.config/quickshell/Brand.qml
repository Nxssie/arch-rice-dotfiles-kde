pragma Singleton

import QtQuick
import Quickshell

// One colour and one mark per AI provider, so a tile, its ring and its band
// in the token graph always agree. Colours are the providers' own: Claude's
// coral and Gemini's blue; OpenAI, OpenCode and Z.ai are monochrome brands,
// so they take the theme's ink (white here, near-black on a light theme).
Singleton {
    readonly property color claude: "#d97757"
    readonly property color gemini: "#3186ff"
    readonly property color mono: Theme.isLight ? "#111111" : "#f4f4f5"

    // Accepts a provider name ("Claude (Antigravity)", "OpenCode Go") or a
    // graph label ("Anthropic", "OpenAI").
    function keyOf(name) {
        const n = (name || "").toLowerCase();
        if (n.includes("antigravity")) return "antigravity-claude";
        if (n.includes("claude") || n.includes("anthropic")) return "claude";
        if (n.includes("codex") || n.includes("openai") || n.includes("gpt")) return "codex";
        if (n.includes("gemini") || n.includes("google")) return "gemini";
        if (n.includes("opencode") && !n.includes("zen")) return "opencode-go";
        if (n === "nan" || n.startsWith("nan ") || n.includes("nan.builders")) return "nan";
        if (n.includes("glm") || n.includes("z.ai") || n.includes("zai") || n.includes("zhipu")) return "glm";
        return "";
    }

    function colorOf(name) {
        const key = keyOf(name);
        if (key === "claude" || key === "antigravity-claude") return claude;
        if (key === "gemini") return gemini;
        if (key === "nan") return Theme.accent;
        if (key.length > 0) return mono;
        return Theme.accent;
    }

    // The graph stacks bands, and three brands share the same white; the
    // non-OpenAI mono brands step down in lightness so bands stay separable.
    function graphColorOf(name) {
        const key = keyOf(name);
        if (key === "opencode-go") return Theme.mix(mono, Theme.surface, 0.45);
        if (key === "glm") return Theme.mix(mono, Theme.surface, 0.65);
        if (key.length === 0) return Theme.textFaint;
        return colorOf(name);
    }
}
