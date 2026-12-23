{ user, ... }:
{
  imports = [
    ./hyde.nix
    ./shell.nix
    ./apps.nix
    ./browser.nix
    ./neovim.nix
    ./webapps.nix
    ./extra-apps.nix
    ./theming.nix
  ];

  home.username = user;
  home.homeDirectory = "/home/${user}";
  home.stateVersion = "27.05";
  programs.home-manager.enable = true;
}
