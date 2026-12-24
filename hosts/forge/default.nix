{ inputs, user, ... }:
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.home-manager.nixosModules.home-manager
    ./disko.nix
    ./hardware.nix
    ../../modules/core
  ]
  # Optional, untracked modules for this machine (see README). Only a `path:`
  # flake sees untracked files, which is how `rebuild` builds; a fresh clone
  # without local/ builds the published system.
  ++ (if builtins.pathExists ../../local/default.nix then [ ../../local/default.nix ] else [ ]);

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "hm-backup";
    extraSpecialArgs = { inherit inputs user; };
    users.${user} = import ../../modules/home;
  };

  networking.hostName = "forge";
  system.stateVersion = "27.05";
}
