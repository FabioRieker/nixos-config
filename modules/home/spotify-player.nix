# spotify-player: a terminal Spotify client, next to the full client in
# spotify.nix (both can be installed; one plays at a time).
#
# It uses far less memory than the desktop client. Media keys and the bar's
# mini-player work through MPRIS (the nixpkgs build has the media-control,
# notify and image features). Colours: the theme only names terminal
# colours, and kitty's are rewritten from the wallpaper on every change, so
# the player follows the wallpaper with no hook of its own.
#
# Login: the first start (or `spotify_player authenticate`) opens Spotify's
# page in the browser; the tokens are cached in ~/.cache/spotify-player.
{ ... }:

{
  programs.spotify-player = {
    enable = true;
    settings = {
      theme = "forge";
      # Login: Spotify now accepts a different callback for each of the two
      # clients: the Web API one only takes /ncspot_login, streaming only the
      # default /login. Its token is cached; if it is ever lost, sign in once
      # with login_redirect_uri = "http://127.0.0.1:8989/ncspot_login".
      border_type = "Rounded";
      progress_bar_type = "Line";
      enable_media_control = true;
      enable_notify = true;
      # one short note per track, not a pile of them
      notify_transient = true;
      notify_timeout_in_secs = 4;
      # the cover is a small picture drawn through kitty's graphics protocol
      enable_cover_image_cache = true;
      copy_command = {
        command = "wl-copy";
        args = [ ];
      };
      device = {
        name = "forge";
        bitrate = 320;
        audio_cache = false;
        normalization = true;
      };
      layout.playback_window_position = "Bottom";
    };
    themes = [
      {
        name = "forge";
        # no palette: kitty's colours, written from the wallpaper
        component_style = {
          block_title = {
            fg = "Yellow";
            modifiers = [ "Bold" ];
          };
          border.fg = "BrightBlack";
          playback_status = {
            fg = "Yellow";
            modifiers = [ "Bold" ];
          };
          playback_track = {
            fg = "White";
            modifiers = [ "Bold" ];
          };
          playback_artists.fg = "Yellow";
          playback_album.fg = "BrightBlack";
          playback_genres.fg = "BrightBlack";
          playback_metadata.fg = "BrightBlack";
          playback_progress_bar.fg = "Yellow";
          playback_progress_bar_unfilled.fg = "BrightBlack";
          current_playing = {
            fg = "Yellow";
            modifiers = [ "Bold" ];
          };
          page_desc = {
            fg = "Cyan";
            modifiers = [ "Bold" ];
          };
          playlist_desc.fg = "BrightBlack";
          table_header = {
            fg = "Blue";
            modifiers = [ "Bold" ];
          };
          selection = {
            modifiers = [
              "Bold"
              "Reversed"
            ];
          };
          like.fg = "Red";
          lyrics_played.fg = "BrightBlack";
          lyrics_playing = {
            fg = "Yellow";
            modifiers = [ "Bold" ];
          };
        };
      }
    ];
  };

  # in the app search, opened in its own kitty window
  xdg.desktopEntries.spotify-player = {
    name = "Spotify (terminal)";
    genericName = "Music player";
    comment = "Light Spotify client in the terminal";
    exec = "kitty --class spotify-player -e spotify_player";
    icon = "spotify";
    terminal = false;
    categories = [
      "Audio"
      "Music"
      "Player"
    ];
  };
}
