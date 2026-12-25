# shellcheck shell=bash
# --- headphones: EQ and virtual surround on the motherboard's analog output ---
H=/home/$U
hp_sink() { asuser pactl list short sinks | cut -f2 | grep -qx "$1"; }
hp_link() { asuser pw-link -l | grep -A3 "^$1:" | grep -q "$2:"; }
hp_no_ee_autostart() { ! ls "$H"/.config/systemd/user/*.wants/easyeffects* "$H"/.config/autostart/*easyeffects* >/dev/null 2>&1; }

check "forge-audio-bin" test -x "/etc/profiles/per-user/$U/bin/forge-audio"
check "easyeffects-bin" test -x "/etc/profiles/per-user/$U/bin/easyeffects"
check "easyeffects-not-autostarted" hp_no_ee_autostart
check "hp-eq-preset" grep -q '^Preamp: -4.5 dB' "$H/.local/share/forge/headphones/DT900-PRO-X-ParametricEQ.txt"
hpconf=$(grep -o '/nix/store/[^ ]*forge-headphones.conf' "$(readlink -f "/etc/profiles/per-user/$U/bin/forge-audio")" | head -1)
check "hp-conf" test -s "$hpconf"
check "hp-conf-hrir" test -s "$(grep -o '/nix/store/[^"]*hrir.sofa' "$hpconf" | head -1)"
check "hp-unit-enabled" test -e "$H/.config/systemd/user/pipewire.service.wants/forge-headphones.service"
check "pw-rates" grep -rqs 96000 /etc/pipewire/pipewire.conf.d/
check "wp-onboard-rules" grep -rqs suspend-timeout /etc/wireplumber/wireplumber.conf.d/
hpcard=$(asuser forge-audio card 2>/dev/null)
if [ -n "$hpcard" ]; then
  # The config parses: the process stays up and both outputs are linked.
  check "hp-unit-active" asuser systemctl --user is-active forge-headphones.service
  check "hp-sink-eq" hp_sink forge_hp_eq
  check "hp-sink-surround" hp_sink forge_hp_surround
  check "hp-eq-linked-to-card" hp_link forge_hp_eq_out "$hpcard"
  check "hp-surround-into-eq" hp_link forge_hp_surround_out forge_hp_eq
else
  echo "skip hp-sinks (onboard card not present)"
fi
