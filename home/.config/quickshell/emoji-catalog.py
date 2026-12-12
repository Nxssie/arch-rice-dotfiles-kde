"""Read the installed GTK 4 emoji catalogue. The Spanish resource includes English."""
import json
import unicodedata

from gi.repository import Gio, GLib

# GTK represents tone slots with the lightest skin tone or a zero where
# the unmodified glyph needs an emoji presentation selector.
LIGHT = 0x1F3FB
PRESENTATION = "\ufe0f"
BASE_FOR_PAIR = {
    "men with bunny ears": "👯‍♂️", "women with bunny ears": "👯‍♀️",
    "men wrestling": "🤼‍♂️", "women wrestling": "🤼‍♀️",
}
# Shortcuts that don't occur in the CLDR names, or are too ambiguous there.
SHORTCUTS = {
    "😂": "risa risas jajaja jaja haha lol joy laugh", "🤣": "rofl descojone xdd",
    "😆": "xd", "🥹": "emocion", "🥺": "porfa porfi", "❤️": "amor corazon heart love <3",
    "👍": "ok vale bien like +1 pulgar", "👎": "dislike -1", "🙏": "gracias please porfavor",
    "👏": "aplauso aplausos clap", "👋": "hola adios bye", "💪": "fuerza gym",
    "🥳": "fiesta cumple", "😭": "llorar lloro cry", "💀": "muerto skull calavera",
    "💩": "caca mierda", "🥰": "carino", "😎": "guay cool", "😜": "lengua",
    "🔥": "fuego fire", "✅": "check tick visto", "❌": "cruz error", "💯": "100 cien",
    "👀": "ojos eyes", "🎉": "celebrar party", "🐱": "gato cat", "🐶": "perro dog",
    "🚗": "coche auto car", "⌨️": "teclado keyboard", "👁️": "ojo eye",
    "🇪🇸": "es espanol espanola", "🇬🇧": "uk britanica inglesa", "🇺🇸": "usa americana",
    "😡": "enfadado enfadada enfado angry", "😴": "sueno dormir sleep",
    "🫠": "derretido melt", "😈": "diablo demonio devil", "💃": "bailarina sevillana",
    "✨": "brillos brillitos", "🥲": "lagrimita", "🤗": "abrazo abrazos hug",
}


def fold(text):
    return "".join(ch for ch in unicodedata.normalize("NFD", text.lower())
                   if not unicodedata.combining(ch)).replace(":", " ").replace("_", " ")


def catalogue():
    resource = Gio.Resource.load("/usr/share/gtk-4.0/emoji/es.gresource")
    data = resource.lookup_data("/org/gtk/libgtk/emoji/es.data", 0)
    rows = GLib.Variant.new_from_bytes(GLib.VariantType.new("a(aussasasu)"), data, False)
    if not rows.is_normal_form() or not rows.n_children():
        raise ValueError("Unexpected GTK emoji catalogue")
    rows = rows.unpack()
    needs_vs = {codes[0] for codes, *_ in rows if 0 in codes}
    for codes, en, es, english, spanish, group in rows:
        base = "".join((PRESENTATION if codes[i - 1] in needs_vs else "")
                       if code in (0, LIGHT) else chr(code) for i, code in enumerate(codes))
        base = BASE_FOR_PAIR.get(en, base)
        pattern = ""
        if en in BASE_FOR_PAIR:
            # The long pair sequences are for two *different* skin tones.
            pattern = base[0] + "@" + base[1:]
        elif 0 in codes or LIGHT in codes:
            pattern = "".join("@" if code in (0, LIGHT) else chr(code) for code in codes)
        names = fold(f"{es} {en}")
        words = fold(" ".join(english + spanish))
        # Fold hair components into the people tab.
        yield dict(glyph=base, label=es or en, pattern=pattern, group=1 if group == 2 else group,
                   names=names, keywords=words, shortcuts=SHORTCUTS.get(base, ""))


if __name__ == "__main__":
    print(json.dumps(list(catalogue()), ensure_ascii=False, separators=(",", ":")))
