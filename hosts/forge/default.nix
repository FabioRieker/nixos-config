{ inputs, user, ... }:
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.home-manager.nixosModules.home-manager
    ./disko.nix
    ./hardware.nix
    ../../modules/core
  ];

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
