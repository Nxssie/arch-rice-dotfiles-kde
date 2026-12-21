#!/usr/bin/env python3
"""limine-lib.py — theme the Limine boot menu from a theme-switcher theme.

Commands:
  build [Theme] --out DIR [--size WxH]
      Writes DIR/wallpaper.png (the GRUB background treatment: cover-cropped,
      blurred, scrimmed) and DIR/globals.conf (Limine global options).
  merge --conf limine.conf --globals globals.conf --out OUT
      Copies limine.conf to OUT with the managed global options replaced by
      globals.conf. Only the global section (before the first "/" entry) is
      touched; every entry, comment and unmanaged option is kept as is.

Colours and the wallpaper come from grub-lib.py, so GRUB, Plymouth and Limine
share one derivation.
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import sys
from pathlib import Path
from typing import Dict, List

SCRIPT_DIR = Path(__file__).resolve().parent

_spec = importlib.util.spec_from_file_location("grub_lib", SCRIPT_DIR / "grub-lib.py")
grub = importlib.util.module_from_spec(_spec)  # type: ignore[arg-type]
_spec.loader.exec_module(grub)  # type: ignore[union-attr]

# Where the wallpaper lives on the ESP, as Limine sees it (the partition that
# holds limine.conf) and as Linux mounts it (ESP_PATH).
ESP_WALLPAPER = "rice-theme/wallpaper.png"
BEGIN = "# >>> rice theme (setup-limine.sh) >>>"
END = "# <<< rice theme <<<"

# Global options this tool owns. Any of them outside our block is dropped so
# the block always wins (Limine keeps the last value it reads otherwise, and a
# second "wallpaper" would make it pick one at random).
MANAGED = {
    "wallpaper",
    "wallpaper_style",
    "backdrop",
    "interface_branding",
    "interface_branding_colour",
    "interface_branding_color",
    "interface_help_colour",
    "interface_help_color",
    "interface_help_colour_bright",
    "interface_help_color_bright",
    "term_palette",
    "term_palette_bright",
    "term_background",
    "term_foreground",
    "term_background_bright",
    "term_foreground_bright",
    "term_font_scale",
}


def os_name() -> str:
    """PRETTY_NAME from os-release, for the line on top of the menu."""
    for path in ("/etc/os-release", "/usr/lib/os-release"):
        try:
            for line in Path(path).read_text().splitlines():
                if line.startswith("PRETTY_NAME="):
                    return line.split("=", 1)[1].strip().strip('"')
        except OSError:
            continue
    return "Linux"


def hx(c) -> str:
    return grub.rgb_to_hex(c).lstrip("#")


def kitty_slots(theme: str) -> Dict[str, str]:
    return grub.parse_kv_colors(grub.THEME_ROOT / theme / "kitty.conf")


def globals_block(theme: str, wallpaper_hash: str) -> List[str]:
    tok = grub.derive_tokens(theme)
    kitty = kitty_slots(theme)

    def slot(i: int, fallback) -> str:
        v = kitty.get(f"color{i}")
        return v.lstrip("#").lower() if v else hx(fallback)

    normal = ";".join(slot(i, tok["text_dim"]) for i in range(8))
    bright = ";".join(slot(i, tok["text"]) for i in range(8, 16))
    return [
        BEGIN,
        f"# theme: {theme}",
        f"wallpaper: boot():/{ESP_WALLPAPER}#{wallpaper_hash}",
        "wallpaper_style: stretched",
        f"backdrop: {hx(tok['base'])}",
        f"interface_branding: {os_name()}",
        f"interface_branding_colour: {hx(tok['accent'])}",
        f"interface_help_colour: {hx(tok['text_dim'])}",
        f"interface_help_colour_bright: {hx(tok['accent'])}",
        # The 8x16 font at its own size; Limine only scales by whole numbers.
        "term_font_scale: 1x1",
        f"term_palette: {normal}",
        f"term_palette_bright: {bright}",
        # TT is transparency: ff leaves no panel, the wallpaper is already
        # blurred and darkened for the text.
        f"term_background: ff{hx(tok['base'])}",
        f"term_foreground: {hx(tok['text'])}",
        # The selected entry: the accent, with the text the shell puts on it.
        f"term_background_bright: {hx(tok['accent'])}",
        f"term_foreground_bright: {hx(tok['on_accent'])}",
        END,
    ]


def build(theme: str, out: Path, size: str) -> None:
    w, h = (int(v) for v in size.lower().split("x"))
    out.mkdir(parents=True, exist_ok=True)
    tok = grub.derive_tokens(theme)
    wall = out / "wallpaper.png"
    grub.make_background(theme, tok, wall, (w, h))
    # Same digest as b2sum: Limine checks it, and with Secure Boot and an
    # enrolled config it silently skips a wallpaper that has no hash.
    digest = hashlib.blake2b(wall.read_bytes()).hexdigest()
    (out / "globals.conf").write_text("\n".join(globals_block(theme, digest)) + "\n")
    (out / "theme").write_text(theme + "\n")


def option_key(line: str) -> str | None:
    s = line.strip()
    if not s or s.startswith("#") or ":" not in s:
        return None
    return s.split(":", 1)[0].strip().lower()


def merge(conf: str, block: List[str]) -> str:
    lines = conf.splitlines()
    first_entry = next((i for i, l in enumerate(lines) if l.lstrip().startswith("/")), len(lines))
    head, rest = lines[:first_entry], lines[first_entry:]

    # The block goes where the first option it replaces was, so lines that
    # belong next to the first entry (limine-entry-tool's "comment:
    # machine-id=...") stay there.
    kept: List[str] = []
    at: int | None = None
    inside = False
    for line in head:
        s = line.strip()
        if s == BEGIN:
            inside = True
        if inside or option_key(line) in MANAGED:
            if at is None:
                at = len(kept)
            if s == END:
                inside = False
            continue
        kept.append(line)
    if inside:
        raise SystemExit("limine.conf has an unterminated rice theme block; fix it by hand")

    if at is None:
        # Nothing to replace: after the last option, before any trailing
        # comment:/blank lines.
        at = len(kept)
        while at and (not kept[at - 1].strip() or option_key(kept[at - 1]) == "comment"):
            at -= 1
    return "\n".join(kept[:at] + block + kept[at:] + rest) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("build")
    p.add_argument("theme", nargs="?", default=None)
    p.add_argument("--out", required=True, type=Path)
    p.add_argument("--size", default="1920x1080")

    x = sub.add_parser("extract", help="print the managed options limine.conf has now")
    x.add_argument("--conf", required=True, type=Path)

    m = sub.add_parser("merge")
    m.add_argument("--conf", required=True, type=Path)
    m.add_argument("--globals", required=True, type=Path)
    m.add_argument("--out", required=True, type=Path)

    a = ap.parse_args()
    if a.cmd == "build":
        theme = a.theme or grub.active_theme_name()
        if not (grub.THEME_ROOT / theme / "kitty.conf").is_file():
            print(f"Unknown theme: {theme}", file=sys.stderr)
            return 1
        build(theme, a.out, a.size)
        print(f"Built Limine theme '{theme}' -> {a.out}")
    elif a.cmd == "extract":
        for line in a.conf.read_text().splitlines():
            if line.lstrip().startswith("/"):
                break
            if option_key(line) in MANAGED:
                print(line.strip())
    else:
        block = a.globals.read_text().splitlines()
        a.out.write_text(merge(a.conf.read_text(), block))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
