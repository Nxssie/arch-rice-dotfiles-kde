#!/bin/sh
# preview-sddm.sh — inspect or test-launch the SDDM greeter for a theme,
# without logging out.
#
#   preview-sddm.sh <ThemeName>         show the config the greeter would get
#   preview-sddm.sh <ThemeName> --test  also launch sddm-greeter in test mode
#
# The conf shown is generated on the fly from the theme's kitty.conf and
# wallpaper (same as switch-theme.sh applies), so it reflects edits
# immediately rather than a possibly stale checked-in copy.
#
# Test mode temporarily publishes the requested theme to sddm/live/ (which the
# installed greeter theme follows), launches sddm-greeter --test-mode, and
# restores the currently applied theme afterwards. Ctrl+C also restores.

THEME_NAME="$1"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/sddm-lib.sh"

if [ -z "$THEME_NAME" ] || [ ! -d "$THEME_ROOT/$THEME_NAME" ]; then
    echo "Usage: $0 <ThemeName> [--test]"
    echo "Available themes:"
    ls -1 "$THEME_ROOT"
    exit 1
fi

WALL=$(sddm_wallpaper "$THEME_NAME") || WALL="(none — greeter falls back to the theme colour)"

echo "=== SDDM config for '$THEME_NAME' (generated from its kitty.conf) ==="
echo
sddm_conf "$THEME_NAME" "$WALL" || exit 1
echo
echo "Wallpaper: $WALL"
echo
echo "=== Greeter wiring ==="
if sddm_status; then
    :
else
    echo "  Run once to wire the greeter:  sudo $SCRIPT_DIR/setup-sddm.sh"
fi

if [ "${2:-}" = "--test" ]; then
    ACTIVE=$(p=$(readlink -f "$HOME/.config/theme-switcher/current/kitty.conf" 2>/dev/null) &&
             [ -f "$p" ] && basename "$(dirname "$p")")
    [ "$ACTIVE" = "$THEME_NAME" ] && ACTIVE=""

    PREVIEW_DIR=""
    restore() {
        [ -n "$ACTIVE" ] && sddm_apply_live "$ACTIVE" >/dev/null 2>&1
        [ -n "$PREVIEW_DIR" ] && rm -rf "$PREVIEW_DIR"
    }
    trap restore INT TERM EXIT

    if [ -n "$ACTIVE" ]; then
        sddm_apply_live "$THEME_NAME" || exit 1
    else
        echo "  (could not determine the applied theme; sddm/live will keep this"
        echo "   preview theme until the next switch-theme.sh run)"
    fi

    # Test the editable source rather than the installed system copy. The
    # latter must remain root-owned so an unprivileged user cannot alter the
    # login greeter; this disposable directory keeps previews root-free.
    PREVIEW_DIR=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/hyperion-sddm-preview.XXXXXX") || exit 1
    cp "$SCRIPT_DIR/sddm-configs/Main.qml" "$SCRIPT_DIR/sddm-configs/metadata.desktop" "$PREVIEW_DIR/"
    ln -s "$SDDM_LIVE_DIR/theme.conf" "$PREVIEW_DIR/theme.conf"
    [ -d "$SDDM_INSTALLED_DIR/images" ] && ln -s "$SDDM_INSTALLED_DIR/images" "$PREVIEW_DIR/images"

    echo
    echo "=== Launching source greeter test mode (Esc/Ctrl+C to exit) ==="
    sddm-greeter --test-mode --theme "$PREVIEW_DIR"
else
    echo
    echo "To see it rendered:            $0 $THEME_NAME --test"
    echo "To apply it for real:          $SCRIPT_DIR/switch-theme.sh $THEME_NAME"
fi
