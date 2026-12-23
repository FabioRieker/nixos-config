# VLC as the default player for video and audio files (mpv stays available).
#
# VLC 3 is a Qt 5 app. The session asks Qt for the qt6ct platform theme,
# which Qt 5 cannot load, so VLC is wrapped to use qt5ct instead: that gives
# it Kvantum's wallbash style and colours, like Dolphin. Decoding goes through VA-API, which on the
# NVIDIA card is nvidia-vaapi-driver (LIBVA_DRIVER_NAME=nvidia, set by the
# system); VLC falls back to software decoding on its own when that fails.
{ lib, pkgs, ... }:

let
  vlc = pkgs.symlinkJoin {
    name = "vlc-qt5ct";
    paths = [ pkgs.vlc ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      # VLC runs through XWayland, which is not scaled here (sharp games):
      # Qt scales its interface to the desktop's 1.25 instead.
      wrapProgram $out/bin/vlc --set QT_QPA_PLATFORMTHEME qt5ct --set QT_SCALE_FACTOR 1.25
      # The launcher entry points at the unwrapped binary by absolute path.
      desktop=$out/share/applications/vlc.desktop
      cp --remove-destination "$(readlink -f "$desktop")" "$desktop"
      substituteInPlace "$desktop" --replace-fail ${pkgs.vlc}/bin/vlc $out/bin/vlc
    '';
  };

  vlcDesktop = "vlc.desktop";

  videoTypes = [
    "video/mp4"
    "video/x-matroska"
    "video/webm"
    "video/x-msvideo"
    "video/quicktime"
    "video/mpeg"
    "video/ogg"
    "video/x-flv"
    "video/x-ms-wmv"
    "video/3gpp"
    "video/mp2t"
    "video/x-m4v"
  ];
  audioTypes = [
    "audio/mpeg"
    "audio/flac"
    "audio/x-flac"
    "audio/ogg"
    "audio/x-vorbis+ogg"
    "audio/opus"
    "audio/wav"
    "audio/x-wav"
    "audio/aac"
    "audio/mp4"
    "audio/x-m4a"
    "audio/x-matroska"
  ];
in
{
  home.packages = [
    vlc
    pkgs.mpv
  ];

  xdg.mimeApps.defaultApplications = lib.genAttrs (videoTypes ++ audioTypes) (_: vlcDesktop);

  # Seeded once (VLC rewrites vlcrc on exit): hardware decoding through
  # VA-API, the Qt interface without the privacy prompt on first start, and
  # no album-art lookups on the network.
  home.activation.vlcSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    rc="$HOME/.config/vlc/vlcrc"
    if [ ! -e "$rc" ]; then
      run mkdir -p "$(dirname "$rc")"
      run sh -c 'cat > "$1"' _ "$rc" <<'EOF'
    [avcodec]
    avcodec-hw=vaapi

    [core]
    metadata-network-access=0
    one-instance-when-started-from-file=1

    [qt]
    qt-privacy-ask=0
    qt-recentplay=1
    qt-system-tray=0
    EOF
    fi
  '';
}
