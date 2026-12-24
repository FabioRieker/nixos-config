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

    # "release" only ever points at kernels that are already in the binary cache
    cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    hyde = {
      url = "github:HyDE-Project/HyDE";
      flake = false;
    };

    # Spotify themed through Spicetify
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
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
        specialArgs = {
          inherit inputs user;
          host = "forge";
        };
        modules = [ ./hosts/forge ];
      };

      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-rfc-style;

      # Project dev shells: `nix flake init -t ~/nixos-config#rust`, then
      # `direnv allow` loads the tools on entering the folder.
      templates = {
        java = {
          path = ./templates/java;
          description = "Java: JDK 21 with JavaFX, Maven, Gradle";
        };
        python-uv = {
          path = ./templates/python-uv;
          description = "Python with uv, ruff and pyright";
        };
        rust = {
          path = ./templates/rust;
          description = "Rust: cargo, clippy, rustfmt, rust-analyzer";
        };
        node = {
          path = ./templates/node;
          description = "Node.js LTS with pnpm";
        };
        android = {
          path = ./templates/android;
          description = "Android: JDK 21, Gradle, adb (SDK from Android Studio)";
        };
      };
    };
}
