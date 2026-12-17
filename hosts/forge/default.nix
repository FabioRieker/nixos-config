{ inputs, ... }:
{
  imports = [
    inputs.disko.nixosModules.disko
    ./disko.nix
    ./hardware.nix
    ../../modules/core
  ];

  networking.hostName = "forge";
  system.stateVersion = "27.05";
}
