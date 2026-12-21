#!/bin/sh
# sddm-lib.sh — derive the SDDM greeter theme from the theme-switcher themes.
#
# The shell (quickshell Theme.qml) does not read the per-theme sddm/ configs:
# it re-tints from the active theme's kitty.conf (background/foreground) plus
# the theme's optional palette.conf (designed accent), and uses the theme's
# wallpaper.png. This library mirrors those derivations so the login screen
# belongs to the active theme the same way the shell does, instead of being a
# stale hand-edited copy.
#
# Per-theme sddm/theme.conf files are GENERATED (see `regen-all`); edit the
# theme's kitty.conf instead and re-run. The greeter itself follows
# sddm/live/theme.conf, which switch-theme.sh refreshes on every switch — no
# root needed after the one-time `sudo setup-sddm.sh` wiring.

THEME_ROOT="${THEME_ROOT:-$HOME/.config/theme-switcher/themes}"
SDDM_STATE_DIR="${SDDM_STATE_DIR:-$HOME/.config/theme-switcher/sddm}"
SDDM_LIVE_DIR="$SDDM_STATE_DIR/live"
SDDM_THEME_ID="${SDDM_THEME_ID:-hyperion-sddm}"          # installed by setup-sddm.sh
SDDM_INSTALLED_DIR="/usr/share/sddm/themes/$SDDM_THEME_ID"
SDDM_ETC_CONF="/etc/sddm.conf"

sddm_theme_dir() {
    printf '%s\n' "$THEME_ROOT/$1"
}

# Print the theme's resolved wallpaper path (wallpaper.png may be a symlink
# into ~/Pictures/wallpapers), or nothing if the theme has none.
sddm_wallpaper() {
    _d=$(sddm_theme_dir "$1")
    for _ext in png jpg jpeg; do
        if [ -f "$_d/wallpaper.$_ext" ]; then
            # One hop only: ~/Pictures/wallpapers/* are themselves links into
            # the repo, and following them makes the generated path depend on
            # where the checkout lives (dirtying git on every switch).
            _w=$(readlink "$_d/wallpaper.$_ext" 2>/dev/null) || _w="$_d/wallpaper.$_ext"
            case "$_w" in /*) ;; *) _w="$_d/$_w" ;; esac
            printf '%s\n' "$_w"
            return 0
        fi
    done
    return 1
}

# Print a complete theme.conf for a theme to stdout. Second argument overrides
# the background= path (the live copy under sddm/live/, for the greeter).
# All keys are exactly the ones Main.qml reads — nothing speculative.
sddm_conf() {
    _conf_kitty="$(sddm_theme_dir "$1")/kitty.conf"
    [ -f "$_conf_kitty" ] || { echo "sddm-lib: no kitty.conf for theme '$1'" >&2; return 1; }
    _conf_palette="$(sddm_theme_dir "$1")/palette.conf"
    [ -f "$_conf_palette" ] || _conf_palette=/dev/null
    awk -v theme="$1" -v bg="$2" '
        # Optional palette.conf: the theme designed accent, preferred over
        # guessing from kitty ANSI slots.
        FILENAME ~ /palette\.conf$/ {
            p[tolower($1)] = $2
            next
        }
        /^ *[A-Za-z0-9_]+[ \t]+#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]([ \t]|$)/ {
            c[tolower($1)] = $2
        }
        # POSIX-safe hex math: mawk has no strtonum, so nibble it by hand.
        function hx(s) { return index("0123456789abcdef", tolower(s)) - 1 }
        function parse(h) {          # fills P[1..3] with 0-255 channels
            P[1] = hx(substr(h, 2, 1)) * 16 + hx(substr(h, 3, 1))
            P[2] = hx(substr(h, 4, 1)) * 16 + hx(substr(h, 5, 1))
            P[3] = hx(substr(h, 6, 1)) * 16 + hx(substr(h, 7, 1))
        }
        function hex3(v) { v = int(v + 0.5); if (v < 0) v = 0; if (v > 255) v = 255
            return sprintf("%02x", v) }
        function mix(h1, h2, t,   a, b, i) {
            parse(h1); for (i = 1; i <= 3; i++) a[i] = P[i]
            parse(h2); for (i = 1; i <= 3; i++) b[i] = P[i]
            return "#" hex3((1 - t) * a[1] + t * b[1]) \
                     hex3((1 - t) * a[2] + t * b[2]) \
                     hex3((1 - t) * a[3] + t * b[3])
        }
        function luma(h,   w) { parse(h)
            w = (0.299 * P[1] + 0.587 * P[2] + 0.114 * P[3]) / 255; return w }
        # Same picker as Theme.qml: cursor first, then color4/color6/color9/
        # color1, skipping near-greys (sat < 0.35) and washed-out near-whites
        # (midpoint of max/min channels > 0.85 of full scale).
        function pickAccent(   i, k, cand, n, hi, lo) {
            n = split("cursor color4 color6 color9 color1", cand, " ")
            for (i = 1; i <= n; i++) {
                k = cand[i]
                if (!(k in c)) continue
                parse(c[k])
                hi = P[1]; if (P[2] > hi) hi = P[2]; if (P[3] > hi) hi = P[3]
                lo = P[1]; if (P[2] < lo) lo = P[2]; if (P[3] < lo) lo = P[3]
                if (hi > 0 && (hi - lo) / hi >= 0.35 && (hi + lo) / 2 / 255 <= 0.85) return c[k]
            }
            return ("cursor" in c) ? c["cursor"] : (("color9" in c) ? c["color9"] : "#6fb0d2")
        }
        END {
            if (!("background" in c)) exit 3
            base    = c["background"]
            text0   = ("foreground" in c) ? c["foreground"] : (("color7" in c) ? c["color7"] : "#e6e6e6")
            accent  = ("accent" in p) ? p["accent"] : pickAccent()
            deep    = ("accentdeep" in p) ? p["accentdeep"] : mix(accent, "#000000", 0.22)
            light   = luma(base) > 0.5
            tint    = mix("#ffffff", accent, 0.08)

            # Surfaces lift toward the text colour in dark themes — what the
            # hand-tuned panels did (#2c1810→#3c2314, #1e1e2e→#313244) — and
            # toward a faint accent-tinted white in light ones; input fields
            # dip just darker than the page instead of sinking to black mud.
            surface = light ? mix(base, tint, 0.93) : mix(base, text0, 0.13)
            field   = light ? mix(base, "#000000", 0.06) : mix(base, text0, 0.21)
            edge    = light ? mix(base, "#000000", 0.16) : mix(base, text0, 0.30)
            text    = light ? mix(text0, "#000000", 0.08) : mix(text0, "#ffffff", 0.34)
            # Deep-dark text on the accent like the hand-tuned palettes
            # (#1e1e2e on #cba6f7); white only for genuinely dark accents.
            onAcc   = luma(accent) > 0.45 ? (light ? mix(text0, "#000000", 0.40) : mix(base, "#000000", 0.72)) : "#ffffff"
            hover   = light ? mix(accent, "#000000", 0.12) : mix(accent, "#ffffff", 0.18)
            focus   = light ? mix(accent, "#000000", 0.22) : mix(accent, "#ffffff", 0.32)
            error   = mix("#e2564f", base, 0.08)
            clock   = light ? mix(text0, base, 0.10) : mix(text0, base, 0.15)

            printf "# Generated by sddm-lib.sh from %s/kitty.conf — edit that, not this.\n", theme
            print  "[General]"
            if (bg != "") printf "background=%s\n", bg
            printf "backgroundColor=%s\n", surface
            printf "color=%s\n", field
            printf "primaryColor=%s\n", accent
            printf "disabledColor=%s\n", edge
            printf "activeColor=%s\n", deep
            printf "focusColor=%s\n", focus
            printf "normalTextColor=%s\n", text
            printf "selectedTextColor=%s\n", onAcc
            printf "buttonTextColor=%s\n", onAcc
            printf "buttonBackgroundColor=%s\n", accent
            printf "buttonHoverColor=%s\n", hover
            printf "buttonFocusColor=%s\n", focus
            printf "clockColor=%s\n", clock
            printf "errorTextColor=%s\n", error
            printf "fontSize=12\n"
            printf "font=JetBrainsMono Nerd Font\n"
            printf "fontSans=Hanken Grotesk\n"
        }
    ' "$_conf_kitty" "$_conf_palette"
}

# Refresh themes/<Name>/sddm/theme.conf for every theme (background= points at
# the theme's own wallpaper; preview-sddm.sh shows these).
sddm_regen_all() {
    for _dir in "$THEME_ROOT"/*/; do
        _name=$(basename "$_dir")
        _wall=""
        _wall=$(sddm_wallpaper "$_name") || true
        mkdir -p "$_dir/sddm"
        if sddm_conf "$_name" "$_wall" > "$_dir/sddm/theme.conf.new"; then
            mv "$_dir/sddm/theme.conf.new" "$_dir/sddm/theme.conf"
            chmod 644 "$_dir/sddm/theme.conf"
            echo "  ✓ $_name/sddm/theme.conf"
        else
            rm -f "$_dir/sddm/theme.conf.new"
            echo "  ✗ $_name (no usable kitty.conf), skipped" >&2
        fi
    done
}

# Publish a theme to sddm/live/, which the installed greeter theme's
# theme.conf symlinks to (wired once by setup-sddm.sh). Copies the wallpaper
# so the greeter never depends on ~/Pictures staying put, and so a missing
# wallpaper leaves no previous theme's image behind.
sddm_apply_live() {
    mkdir -p "$SDDM_LIVE_DIR" || return 1
    rm -f "$SDDM_LIVE_DIR"/background.png "$SDDM_LIVE_DIR"/background.jpg "$SDDM_LIVE_DIR"/background.jpeg

    _live_bg=""
    if _src=$(sddm_wallpaper "$1"); then
        case "$_src" in
            *.jpg)  _ext=jpg ;;
            *.jpeg) _ext=jpeg ;;
            *)      _ext=png ;;
        esac
        cp "$_src" "$SDDM_LIVE_DIR/background.$_ext" && chmod 644 "$SDDM_LIVE_DIR/background.$_ext"
        _live_bg="$SDDM_LIVE_DIR/background.$_ext"
    fi

    _tmp="$SDDM_LIVE_DIR/theme.conf.new"
    if sddm_conf "$1" "$_live_bg" > "$_tmp"; then
        mv "$_tmp" "$SDDM_LIVE_DIR/theme.conf"
        chmod 644 "$SDDM_LIVE_DIR/theme.conf"
    else
        rm -f "$_tmp"
        return 1
    fi
    sddm_lock_palette "$SDDM_LIVE_DIR/theme.conf" > "$SDDM_LIVE_DIR/LockPalette.qml.new" \
        && mv "$SDDM_LIVE_DIR/LockPalette.qml.new" "$SDDM_LIVE_DIR/LockPalette.qml"
}

# The Plasma lock screen (look-and-feel package "rice") can't parse theme.conf,
# so mirror it as a QML object it loads by path. Same keys, camelCase as-is.
sddm_lock_palette() {
    awk -F= '
        BEGIN { print "// Generated by sddm-lib.sh from theme.conf, do not edit."
                print "import QtQuick"; print "QtObject {" }
        /^[A-Za-z]+=/ {
            k = $1; v = substr($0, length(k) + 2)
            gsub(/\\/, "\\\\", v); gsub(/"/, "\\\"", v)
            if (k == "fontSize") printf "    property int %s: %d\n", k, v
            else printf "    property string %s: \"%s\"\n", k, v
        }
        END { print "}" }' "$1"
}

# Is the installed greeter wired to sddm/live/? Prints a report; returns 0 if
# switching themes will actually reach the login screen.
sddm_status() {
    _ok=0
    if [ -L "$SDDM_INSTALLED_DIR/theme.conf" ] \
        && [ "$(readlink "$SDDM_INSTALLED_DIR/theme.conf")" = "$SDDM_LIVE_DIR/theme.conf" ]; then
        echo "  ✓ greeter theme.conf linked to sddm/live/theme.conf"
        _ok=1
    else
        echo "  ✗ $SDDM_INSTALLED_DIR/theme.conf is not linked to sddm/live/theme.conf"
        _ok=0
    fi
    if grep -Eq '^[[:space:]]*Current[[:space:]]*=[[:space:]]*'"$SDDM_THEME_ID"'[[:space:]]*$' "$SDDM_ETC_CONF" 2>/dev/null; then
        echo "  ✓ sddm.conf Current=$SDDM_THEME_ID"
    else
        echo "  ✗ sddm.conf does not select $SDDM_THEME_ID"
        _ok=0
    fi
    [ "$_ok" -eq 1 ]
}

# --- CLI when run directly; sourceable otherwise -------------------------
if [ "${0##*/}" = "sddm-lib.sh" ]; then
    case "${1:-}" in
        conf)      shift; sddm_conf "$@" ;;
        wallpaper) shift; sddm_wallpaper "$@" ;;
        live)      shift; sddm_apply_live "$@" && echo "published $1 to $SDDM_LIVE_DIR" ;;
        regen-all) sddm_regen_all ;;
        status)    sddm_status ;;
        *)
            echo "Usage: sddm-lib.sh {conf <theme> [background]|wallpaper <theme>|live <theme>|regen-all|status}"
            echo "  conf       print the generated theme.conf for a theme"
            echo "  wallpaper  print the theme's resolved wallpaper path"
            echo "  live       publish a theme to $SDDM_LIVE_DIR (what the greeter reads)"
            echo "  regen-all  refresh every theme's sddm/theme.conf"
            echo "  status     report whether the greeter is wired to the live config"
            exit 1
            ;;
    esac
fi
