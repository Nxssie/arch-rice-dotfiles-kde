#!/usr/bin/env bash
# setup-plymouth.sh — install (or roll back) the Hyperion Ring Plymouth splash on Limine.
#
# Usage:
#   sudo ~/.config/theme-switcher/setup-plymouth.sh [ThemeName]   # install/update (default: active theme)
#   ~/.config/theme-switcher/setup-plymouth.sh --dry-run [Theme]  # build + preview without sudo
#   sudo ~/.config/theme-switcher/setup-plymouth.sh --rollback    # back to the previous Plymouth theme
#
# Port of upstream's GRUB installer for a Limine boot (limine-mkinitcpio-hook)
# that already runs Plymouth (plymouth hook in mkinitcpio, "splash" on the
# kernel line).
# It never edits mkinitcpio.conf or /etc/default/limine: it only installs the
# theme, selects it, and rebuilds the initramfs with limine-mkinitcpio.

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
THEME_ID="hyperion-plymouth"
INSTALL_DIR="/usr/share/plymouth/themes/$THEME_ID"
STATE_DIR="/var/lib/$THEME_ID"
PREVIOUS_FILE="$STATE_DIR/previous-theme"

MODE="install"
THEME_ARG=""
for arg in "$@"; do
    case "$arg" in
        --dry-run) MODE="dry-run" ;;
        --rollback|--uninstall) MODE="rollback" ;;
        -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "Unknown option: $arg" >&2; exit 2 ;;
        *) THEME_ARG="$arg" ;;
    esac
done

# The generator reads the invoking user's themes and fonts, so it runs as them.
INVOKER="${SUDO_USER:-$USER}"
INVOKER_HOME=$(getent passwd "$INVOKER" | cut -d: -f6)
as_invoker() {
    if [[ "$(id -u)" -eq 0 && "$INVOKER" != root ]]; then
        runuser -u "$INVOKER" -- env HOME="$INVOKER_HOME" "$@"
    else
        "$@"
    fi
}

build() {
    local out="$1" preview="${2:-}"
    local args=(build ${THEME_ARG:+"$THEME_ARG"} --out "$out")
    [[ -n "$preview" ]] && args+=(--preview "$preview")
    # System python: Pillow comes from python-pillow, not a user toolchain.
    as_invoker /usr/bin/python3 -I "$SCRIPT_DIR/plymouth-lib.py" "${args[@]}"
}

if [[ "$MODE" == "dry-run" ]]; then
    out=$(mktemp -d "${TMPDIR:-/tmp}/$THEME_ID.XXXXXX")
    build "$out/theme" "$out/preview.png"
    echo "Preview: $out/preview.png"
    exit 0
fi

if [[ "$(id -u)" -ne 0 ]]; then
    echo "This installs a Plymouth theme and rebuilds the initramfs; re-running with sudo..."
    exec sudo "$0" "$@"
fi

for tool in plymouth-set-default-theme limine-mkinitcpio; do
    command -v "$tool" >/dev/null || { echo "ERROR: $tool not found" >&2; exit 1; }
done

rebuild() {
    echo "==> Rebuilding initramfs and Limine entries (limine-mkinitcpio)..."
    limine-mkinitcpio
}

if [[ "$MODE" == "rollback" ]]; then
    previous=$(cat "$PREVIOUS_FILE" 2>/dev/null || echo bgrt)
    echo "==> Restoring Plymouth theme '$previous'..."
    plymouth-set-default-theme "$previous"
    rebuild
    rm -rf "$INSTALL_DIR"
    echo "Done. Reboot to see '$previous'."
    exit 0
fi

# Plymouth must already run at boot; this script does not set that up.
if ! grep -Eq '^[[:space:]]*HOOKS=.*\bplymouth\b' /etc/mkinitcpio.conf /etc/mkinitcpio.conf.d/*.conf 2>/dev/null; then
    echo "ERROR: no plymouth hook in mkinitcpio HOOKS; add it first." >&2
    exit 1
fi
if ! grep -q '\bsplash\b' /proc/cmdline; then
    echo "WARNING: 'splash' is not on the running kernel command line; the theme will not show." >&2
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
chown "$INVOKER" "$work"
echo "==> Building theme..."
build "$work/theme"

current=$(plymouth-set-default-theme)
mkdir -p "$STATE_DIR"
if [[ "$current" != "$THEME_ID" ]]; then
    printf '%s\n' "$current" > "$PREVIOUS_FILE"
    echo "==> Previous theme '$current' saved for --rollback"
fi

echo "==> Installing to $INSTALL_DIR..."
rm -rf "$INSTALL_DIR.new"
install -d -m 755 "$INSTALL_DIR.new"
install -m 644 "$work/theme"/* "$INSTALL_DIR.new/"
rm -rf "$INSTALL_DIR"
mv "$INSTALL_DIR.new" "$INSTALL_DIR"

plymouth-set-default-theme "$THEME_ID"
if ! rebuild; then
    echo "ERROR: limine-mkinitcpio failed; restoring '$current'" >&2
    plymouth-set-default-theme "$current"
    rebuild || true
    exit 1
fi
echo "Done. Reboot to see it; undo with: sudo $0 --rollback"
