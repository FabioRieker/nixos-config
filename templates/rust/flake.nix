{
  description = "Rust project with cargo, clippy, rustfmt and rust-analyzer";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      devShells.x86_64-linux.default = pkgs.mkShell {
        packages = with pkgs; [
          cargo
          rustc
          clippy
          rustfmt
          rust-analyzer
          clang
          mold
        ];
        env.RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
      };
    };
}
