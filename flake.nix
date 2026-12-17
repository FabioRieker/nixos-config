{
  description = "forge — a NixOS gaming & dev workstation running as a VFIO guest";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, ... }@inputs:
    let
      system = "x86_64-linux";
      user = "elseto";
    in
    {
      nixosConfigurations.forge = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs user; host = "forge"; };
        modules = [ ./hosts/forge ];
      };

      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-rfc-style;
    };
}
