#!/bin/sh
# setup-sddm.sh — one-time wiring so the SDDM greeter follows the active
# theme-switcher theme. Run once as root:
#
#     sudo ~/.config/theme-switcher/setup-sddm.sh
#
# After this, switch-theme.sh publishes every theme change to
# ~/.config/theme-switcher/sddm/live/ and the greeter picks it up at the next
# logout/reboot — no root needed per switch.
#
# Why each step exists (the failures this fixes):
#   * The greeter runs as user "sddm" and $HOME is mode 700, so any
#     /home/<user>/... wallpaper path silently failed — it showed a flat
#     colour. We grant the sddm user traverse-only access and keep the
#     greeter's copies under sddm/live/.
#   * theme.conf lived root-owned in /usr/share, so theme switches could never
#     reach it. It is now a symlink to sddm/live/theme.conf.
#   * The rice's fonts (Hanken Grotesk, IBM Plex Mono, JetBrainsMono NF) are
#     only in ~/.local/share/fonts, invisible to the greeter. They get a
#     system-wide copy in /usr/local/share/fonts.
#
# Idempotent: safe to re-run (e.g. after editing sddm-configs/Main.qml).

set -e

if [ "$(id -u)" -ne 0 ]; then
    echo "This script wires system files; re-running with sudo..."
    exec sudo "$0" "$@"
fi

INVOKER="${SUDO_USER:-$LOGNAME}"
INVOKER_HOME=$(getent passwd "$INVOKER" | cut -d: -f6)
if [ -z "$INVOKER_HOME" ] || [ ! -d "$INVOKER_HOME/.config/theme-switcher" ]; then
    # Running as plain root (no sudo): find the theme-switcher owner instead.
    for _h in /home/*/.config/theme-switcher; do
        [ -d "$_h" ] || continue
        INVOKER=$(stat -c %U "$_h")
        INVOKER_HOME=$(dirname "$(dirname "$_h")")
        echo "Note: inferred invoking user $INVOKER ($INVOKER_HOME)"
        break
    done
fi
if [ -z "$INVOKER_HOME" ] || [ ! -d "$INVOKER_HOME/.config/theme-switcher" ]; then
    echo "Error: could not resolve a user owning ~/.config/theme-switcher (user: $INVOKER)" >&2
    exit 1
fi

TS_DIR="$INVOKER_HOME/.config/theme-switcher"
LIVE_DIR="$TS_DIR/sddm/live"
THEME_ID="hyperion-sddm"
INSTALL_DIR="/usr/share/sddm/themes/$THEME_ID"
SDDM_ETC_CONF="/etc/sddm.conf"

as_user() {
    # HOME is forced because runuser/sudo do not reset it for non-login runs.
    if command -v runuser >/dev/null 2>&1; then
        runuser -u "$INVOKER" -- env HOME="$INVOKER_HOME" "$@"
    else
        sudo -u "$INVOKER" -- env HOME="$INVOKER_HOME" "$@"
    fi
}

as_sddm() {
    if command -v runuser >/dev/null 2>&1; then
        runuser -u sddm -- "$@"
    else
        sudo -u sddm -- "$@"
    fi
}

if ! id sddm >/dev/null 2>&1 || ! command -v setfacl >/dev/null || ! command -v sddm-greeter-qt6 >/dev/null; then
    echo "Install the current Arch sddm and acl packages before setting up the login theme." >&2
    exit 1
fi

echo "==> Wiring SDDM greeter to theme-switcher (user: $INVOKER)"

# 1. Make sure the live config exists before anything points at it: regenerate
#    for whichever theme is currently applied (kitty symlink is the source of
#    truth, same as the quickshell Theme.qml).
if [ ! -f "$LIVE_DIR/theme.conf" ]; then
    CURRENT=$(as_user sh -c 'p=$(readlink -f "$HOME/.config/theme-switcher/current/kitty.conf" 2>/dev/null) &&
                              [ -f "$p" ] && basename "$(dirname "$p")"' || true)
    CURRENT=${CURRENT:-Catppuccin}
    echo "==> Generating initial live SDDM config for '$CURRENT'"
    as_user "$TS_DIR/sddm-lib.sh" live "$CURRENT"
fi

# An existing ~/.config may be private even if the home ACL permits
# traversal. Grant only the missing search permissions to the greeter.
for dir in "$INVOKER_HOME" "$INVOKER_HOME/.config" "$TS_DIR" "$TS_DIR/sddm" "$LIVE_DIR"; do
    if ! as_sddm test -x "$dir"; then
        echo "==> Granting sddm directory traversal on $dir"
        as_user setfacl -m u:sddm:x "$dir"
    fi
done
if ! as_sddm test -r "$LIVE_DIR/theme.conf"; then
    echo "Cannot read $LIVE_DIR/theme.conf as sddm. Check the home ACLs." >&2
    exit 1
fi

# 2. Install the greeter theme: QML, metadata and images from
#    sddm-configs/, and theme.conf as a symlink into
#    sddm/live/ so future switches need no root.
echo "==> Installing theme to $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
cp "$TS_DIR/sddm-configs/Main.qml" "$TS_DIR/sddm-configs/metadata.desktop" "$INSTALL_DIR/"
if [ -d "$INSTALL_DIR/images" ]; then
    echo "    images/ already present"
elif [ -d "$TS_DIR/sddm-configs/images" ]; then
    cp -r "$TS_DIR/sddm-configs/images" "$INSTALL_DIR/"
else
    echo "    Warning: no images/ found in $TS_DIR/sddm-configs; power icons will be missing" >&2
fi
ln -sfn "$LIVE_DIR/theme.conf" "$INSTALL_DIR/theme.conf"
chmod 755 "$INSTALL_DIR"
chmod 644 "$INSTALL_DIR/Main.qml" "$INSTALL_DIR/metadata.desktop" "$INSTALL_DIR"/images/* 2>/dev/null || true

# 3. Select the theme in /etc/sddm.conf (tolerates indented key style).
echo "==> Setting Current=$THEME_ID in $SDDM_ETC_CONF"
if [ -f "$SDDM_ETC_CONF" ] && grep -Eq '^[[:space:]]*Current[[:space:]]*=' "$SDDM_ETC_CONF"; then
    sed -i "s|^[[:space:]]*Current[[:space:]]*=.*|Current=$THEME_ID|" "$SDDM_ETC_CONF"
else
    if [ -f "$SDDM_ETC_CONF" ] && grep -q '^\[Theme\]' "$SDDM_ETC_CONF"; then
        sed -i "/^\[Theme\]/a Current=$THEME_ID" "$SDDM_ETC_CONF"
    else
        printf '[Theme]\nCurrent=%s\n' "$THEME_ID" >> "$SDDM_ETC_CONF"
    fi
fi

# 4. The greeter cannot read ~/.local/share/fonts, so give it its own copy of
#    the rice's fonts (Hanken Grotesk / IBM Plex Mono / JetBrainsMono NF).
echo "==> Installing greeter-visible fonts to /usr/local/share/fonts/hyperion"
FONT_SRC="$INVOKER_HOME/.local/share/fonts"
FONT_DST="/usr/local/share/fonts/hyperion"
if [ -d "$FONT_SRC" ]; then
    mkdir -p "$FONT_DST"
    found=0
    for f in "$FONT_SRC"/hyperion/*.ttf \
             "$FONT_SRC"/hyperion/*.otf \
             "$FONT_SRC"/JetBrains*.ttf \
             "$FONT_SRC"/JetBrains*.otf; do
        [ -f "$f" ] || continue
        cp "$f" "$FONT_DST/"
        found=1
    done
    chmod 644 "$FONT_DST"/* 2>/dev/null || true
    if [ "$found" -eq 1 ] && command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f "$FONT_DST" >/dev/null
    else
        echo "    No matching font files found; greeter keeps fontconfig defaults" >&2
    fi
else
    echo "    $FONT_SRC missing; skipping font install" >&2
fi

# 5. Verify as the user that actually runs the greeter.
echo "==> Verifying greeter access as user sddm"
fail=0
for f in "$INSTALL_DIR/Main.qml" "$INSTALL_DIR/theme.conf" "$LIVE_DIR/theme.conf"; do
    if as_sddm test -r "$f" 2>/dev/null; then
        echo "    readable: $f"
    else
        echo "    NOT READABLE by sddm: $f" >&2
        fail=1
    fi
done
BG=$(grep -s '^background=' "$LIVE_DIR/theme.conf" | head -n 1 | cut -d= -f2-)
if [ -n "$BG" ]; then
    if as_sddm test -r "$BG" 2>/dev/null; then
        echo "    readable: $BG"
    else
        echo "    NOT READABLE by sddm: $BG" >&2
        fail=1
    fi
fi
if command -v fc-match >/dev/null 2>&1 && as_sddm fc-match "Hanken Grotesk" >/dev/null 2>&1; then
    echo "    font: $(as_sddm fc-match 'Hanken Grotesk' 2>/dev/null)"
fi

echo ""
if [ "$fail" -eq 0 ]; then
    echo "Done. The login screen now follows theme-switcher."
    echo "  - Preview without logging out:  $TS_DIR/preview-sddm.sh <Theme>"
    echo "  - Or see it for real at the next logout/reboot."
    echo "  - Roll back anytime: set Current=<your previous theme> in $SDDM_ETC_CONF"
else
    echo "Done, but some files are not readable by the greeter — see above." >&2
    exit 1
fi
