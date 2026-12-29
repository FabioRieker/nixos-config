# forge-screensaver: the animated text-mode screensaver (Rust). The logo and
# the time take turns, each told by one of its scenes; see src/main.rs.
# The wrapper that opens it on every screen is modules/home/desktop/forge-screensaver.sh.
# forge-lock-run (src/lock.rs) is the same screensaver as the lock screen:
# a Wayland session lock with a PAM password prompt (modules/home/desktop/forge-lock.sh).
# forge-layer-run (src/layer.rs) puts the scenes on the desktop: the login
# intro, the ASCII wallpapers and the ASCII wallpaper change.
{
  lib,
  rustPlatform,
  makeWrapper,
  pkg-config,
  libxkbcommon,
  pam,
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

  nativeBuildInputs = [
    makeWrapper
    pkg-config
  ];
  # the lock screen: keyboard layouts (xkbcommon) and the password (PAM)
  buildInputs = [
    libxkbcommon
    pam
  ];

  # ImageMagick scales the wallpaper for the "mural" scene; ffmpeg and the
  # terminal font are only for `record` (previews without a window).
  postFixup = ''
    for bin in forge-screensaver-run forge-lock-run forge-layer-run; do
      wrapProgram $out/bin/$bin \
        --suffix PATH : ${
          lib.makeBinPath [
            imagemagick
            ffmpeg
          ]
        } \
        --set-default FORGE_SCREENSAVER_FONT ${nerd-fonts.caskaydia-cove}/share/fonts/truetype/NerdFonts/CaskaydiaCove/CaskaydiaCoveNerdFontMono-Regular.ttf
    done
  '';

  meta = {
    description = "Animated text-mode screensaver and lock screen: a logo and the time in many scenes";
    license = lib.licenses.mit;
    mainProgram = "forge-screensaver-run";
    platforms = lib.platforms.linux;
  };
}
