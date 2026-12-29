# forge-ascii: text-mode pieces of the desktop drawn like the screensaver
# (its logos, palette and font come from ../forge-screensaver/src, used as
# they are): the session menu (forge-powermenu-run), the system monitor's
# header, the shortcuts overlay, the screenshot flash and its thumbnail,
# and the logo for Neovim's dashboard (forge-ascii). See src/*.rs.
{
  lib,
  rustPlatform,
  makeWrapper,
  imagemagick,
  ffmpeg,
  nerd-fonts,
}:

rustPlatform.buildRustPackage {
  pname = "forge-ascii";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./..;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
      ../forge-screensaver/src
    ];
  };
  cargoRoot = "forge-ascii";
  buildAndTestSubdir = "forge-ascii";
  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [ makeWrapper ];

  # ImageMagick reads the wallpaper and the screenshots; ffmpeg and the
  # terminal font are for headless previews and thumbnails.
  postFixup = ''
    for bin in forge-powermenu-run forge-ascii; do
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
    description = "Text-mode session menu, monitor header, shortcuts overlay and screenshot flash";
    license = lib.licenses.mit;
    mainProgram = "forge-ascii";
    platforms = lib.platforms.linux;
  };
}
