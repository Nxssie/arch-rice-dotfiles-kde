// Seeds copied from home/.config/theme-switcher/themes/*/{kitty,palette}.conf:
// background, foreground and the designed accent. Everything else is mixed
// from these in style.css, the way Theme.qml does it on the desktop.
const THEMES = [
  { name: "Catppuccin", base: "#1e1e2e", text: "#cdd6f4", accent: "#cba6f7", deep: "#9e81c0" },
  { name: "Everforest", base: "#2d353b", text: "#d3c6aa", accent: "#a7c080", deep: "#829664" },
  { name: "Gruvbox", base: "#282828", text: "#ebdbb2", accent: "#fe8019", deep: "#c66414" },
  { name: "Kanagawa", base: "#1f1f28", text: "#dcd7ba", accent: "#e6c384", deep: "#b39867" },
  { name: "Nord", base: "#2e3440", text: "#d8dee9", accent: "#88c0d0", deep: "#6a96a2" },
  { name: "RosePine", base: "#191724", text: "#e0def4", accent: "#ebbcba", deep: "#b79391" },
  { name: "RosePineDawn", base: "#faf4ed", text: "#575279", accent: "#286983", deep: "#1f5266", light: true },
  { name: "CatppuccinLatte", base: "#eff1f5", text: "#4c4f69", accent: "#8839ef", deep: "#6a2cba", light: true },
  { name: "TokyoNight", base: "#1a1b26", text: "#c0caf5", accent: "#7aa2f7", deep: "#5f7ec1" },
  { name: "YoRHa", base: "#DCD8C0", text: "#454138", accent: "#D35C31", deep: "#A54826", light: true },
];

const SHORTCUTS = [
  ["Launcher", "Meta+R"],
  ["Calculadora", "Alt+Space"],
  ["Historial del portapapeles", "Meta+V"],
  ["Notificaciones", "Meta+N"],
  ["Carrusel de temas", "Meta+T"],
  ["Menú de sesión", "Meta+M"],
  ["Todos los atajos, con buscador", "Meta+K"],
];

const STORAGE_KEY = "rice-theme";

function caps(sequence) {
  const row = document.createElement("span");
  row.className = "keys";
  for (const key of sequence.split("+")) {
    const cap = document.createElement("span");
    cap.className = "cap";
    cap.textContent = key;
    row.append(cap);
  }
  return row;
}

function applyTheme(theme, persist = true) {
  const root = document.documentElement;
  root.style.setProperty("--base", theme.base);
  root.style.setProperty("--text-seed", theme.text);
  root.style.setProperty("--accent", theme.accent);
  root.style.setProperty("--accent-deep", theme.deep);
  root.style.setProperty("--wallpaper", `url("/themes/${theme.name}.webp")`);
  root.toggleAttribute("data-light", Boolean(theme.light));
  document.querySelector('meta[name="theme-color"]')?.setAttribute("content", theme.base);
  for (const card of document.querySelectorAll(".theme")) {
    card.setAttribute("aria-checked", String(card.dataset.name === theme.name));
    card.tabIndex = card.dataset.name === theme.name ? 0 : -1;
  }
  if (persist) {
    try { localStorage.setItem(STORAGE_KEY, theme.name); } catch {}
  }
}

function buildThemes() {
  const host = document.getElementById("themes");
  for (const theme of THEMES) {
    const card = document.createElement("button");
    card.type = "button";
    card.className = "theme";
    card.dataset.name = theme.name;
    card.setAttribute("role", "radio");
    card.style.backgroundImage = `url("/themes/${theme.name}.webp")`;
    card.innerHTML = `<span class="theme-label"><span class="swatch"></span>${theme.name}</span>`;
    card.querySelector(".swatch").style.background = theme.accent;
    card.addEventListener("click", () => applyTheme(theme));
    host.append(card);
  }
  // Arrow keys move between themes, as in a radio group.
  host.addEventListener("keydown", (event) => {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key];
    if (!step) return;
    event.preventDefault();
    const cards = [...host.children];
    const index = cards.findIndex((card) => card.getAttribute("aria-checked") === "true");
    const next = cards[(index + step + cards.length) % cards.length];
    applyTheme(THEMES.find((theme) => theme.name === next.dataset.name));
    next.focus();
  });
}

function buildShortcuts() {
  const host = document.getElementById("shortcuts");
  for (const [label, keys] of SHORTCUTS) {
    const row = document.createElement("div");
    row.className = "shortcut";
    const name = document.createElement("span");
    name.textContent = label;
    row.append(name, caps(keys));
    host.append(row);
  }
  for (const inline of document.querySelectorAll("kbd-row")) {
    inline.replaceWith(caps(inline.dataset.keys));
  }
}

buildThemes();
buildShortcuts();

let saved = null;
try { saved = localStorage.getItem(STORAGE_KEY); } catch {}
applyTheme(THEMES.find((theme) => theme.name === saved) || THEMES[0], false);
