# Arch rice, versión KDE

Web: https://rice.nxssie.dev

Port a **KDE Plasma (Wayland, CachyOS)** del escritorio de
[GodGMN/arch-rice-dotfiles](https://github.com/GodGMN/arch-rice-dotfiles):
el mismo shell en Quickshell (barra, dock, launcher, paneles, notificaciones,
OSD) y el cambiador de temas, pero corriendo encima de Plasma/KWin en vez de
Hyprland. La guía del original sigue sirviendo para el estilo y los paquetes:
https://arch.perrocarril.com

## Rápido

```sh
git clone https://github.com/Nxssie/arch-rice-dotfiles-kde && cd arch-rice-dotfiles-kde
./install.sh            # simulacro: enseña qué enlazaría
./install.sh --yes      # enlaza home/ en tu $HOME, con backup de lo que reemplace
~/.config/theme-switcher/switch-theme.sh Catppuccin
```

Después cierra sesión y vuelve a entrar: Quickshell arranca solo desde
`~/.config/autostart/rice-quickshell.desktop`.

## Qué cambia respecto a Hyprland

| Hyprland (original) | KDE (aquí) |
| --- | --- |
| `hyprland.lua`, binds de Hyprland | Atajos globales de KDE: `.desktop` en `~/.local/share/applications/rice-*.desktop` que llaman a `qs ipc call shell <panel>` |
| `hyprctl` para ventanas y escritorios | Script de KWin `rice-windows` + puente D-Bus `~/.local/bin/rice-windows` para el dock |
| `quickshell-lock`, `quickshell-idle` | Bloqueo de Plasma con greeter propio (`~/.local/share/plasma/shells/rice`, colores del tema activo) e inactividad de Plasma |
| autostart en `hyprland.lua` | `~/.config/autostart/rice-*.desktop` |
| Thunderbird siempre abierto y oculto (`special:mail`) para los avisos de correo | `mail-notify.service`: IMAP IDLE con las cuentas y contraseñas del perfil de Thunderbird, que queda como app normal |

Añadidos de esta versión: dock con apps fijadas, panel de baterías de
periféricos (`device-battery`), panel de atajos con buscador (Meta+K,
`rice-shortcuts`), y `launch-here` para que las apps lanzadas desde el shell
vivan en su propio scope de systemd.

## Atajos sugeridos

Son los míos: `install.sh` no asigna ninguno, cada uno pone los que prefiera.

| Tecla | Qué |
| --- | --- |
| Meta+R | launcher |
| Alt+Space | calculadora |
| Meta+V | historial del portapapeles |
| Meta+N | notificaciones |
| Meta+T | temas |
| Meta+M | menú de sesión |
| Meta+K | todos los atajos, con buscador |
| Meta+Enter | terminal (Ghostty) |

Para añadir uno nuevo sin pasar por System Settings:
`~/.local/bin/rice-shortcuts bind rice-<algo>.desktop Meta+X`.
El de Ghostty usa su `.desktop` del sistema:
`~/.local/bin/rice-shortcuts bind com.mitchellh.ghostty.desktop Meta+Return`.

## Qué hay

`home/` es un espejo de `$HOME`. `install.sh` crea enlaces simbólicos (no
copias), así que se edita aquí y el escritorio lo recoge al momento.

| Ruta | Qué |
| --- | --- |
| `.config/quickshell/` | el shell |
| `.config/theme-switcher/` | 7 temas, `switch-theme.sh`, el tema de SDDM |
| `.config/autostart/` | Quickshell y el historial del portapapeles |
| `.config/systemd/user/` | override del servicio de Ghostty, `mail-notify` |
| `.config/tmux/theme.conf` | tema de tmux |
| `.local/bin/` | scripts del shell, sincronización de temas, baterías, atajos |
| `.local/share/applications/` | los `rice-*.desktop` de los atajos |
| `.local/share/kwin/scripts/rice-windows/` | script de KWin para el dock |
| `.local/share/fonts/hyperion/` | Hanken Grotesk e IBM Plex Mono (OFL) |
| `Pictures/wallpapers/` | wallpaper y arte del launcher de cada tema |

## Notas

- Las rutas están escritas para `/home/nxssie`.
- No reinicies `app-rice\x2dquickshell@autostart.service`: mata las apps de
  su cgroup. Guardar un `.qml` basta para recargar.
- Traer cambios del original: `git fetch upstream && git merge upstream/main`
  (el remoto `upstream` apunta a GodGMN). Lo de Hyprland se descarta en el
  merge; lo de Quickshell se revisa a mano.

## Créditos

Todo el diseño y casi todo el código de este escritorio son de
**[GodGMN](https://github.com/GodGMN)**: el shell de Quickshell, el cambiador
de temas, los temas, el tema de SDDM y la guía en
https://arch.perrocarril.com salen de
[arch-rice-dotfiles](https://github.com/GodGMN/arch-rice-dotfiles). Este repo
solo lo adapta a KDE Plasma y añade algunas piezas (dock, baterías de
periféricos, panel de atajos). Si te gusta, dale la estrella al original.

Fuentes: Hanken Grotesk e IBM Plex Mono, bajo la SIL Open Font License
(`home/.local/share/fonts/hyperion/OFL.txt`). Licencia del repo: MIT, con el
aviso de copyright del original intacto (`LICENSE`).

## Web

`site/` es una web estática (Vite, sin framework) servida como static assets
de Cloudflare Workers: `cd site && bun install && bun run deploy`.
