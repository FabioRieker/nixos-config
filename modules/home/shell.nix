# Shell: zsh, the starship prompt and fastfetch, on top of HyDE's zsh setup.
#
# How this coexists with HyDE. hyde.nix copies HyDE's zsh files into
# ~/.config/zsh as mutable files. HyDE splits them in two groups:
#
#   * files HyDE owns and refreshes on every update (.zshenv, conf.d/hyde/,
#     functions/): left alone, they keep HyDE's environment and helpers;
#   * files it hands to the user (user.zsh, plugin.zsh, prompt.zsh, .zshrc),
#     copied only when missing: this module owns those. hyde/deploy.py skips
#     any target that is already a home-manager link, and home-manager moves
#     a pre-existing copy aside as *.hm-backup the first time.
#
# user.zsh switches oh-my-zsh and HyDE's prompt loader off and makes compinit
# cheap; .zshrc then loads everything below, after /etc/zshrc, in a fixed
# order. home-manager's programs.zsh stays disabled because it would write
# ~/.zshenv and ~/.zshrc, which are HyDE's entry points.
#
# The same split applies to starship.toml and fastfetch/config.jsonc: HyDE
# marks both as user files, so they are written here declaratively.
{
  lib,
  pkgs,
  ...
}:

let
  # Shell init scripts, generated at build time instead of on every startup
  # (each `eval "$(tool init zsh)"` would cost a process per shell).
  inits = pkgs.runCommand "zsh-forge-inits" { } ''
    export HOME=$TMPDIR # atuin wants a writable home even to print its hook
    {
      echo '# zoxide: z <dir>, zi (interactive)'
      ${lib.getExe pkgs.zoxide} init zsh
      echo '# atuin: Ctrl-R searches history (local database, no sync)'
      ${lib.getExe pkgs.atuin} init zsh --disable-up-arrow
      echo '# direnv: loads .envrc files (use nix / use flake via nix-direnv)'
      ${lib.getExe pkgs.direnv} hook zsh
      echo '# starship prompt'
      ${lib.getExe pkgs.starship} init zsh --print-full-init
    } > $out
  '';

  preview = pkgs.writeShellApplication {
    name = "forge-preview";
    runtimeInputs = with pkgs; [
      bat
      eza
      file
      coreutils
    ];
    text = builtins.readFile ./shell/preview.sh;
  };

  zshrc = pkgs.replaceVars ./shell/zshrc.zsh {
    inherit inits;
    preview = lib.getExe preview;
    fzfTab = "${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh";
    fzfBindings = "${pkgs.fzf}/share/fzf/key-bindings.zsh";
    autosuggestions = "${pkgs.zsh-autosuggestions}/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh";
    syntaxHighlighting = "${pkgs.zsh-fast-syntax-highlighting}/share/zsh/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh";
    substringSearch = "${pkgs.zsh-history-substring-search}/share/zsh-history-substring-search/zsh-history-substring-search.zsh";
  };
in
{
  home.packages = with pkgs; [
    starship
    fastfetch
    nh # nixos-rebuild front end used by `rebuild`, `update` and `cleanup`
    zsh-completions # completions for commands zsh does not cover itself
    eza
    bat
    duf
    fd
    fzf
    ripgrep
    zoxide
    file
    btop
  ];

  xdg.configFile = {
    "zsh/.zshrc".source = zshrc;
    "zsh/user.zsh".source = ./shell/user.zsh;
    "zsh/plugin.zsh".source = ./shell/plugin.zsh;
    "zsh/prompt.zsh".source = ./shell/prompt.zsh;
    "starship/starship.toml".source = ./shell/starship.toml;
    "fastfetch/config.jsonc".source = ./shell/fastfetch.jsonc;
    "fastfetch/compact.jsonc".source = ./shell/fastfetch-compact.jsonc;
    "fastfetch/minimal.jsonc".source = ./shell/fastfetch-minimal.jsonc;
  };

  # Shell history search with a local database. Sync is a hosted service;
  # it stays off.
  programs.atuin = {
    enable = true;
    enableZshIntegration = false; # loaded by .zshrc from the store
    settings = {
      auto_sync = false;
      update_check = false;
      search_mode = "fuzzy";
      filter_mode_shell_up_key_binding = "session";
      style = "compact";
      inline_height = 18;
      show_preview = true;
      show_help = false;
      show_tabs = false;
      enter_accept = false; # Enter puts the line in the prompt to review
    };
  };

  # Per-directory environments; nix-direnv caches `use flake` shells so
  # entering a project is instant after the first time.
  programs.direnv = {
    enable = true;
    enableZshIntegration = false; # loaded by .zshrc from the store
    nix-direnv.enable = true;
    config.global = {
      hide_env_diff = true;
      warn_timeout = "30s";
    };
  };
}
