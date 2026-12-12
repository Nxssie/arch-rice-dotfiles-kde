// Seeds copied from home/.config/theme-switcher/themes/*/{kitty,palette}.conf:
// background, foreground and the designed accent. Everything else is mixed
// from these in style.css, the way Theme.qml does it on the desktop.
const THEMES = [
  { name: "Catppuccin", base: "#1e1e2e", text: "#cdd6f4", accent: "#cba6f7", deep: "#9e81c0" },
  { name: "BlueDark", base: "#1b1b2d", text: "#c8d5f5", accent: "#6699dd", deep: "#4f77ac" },
  { name: "CyberPunk", base: "#0d0a15", text: "#cc88ff", accent: "#aa66ff", deep: "#844fc6" },
  { name: "ForestGreen", base: "#1a2a1a", text: "#a8cc8c", accent: "#77aa66", deep: "#5c844f" },
  { name: "RedDark", base: "#2d1b1b", text: "#e5b8b8", accent: "#dd6666", deep: "#ac4f4f" },
  { name: "SunsetWarm", base: "#2c1810", text: "#ffeaa7", accent: "#ff8c42", deep: "#c66d33" },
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
