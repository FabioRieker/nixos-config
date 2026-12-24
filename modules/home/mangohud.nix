# MangoHud, the in-game overlay: small, top left, in the wallpaper colours
# (a wallbash template rewrites the file on every wallpaper change).
#
# It is loaded per game: in Steam, a game's Properties > Launch options
#   mangohud %command%            (or  gamemoderun mangohud %command%)
# Lutris and Heroic have a "MangoHud" switch in each game's settings.
# SUPER+SHIFT+F1 shows or hides it while playing (forge-gamemode hud).
{ config, ... }:
let
  # wallbash only writes into folders that exist; the cache one always does
  conf = "${config.xdg.cacheHome}/hyde/wallbash/mangohud.conf";
in
{
  xdg.configFile."MangoHud/MangoHud.conf".source = config.lib.file.mkOutOfStoreSymlink conf;
  xdg.dataFile."wallbash/always/forge-mangohud.dcol".text = ''
    ${conf}
    # written by wallbash from the current wallpaper (forge-mangohud.dcol)
    control=mangohud
    legacy_layout=0
    position=top-left
    offset_x=14
    offset_y=14
    font_size=18
    round_corners=10
    background_alpha=0.55
    background_color=<wallbash_pry1>
    text_color=<wallbash_txt1>
    horizontal_separator_color=<wallbash_1xa5>
    fps
    fps_color_change
    fps_value=30,60
    fps_color=<wallbash_3xa6>,<wallbash_2xa7>,<wallbash_1xa8>
    frametime
    frame_timing=1
    frametime_color=<wallbash_1xa7>
    cpu_stats
    cpu_temp
    cpu_color=<wallbash_1xa7>
    gpu_stats
    gpu_temp
    gpu_color=<wallbash_2xa7>
    vram
    vram_color=<wallbash_2xa6>
    toggle_hud=Shift_R+F12
  '';
}
