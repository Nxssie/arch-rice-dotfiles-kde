#!/usr/bin/env python3
"""plymouth-lib.py — generate the Hyperion Ring Plymouth theme from theme-switcher.

Derives every colour from the active theme's kitty.conf + palette.conf using the
exact same formulas as ~/.config/quickshell/Theme.qml and grub-lib.py so boot
flows seamlessly: GRUB -> Plymouth -> SDDM -> Quickshell.

Usage:
  plymouth-lib.py build [THEME] --out DIR [--host NAME] [--preview PNG]
"""

from __future__ import annotations

import argparse
import importlib.util
import math
import os
import shutil
import socket
import subprocess
import tempfile
from pathlib import Path
from typing import Dict, Tuple

from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = Path(__file__).resolve().parent
THEME_ID = "hyperion-plymouth"
INSTALL_DIR = f"/usr/share/plymouth/themes/{THEME_ID}"
FRAME_COUNT = 60

# Reuse the exact Theme.qml colour derivation and background builder from grub-lib.py
_spec = importlib.util.spec_from_file_location("hyperion_grub_lib", SCRIPT_DIR / "grub-lib.py")
assert _spec and _spec.loader
_gl = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_gl)

RGB = Tuple[int, int, int]
RGBA = Tuple[int, int, int, int]


def render_arch_logo(size: int, col: RGBA) -> Image.Image:
    s = size * 4
    im = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    sc = s / 112.0
    outer = [
        (x * sc, y * sc)
        for x, y in [
            (56, 12),
            (98, 96),
            (76, 90),
            (65, 72),
            (56, 56),
            (47, 72),
            (36, 90),
            (14, 96),
        ]
    ]
    d.polygon(outer, fill=col)
    d.pieslice([42 * sc, 68 * sc, 70 * sc, 108 * sc], start=180, end=360, fill=(0, 0, 0, 0))
    return im.resize((size, size), Image.Resampling.LANCZOS)


# Optional local logo (gitignored): any SVG, drawn as a flat silhouette in
# the theme's text colour. Without it the splash shows the Arch logo.
CUSTOM_LOGO_SVG = SCRIPT_DIR / "plymouth-logo.svg"


def render_custom_logo(size: int, col: RGBA) -> Image.Image | None:
    """plymouth-logo.svg as a flat silhouette in one colour, like the Arch one.

    Rasterised with rsvg-convert; None when the SVG or the tool is missing,
    so the caller falls back to the Arch logo.
    """
    rsvg = shutil.which("rsvg-convert")
    if not rsvg or not CUSTOM_LOGO_SVG.is_file():
        return None
    with tempfile.TemporaryDirectory() as tmp:
        png = Path(tmp) / "logo.png"
        subprocess.run([rsvg, "-w", str(size * 4), "-h", str(size * 4), "-o", str(png), str(CUSTOM_LOGO_SVG)], check=True)
        mask = Image.open(png).convert("RGBA").getchannel("A")
    mask = mask.crop(mask.getbbox() or (0, 0, mask.width, mask.height))
    side = max(mask.size)
    square = Image.new("L", (side, side), 0)
    square.paste(mask, ((side - mask.width) // 2, (side - mask.height) // 2))
    mask = square.resize((size, size), Image.Resampling.LANCZOS)
    fill = Image.new("RGBA", (size, size), col[:3] + (0,))
    fill.putalpha(mask.point(lambda a: a * col[3] // 255))
    return fill


def render_ring_track(size: int, stroke: int, col: RGBA) -> Image.Image:
    scale = 4
    S = size * scale
    W = stroke * scale
    pad = W * 2
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.arc([pad, pad, S - pad, S - pad], start=0, end=360, fill=col, width=W)
    return im.resize((size, size), Image.Resampling.LANCZOS)


def render_ring_frame(size: int, stroke: int, accent: RGB, head_deg: float, sweep_deg: float = 112.0) -> Image.Image:
    """Render one crisp 4x-supersampled frame of a tapered spinning ring arc."""
    scale = 4
    S = size * scale
    W = stroke * scale
    pad = W * 2
    cx = cy = S / 2.0
    radius = (S - 2 * pad - W) / 2.0
    cap_r = W / 2.0

    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    steps = 220
    # Dense sub-degree strokes produce a liquid-smooth tapered arc with rounded
    # endcaps and zero beadiness after 4x LANCZOS downsampling.
    for i in range(steps + 1):
        t = i / steps  # 0 at tail, 1 at head
        ang_deg = head_deg - sweep_deg * (1.0 - t)
        ang = math.radians(ang_deg)
        px = cx + radius * math.cos(ang)
        py = cy + radius * math.sin(ang)
        alpha = 0.06 + 0.94 * (t ** 1.45)
        col = _gl.rgba(accent, alpha)
        d.ellipse([px - cap_r, py - cap_r, px + cap_r, py + cap_r], fill=col)

    return im.resize((size, size), Image.Resampling.LANCZOS)


def render_tracked_text_png(
    text: str,
    font_path: Path,
    font_size: int,
    col: RGB,
    alpha: float = 1.0,
    tracking: int = 0,
    glow_col: RGB | None = None,
    glow_alpha: float = 0.0,
) -> Image.Image:
    from PIL import ImageFilter

    scale = 2
    font = ImageFont.truetype(str(font_path), font_size * scale)
    track = tracking * scale
    tmp = Image.new("RGBA", (1, 1), (0, 0, 0, 0))
    td = ImageDraw.Draw(tmp)

    glyphs = list(text)
    advances = []
    max_top = 0
    max_bot = 0
    for ch in glyphs:
        bb = td.textbbox((0, 0), ch, font=font)
        adv = td.textlength(ch, font=font)
        advances.append((ch, adv, bb))
        max_top = min(max_top, bb[1])
        max_bot = max(max_bot, bb[3])

    total_w = int(math.ceil(sum(a for _, a, _ in advances) + max(0, len(glyphs) - 1) * track))
    total_h = max(1, max_bot - max_top)
    pad_x, pad_y = 24 * scale, 16 * scale
    im = Image.new("RGBA", (total_w + 2 * pad_x, total_h + 2 * pad_y), (0, 0, 0, 0))

    if glow_col is not None and glow_alpha > 0:
        glow = Image.new("RGBA", im.size, (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow)
        x = float(pad_x)
        y = float(pad_y - max_top)
        for ch, adv, _ in advances:
            gd.text((x, y), ch, font=font, fill=_gl.rgba(glow_col, glow_alpha))
            x += adv + track
        glow = glow.filter(ImageFilter.GaussianBlur(radius=6 * scale))
        im = Image.alpha_composite(im, glow)

    d = ImageDraw.Draw(im)
    x = float(pad_x)
    y = float(pad_y - max_top)
    for ch, adv, _ in advances:
        d.text((x, y), ch, font=font, fill=_gl.rgba(col, alpha))
        x += adv + track

    return im.resize((im.width // scale, im.height // scale), Image.Resampling.LANCZOS)


def render_monolith_label(
    host_upper: str,
    subtitle: str | None,
    mono_med: Path,
    mono_reg: Path,
    tok: Dict[str, object],
) -> Image.Image:
    text_rgb: RGB = tok["text"]  # type: ignore[assignment]
    accent_rgb: RGB = tok["accent"]  # type: ignore[assignment]
    faint_rgb: RGB = tok["text_faint"]  # type: ignore[assignment]
    is_light: bool = tok["is_light"]  # type: ignore[assignment]

    title_img = render_tracked_text_png(
        host_upper,
        mono_med,
        font_size=38,
        col=text_rgb,
        alpha=0.96,
        tracking=22,
        glow_col=accent_rgb if not is_light else None,
        glow_alpha=0.40 if not is_light else 0.0,
    )
    if not subtitle:
        return title_img

    sub_img = render_tracked_text_png(
        subtitle,
        mono_reg,
        font_size=11,
        col=faint_rgb,
        alpha=0.82,
        tracking=5,
    )
    w = max(title_img.width, sub_img.width)
    gap = 4
    h = title_img.height + gap + sub_img.height
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.alpha_composite(title_img, ((w - title_img.width) // 2, 0))
    out.alpha_composite(sub_img, ((w - sub_img.width) // 2, title_img.height + gap))
    return out


def write_plymouth_files(out_dir: Path, tok: Dict[str, object], theme_name: str) -> None:
    text_rgb: RGB = tok["text"]  # type: ignore[assignment]
    dim_rgb: RGB = tok["text_dim"]  # type: ignore[assignment]
    base_rgb: RGB = tok["base"]  # type: ignore[assignment]

    plymouth_desc = f"""[Plymouth Theme]
Name=Hyperion Ring ({theme_name})
Description=Hyperion minimal Arch ring splash derived from theme-switcher
ModuleName=script

[script]
ImageDir={INSTALL_DIR}
ScriptFile={INSTALL_DIR}/{THEME_ID}.script
"""
    (out_dir / f"{THEME_ID}.plymouth").write_text(plymouth_desc, encoding="utf-8")

    # Normalised 0..1 RGB floats for Plymouth's Image.Text()
    tr, tg, tb = text_rgb[0] / 255.0, text_rgb[1] / 255.0, text_rgb[2] / 255.0
    dr, dg, db = dim_rgb[0] / 255.0, dim_rgb[1] / 255.0, dim_rgb[2] / 255.0
    br, bg_c, bb = base_rgb[0] / 255.0, base_rgb[1] / 255.0, base_rgb[2] / 255.0

    script = f"""// Hyperion Ring Plymouth theme — generated from theme-switcher ({theme_name})

Window.SetBackgroundTopColor({br:.4f}, {bg_c:.4f}, {bb:.4f});
Window.SetBackgroundBottomColor({br:.4f}, {bg_c:.4f}, {bb:.4f});

screen_w = Window.GetWidth();
screen_h = Window.GetHeight();
cx = Math.Int(screen_w / 2);
cy = Math.Int(screen_h / 2);

// Cover-scale blurred wallpaper scrim so every resolution & aspect ratio fills cleanly.
bg_raw = Image("background.png");
bg_w = bg_raw.GetWidth();
bg_h = bg_raw.GetHeight();
scale_x = screen_w / bg_w;
scale_y = screen_h / bg_h;
bg_scale = scale_x;
if (scale_y > bg_scale) bg_scale = scale_y;
scaled_w = Math.Int(bg_w * bg_scale + 1);
scaled_h = Math.Int(bg_h * bg_scale + 1);
bg_img = bg_raw.Scale(scaled_w, scaled_h);
bg_sprite = Sprite(bg_img);
bg_sprite.SetPosition(Math.Int((screen_w - scaled_w) / 2), Math.Int((screen_h - scaled_h) / 2), -100);

// Ring track + animated accent arc + distro logo
ring_offset_y = -44;

track_img = Image("ring-track.png");
track_sprite = Sprite(track_img);
track_sprite.SetPosition(cx - Math.Int(track_img.GetWidth() / 2), cy - Math.Int(track_img.GetHeight() / 2) + ring_offset_y, 10);

frame_count = {FRAME_COUNT};
for (i = 0; i < frame_count; i++) {{
    if (i < 10)
        fname = "ring-0" + i + ".png";
    else
        fname = "ring-" + i + ".png";
    ring_frames[i] = Image(fname);
}}
ring_sprite = Sprite(ring_frames[0]);
ring_sprite.SetPosition(cx - Math.Int(ring_frames[0].GetWidth() / 2), cy - Math.Int(ring_frames[0].GetHeight() / 2) + ring_offset_y, 20);

logo_img = Image("logo.png");
logo_sprite = Sprite(logo_img);
logo_sprite.SetPosition(cx - Math.Int(logo_img.GetWidth() / 2), cy - Math.Int(logo_img.GetHeight() / 2) + ring_offset_y, 30);

// Mode-specific pre-rendered IBM Plex Mono caption
mode = Plymouth.GetMode();
if (mode == "shutdown")
    label_img = Image("label-shutdown.png");
else if (mode == "reboot")
    label_img = Image("label-reboot.png");
else
    label_img = Image("label-boot.png");

label_sprite = Sprite(label_img);
label_sprite.SetPosition(cx - Math.Int(label_img.GetWidth() / 2), cy + Math.Int(track_img.GetHeight() / 2) + ring_offset_y + 22, 30);

// Dynamic system message line (fsck / systemd alerts)
message_sprite = Sprite();
message_sprite.SetZ(40);

fun show_message(text) {{
    if (text == "" || !text) {{
        message_sprite.SetOpacity(0);
        return;
    }}
    msg_img = Image.Text(text, {dr:.4f}, {dg:.4f}, {db:.4f}, 0.9, "Sans 11");
    message_sprite.SetImage(msg_img);
    message_sprite.SetPosition(cx - Math.Int(msg_img.GetWidth() / 2), cy + Math.Int(track_img.GetHeight() / 2) + ring_offset_y + 92, 40);
    message_sprite.SetOpacity(1);
}}
Plymouth.SetMessageFunction(show_message);

// Optional LUKS password dialog (keeps theme portable for encrypted setups)
lock_box_img = Image("lock-box.png");
dot_img = Image("dot.png");
lock_box_sprite = Sprite(lock_box_img);
lock_box_sprite.SetPosition(cx - Math.Int(lock_box_img.GetWidth() / 2), cy + Math.Int(track_img.GetHeight() / 2) + ring_offset_y + 94, 50);
lock_box_sprite.SetOpacity(0);

prompt_sprite = Sprite();
prompt_sprite.SetZ(55);
prompt_sprite.SetOpacity(0);

max_dots = 20;
for (d = 0; d < max_dots; d++) {{
    dot_sprites[d] = Sprite(dot_img);
    dot_sprites[d].SetZ(60);
    dot_sprites[d].SetOpacity(0);
}}

fun hide_password_ui() {{
    lock_box_sprite.SetOpacity(0);
    prompt_sprite.SetOpacity(0);
    for (d = 0; d < max_dots; d++) dot_sprites[d].SetOpacity(0);
}}

fun display_password_callback(prompt, bullets) {{
    lock_box_sprite.SetOpacity(1);
    if (prompt && prompt != "") {{
        p_img = Image.Text(prompt, {tr:.4f}, {tg:.4f}, {tb:.4f}, 0.92, "Sans 11");
        prompt_sprite.SetImage(p_img);
        prompt_sprite.SetPosition(cx - Math.Int(p_img.GetWidth() / 2), cy + Math.Int(track_img.GetHeight() / 2) + ring_offset_y + 154, 55);
        prompt_sprite.SetOpacity(1);
    }}
    count = bullets;
    if (count > max_dots) count = max_dots;
    spacing = 14;
    total_w = count * spacing;
    start_x = cx - Math.Int(total_w / 2);
    dot_y = cy + Math.Int(track_img.GetHeight() / 2) + ring_offset_y + 94 + Math.Int((lock_box_img.GetHeight() - dot_img.GetHeight()) / 2);
    for (d = 0; d < max_dots; d++) {{
        if (d < count) {{
            dot_sprites[d].SetPosition(start_x + d * spacing, dot_y, 60);
            dot_sprites[d].SetOpacity(1);
        }} else {{
            dot_sprites[d].SetOpacity(0);
        }}
    }}
}}
Plymouth.SetDisplayPasswordFunction(display_password_callback);
Plymouth.SetDisplayNormalFunction(hide_password_ui);

// Smooth continuous spin (~50 Hz tick in Plymouth -> ~1.2 s per revolution)
tick = 0;
fun refresh_callback() {{
    idx = Math.Int(tick) % frame_count;
    ring_sprite.SetImage(ring_frames[idx]);
    tick = tick + 1;
}}
Plymouth.SetRefreshFunction(refresh_callback);

fun quit_callback() {{
    ring_sprite.SetOpacity(0);
    track_sprite.SetOpacity(0);
    logo_sprite.SetOpacity(0);
    label_sprite.SetOpacity(0);
    hide_password_ui();
}}
Plymouth.SetQuitFunction(quit_callback);
"""
    (out_dir / f"{THEME_ID}.script").write_text(script, encoding="utf-8")


def render_preview(out_dir: Path, preview_path: Path) -> None:
    bg = Image.open(out_dir / "background.png").convert("RGBA")
    w, h = bg.size
    cx, cy = w // 2, h // 2
    ring_offset_y = -44

    track = Image.open(out_dir / "ring-track.png").convert("RGBA")
    arc = Image.open(out_dir / "ring-45.png").convert("RGBA")
    logo = Image.open(out_dir / "logo.png").convert("RGBA")
    label = Image.open(out_dir / "label-boot.png").convert("RGBA")

    bg.alpha_composite(track, (cx - track.width // 2, cy - track.height // 2 + ring_offset_y))
    bg.alpha_composite(arc, (cx - arc.width // 2, cy - arc.height // 2 + ring_offset_y))
    bg.alpha_composite(logo, (cx - logo.width // 2, cy - logo.height // 2 + ring_offset_y))
    bg.alpha_composite(label, (cx - label.width // 2, cy + track.height // 2 + ring_offset_y + 22))

    bg.convert("RGB").save(preview_path, format="PNG", optimize=True)


def build_theme(theme_name: str, out_dir: Path, host_label: str, preview_path: Path | None = None) -> Dict[str, object]:
    tok = _gl.derive_tokens(theme_name)
    out_dir.mkdir(parents=True, exist_ok=True)

    is_light: bool = tok["is_light"]  # type: ignore[assignment]
    accent: RGB = tok["accent"]  # type: ignore[assignment]
    text_rgb: RGB = tok["text"]  # type: ignore[assignment]
    dim_rgb: RGB = tok["text_dim"]  # type: ignore[assignment]
    bar_rgb: RGB = tok["bar"]  # type: ignore[assignment]
    border_strong: RGB = tok["border_strong"]  # type: ignore[assignment]

    # 1. Exact same blurred wallpaper + scrim as hyperion-grub
    _gl.make_background(theme_name, tok, out_dir / "background.png")

    # 2. Ring track + 60 smooth tapered frames + Arch logo
    ring_size = 180
    render_ring_track(ring_size, stroke=4, col=_gl.rgba(border_strong, 0.48)).save(out_dir / "ring-track.png")
    for i in range(FRAME_COUNT):
        head_deg = (i * 360.0 / FRAME_COUNT) - 90.0
        render_ring_frame(ring_size, stroke=4, accent=accent, head_deg=head_deg).save(
            out_dir / f"ring-{i:02d}.png", format="PNG"
        )

    logo_col = _gl.rgba(text_rgb, 0.95)
    (render_custom_logo(72, logo_col) or render_arch_logo(76, logo_col)).save(out_dir / "logo.png")

    # 3. Pre-rendered ominous wide-tracked IBM Plex Mono monolith labels
    mono_reg = _gl.find_font_file("IBMPlexMono-Regular.ttf")
    mono_med = _gl.find_font_file("IBMPlexMono-Medium.ttf")
    host_upper = host_label.upper()
    render_monolith_label(host_upper, None, mono_med, mono_reg, tok).save(out_dir / "label-boot.png")
    render_monolith_label(host_upper, "SHUTTING DOWN", mono_med, mono_reg, tok).save(out_dir / "label-shutdown.png")
    render_monolith_label(host_upper, "RESTARTING", mono_med, mono_reg, tok).save(out_dir / "label-reboot.png")

    # 4. Optional LUKS password box & bullet
    lock_box = _gl.render_rounded_card(
        320,
        46,
        radius=10,
        fill=_gl.rgba(bar_rgb, 0.94 if is_light else 0.92),
        border_col=_gl.rgba(border_strong, 0.8),
        border_width=1,
    )
    lock_box.save(out_dir / "lock-box.png")

    dot = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    ImageDraw.Draw(dot).ellipse([4, 4, 27, 27], fill=_gl.rgba(accent, 0.96))
    dot.resize((8, 8), Image.Resampling.LANCZOS).save(out_dir / "dot.png")

    # 5. Plymouth metadata + script
    write_plymouth_files(out_dir, tok, theme_name)

    if preview_path is not None:
        render_preview(out_dir, preview_path)

    return {"theme": theme_name, "out_dir": str(out_dir), "frames": FRAME_COUNT}


def main() -> int:
    ap = argparse.ArgumentParser(description="Build Hyperion Ring Plymouth theme")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_build = sub.add_parser("build", help="Generate Plymouth theme directory")
    p_build.add_argument("theme", nargs="?", default=None, help="Theme name (default: active theme)")
    p_build.add_argument("--out", required=True, type=Path, help="Output directory")
    p_build.add_argument("--host", default=socket.gethostname(), help="Host label shown below ring")
    p_build.add_argument("--preview", type=Path, default=None, help="Optional 1920x1080 PNG preview")

    args = ap.parse_args()
    theme_name = args.theme or _gl.active_theme_name()
    info = build_theme(theme_name, args.out, args.host, args.preview)
    print(f"Built Hyperion Plymouth theme '{info['theme']}' ({info['frames']} frames) -> {info['out_dir']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
