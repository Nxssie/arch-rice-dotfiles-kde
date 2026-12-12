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
# Test mode uses a temporary copy and never changes the actual login theme.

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
    command -v sddm-greeter-qt6 >/dev/null || { echo "Install the sddm package for a preview." >&2; exit 1; }
    PREVIEW_DIR=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/hyperion-sddm-preview.XXXXXX") || exit 1
    trap 'rm -rf "$PREVIEW_DIR"' EXIT
    trap 'exit 1' INT TERM
    cp "$SCRIPT_DIR/sddm-configs/Main.qml" "$SCRIPT_DIR/sddm-configs/metadata.desktop" "$PREVIEW_DIR/" || exit 1
    sddm_conf "$THEME_NAME" "$WALL" > "$PREVIEW_DIR/theme.conf" || exit 1
    ln -s "$SCRIPT_DIR/sddm-configs/images" "$PREVIEW_DIR/images" || exit 1

    echo
    echo "=== Launching source greeter test mode (Esc/Ctrl+C to exit) ==="
    sddm-greeter-qt6 --test-mode --theme "$PREVIEW_DIR"
else
    echo
    echo "To see it rendered:            $0 $THEME_NAME --test"
    echo "To apply it for real:          $SCRIPT_DIR/switch-theme.sh $THEME_NAME"
fi
