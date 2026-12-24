{
  description = "Android app: JDK 21, Gradle and adb (Android Studio manages the SDK)";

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
          gradle
          android-tools
          kotlin
        ];
        shellHook = ''
          export ANDROID_HOME=$HOME/Android/Sdk
          export PATH=$ANDROID_HOME/platform-tools:$PATH
        '';
      };
    };
}
