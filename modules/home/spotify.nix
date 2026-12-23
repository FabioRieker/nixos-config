# Spotify, themed with Spicetify (Sleek layout) in the wallpaper's colours.
#
# spicetify-nix patches the client at build time. Its colour sheet
# (Apps/xpui/colors.css) is then replaced by a link to a file that wallbash
# renders on every wallpaper change, and a tiny local extension re-reads that
# file while Spotify runs: new colours apply live, without a rebuild.
#
# Only a theme and plain UI extensions are added; nothing that changes what
# the service delivers.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

let
  spicePkgs = inputs.spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  colors = "${config.xdg.cacheHome}/hyde/wallbash/spotify-colors.css";

  # Palette slot for every colour the theme and Spotify's own sheet use.
  # Backgrounds from the primary colour, accents from the first accent curve.
  scheme = {
    text = "txt1";
    subtext = "1xa8";
    main = "pry1";
    main-elevated = "pry2";
    main-secondary = "pry2";
    highlight = "1xa2";
    highlight-elevated = "1xa3";
    sidebar = "pry1";
    player = "pry1";
    card = "pry2";
    shadow = "pry1";
    selected-row = "1xa8";
    button = "1xa6";
    button-active = "1xa7";
    button-secondary = "1xa8";
    button-disabled = "1xa3";
    nav-active = "1xa2";
    nav-active-text = "txt1";
    play-button = "1xa6";
    playback-bar = "1xa6";
    tab-active = "1xa2";
    notification = "1xa3";
    notification-error = "4xa5";
    misc = "1xa4";
  };

  cssVariables = lib.concatStrings (
    lib.mapAttrsToList (name: slot: ''
      --spice-${name}: #<wallbash_${slot}>;
      --spice-rgb-${name}: <wallbash_${slot}_rgb>;
    '') scheme
  );

  liveExtension = {
    src = ./spotify;
    name = "wallbash-live.js";
  };

  spiced = config.programs.spicetify.spicedSpotify.overrideAttrs (old: {
    postInstall = old.postInstall + ''
      xpui=$out/share/spotify/Apps/xpui
      # Keep the build-time sheet as the seed for the first start.
      cp "$xpui/colors.css" $out/share/spotify/wallbash-seed.css
      ln -sf ${colors} "$xpui/colors.css"
    '';
  });
in
{
  imports = [ inputs.spicetify-nix.homeManagerModules.spicetify ];

  programs.spicetify = {
    # Not installed through the module: the package below is a variant of it.
    enable = false;
    theme = spicePkgs.themes.sleek;
    # Seed colours (a neutral dark palette) until wallbash writes its own.
    customColorScheme = lib.mapAttrs (_: _: "1e1e2e") scheme // {
      text = "cdd6f4";
      subtext = "a6adc8";
      button = "89b4fa";
      button-active = "b4befe";
      play-button = "89b4fa";
      playback-bar = "89b4fa";
      selected-row = "bac2de";
      highlight = "313244";
      highlight-elevated = "45475a";
      tab-active = "313244";
      nav-active = "313244";
      nav-active-text = "cdd6f4";
      button-secondary = "bac2de";
      button-disabled = "45475a";
      misc = "585b70";
      notification = "313244";
      notification-error = "f38ba8";
    };
    enabledExtensions = [
      spicePkgs.extensions.fullAppDisplay # full-screen now-playing view
      spicePkgs.extensions.shuffle # true random shuffle
      liveExtension
    ];
    wayland = true;
  };

  home.packages = [ spiced ];

  # Same CSS variables Spicetify writes, from the palette.
  xdg.dataFile."wallbash/always/forge-spotify.dcol".text = ''
    ${colors}
    :root {
    ${cssVariables}}
  '';

  # First start before any wallpaper change: use the build-time colours.
  home.activation.spotifyColors = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -s "${colors}" ]; then
      run mkdir -p "$(dirname "${colors}")"
      run install -m644 ${spiced}/share/spotify/wallbash-seed.css "${colors}"
    fi
  '';
}
