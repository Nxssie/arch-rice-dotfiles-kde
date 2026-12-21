#!/usr/bin/env bash
# install.sh: link this desktop into your $HOME (home/ mirrors $HOME).
#   ./install.sh          dry run: lists what it would link, touches nothing
#   ./install.sh --yes    install
# Symlinks, not copies: edit files here and the desktop picks them up
# (Quickshell hot-reloads). Whole directories are linked for the shell, the
# theme switcher and the KWin script; everything else file by file. A target
# identical to the repo copy is replaced silently; anything else is backed up
# to ~/.dotfiles-backup/<date>/ (same relative path), never next to the
# target (a stray copy in ~/.local/bin or kwin/scripts would get loaded).
# Paths in the configs are written for /home/nxssie.
set -euo pipefail

REPO=$(cd "$(dirname "$0")" && pwd)
H=$REPO/home
BK="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
DRY=1
[ "${1:-}" = "--yes" ] && DRY=0

DIRS=(.config/quickshell .config/theme-switcher .local/share/kwin/scripts/rice-windows
      .local/share/plasma/shells/rice)  # KPackage rejects files linked from outside the package
# Untracked runtime state that lives inside the linked dirs (.gitignore).
STATE=(.config/quickshell/launcher-history.json .config/quickshell/dock-pinned.json .config/quickshell/shaders/blob.frag.qsb
       .config/theme-switcher/current .config/theme-switcher/sddm/live)

same() {
    if [ -d "$1" ]; then diff -rq --no-dereference "$1" "$2" >/dev/null 2>&1
    else cmp -s "$1" "$2"; fi
}

backup() {  # backup <target> move|copy
    local b="$BK/${1#"$HOME/"}"
    mkdir -p "$(dirname "$b")"
    if [ "$2" = move ]; then mv "$1" "$b"; else cp -a "$1" "$b"; fi
    echo "backup  $b"
}

link() {  # link <relative path>
    local src="$H/$1" dst="$HOME/$1"
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then return; fi
    if [ "$DRY" = 1 ]; then echo "link    ~/$1"; return; fi
    mkdir -p "$(dirname "$dst")"
    if [ -d "$dst" ] && [ ! -L "$dst" ]; then
        backup "$dst" move          # a real dir cannot be swapped atomically
        ln -s "$src" "$dst"
    else
        if [ -e "$dst" ] && ! same "$src" "$dst"; then backup "$dst" copy; fi
        ln -s "$src" "$dst.tmp.$$"  # atomic: never a moment without the file
        mv -T "$dst.tmp.$$" "$dst"
    fi
    echo "linked  ~/$1"
}

# Keep the live runtime state before its directory becomes a symlink.
for p in "${STATE[@]}"; do
    live="$HOME/$p"
    if [ -e "$live" ] && [ ! -e "$H/$p" ] && [ "$(readlink -f "$live")" != "$(readlink -f "$H/$p" 2>/dev/null)" ]; then
        if [ "$DRY" = 1 ]; then echo "state   ~/$p"; continue; fi
        mkdir -p "$(dirname "$H/$p")"
        cp -a "$live" "$H/$p"
        echo "state   ~/$p"
    fi
done

for d in "${DIRS[@]}"; do link "$d"; done

prune=()
for d in "${DIRS[@]}"; do prune+=(-path "./$d" -prune -o); done
prune+=(-name __pycache__ -prune -o)  # bytecode Python drops next to the scripts
(cd "$H" && find . "${prune[@]}" \( -type f -o -type l \) -print) | sed 's#^\./##' | sort |
while read -r f; do link "$f"; done

if [ "$DRY" = 1 ]; then
    echo; echo "Dry run. Run ./install.sh --yes to do it."
    exit 0
fi
command -v fc-cache >/dev/null && fc-cache -f >/dev/null
# Noto Emoji 3D rebuilt for Qt, and rebuilt again whenever pacman updates it.
if [ -f /usr/share/fonts/noto/Noto-3D-192.ttf ]; then
    systemctl --user daemon-reload
    systemctl --user enable --now noto-3d-cbdt.path noto-3d-cbdt.service >/dev/null 2>&1 ||
        echo "warning: could not enable noto-3d-cbdt (systemctl --user status noto-3d-cbdt)"
fi
# Hex voice dictation (hex-bin), ready from login: the bar mic reads its state.
if [ -f /usr/lib/systemd/user/hex.service ]; then
    systemctl --user enable hex.service >/dev/null 2>&1 ||
        echo "warning: could not enable hex.service (systemctl --user status hex)"
fi
# New-mail notifications from Thunderbird's accounts, with Thunderbird closed.
if [ -d "$HOME/.thunderbird" ]; then
    systemctl --user daemon-reload
    systemctl --user enable mail-notify.service >/dev/null 2>&1 ||
        echo "warning: could not enable mail-notify (systemctl --user status mail-notify)"
fi
# Cloudflare WARP's tray app: its package enables it for every user
# (systemctl --global) and it is D-Bus activatable, so only a mask keeps it
# away. The network panel drives warp-cli instead. Masking works before the
# package is installed too.
systemctl --user mask --now warp-taskbar.service >/dev/null 2>&1 ||
    echo "warning: could not mask warp-taskbar.service"
echo "Installed. Backups (if any): $BK"
echo "New global shortcut? ~/.local/bin/rice-shortcuts bind <file>.desktop Meta+X"
echo "Do NOT restart app-rice\\x2dquickshell@autostart.service (kills apps in its cgroup)."
