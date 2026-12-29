{ user, ... }:
{
  imports = [
    ./hyde.nix
    ./menus.nix
    ./shell.nix
    ./apps.nix
    ./dev.nix
    ./office.nix
    ./browser.nix
    ./neovim.nix
    ./webapps.nix
    ./extra-apps.nix
    ./theming.nix
    ./icons.nix
    ./files.nix
    ./spotify.nix
    ./spotify-player.nix
    ./media.nix
    ./game-library.nix
    ./passwords.nix
    ./lazygit.nix
    ./mangohud.nix
    ./restore.nix
    ./headphones.nix
    ./screensaver.nix
    ./ascii.nix
  ];

  home.username = user;
  home.homeDirectory = "/home/${user}";
  home.stateVersion = "27.05";
  programs.home-manager.enable = true;
}
