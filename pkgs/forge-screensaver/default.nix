# forge-screensaver: the animated text-mode screensaver (Rust). The logo and
# the time take turns, each told by one of thirteen scenes; see src/main.rs.
# The wrapper that opens it on every screen is modules/home/desktop/forge-screensaver.sh.
{
  lib,
  rustPlatform,
  makeWrapper,
  imagemagick,
  ffmpeg,
  nerd-fonts,
}:

rustPlatform.buildRustPackage {
  pname = "forge-screensaver";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
    ];
  };
  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [ makeWrapper ];

  # ImageMagick scales the wallpaper for the "mural" scene; ffmpeg and the
  # terminal font are only for `record` (previews without a window).
  postFixup = ''
    wrapProgram $out/bin/forge-screensaver-run \
      --suffix PATH : ${
        lib.makeBinPath [
          imagemagick
          ffmpeg
        ]
      } \
      --set-default FORGE_SCREENSAVER_FONT ${nerd-fonts.caskaydia-cove}/share/fonts/truetype/NerdFonts/CaskaydiaCove/CaskaydiaCoveNerdFontMono-Regular.ttf
  '';

  meta = {
    description = "Animated text-mode screensaver: a logo and the time in thirteen scenes";
    license = lib.licenses.mit;
    mainProgram = "forge-screensaver-run";
    platforms = lib.platforms.linux;
  };
}
