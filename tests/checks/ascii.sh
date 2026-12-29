# shellcheck shell=bash
# --- text-mode pieces (modules/home/ascii.nix): all without a window, and
# the session menu only ever simulated (nothing is executed) ---
ax_dir=$(mktemp -d)
chmod 777 "$ax_dir"
check "ascii-bins" asuser sh -c 'for b in forge-ascii forge-powermenu forge-powermenu-run forge-sysmon forge-atajos forge-shotfx; do command -v $b >/dev/null || exit 1; done'
# the menu: Apagar needs a second press; Esc and a lone press do nothing
ax_pm() { # KEYS EXPECTED
  local out
  out=$(asuser forge-powermenu-run simulate --keys "$1" --no-palette 2>/dev/null) || return 1
  grep -qF -- "$2" <<<"$out"
}
check "powermenu-confirm-poweroff" ax_pm "a a" "simulacro: Apagar -> systemctl poweroff"
check "powermenu-one-press-is-nothing" ax_pm "a" "cerrado sin hacer nada"
check "powermenu-esc" ax_pm "esc" "cerrado sin hacer nada"
check "powermenu-lock" ax_pm "right left enter" "loginctl lock-session"
check "powermenu-mouse-reboot" ax_pm "click:1 click:1" "systemctl reboot"
ax_labels() { asuser forge-powermenu-run simulate --keys b --print --no-palette 2>/dev/null | grep -q "Cerrar sesión"; }
check "powermenu-labels" ax_labels
check "powermenu-record" asuser forge-powermenu-run record "$ax_dir/pm.png" --keys "left enter" --at 1.2 --no-palette
check "powermenu-adopt-unadopt" asuser sh -c "XDG_CONFIG_HOME=$ax_dir/cfg forge-powermenu adopt --no-reload >/dev/null && grep -q 'exec, forge-powermenu' $ax_dir/cfg/hypr/forge/powermenu-adopt.conf && XDG_CONFIG_HOME=$ax_dir/cfg forge-powermenu unadopt --no-reload >/dev/null && ! test -e $ax_dir/cfg/hypr/forge/powermenu-adopt.conf"
# the logo for Neovim, the shortcuts from the live binds, the thumbnail
check "ascii-logo-json" asuser sh -c 'forge-ascii logo --json --no-palette | jq -e ".lines | length > 2"'
ax_binds() {
  his=$(ls -t "/run/user/$(id -u "$U")/hypr" 2>/dev/null | head -1)
  asuser env HYPRLAND_INSTANCE_SIGNATURE="$his" sh -c "hyprctl binds -j | jq -r '.[] | [.modmask, .key, .description, .submap] | @tsv' > $ax_dir/binds.tsv" &&
    asuser forge-ascii atajos "$ax_dir/binds.tsv" --print --no-palette 2>/dev/null | grep -q Ventanas
}
check "atajos-from-live-binds" ax_binds
# the window tabs split moving and focus out; the panel renders with motion
check "atajos-mover-tab" asuser sh -c "forge-ascii atajos $ax_dir/binds.tsv --print --no-palette --tab 2 >$ax_dir/mover.txt && grep -q izquierda $ax_dir/mover.txt"
check "atajos-panel-record" asuser sh -c "forge-ascii record-atajos $ax_dir/atajos.png $ax_dir/binds.tsv --demo-at 2 --no-palette >/dev/null && test -s $ax_dir/atajos.png"
check "shot-thumbnail" asuser sh -c "magick -size 320x180 gradient:red-blue $ax_dir/in.png && forge-ascii thumb $ax_dir/in.png $ax_dir/t.png && test -s $ax_dir/t.png"
# the monitor's btop finds NVML (the GPU box), its settings and colours
check "sysmon-btop-gpu" asuser sh -c 'b=$(grep -o "/nix/store/[^ ]*/bin/btop" "$(command -v forge-sysmon)" | head -1); grep -aq /run/opengl-driver "$b"'
check "sysmon-settings" asuser sh -c 'test -e ~/.config/btop/forge-sysmon.conf && test -e ~/.local/share/wallbash/always/forge-btop.dcol'
check "nvim-dashboard-starts" asuser sh -c 'test -e ~/.config/nvim/lua/plugins/elseto-dashboard.lua && ! nvim --headless "+lua print(#Snacks.config.dashboard.sections)" +qa 2>&1 | grep -qi error'
rm -rf "$ax_dir"
