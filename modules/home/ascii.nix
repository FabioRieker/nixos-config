# Text-mode pieces drawn like the screensaver (pkgs/forge-ascii):
#
#   forge-sysmon     the system monitor: btop with the wallpaper's colours
#                    and the GPU, under a small header (SUPER+SHIFT+Escape,
#                    the control centre)
#   forge-atajos     every keyboard shortcut on one screen (SUPER+SHIFT+H)
#   forge-shotfx     the screenshot flash and the block-drawn thumbnail in
#                    its notification (called by forge-shot)
#   forge-powermenu  the session menu in text mode: a prototype, opt-in
#                    with `forge-powermenu adopt`
#
# and the logo on Neovim's dashboard.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  ascii = pkgs.callPackage ../../pkgs/forge-ascii { };

  # btop that finds the NVIDIA driver's NVML at run time (the GPU box);
  # only the monitor uses it, plain `btop` stays as it is
  btopGpu = pkgs.btop.override { cudaSupport = true; };

  # hyprctl comes from the session's PATH (the running Hyprland's own)
  tool =
    name: deps:
    pkgs.writeShellScriptBin name ''
      PATH="${lib.makeBinPath deps}:$PATH"
      ${builtins.replaceStrings [ "@btop@" ] [ "${btopGpu}/bin/btop" ] (
        builtins.readFile (./desktop + "/${name}.sh")
      )}
    '';
  base = with pkgs; [
    ascii
    kitty
    jq
    coreutils
    procps
  ];
in
{
  home.packages = [
    ascii
    (tool "forge-powermenu" base)
    (tool "forge-atajos" base)
    (tool "forge-shotfx" (
      base
      ++ (with pkgs; [
        gnused
        libnotify
        xdg-utils
        util-linux
      ])
    ))
    (tool "forge-sysmon" base)
  ];

  xdg.configFile."hypr/forge/ascii.lua".source = ./hyde/forge-ascii.lua;

  # --- the monitor's btop ---------------------------------------------------
  # Its own settings file, so a plain `btop` keeps its own. Four roomy
  # boxes (CPU, GPU, memory with / and /games, processes), block graphs,
  # one large CPU graph, no network box.
  xdg.configFile."btop/forge-sysmon.conf".text = ''
    color_theme = "elseto"
    theme_background = false
    truecolor = true
    rounded_corners = true
    graph_symbol = "block"
    shown_boxes = "cpu mem proc gpu0"
    update_ms = 1000
    proc_sorting = "cpu lazy"
    proc_gradient = false
    proc_colors = true
    proc_mem_bytes = true
    proc_cpu_graphs = false
    cpu_single_graph = true
    show_uptime = false
    clock_format = ""
    show_gpu_info = "Off"
    shown_gpus = "nvidia"
    gpu_mirror_graph = false
    disks_filter = "/ /games"
    use_fstab = false
    only_physical = true
    show_io_stat = false
    mem_graphs = true
    show_swap = false
    swap_disk = false
    show_battery = false
    save_config_on_exit = false
    log_level = "WARNING"
  '';

  # The colours, rendered by HyDE on every wallpaper change; running
  # monitors reload them at once (btop rereads its settings on SIGUSR2).
  xdg.dataFile."wallbash/always/forge-btop.dcol".text = ''
    ${config.xdg.configHome}/btop/themes/elseto.theme|${pkgs.writeShellScript "forge-btop-reload" "${pkgs.procps}/bin/pkill -USR2 -x btop || true"}
    # btop colours from the wallpaper (written on each wallpaper change)
    theme[main_bg]=""
    theme[main_fg]="#<wallbash_txt1>"
    theme[gpu_box]="#<wallbash_3xa7>"
    theme[title]="#<wallbash_txt1>"
    theme[hi_fg]="#<wallbash_1xa9>"
    theme[selected_bg]="#<wallbash_1xa4>"
    theme[selected_fg]="#<wallbash_txt1>"
    theme[inactive_fg]="#<wallbash_1xa8>"
    theme[graph_text]="#<wallbash_txt1>"
    theme[meter_bg]="#<wallbash_1xa3>"
    theme[proc_misc]="#<wallbash_2xa8>"
    theme[cpu_box]="#<wallbash_1xa7>"
    theme[mem_box]="#<wallbash_2xa7>"
    theme[net_box]="#<wallbash_3xa7>"
    theme[proc_box]="#<wallbash_4xa7>"
    theme[div_line]="#<wallbash_1xa6>"
    theme[temp_start]="#<wallbash_3xa6>"
    theme[temp_mid]="#<wallbash_2xa7>"
    theme[temp_end]="#<wallbash_1xa9>"
    theme[cpu_start]="#<wallbash_1xa7>"
    theme[cpu_mid]="#<wallbash_1xa7>"
    theme[cpu_end]="#<wallbash_1xa9>"
    theme[free_start]="#<wallbash_3xa4>"
    theme[free_mid]="#<wallbash_3xa6>"
    theme[free_end]="#<wallbash_3xa8>"
    theme[cached_start]="#<wallbash_4xa4>"
    theme[cached_mid]="#<wallbash_4xa6>"
    theme[cached_end]="#<wallbash_4xa8>"
    theme[available_start]="#<wallbash_2xa4>"
    theme[available_mid]="#<wallbash_2xa6>"
    theme[available_end]="#<wallbash_2xa8>"
    theme[used_start]="#<wallbash_1xa7>"
    theme[used_mid]="#<wallbash_1xa7>"
    theme[used_end]="#<wallbash_1xa9>"
    theme[download_start]="#<wallbash_3xa5>"
    theme[download_mid]="#<wallbash_3xa7>"
    theme[download_end]="#<wallbash_3xa9>"
    theme[upload_start]="#<wallbash_2xa5>"
    theme[upload_mid]="#<wallbash_2xa7>"
    theme[upload_end]="#<wallbash_2xa9>"
    theme[process_start]="#<wallbash_1xa8>"
    theme[process_mid]="#<wallbash_1xa7>"
    theme[process_end]="#<wallbash_1xa9>"
  '';

  # --- Neovim ---------------------------------------------------------------
  # One plugin spec in the hand-managed LazyVim config, like wallbash.lua.
  xdg.configFile."nvim/lua/plugins/elseto-dashboard.lua".source = ./nvim/elseto-dashboard.lua;
}
