# Shell: HyDE's zsh setup (deployed by hyde.nix into ~/.config/zsh) with the
# pieces it expects to find on an Arch install: oh-my-zsh with its plugins,
# starship for the prompt, and the modern CLI tools its functions wrap.
#
# home-manager's programs.zsh is deliberately NOT enabled: it would write
# ~/.zshenv and ~/.zshrc, which belong to HyDE. zsh itself is enabled system
# wide in modules/core/desktop.nix.
{ lib, pkgs, ... }:

let
  zsh-256color = pkgs.fetchFromGitHub {
    owner = "chrissicool";
    repo = "zsh-256color";
    rev = "559fee48bb74b75cec8b9887f8f3e046f01d5d8f";
    hash = "sha256-P/pbpDJmsMSZkNi5GjVTDy7R+OxaIVZhb/bEnYQlaLo=";
  };

  # HyDE looks for oh-my-zsh in /usr/share/oh-my-zsh or ~/.oh-my-zsh and
  # enables the zsh-256color, zsh-autosuggestions and zsh-syntax-highlighting
  # plugins, which Arch installs into oh-my-zsh's custom plugin directory.
  ohMyZsh = pkgs.runCommand "oh-my-zsh-hyde" { } ''
    cp -r ${pkgs.oh-my-zsh}/share/oh-my-zsh $out
    chmod -R u+w $out
    plugins=$out/custom/plugins
    mkdir -p $plugins
    cp -r --no-preserve=mode ${pkgs.zsh-autosuggestions}/share/zsh-autosuggestions $plugins/zsh-autosuggestions
    cp -r --no-preserve=mode ${pkgs.zsh-syntax-highlighting}/share/zsh-syntax-highlighting $plugins/zsh-syntax-highlighting
    ln -s zsh-syntax-highlighting.zsh $plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.plugin.zsh
    mkdir -p $plugins/zsh-256color
    cp ${zsh-256color}/zsh-256color.plugin.zsh $plugins/zsh-256color/
  '';
in
{
  home.file.".oh-my-zsh".source = ohMyZsh;

  home.packages = with pkgs; [
    starship
    fastfetch
    eza
    bat
    duf
    fzf
    zoxide
    ripgrep
    fd
    btop
  ];

  # oh-my-zsh notices its tree is read-only and keeps its cache in ~/.cache.
  # HyDE's .zshrc sources every conf.d/*.zsh in name order, so this runs after
  # HyDE's own 00-hyde.zsh (plugins and compinit already loaded).
  xdg.configFile."zsh/conf.d/50-forge.zsh".text = ''
    # Managed by the NixOS configuration.
    if [[ $- == *i* ]]; then
      eval "$(${lib.getExe pkgs.zoxide} init zsh)"
    fi
  '';
}
