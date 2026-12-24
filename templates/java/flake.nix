{
  description = "Java project: JDK 21 with JavaFX, Maven, Gradle";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      devShells.x86_64-linux.default = pkgs.mkShell {
        packages = with pkgs; [
          (zulu21.override { enableJavaFX = true; })
          maven
          gradle
        ];
        shellHook = ''
          export JAVA_HOME=$(dirname $(dirname $(readlink -f $(command -v javac))))
        '';
      };
    };
}
