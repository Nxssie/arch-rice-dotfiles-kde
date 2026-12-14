# For the AI agent working on this repo

KDE Plasma (Wayland) port of GodGMN/arch-rice-dotfiles (Hyprland). `home/`
mirrors `$HOME` and `install.sh --yes` symlinks it into place, so editing a
file here changes the live desktop. Talk to the owner in Spanish.

## Rules

- Never restart `app-rice\x2dquickshell@autostart.service`: it kills every
  app in its cgroup. Quickshell hot-reloads on save; that is enough.
- kglobalaccel runs inside KWin (Plasma 6): it cannot be restarted. Bind a
  global shortcut live with `~/.local/bin/rice-shortcuts bind <id>.desktop
  Meta+X` (D-Bus `doRegister` + `setShortcutKeys` with SetPresent).
- Apps launched from the shell go through `~/.local/bin/launch-here` (own
  systemd scope in `app.slice`) so they survive a shell restart.
- Spectacle screenshots do not show Quickshell overlays opened over IPC; ask
  the owner to look instead of claiming a panel renders.
- Runtime state inside linked dirs is gitignored (`launcher-history.json`,
  `*.qsb`, `theme-switcher/current/`, `theme-switcher/sddm/live/`).

## Map

- Panels: one flag per panel in `home/.config/quickshell/shell.qml`
  (`panelFlags`, `anyPanelOpen`, a `toggle*` function and an `IpcHandler`
  entry), the component instantiated in `Drawers.qml`. Keyboard shortcuts are
  `.desktop` files in `home/.local/share/applications/` that run
  `qs ipc call shell <name>`.
- Dock and window state: `DockState.qml`, fed by the KWin script
  `home/.local/share/kwin/scripts/rice-windows` through `rice-windows bridge`.
- Theme: `Theme.qml` reads the active theme from
  `~/.config/theme-switcher/current/kitty.conf`; `switch-theme.sh` relinks it
  and pokes every client (`qs ipc call theme reload`).

## Upstream

Remote `upstream` is GodGMN's repo, last merged at `e67064f` (14 Dec 2026),
so `git merge upstream/main` brings in everything later. Drop Hyprland-only
files (`hypr/`, `quickshell-lock/`, `quickshell-idle/`, `examples/`, `hypr-*`,
`keyboard-toggle`, `screenshot-area`, `wallpaper-restore`, `tools/emoji-insert`),
the owner-only `ContentionBox*`, and their rsync installer (`packages.txt`,
`restore.py`, `tests/install.sh`); keep our symlink `install.sh`. The boot
is Limine, not GRUB: drop `setup-grub.sh`, but keep `grub-lib.py` (the colour
and background code `plymouth-lib.py` imports); `setup-plymouth.sh` is ours,
rewritten for `limine-mkinitcpio`. Port
Quickshell changes by hand where they touch Hyprland APIs. Work in a separate
worktree: this checkout is the live desktop.
