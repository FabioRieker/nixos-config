<div align="center">

# forge

**A NixOS workstation for gaming and development, built to feel like a polished desktop OS.**

Hyprland · HyDE · CachyOS kernel · NVIDIA · fully declarative · tested on every change

![NixOS](https://img.shields.io/badge/NixOS-unstable-5277C3?logo=nixos&logoColor=white)
![Hyprland](https://img.shields.io/badge/Hyprland-0.57-58E1FF?logo=hyprland&logoColor=white)
![License](https://img.shields.io/badge/license-MIT-informational)
![CI](https://img.shields.io/badge/CI-full%20system%20build-success)

</div>

---

## What it is

`forge` is my daily machine: a single flake that turns a blank disk into a complete
desktop for games, coding and everyday work. It runs as a virtual machine with a
dedicated GPU passed through (VFIO), so it behaves like bare metal while the host
keeps serving everything else on my home server.

The goal is a desktop that looks and feels finished: colours that follow the
wallpaper everywhere, macOS-style popovers instead of floating dialogs, quick and
consistent motion, and no visual noise.

## Highlights

### Desktop
- **Hyprland + HyDE**, packaged and deployed reproducibly from a pinned revision.
- **Colours follow the wallpaper** (wallbash) across the bar, launcher, terminal,
  GTK/Qt apps, notifications, lock screen, login screen, Neovim and RGB lighting.
  A small contrast pass keeps text readable on any wallpaper.
- **Floating pill bar** with macOS-style popovers built with eww: sound (sliders and
  output picker), network, Bluetooth, calendar, system load graphs, streaming status
  and the state of my home services.
- **Mini media player** in the bar: a spinning cover-art disc, controls, and an
  expanded view on hover with a seek bar.
- **Wallpaper picker by category**: pick a collection, then a thumbnail grid; any
  folder dropped in `~/Pictures/Wallpapers` becomes a new category.
- **Custom login screen** (SDDM, Qt 6) with the current wallpaper and accent colour,
  and a quiet Plymouth boot.
- A tuned **motion preset**: short, eased window, workspace and layer animations.

### Gaming
- **CachyOS kernel** (BORE, LTO, x86-64-v3) with **sched_ext** (`scx_lavd`) and
  `ananicy-cpp`.
- **NVIDIA open kernel modules** with early KMS.
- Steam with Proton-GE and protontricks, Heroic, Lutris, GameMode, MangoHud and gamescope.
- Games live on their own disk.
- **Sunshine** for streaming the desktop or games to any device over Tailscale.

### Development
- IntelliJ IDEA, Android Studio, Neovim (LazyVim) and more, all declared here.
- Podman + Distrobox for anything that needs another distribution.
- **zsh** that starts in about 80 ms: fzf-tab with previews, autosuggestions,
  syntax highlighting, zoxide, atuin history (local only), direnv + nix-direnv and a
  two-line starship prompt.

### System
- **Btrfs** with snapper snapshots; the disk layout is declared with disko.
- Never suspends (it owns a passed-through GPU); locks and turns the screen off instead.
- Network shares and private addresses are read from local files, so nothing
  personal ever lands in this repository.

## Repository layout

```
.
├── flake.nix              inputs and the single host
├── hosts/forge/           hardware, disk layout (disko)
├── modules/
│   ├── core/              system: kernel, NVIDIA, gaming, login, boot, network…
│   └── home/              user: HyDE, bar and popovers, shell, apps, theming
│       ├── hyde/          HyDE packaging, deploy script, Lua/rofi/waybar overrides
│       └── desktop/       eww popovers, bar scripts, contrast pass
├── pkgs/                  packages not in nixpkgs
└── tests/                 forge-checks.sh and one check file per area
```

## Install

On a machine booted from the NixOS installer:

```sh
git clone <this repository> forge && cd forge
# review hosts/forge/disko.nix first: it partitions the target disk
sudo nix run github:nix-community/disko -- --mode disko hosts/forge/disko.nix
sudo nixos-install --flake .#forge
```

Day to day:

| Command | What it does |
|---|---|
| `rebuild` | apply the configuration |
| `update` | update every input, then apply |
| `cleanup` | remove old generations and garbage |
| `nsh <pkg>` | try a package without installing it |

## Keybindings (excerpt)

| Keys | Action |
|---|---|
| `SUPER` + `A` | app launcher |
| `SUPER` + `SHIFT` + `A` | launcher style |
| `SUPER` + `SHIFT` + `W` | wallpaper picker |
| `SUPER` + `ALT` + `←/→` | previous / next wallpaper |
| `SUPER` + `E` | files |
| `SUPER` + `L` | lock |
| `SUPER` + `H` | all keybindings |

## Tests

Every area has its own checks (`tests/checks/*.sh`), run on the live machine after
each switch:

```sh
sudo bash tests/forge-checks.sh
```

They cover services, the bar and popovers, launcher styles, theming, shell start-up,
gaming tools, snapshots and more — 174+ checks in total. CI builds the whole
system closure on every push.

## Credits

Built on the shoulders of [HyDE](https://github.com/HyDE-Project/HyDE),
[Hyprland](https://hyprland.org), [nix-cachyos-kernel](https://github.com/xddxdd/nix-cachyos-kernel),
[home-manager](https://github.com/nix-community/home-manager),
[disko](https://github.com/nix-community/disko) and
[zen-browser-flake](https://github.com/0xc000022070/zen-browser-flake).

## License

[MIT](LICENSE)
