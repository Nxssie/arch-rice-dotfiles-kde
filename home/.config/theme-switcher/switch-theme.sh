#!/bin/sh

set -e

# Greeter-readable artifacts (sddm/live/) live under ~/.config, so they must
# not inherit a private umask.
umask 022

THEME_NAME="$1"
THEME_DIR="$HOME/.config/theme-switcher/themes/$THEME_NAME"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# Validate input
if [ -z "$THEME_NAME" ]; then
    echo "Usage: $0 <theme-name>"
    exit 1
fi

if [ ! -d "$THEME_DIR" ]; then
    echo "Error: Theme '$THEME_NAME' not found at $THEME_DIR"
    exit 1
fi

echo "Switching to theme: $THEME_NAME"
CUR="$HOME/.config/theme-switcher/current"
mkdir -p "$CUR" "$HOME/.config/tmux" "$HOME/.config/ghostty/themes"

# Helper function to safely symlink files
safe_link() {
    local src="$1"
    local dst="$2"

    if [ -f "$src" ]; then
        ln -sf "$src" "$dst"
        echo "  ✓ Linked $(basename "$src")"
        return 0
    else
        echo "  ✗ $(basename "$src") not found, skipping"
        return 1
    fi
}

# Wallpaper (KDE Plasma)
echo "Setting wallpaper..."
WALLPAPER=""
for ext in jpg jpeg png; do
    if [ -f "$THEME_DIR/wallpaper.$ext" ]; then
        WALLPAPER=$(readlink -f "$THEME_DIR/wallpaper.$ext")
        break
    fi
done
if [ -n "$WALLPAPER" ] && command -v plasma-apply-wallpaperimage >/dev/null 2>&1; then
    plasma-apply-wallpaperimage "$WALLPAPER" >/dev/null 2>&1 && echo "  ✓ Wallpaper set" || echo "  ✗ plasma-apply-wallpaperimage failed, continuing"
else
    echo "  ✗ No wallpaper or plasma-apply-wallpaperimage missing"
fi

# Icon theme follows the theme's brightness: WhiteSur-dark draws light
# symbolic icons, which vanish on a light theme's bar (tray icons above all).
BG=$(awk '$1 == "background" { print $2; exit }' "$THEME_DIR/kitty.conf" 2>/dev/null)
if [ -n "$BG" ] && [ -x /usr/lib/plasma-changeicons ]; then
    ICONS=WhiteSur-dark
    SCHEME=WhiteSurDark
    # Same luma and 0.5 cut-off as Theme.qml's isLight.
    HEX=${BG#\#}
    R=$(printf '%d' "0x$(printf '%s' "$HEX" | cut -c1-2)")
    G=$(printf '%d' "0x$(printf '%s' "$HEX" | cut -c3-4)")
    B=$(printf '%d' "0x$(printf '%s' "$HEX" | cut -c5-6)")
    if [ $((299 * R + 587 * G + 114 * B)) -gt 127500 ]; then
        ICONS=WhiteSur-light
        SCHEME=WhiteSur
    fi
    # KDE apps (Dolphin, System Settings...) follow too, so windows match the bar.
    if command -v plasma-apply-colorscheme >/dev/null 2>&1 \
        && [ "$(kreadconfig6 --group General --key ColorScheme 2>/dev/null)" != "$SCHEME" ]; then
        plasma-apply-colorscheme "$SCHEME" >/dev/null 2>&1 && echo "  ✓ Colour scheme: $SCHEME" || echo "  ✗ plasma-apply-colorscheme failed, continuing"
    fi
    if [ "$(kreadconfig6 --group Icons --key Theme 2>/dev/null)" != "$ICONS" ] \
        && { [ -d "/usr/share/icons/$ICONS" ] || [ -d "$HOME/.local/share/icons/$ICONS" ]; }; then
        /usr/lib/plasma-changeicons "$ICONS" >/dev/null 2>&1 && echo "  ✓ Icon theme: $ICONS" || echo "  ✗ plasma-changeicons failed, continuing"
    fi
fi

# Colour sources read by the shell and the *-theme-sync scripts
echo "Linking theme colours..."
safe_link "$THEME_DIR/kitty.conf" "$CUR/kitty.conf" || true
# Theme.qml reads this to load the exact palette before its first frame.
printf '%s\n' "$THEME_NAME" > "$CUR/name"
safe_link "$THEME_DIR/hyprland.lua" "$CUR/hyprland.lua" || true

# Ghostty: generated from the theme's kitty.conf palette
echo "Configuring ghostty..."
if [ -f "$THEME_DIR/kitty.conf" ]; then
    awk '
        $1=="background" {print "background = " $2}
        $1=="foreground" {print "foreground = " $2}
        $1=="cursor" {print "cursor-color = " $2}
        $1=="selection_background" {print "selection-background = " $2}
        $1=="selection_foreground" {print "selection-foreground = " $2}
        $1 ~ /^color[0-9]+$/ {n=substr($1,6); print "palette = " n "=" $2}
    ' "$THEME_DIR/kitty.conf" > "$HOME/.config/ghostty/themes/rice-current"
    pkill -x -USR2 ghostty 2>/dev/null || true
    echo "  ✓ Ghostty theme written (rice-current)"
fi

# tmux — per-theme file is a pure @c-* palette; layout lives once in
# ~/.config/tmux/theme.conf and references those variables, so both must be
# re-sourced (palette first) to apply a switch live.
echo "Configuring tmux..."
mkdir -p "$HOME/.config/tmux"
if safe_link "$THEME_DIR/tmux.conf" "$HOME/.config/tmux/current-theme.conf"; then
    # NB: no `pgrep -x tmux` here — tmux >= 3.5 names its processes
    # "tmux: server"/"tmux: client", so an exact match never hits and the
    # live reload would be silently skipped.
    if command -v tmux >/dev/null 2>&1 && pgrep tmux >/dev/null 2>&1; then
        for sock in "" /tmp/tmux-$(id -u)/*/default; do
            [ -n "$sock" ] && { [ -S "$sock" ] || continue; }
            if [ -n "$sock" ]; then t="tmux -S $sock"; else t="tmux"; fi
            $t source-file "$HOME/.config/tmux/current-theme.conf" 2>/dev/null || true
            $t source-file "$HOME/.config/tmux/theme.conf" 2>/dev/null || true
        done
        echo "  ✓ tmux reloaded"
    fi
fi

# Brave (Omarchy-style live theming via managed policy): brave-theme-sync is
# the single owner of the color policy. It blends the theme accent
# (hyprland.lua) into the theme background (kitty.conf) for a muted frame
# tint, retints the new-tab background, and pushes policies to the running
# browser with --refresh-platform-policy. Called here once all theme links
# and the GTK color-scheme are in place; nothing else writes it, so colours
# never conflict.
echo "Configuring brave..."
BTS=$(command -v brave-theme-sync 2>/dev/null || true)
[ -z "$BTS" ] && [ -x "$HOME/.local/bin/brave-theme-sync" ] && BTS="$HOME/.local/bin/brave-theme-sync"
if [ -n "$BTS" ]; then
    if "$BTS" >/dev/null 2>&1; then
        echo "  ✓ Brave themed (muted tint from theme accent + background)"
    else
        echo "  · Brave/Helium not themed (optional: needs a writable /etc/brave/policies/managed)"
    fi
else
    echo "  ✗ brave-theme-sync not found, skipping"
fi


# Quickshell shell (bar, launcher, popovers, OSD, lock)
echo "Configuring quickshell..."
if command -v qs >/dev/null 2>&1; then
    qs ipc call theme reload 2>/dev/null && echo "  ✓ Shell re-tinted" || echo "  ✗ Shell not running, skipping"
fi

# fcitx5 candidate window (the Japanese conversion popup). Drawn by fcitx5's
# own classicui, not by the shell, so it needs its own generated skin --
# derived from the same kitty.conf/palette.conf this script just linked.
echo "Configuring fcitx5..."
FTS=$(command -v fcitx5-theme-sync 2>/dev/null || true)
[ -z "$FTS" ] && [ -x "$HOME/.local/bin/fcitx5-theme-sync" ] && FTS="$HOME/.local/bin/fcitx5-theme-sync"
if [ -n "$FTS" ] && command -v fcitx5 >/dev/null 2>&1; then
    "$FTS" || echo "  ✗ fcitx5-theme-sync failed, continuing"
else
    echo "  · fcitx5 not installed, skipping"
fi

# Discord (Vencord QuickCSS): surfaces, accent and a Nitro-style gradient
# from the theme colours; Vencord repaints live when the file changes.
echo "Configuring discord..."
DTS=$(command -v discord-theme-sync 2>/dev/null || true)
[ -z "$DTS" ] && [ -x "$HOME/.local/bin/discord-theme-sync" ] && DTS="$HOME/.local/bin/discord-theme-sync"
if [ -n "$DTS" ] && [ -d "$HOME/.config/Vencord" ]; then
    "$DTS" || echo "  ✗ discord-theme-sync failed, continuing"
else
    echo "  · Discord/Vencord not set up, skipping"
fi

# SDDM greeter (login screen). Derived from the same sources the shell reads
# (Theme.qml re-tints from kitty.conf; the wallpaper is the theme's own), so
# the greeter matches by construction instead of via hand-edited copies.
# Published to sddm/live/, which the installed greeter theme follows through a
# symlink created once by setup-sddm.sh — switching needs no root.
echo "Configuring SDDM greeter..."
. "$SCRIPT_DIR/sddm-lib.sh"
if sddm_apply_live "$THEME_NAME"; then
    # Keep the per-theme copy in step for preview-sddm.sh.
    mkdir -p "$THEME_DIR/sddm"
    SDDM_WALL=$(sddm_wallpaper "$THEME_NAME") || SDDM_WALL=""
    if sddm_conf "$THEME_NAME" "$SDDM_WALL" > "$THEME_DIR/sddm/theme.conf"; then
        chmod 644 "$THEME_DIR/sddm/theme.conf"
    fi
    if sddm_status >/dev/null 2>&1; then
        echo "  ✓ Login screen now follows '$THEME_NAME' (picked up at next logout/reboot)"
    else
        echo "  ✗ Greeter not wired to the live config yet — run once:"
        echo "      sudo ~/.config/theme-switcher/setup-sddm.sh"
    fi
else
    echo "  ✗ Could not derive SDDM colours, skipping"
fi

# Limine boot menu. Writing the ESP and re-signing Limine needs root, so this
# only says when the boot menu is behind; setup-limine.sh records the theme
# it applied in a world-readable file.
if [ -f /var/lib/rice-limine/theme ] || [ -f /etc/boot/hooks/post.d/95-rice-limine-fallback ]; then
    echo "Checking Limine boot menu..."
    LIMINE_THEME=$(cat /var/lib/rice-limine/theme 2>/dev/null || echo unknown)
    if [ "$LIMINE_THEME" = "$THEME_NAME" ]; then
        echo "  ✓ Limine already uses '$THEME_NAME'"
    else
        echo "  · Limine still uses '$LIMINE_THEME'; to follow '$THEME_NAME' run:"
        echo "      sudo ~/.config/theme-switcher/setup-limine.sh"
    fi
fi

echo ""
echo "Theme '$THEME_NAME' applied successfully!"
