#!/usr/bin/env python3
"""Rebuild Google's Noto Emoji 3D (sbix) as a CBDT font Qt renders properly.

noto-fonts-emoji-3d ships sbix bitmaps (Apple's format). Qt/FreeType places
those wrong: KDE's emoji selector and the rice picker draw them off their
cells or not at all. The flat Noto Color Emoji is CBDT and renders fine, so
use it as the template: same glyph names, cmap and GSUB (ZWJ sequences, skin
tones), with each 136x128 bitmap replaced by the 3D drawing (sbix 109 ppem
strike, 128x128, centred). Glyphs the 3D font lacks keep the flat art.

Needs fonttools and pillow. Usage:
    noto-3d-cbdt.py [out.ttf]   (default ~/.local/share/fonts/Noto3DColorEmoji.ttf)
The output keeps the family name "Noto Color Emoji"; fontconfig must reject
the two system files (see ~/.config/fontconfig/conf.d/75-emoji.conf).
"""
import io
import os
import sys

from fontTools.ttLib import TTFont
from PIL import Image

FLAT = "/usr/share/fonts/noto/NotoColorEmoji.ttf"
SBIX = "/usr/share/fonts/noto/Noto-3D-192.ttf"
out = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser(
    "~/.local/share/fonts/Noto3DColorEmoji.ttf")

flat = TTFont(FLAT)
art = TTFont(SBIX)["sbix"].strikes[109].glyphs

replaced = kept = 0
for strike in flat["CBDT"].strikeData:
    for name, bitmap in strike.items():
        glyph = art.get(name)
        if glyph is None or glyph.graphicType != "png ":
            kept += 1
            continue
        m = bitmap.metrics
        src = Image.open(io.BytesIO(glyph.imageData)).convert("RGBA")
        if src.size != (m.height, m.height):
            src = src.resize((m.height, m.height), Image.LANCZOS)
        canvas = Image.new("RGBA", (m.width, m.height))
        canvas.paste(src, ((m.width - src.width) // 2, 0))
        buf = io.BytesIO()
        canvas.save(buf, "PNG", optimize=True)
        bitmap.imageData = buf.getvalue()
        replaced += 1

os.makedirs(os.path.dirname(out), exist_ok=True)
flat.save(out)
print(f"{out}: {replaced} glyphs from the 3D font, {kept} kept flat")
