#!/usr/bin/env python3
"""grub-lib.py — generate a Hyperion GRUB2 theme from any theme-switcher theme.

Mirrors the exact colour derivation in ~/.config/quickshell/Theme.qml and
~/.config/theme-switcher/sddm-lib.sh so GRUB belongs to the same visual system
as the desktop shell and SDDM greeter.

Usage:
  grub-lib.py build [THEME] --out DIR [--host NAME] [--preview PNG]
  grub-lib.py preview [THEME] --out PNG [--host NAME]
"""

from __future__ import annotations

import argparse
import math
import os
import re
import socket
import struct
import subprocess
import sys
from pathlib import Path
from typing import Dict, Tuple

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HOME = Path.home()
THEME_ROOT = Path(os.environ.get("THEME_ROOT", HOME / ".config/theme-switcher/themes"))
KITTY_CURRENT = HOME / ".config/theme-switcher/current/kitty.conf"
FONT_DIRS = [
    HOME / ".local/share/fonts/hyperion",
    Path("/usr/local/share/fonts/hyperion"),
]

RGB = Tuple[int, int, int]
RGBA = Tuple[int, int, int, int]


def hex_to_rgb(h: str) -> RGB:
    h = h.strip().lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def rgb_to_hex(c: RGB) -> str:
    return "#{:02x}{:02x}{:02x}".format(
        max(0, min(255, int(round(c[0])))),
        max(0, min(255, int(round(c[1])))),
        max(0, min(255, int(round(c[2])))),
    )


def mix(a: RGB, b: RGB, t: float) -> RGB:
    return (
        int(round(a[0] + (b[0] - a[0]) * t)),
        int(round(a[1] + (b[1] - a[1]) * t)),
        int(round(a[2] + (b[2] - a[2]) * t)),
    )


def rgba(c: RGB, alpha: float) -> RGBA:
    return (c[0], c[1], c[2], max(0, min(255, int(round(alpha * 255)))))


def luma(c: RGB) -> float:
    return (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) / 255.0


def active_theme_name() -> str:
    current_file = THEME_ROOT.parent / "current" / "name"
    if current_file.is_file():
        name = current_file.read_text(encoding="utf-8").strip()
        if name and (THEME_ROOT / name / "kitty.conf").is_file():
            return name
    if KITTY_CURRENT.exists():
        resolved = KITTY_CURRENT.resolve()
        if resolved.name == "kitty.conf" and resolved.parent.parent == THEME_ROOT:
            return resolved.parent.name
    return "Catppuccin"


def parse_kv_colors(path: Path) -> Dict[str, str]:
    out: Dict[str, str] = {}
    if not path.is_file():
        return out
    pat = re.compile(r"^\s*([A-Za-z0-9_]+)\s+(#[0-9a-fA-F]{6})(?:\s|$)")
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        m = pat.match(line)
        if m:
            out[m.group(1).lower()] = m.group(2)
    return out


def pick_accent(colors: Dict[str, str]) -> str:
    for key in ("cursor", "color4", "color6", "color9", "color1"):
        val = colors.get(key)
        if not val:
            continue
        r, g, b = [v / 255.0 for v in hex_to_rgb(val)]
        hi, lo = max(r, g, b), min(r, g, b)
        sat = (hi - lo) / hi if hi > 0 else 0.0
        if sat >= 0.35 and (hi + lo) / 2.0 <= 0.85:
            return val
    return colors.get("cursor") or colors.get("color9") or "#cba6f7"


def derive_tokens(theme_name: str) -> Dict[str, object]:
    tdir = THEME_ROOT / theme_name
    kitty = parse_kv_colors(tdir / "kitty.conf")
    if "background" not in kitty:
        raise FileNotFoundError(f"No kitty.conf with background in {tdir}")
    palette = parse_kv_colors(tdir / "palette.conf")

    black: RGB = (0, 0, 0)
    white: RGB = (255, 255, 255)
    seed_base = hex_to_rgb(kitty["background"])
    seed_text = hex_to_rgb(kitty.get("foreground") or kitty.get("color7") or "#e6e6e6")
    seed_accent = hex_to_rgb(palette.get("accent") or pick_accent(kitty))
    seed_accent_deep = hex_to_rgb(palette["accentdeep"]) if "accentdeep" in palette else mix(seed_accent, black, 0.22)

    is_light = luma(seed_base) > 0.5
    light_tint = mix(white, seed_accent, 0.08)

    base = seed_base if is_light else mix(seed_base, seed_text, 0.06)
    bar = mix(seed_base, light_tint, 0.86) if is_light else mix(seed_base, seed_text, 0.09)
    surface = mix(seed_base, light_tint, 0.93) if is_light else mix(seed_base, seed_text, 0.13)
    surface_raised = mix(seed_base, light_tint, 0.68) if is_light else mix(seed_base, seed_text, 0.21)
    border = mix(seed_base, black, 0.11) if is_light else mix(seed_base, seed_text, 0.24)
    border_strong = mix(seed_base, black, 0.26) if is_light else mix(seed_base, seed_text, 0.38)

    text = mix(seed_text, black, 0.08) if is_light else mix(seed_text, white, 0.34)
    text_soft = mix(text, surface, 0.16)
    text_dim = mix(text, surface, 0.35 if is_light else 0.32)
    text_faint = mix(text, surface, 0.50)

    on_accent = (
        (mix(seed_text, black, 0.40) if is_light else mix(seed_base, black, 0.72))
        if luma(seed_accent) > 0.45
        else white
    )
    ok = mix(hex_to_rgb("#43c792"), seed_base, 0.12)
    warn = mix(hex_to_rgb("#e0a54a"), seed_base, 0.12)
    critical = mix(hex_to_rgb("#e2564f"), seed_base, 0.08)

    return {
        "name": theme_name,
        "is_light": is_light,
        "seed_base": seed_base,
        "base": base,
        "bar": bar,
        "surface": surface,
        "surface_raised": surface_raised,
        "border": border,
        "border_strong": border_strong,
        "text": text,
        "text_soft": text_soft,
        "text_dim": text_dim,
        "text_faint": text_faint,
        "accent": seed_accent,
        "accent_deep": seed_accent_deep,
        "on_accent": on_accent,
        "ok": ok,
        "warn": warn,
        "critical": critical,
    }


def find_wallpaper(theme_name: str) -> Path | None:
    tdir = THEME_ROOT / theme_name
    for ext in ("png", "jpg", "jpeg"):
        p = tdir / f"wallpaper.{ext}"
        if p.exists():
            return p.resolve()
    return None


def find_font_file(filename: str) -> Path:
    for d in FONT_DIRS:
        p = d / filename
        if p.is_file():
            return p
    raise FileNotFoundError(f"Font {filename} not found in {', '.join(str(d) for d in FONT_DIRS)}")


def read_pf2_name(pf2_path: Path) -> str:
    data = pf2_path.read_bytes()
    pos = 0
    while pos + 8 <= len(data):
        tag = data[pos : pos + 4]
        length = struct.unpack(">I", data[pos + 4 : pos + 8])[0]
        val = data[pos + 8 : pos + 8 + length]
        if tag == b"NAME":
            return val.rstrip(b"\x00").decode("utf-8")
        if tag == b"DATA":
            break
        pos += 8 + length
    raise ValueError(f"No NAME section in PF2 font {pf2_path}")


def build_pf2_font(ttf_path: Path, out_path: Path, size: int, bold: bool = False, name_override: str | None = None) -> str:
    cmd = ["grub-mkfont", "-s", str(size)]
    if bold:
        cmd.append("-b")
    if name_override:
        cmd.extend(["-n", name_override])
    cmd.extend(["-o", str(out_path), str(ttf_path)])
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"grub-mkfont failed for {ttf_path}: {res.stderr}")
    return read_pf2_name(out_path)


def make_background(theme_name: str, tok: Dict[str, object], out_path: Path, size: Tuple[int, int] = (1920, 1080)) -> Image.Image:
    w, h = size
    wall_path = find_wallpaper(theme_name)
    base: RGB = tok["base"]  # type: ignore[assignment]
    is_light: bool = tok["is_light"]  # type: ignore[assignment]

    if wall_path and wall_path.is_file():
        img = Image.open(wall_path).convert("RGB")
        # Cover-crop to exact 16:9 target
        src_ratio = img.width / img.height
        dst_ratio = w / h
        if src_ratio > dst_ratio:
            new_w = int(round(img.height * dst_ratio))
            left = (img.width - new_w) // 2
            img = img.crop((left, 0, left + new_w, img.height))
        else:
            new_h = int(round(img.width / dst_ratio))
            top = (img.height - new_h) // 2
            img = img.crop((0, top, img.width, top + new_h))
        img = img.resize((w, h), Image.Resampling.LANCZOS)
        img = img.filter(ImageFilter.GaussianBlur(radius=9))
        scrim_alpha = 0.72 if is_light else 0.74
        scrim = Image.new("RGBA", (w, h), rgba(base, scrim_alpha))
        composed = Image.alpha_composite(img.convert("RGBA"), scrim)
    else:
        composed = Image.new("RGBA", (w, h), rgba(base, 1.0))

    # Subtle radial vignette so focus settles cleanly on the centred platter
    vig = Image.new("L", (240, 135), 0)
    vdraw = ImageDraw.Draw(vig)
    for y in range(135):
        dy = (y - 67.5) / 67.5
        for x in range(240):
            dx = (x - 120.0) / 120.0
            dist = math.sqrt(dx * dx + dy * dy)
            val = int(max(0.0, min(1.0, (dist - 0.55) / 0.85)) * (36 if is_light else 88))
            vig.putpixel((x, y), val)
    vig = vig.resize((w, h), Image.Resampling.BILINEAR)
    edge_col = mix(base, (0, 0, 0), 0.35 if is_light else 0.70)
    vig_layer = Image.new("RGBA", (w, h), (edge_col[0], edge_col[1], edge_col[2], 0))
    vig_layer.putalpha(vig)
    composed = Image.alpha_composite(composed, vig_layer)

    rgb = composed.convert("RGB")
    rgb.save(out_path, format="PNG", optimize=True)
    return rgb


def save_nine_slice(img: Image.Image, prefix: Path, corner: int) -> None:
    w, h = img.size
    c = corner
    mx = w // 2
    my = h // 2
    slices = {
        "nw": (0, 0, c, c),
        "n": (mx, 0, mx + 1, c),
        "ne": (w - c, 0, w, c),
        "w": (0, my, c, my + 1),
        "c": (mx, my, mx + 1, my + 1),
        "e": (w - c, my, w, my + 1),
        "sw": (0, h - c, c, h),
        "s": (mx, h - c, mx + 1, h),
        "se": (w - c, h - c, w, h),
    }
    for suffix, box in slices.items():
        part = img.crop(box).convert("RGBA")
        part.save(f"{prefix}_{suffix}.png", format="PNG")


def render_rounded_card(
    width: int,
    height: int,
    radius: int,
    fill: RGBA,
    border_col: RGBA | None = None,
    border_width: int = 1,
    top_highlight: RGBA | None = None,
    left_stripe: Tuple[RGBA, int] | None = None,
) -> Image.Image:
    scale = 4
    W, H, R = width * scale, height * scale, radius * scale
    bw = border_width * scale

    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle([0, 0, W - 1, H - 1], radius=R, fill=fill)

    if left_stripe is not None:
        stripe_col, stripe_w = left_stripe
        mask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, W - 1, H - 1], radius=R, fill=255)
        stripe = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(stripe).rectangle([0, 0, stripe_w * scale - 1, H - 1], fill=stripe_col)
        stripe_clipped = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        stripe_clipped.paste(stripe, (0, 0), mask)
        img = Image.alpha_composite(img, stripe_clipped)
        draw = ImageDraw.Draw(img)

    if top_highlight is not None:
        draw.line([(R, bw), (W - R, bw)], fill=top_highlight, width=scale)

    if border_col is not None and border_width > 0:
        draw.rounded_rectangle([0, 0, W - 1, H - 1], radius=R, outline=border_col, width=bw)

    return img.resize((width, height), Image.Resampling.LANCZOS)


def make_scrollbar_thumb(tok: Dict[str, object], out_dir: Path) -> None:
    accent: RGB = tok["accent"]  # type: ignore[assignment]
    col = rgba(accent, 0.72)
    scale = 4
    w, h = 6, 18
    img = Image.new("RGBA", (w * scale, h * scale), (0, 0, 0, 0))
    ImageDraw.Draw(img).rounded_rectangle(
        [0, 0, w * scale - 1, h * scale - 1],
        radius=(w * scale) // 2,
        fill=col,
    )
    thumb = img.resize((w, h), Image.Resampling.LANCZOS)
    thumb.crop((0, 0, w, 4)).save(out_dir / "scrollbar_thumb_n.png", format="PNG")
    thumb.crop((0, 4, w, h - 4)).save(out_dir / "scrollbar_thumb_c.png", format="PNG")
    thumb.crop((0, h - 4, w, h)).save(out_dir / "scrollbar_thumb_s.png", format="PNG")


def make_icons(tok: Dict[str, object], icons_dir: Path) -> None:
    icons_dir.mkdir(parents=True, exist_ok=True)
    accent: RGB = tok["accent"]  # type: ignore[assignment]
    text_soft: RGB = tok["text_soft"]  # type: ignore[assignment]
    text_dim: RGB = tok["text_dim"]  # type: ignore[assignment]
    warn: RGB = tok["warn"]  # type: ignore[assignment]

    S = 112  # 4x supersampling -> 28x28

    def finish(im: Image.Image, name: str) -> None:
        im.resize((28, 28), Image.Resampling.LANCZOS).save(icons_dir / f"{name}.png", format="PNG")

    # 1. Arch Linux geometric peak
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    col = rgba(accent, 0.96)
    outer = [(56, 12), (98, 96), (76, 90), (65, 72), (56, 56), (47, 72), (36, 90), (14, 96)]
    d.polygon(outer, fill=col)
    # Clean Arch inner notch
    d.pieslice([42, 68, 70, 108], start=180, end=360, fill=(0, 0, 0, 0))
    finish(im, "arch")

    # 2. Windows 4-pane minimal grid
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    col = rgba(text_soft, 0.88)
    gap = 8
    pad = 18
    cell = (S - 2 * pad - gap) // 2
    for row in range(2):
        for col_i in range(2):
            x0 = pad + col_i * (cell + gap)
            y0 = pad + row * (cell + gap)
            d.rounded_rectangle([x0, y0, x0 + cell, y0 + cell], radius=7, fill=col)
    finish(im, "windows")

    # 3. Snapshots (btrfs rewind clock)
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    col = rgba(warn, 0.95)
    d.arc([18, 18, 94, 94], start=35, end=325, fill=col, width=10)
    # Arrowhead at top-left
    d.polygon([(14, 34), (36, 22), (34, 46)], fill=col)
    # Clock hands
    d.line([(56, 56), (56, 34)], fill=col, width=8)
    d.line([(56, 56), (74, 66)], fill=col, width=8)
    d.ellipse([50, 50, 62, 62], fill=col)
    finish(im, "snapshots")

    # 4. Generic Linux / OS terminal glyph
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    col = rgba(text_dim, 0.92)
    d.rounded_rectangle([14, 22, 98, 90], radius=14, outline=col, width=8)
    d.line([(32, 44), (48, 56), (32, 68)], fill=col, width=8, joint="curve")
    d.line([(56, 68), (78, 68)], fill=col, width=8)
    finish(im, "gnu-linux")
    finish(im, "os")

    # 5. Submenu / advanced options chevron-layers
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    col = rgba(text_dim, 0.92)
    for y in (32, 56, 80):
        d.rounded_rectangle([20, y - 5, 76, y + 5], radius=5, fill=col)
    d.polygon([(82, 44), (96, 56), (82, 68)], fill=rgba(accent, 0.92))
    finish(im, "submenu")

    # 6. Recovery / firmware shield
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    col = rgba(warn, 0.90)
    d.polygon([(56, 14), (90, 28), (86, 64), (56, 98), (26, 64), (22, 28)], outline=col, width=8)
    d.line([(56, 36), (56, 60)], fill=col, width=8)
    d.ellipse([51, 68, 61, 78], fill=col)
    finish(im, "recovery")


def write_theme_txt(out_dir: Path, tok: Dict[str, object], fonts: Dict[str, str], host_label: str) -> None:
    is_light: bool = tok["is_light"]  # type: ignore[assignment]
    bar_rgb: RGB = tok["bar"]  # type: ignore[assignment]
    accent_rgb: RGB = tok["accent"]  # type: ignore[assignment]
    # Opaque accent fill blended into bar so centred progress text stays high-contrast
    prog_fg = mix(bar_rgb, accent_rgb, 0.26 if is_light else 0.30)
    prog_bg = mix(bar_rgb, (0, 0, 0) if is_light else (255, 255, 255), 0.05)

    text_hex = rgb_to_hex(tok["text"])  # type: ignore[arg-type]
    text_soft_hex = rgb_to_hex(tok["text_soft"])  # type: ignore[arg-type]
    text_dim_hex = rgb_to_hex(tok["text_dim"])  # type: ignore[arg-type]
    text_faint_hex = rgb_to_hex(tok["text_faint"])  # type: ignore[arg-type]
    accent_hex = rgb_to_hex(accent_rgb)
    base_hex = rgb_to_hex(tok["base"])  # type: ignore[arg-type]
    bar_hex = rgb_to_hex(bar_rgb)
    border_hex = rgb_to_hex(tok["border_strong"])  # type: ignore[arg-type]

    host_spaced = " ".join(host_label.upper())

    content = f"""# Hyperion GRUB2 theme — generated from theme-switcher ({tok['name']})
# Visual language mirrors ~/.config/quickshell/Theme.qml & SDDM hyperion-sddm.

title-text: ""
desktop-image: "background.png"
desktop-image-scale-method: "crop"
desktop-color: "{base_hex}"

terminal-font: "{fonts['mono_14']}"
terminal-box: "terminal_box_*.png"
terminal-left: "10%"
terminal-top: "12%"
terminal-width: "80%"
terminal-height: "76%"
terminal-border: "0"

message-font: "{fonts['mono_14']}"
message-color: "{text_hex}"
message-bg-color: "{bar_hex}"

# Monolithic host header above the boot card
+ label {{
    left = 20%
    top = 16%
    width = 60%
    height = 46
    align = "center"
    font = "{fonts['mono_med_28']}"
    color = "{text_hex}"
    text = "{host_spaced}"
}}

# Main boot selector card
+ boot_menu {{
    left = 20%
    top = 25%
    width = 60%
    height = 46%
    item_font = "{fonts['hanken_18']}"
    item_color = "{text_soft_hex}"
    selected_item_font = "{fonts['hanken_bold_18']}"
    selected_item_color = "{text_hex}"
    icon_width = 28
    icon_height = 28
    item_icon_space = 14
    item_height = 50
    item_padding = 16
    item_spacing = 8
    menu_pixmap_style = "menu_*.png"
    selected_item_pixmap_style = "select_*.png"
    scrollbar = true
    scrollbar_width = 6
    scrollbar_thumb = "scrollbar_thumb_*.png"
}}

# Auto-boot countdown bar
+ progress_bar {{
    id = "__timeout__"
    left = 20%
    top = 74%
    width = 60%
    height = 34
    font = "{fonts['mono_14']}"
    text_color = "{text_hex}"
    fg_color = "{rgb_to_hex(prog_fg)}"
    bg_color = "{rgb_to_hex(prog_bg)}"
    border_color = "{border_hex}"
    bar_style = "progress_bar_*.png"
    highlight_style = "progress_highlight_*.png"
    text = "Booting default in %d s"
}}

# Keybind hints
+ label {{
    left = 20%
    top = 81%
    width = 60%
    height = 24
    align = "center"
    font = "{fonts['mono_14']}"
    color = "{text_dim_hex}"
    text = "↑↓ Select   ·   Enter Boot   ·   e Edit   ·   c Console"
}}
"""
    (out_dir / "theme.txt").write_text(content, encoding="utf-8")


def render_preview(out_dir: Path, tok: Dict[str, object], host_label: str, preview_path: Path) -> None:
    """Render a 1920x1080 mockup showing how GRUB renders this theme."""
    bg = Image.open(out_dir / "background.png").convert("RGBA")
    w, h = bg.size
    draw = ImageDraw.Draw(bg)

    hanken_path = find_font_file("HankenGrotesk.ttf")
    mono_reg_path = find_font_file("IBMPlexMono-Regular.ttf")
    mono_med_path = find_font_file("IBMPlexMono-Medium.ttf")

    f_head = ImageFont.truetype(str(mono_med_path), 30)
    f_sub = ImageFont.truetype(str(mono_reg_path), 14)
    f_item = ImageFont.truetype(str(hanken_path), 19)
    f_item_sel = ImageFont.truetype(str(hanken_path), 19)
    f_hint = ImageFont.truetype(str(mono_reg_path), 14)

    x0 = int(w * 0.20)
    mw = int(w * 0.60)

    # Monolithic host header
    htitle = " ".join(host_label.upper())
    hb0 = draw.textbbox((0, 0), htitle, font=f_head)
    draw.text((x0 + (mw - (hb0[2] - hb0[0])) // 2, int(h * 0.16)), htitle, font=f_head, fill=tok["text"])

    # Card
    cy = int(h * 0.25)
    ch = int(h * 0.46)
    is_light: bool = tok["is_light"]  # type: ignore[assignment]
    bar_rgb: RGB = tok["bar"]  # type: ignore[assignment]
    border_strong: RGB = tok["border_strong"]  # type: ignore[assignment]
    accent_rgb: RGB = tok["accent"]  # type: ignore[assignment]

    card = render_rounded_card(
        mw,
        ch,
        radius=18,
        fill=rgba(bar_rgb, 0.94 if is_light else 0.92),
        border_col=rgba(border_strong, 0.72),
        border_width=1,
        top_highlight=rgba((255, 255, 255), 0.45 if is_light else 0.09),
    )
    bg.alpha_composite(card, (x0, cy))

    entries = [
        ("arch", "Arch Linux", True),
        ("submenu", "Advanced options for Arch Linux", False),
        ("snapshots", "Arch Linux snapshots", False),
        ("windows", "Windows 10", False),
        ("recovery", "UEFI Firmware Settings", False),
    ]

    pad = 24
    item_h = 52
    spacing = 8
    sel_pill = render_rounded_card(
        mw - 2 * pad,
        item_h,
        radius=10,
        fill=rgba(accent_rgb, 0.16 if is_light else 0.19),
        border_col=rgba(accent_rgb, 0.55),
        border_width=1,
        left_stripe=(rgba(accent_rgb, 1.0), 4),
    )

    iy = cy + 28
    for icon_name, label, selected in entries:
        if selected:
            bg.alpha_composite(sel_pill, (x0 + pad, iy))
        icon_p = out_dir / "icons" / f"{icon_name}.png"
        if icon_p.is_file():
            ic = Image.open(icon_p).convert("RGBA")
            bg.alpha_composite(ic, (x0 + pad + 18, iy + (item_h - ic.height) // 2))
        col = tok["text"] if selected else tok["text_soft"]
        tx = x0 + pad + 18 + 28 + 16
        tb = draw.textbbox((0, 0), label, font=f_item_sel if selected else f_item)
        ty = iy + (item_h - (tb[3] - tb[1])) // 2 - tb[1]
        draw = ImageDraw.Draw(bg)
        draw.text((tx, ty), label, font=f_item_sel if selected else f_item, fill=col)
        iy += item_h + spacing

    # Progress bar (rounded pill, showing 5s / 8s remaining)
    py = int(h * 0.74)
    ph = 30
    prog_fg = mix(bar_rgb, accent_rgb, 0.26 if is_light else 0.30)
    prog_bg = mix(bar_rgb, (0, 0, 0) if is_light else (255, 255, 255), 0.05)
    pbar = render_rounded_card(
        mw, ph, radius=9,
        fill=rgba(prog_bg, 0.92),
        border_col=rgba(border_strong, 0.72),
        border_width=1,
    )
    bg.alpha_composite(pbar, (x0, py))
    fill_w = int((mw - 2) * 0.625)
    pfill = render_rounded_card(
        fill_w, ph - 2, radius=8,
        fill=rgba(prog_fg, 0.96),
    )
    bg.alpha_composite(pfill, (x0 + 1, py + 1))
    draw = ImageDraw.Draw(bg)
    ptxt = "Booting default in 5 s"
    pb = draw.textbbox((0, 0), ptxt, font=f_sub)
    draw.text(
        (x0 + (mw - (pb[2] - pb[0])) // 2, py + (ph - (pb[3] - pb[1])) // 2 - pb[1]),
        ptxt,
        font=f_sub,
        fill=tok["text"],
    )

    # Bottom hints
    htxt = "↑↓ Select   ·   Enter Boot   ·   e Edit   ·   c Console"
    hb = draw.textbbox((0, 0), htxt, font=f_hint)
    draw.text((x0 + (mw - (hb[2] - hb[0])) // 2, int(h * 0.81)), htxt, font=f_hint, fill=tok["text_dim"])

    bg.convert("RGB").save(preview_path, format="PNG", optimize=True)


def build_theme(theme_name: str, out_dir: Path, host_label: str, preview_path: Path | None = None) -> Dict[str, object]:
    tok = derive_tokens(theme_name)
    out_dir.mkdir(parents=True, exist_ok=True)

    is_light: bool = tok["is_light"]  # type: ignore[assignment]
    bar_rgb: RGB = tok["bar"]  # type: ignore[assignment]
    base_rgb: RGB = tok["base"]  # type: ignore[assignment]
    border_strong: RGB = tok["border_strong"]  # type: ignore[assignment]
    accent_rgb: RGB = tok["accent"]  # type: ignore[assignment]

    # 1. Background
    make_background(theme_name, tok, out_dir / "background.png")

    # 2. 9-slice cards
    menu_img = render_rounded_card(
        80,
        80,
        radius=18,
        fill=rgba(bar_rgb, 0.94 if is_light else 0.92),
        border_col=rgba(border_strong, 0.72),
        border_width=1,
        top_highlight=rgba((255, 255, 255), 0.45 if is_light else 0.09),
    )
    save_nine_slice(menu_img, out_dir / "menu", corner=24)

    select_img = render_rounded_card(
        64,
        50,
        radius=8,
        fill=rgba(accent_rgb, 0.16 if is_light else 0.19),
        border_col=rgba(accent_rgb, 0.55),
        border_width=1,
        left_stripe=(rgba(accent_rgb, 1.0), 4),
    )
    save_nine_slice(select_img, out_dir / "select", corner=9)

    term_img = render_rounded_card(
        64,
        64,
        radius=12,
        fill=rgba(base_rgb, 0.96),
        border_col=rgba(border_strong, 0.85),
        border_width=1,
    )
    save_nine_slice(term_img, out_dir / "terminal_box", corner=14)

    prog_fg = mix(bar_rgb, accent_rgb, 0.26 if is_light else 0.30)
    prog_bg = mix(bar_rgb, (0, 0, 0) if is_light else (255, 255, 255), 0.05)
    prog_bar_img = render_rounded_card(
        48,
        34,
        radius=7,
        fill=rgba(prog_bg, 0.92),
        border_col=rgba(border_strong, 0.72),
        border_width=1,
    )
    save_nine_slice(prog_bar_img, out_dir / "progress_bar", corner=8)

    prog_hi_img = render_rounded_card(
        48,
        32,
        radius=6,
        fill=rgba(prog_fg, 0.96),
    )
    save_nine_slice(prog_hi_img, out_dir / "progress_highlight", corner=7)

    # 3. Scrollbar + Icons
    make_scrollbar_thumb(tok, out_dir)
    make_icons(tok, out_dir / "icons")

    # 4. PF2 fonts from the rice's own Hanken Grotesk + IBM Plex Mono
    hanken = find_font_file("HankenGrotesk.ttf")
    mono_reg = find_font_file("IBMPlexMono-Regular.ttf")
    mono_med = find_font_file("IBMPlexMono-Medium.ttf")

    fonts = {
        "hanken_18": build_pf2_font(hanken, out_dir / "hanken_18.pf2", 18, bold=False),
        "hanken_bold_18": build_pf2_font(hanken, out_dir / "hanken_bold_18.pf2", 18, bold=True),
        "mono_14": build_pf2_font(mono_reg, out_dir / "mono_14.pf2", 14, bold=False),
        "mono_med_28": build_pf2_font(mono_med, out_dir / "mono_med_28.pf2", 28, bold=False),
    }

    # 5. theme.txt
    write_theme_txt(out_dir, tok, fonts, host_label)

    # 6. Optional visual preview
    if preview_path is not None:
        render_preview(out_dir, tok, host_label, preview_path)

    return {"theme": theme_name, "out_dir": str(out_dir), "fonts": fonts}


def main() -> int:
    ap = argparse.ArgumentParser(description="Build Hyperion GRUB2 theme from theme-switcher")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_build = sub.add_parser("build", help="Generate GRUB theme directory")
    p_build.add_argument("theme", nargs="?", default=None, help="Theme name (default: active theme)")
    p_build.add_argument("--out", required=True, type=Path, help="Output directory")
    p_build.add_argument("--host", default=socket.gethostname(), help="Host label shown in header")
    p_build.add_argument("--preview", type=Path, default=None, help="Optional PNG preview output")

    args = ap.parse_args()
    theme_name = args.theme or active_theme_name()
    info = build_theme(theme_name, args.out, args.host, args.preview)
    print(f"Built Hyperion GRUB theme '{info['theme']}' -> {info['out_dir']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
