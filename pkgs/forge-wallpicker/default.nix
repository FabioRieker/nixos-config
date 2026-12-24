# forge-wallpicker: the wallpaper picker (GTK 4 on a layer-shell surface,
# written in Rust). See src/main.rs for what it does.
{
  lib,
  rustPlatform,
  pkg-config,
  wrapGAppsHook4,
  gtk4,
  gtk4-layer-shell,
  imagemagick,
  ffmpegthumbnailer,
}:

rustPlatform.buildRustPackage {
  pname = "forge-wallpicker";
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
    pkg-config
    wrapGAppsHook4
  ];
  buildInputs = [
    gtk4
    gtk4-layer-shell
  ];

  # thumbnails are rendered by ImageMagick, video frames by ffmpegthumbnailer
  preFixup = ''
    gappsWrapperArgs+=(--suffix PATH : ${
      lib.makeBinPath [
        imagemagick
        ffmpegthumbnailer
      ]
    })
  '';

  meta = {
    description = "Wallpaper picker with categories, favourites, animated wallpapers and settings";
    license = lib.licenses.mit;
    mainProgram = "forge-wallpicker";
    platforms = lib.platforms.linux;
  };
}
