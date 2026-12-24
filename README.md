<div align="center">

# forge

**A NixOS workstation for gaming and development, built to feel like a polished desktop OS.**

Hyprland · HyDE · CachyOS kernel · NVIDIA · fully declarative · checked on every change

[![check](../../actions/workflows/check.yml/badge.svg)](../../actions/workflows/check.yml)
![NixOS](https://img.shields.io/badge/NixOS-unstable-5277C3?logo=nixos&logoColor=white)
![Hyprland](https://img.shields.io/badge/Hyprland-0.57-58E1FF?logo=hyprland&logoColor=white)
![License](https://img.shields.io/badge/license-MIT-informational)

</div>

---

## What it is

`forge` is my daily machine: a single flake that turns a blank disk into a complete
desktop for games, coding and everyday work. It runs as a virtual machine with a
dedicated GPU passed through (VFIO), so it behaves like bare metal.

The goal is a desktop that looks and feels finished: colours that follow the
wallpaper everywhere, macOS-style popovers instead of floating dialogs, quick and
consistent motion, and no visual noise. Everything, from the kernel to the bar's
popovers, is declared in this repository, so wiping the machine and reinstalling
gives back the same system.

## Highlights

### Desktop
- **Hyprland + HyDE**, packaged and deployed reproducibly from a pinned revision.
- **Colours follow the wallpaper** (wallbash) across the bar, launcher, terminal,
  GTK/Qt apps, browser, Spotify, notifications, lock screen and login screen.
  A small contrast pass keeps text readable on any wallpaper.
- **Floating pill bar** with macOS-style popovers built with eww: sound, network,
  Bluetooth, calendar, system load and health, and a control centre.
- **Spotlight** search (apps, files, sums, unit conversions, the web) and a
  **launchpad** grid of every app.
- **Wallpaper picker** written in Rust (GTK 4): collections, then a thumbnail grid;
  any folder dropped in `~/Pictures/Wallpapers` becomes a new collection.
- **Window transparency** that tells the focused window apart, while video, games
  and full-screen windows stay solid.
- **Custom login and lock screens** with the current wallpaper and accent colour,
  and a quiet Plymouth boot.

### Gaming
- **CachyOS kernel** (BORE, LTO, x86-64-v3) with **sched_ext** (`scx_lavd`).
- **NVIDIA open kernel modules** with early KMS.
- Steam with Proton-GE, Heroic, Lutris, GameMode, MangoHud and gamescope; an
  automatic game mode that quiets the desktop while a game runs.
- **Sunshine** for streaming the desktop or games, reachable only over a VPN.

### Development
- Java (JDK 21/25, JavaFX, Maven, Gradle, IntelliJ IDEA), Android (Android
  Studio + adb), Python (uv, ruff, pyright), Rust (rustup, mold), C/C++, Go and
  Node, plus Neovim (LazyVim), Postman and database clients.
- **Project templates** for each language:
  `nix flake init -t ~/nixos-config#rust` (also `java`,
  `python-uv`, `node`, `android`).
- Rootless **Docker** started on demand, Podman and Distrobox.
- LibreOffice, Obsidian for notes and qBittorrent, themed like the rest.
- **zsh** that starts in about 80 ms: fzf-tab, autosuggestions, syntax
  highlighting, zoxide, atuin (local only), direnv + nix-direnv and a starship prompt.

### System
- **Btrfs** with snapper snapshots; the disk layout is declared with disko.
- Weekly unattended update, built for the next boot, with a notification.
- Nightly backup of the home folder with restic.
- Addresses, tokens and other private settings are read from local files at
  run time, so nothing personal lands in this repository.

## How it fits together

```mermaid
flowchart TD
    flake["flake.nix<br/>inputs + nixosConfigurations.forge"] --> host["hosts/forge<br/>hardware · disko layout"]
    host --> core["modules/core<br/>kernel · NVIDIA · gaming · login · network · backups"]
    host --> hm["home-manager"]
    host -. "only if present" .-> local["local/<br/>optional, git-ignored"]
    hm --> home["modules/home<br/>shell · apps · browser · theming"]
    home --> hyde["modules/home/hyde<br/>HyDE package · Hyprland Lua · rofi · waybar"]
    home --> desk["modules/home/desktop<br/>eww popovers · bar scripts · contrast pass"]
    flake --> pkgs["pkgs/<br/>packages not in nixpkgs"]
    tests["tests/<br/>checks per area"] -. "run after each switch" .-> host
```

```
.
├── flake.nix              inputs and the single host
├── hosts/forge/           hardware, disk layout (disko)
├── modules/
│   ├── core/              system: kernel, NVIDIA, gaming, login, boot, network…
│   └── home/              user: HyDE, bar and popovers, shell, apps, theming
│       ├── hyde/          HyDE packaging, Hyprland Lua config, rofi/waybar overrides
│       └── desktop/       eww popovers, bar scripts, contrast pass
├── pkgs/                  packages not in nixpkgs
└── tests/                 forge-checks.sh and one check file per area
```

## Install

On a machine booted from the NixOS installer:

```sh
git clone <this repository> forge && cd forge
# review hosts/forge/disko.nix first: it partitions and formats the target disk
sudo nix --experimental-features 'nix-command flakes' run github:nix-community/disko -- \
  --mode disko hosts/forge/disko.nix
sudo nixos-install --flake path:.#forge
```

After the first boot, keep the checkout at `~/nixos-config`: the system links
`/etc/nixos` there, and `rebuild`, `update` and the weekly update use it.

The user name lives in `flake.nix` (`user = ...`); change it, and the disk ids in
`hosts/forge/disko.nix`, for a different machine.

Day to day:

| Command | What it does |
|---|---|
| `rebuild` | apply the configuration |
| `update` | update every input, then apply |
| `cleanup` | remove old generations and garbage |
| `nsh <pkg>` | try a package without installing it |

## Reinstall from scratch

1. Boot the NixOS installer, clone this repository and run the two install
   commands above (disko, then `nixos-install`).
2. Before the first rebuild, put back `/var/lib/forge`: the machine's private
   settings (backup key and password, service addresses), kept outside this
   repository. Then restore the home folder from the nightly restic backup
   (`restic ... restore latest --target /`; the exact command is in
   `modules/core/home-backup.nix`). Nothing about the backup server is stored here.
3. Clone the repository again into `~/nixos-config` (the restored home may
   already hold it) and copy back any optional local modules (see below) into
   `local/`.
4. Run `rebuild` once and reboot. The desktop comes back as it was.

## Optional local modules

Anything that should be installed on this machine but not published (work tools,
private apps, extra settings) can go in a `local/` folder at the root of the
checkout. It is listed in `.gitignore` and imported only if `local/default.nix`
exists:

```nix
# local/default.nix: a NixOS module like any other
{ pkgs, user, ... }:
{
  home-manager.users.${user}.home.packages = [ pkgs.hello ];
}
```

Because untracked files are invisible to a `git+file` flake, the configuration is
always built from a plain path (`path:`), which `rebuild` does for you. A fresh
clone without `local/` builds exactly the published system.

## Keybindings (excerpt)

| Keys | Action |
|---|---|
| `SUPER` + `Space` | spotlight: apps, files, sums, web |
| `SUPER` + `A` | launchpad (all apps) |
| `SUPER` + `SHIFT` + `A` | launcher style |
| `SUPER` + `TAB` | overview of every window |
| `ALT` + `TAB` | window switcher |
| `SUPER` + `SHIFT` + `W` | wallpaper picker |
| `SUPER` + `ALT` + `←/→` | previous / next wallpaper |
| `SUPER` + `ALT` + `1…9` | open or focus a pinned app |
| `F12` | drop-down terminal |
| `SUPER` + `G` | game library |
| `SUPER` + `ALT` + `R` | start / stop screen recording |
| `SUPER` + `SHIFT` + `O` | copy the text in an area (OCR) |
| `SUPER` + `E` | files |
| `SUPER` + `L` | lock |
| `SUPER` + `H` | all keybindings |

## Checks

- **CI** (GitHub Actions) evaluates the whole flake and plans the full system build
  on every push: broken options, missing files and bad references fail the run.
  A free runner cannot build the LTO kernel and the NVIDIA driver, so the real
  build happens on the machine itself.
- **On the machine**, every area has its own checks (`tests/checks/*.sh`), run
  after each switch:

```sh
sudo bash tests/forge-checks.sh
```

## Credits

Built on the shoulders of [HyDE](https://github.com/HyDE-Project/HyDE),
[Hyprland](https://hyprland.org), [nix-cachyos-kernel](https://github.com/xddxdd/nix-cachyos-kernel),
[home-manager](https://github.com/nix-community/home-manager),
[disko](https://github.com/nix-community/disko) and
[zen-browser-flake](https://github.com/0xc000022070/zen-browser-flake).

## License

[MIT](LICENSE)
