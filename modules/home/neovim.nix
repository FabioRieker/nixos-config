# Neovim with LazyVim. The config is NOT managed by Nix: the LazyVim starter
# is copied once into ~/.config/nvim as plain writable files, so plugins and
# options can be tweaked with lazy.nvim as usual. Nix only provides neovim and
# the tools LazyVim expects on PATH.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  nvimDir = "${config.xdg.configHome}/nvim";

  starter = pkgs.fetchFromGitHub {
    owner = "LazyVim";
    repo = "starter";
    rev = "803bc181d7c0d6d5eeba9274d9be49b287294d99";
    hash = "sha256-QrpnlDD4r1X4C8PqBhQ+S3ar5C+qDrU1Jm/lPqyMIFM=";
  };
in
{
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;

    # home-manager's own init.lua (provider toggles) is loaded by the wrapper
    # instead of being linked into ~/.config/nvim, which stays ours.
    sideloadInitLua = true;

    # Visible to nvim only (and to the shells/LSPs it spawns)
    extraPackages = with pkgs; [
      git
      ripgrep
      fd
      lazygit
      gcc # nvim-treesitter compiles parsers
      gnumake
      nodejs # Mason-installed language servers
      unzip
      curl
      tree-sitter
      wl-clipboard
    ];
  };

  # lazygit is handy outside the editor too
  home.packages = [ pkgs.lazygit ];

  # Seed the starter only when there is no config yet; never overwrite.
  home.activation.lazyvimStarter = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${nvimDir}" ]; then
      run mkdir -p "${nvimDir}"
      run cp -r --no-preserve=mode,ownership ${starter}/. "${nvimDir}/"
    fi
  '';
}
