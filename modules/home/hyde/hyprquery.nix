# hyq: HyDE's CLI for reading hyprlang files. theme.switch.sh needs its
# `--dump ... --export lua` mode (added after the last tagged release), which
# turns a theme's hypr.theme into the Lua state Hyprland loads.
{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  pkg-config,
  hyprlang,
  hyprutils,
  cli11,
  nlohmann_json,
  libxkbcommon,
}:

stdenv.mkDerivation {
  pname = "hyprquery";
  version = "0.6.8-unstable-2026-06-13";

  src = fetchFromGitHub {
    owner = "HyDE-Project";
    repo = "hyprquery";
    rev = "002af783eeb8c487a4bf90d75e5a804340557967";
    hash = "sha256-nGvpj4vbhUX2Xh6usUPQghKdj2Wy6ADMU16SSrKwzkA=";
  };

  nativeBuildInputs = [
    cmake
    pkg-config
  ];

  buildInputs = [
    hyprlang
    hyprutils
    cli11
    nlohmann_json
    libxkbcommon
  ];

  # Use the nixpkgs libraries instead of fetching them at configure time.
  cmakeFlags = [ (lib.cmakeBool "HYPRQUERY_DISTRO_BUILD" true) ];

  meta = {
    description = "Query values from hyprlang configuration files";
    homepage = "https://github.com/HyDE-Project/hyprquery";
    license = lib.licenses.lgpl3Only;
    mainProgram = "hyq";
    platforms = lib.platforms.linux;
  };
}
