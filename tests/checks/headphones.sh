# shellcheck shell=bash
# --- headphones: EQ profiles, crossfeed and virtual surround on the motherboard's analog output ---
H=/home/$U
hp_sink() { asuser pw-dump | asuser jq -e --arg n "$1" 'any(.[]; .info.props."node.name"? == $n and .info.props."media.class"? == "Audio/Sink")'; }
hp_card_prop() { asuser pw-dump | asuser jq -e --arg n "$hpcard" --arg k "$1" --arg v "$2" 'any(.[]; .info.props."node.name"? == $n and (.info.props[$k] | tostring) == $v)'; }
hp_link() { asuser pw-link -l | grep -A3 "^$1:" | grep -q "$2:"; }
hp_no_ee_autostart() { ! ls "$H"/.config/systemd/user/*.wants/easyeffects* "$H"/.config/autostart/*easyeffects* >/dev/null 2>&1; }

check "forge-audio-bin" test -x "/etc/profiles/per-user/$U/bin/forge-audio"
check "easyeffects-bin" test -x "/etc/profiles/per-user/$U/bin/easyeffects"
check "easyeffects-not-autostarted" hp_no_ee_autostart
check "hp-eq-preset" grep -q '^Preamp: -4.5 dB' "$H/.local/share/forge/headphones/DT900-PRO-X-ParametricEQ.txt"
# The EQ profiles baked into forge-audio: "id|label|file|offset dB" lines.
hpbin=$(readlink -f "/etc/profiles/per-user/$U/bin/forge-audio")
hpprofiles=$(sed -n '/^FORGE_HP_PROFILES="/,/"$/p' "$hpbin" | sed 's/^FORGE_HP_PROFILES="//; s/"$//')
# Every line of a profile is an AutoEq parametric EQ line.
hp_parses() { [ -s "$1" ] && ! grep -Evq '^(Preamp: -?[0-9.]+ dB|Filter [0-9]+: ON (PK|LSC|HSC) Fc [0-9.]+ Hz Gain -?[0-9.]+ dB Q [0-9.]+)$' "$1"; }
# Response of a profile at 48 kHz (RBJ biquads, as param_eq), preamp and
# offset included: "peak mean" in dB, mean over 200 Hz - 2 kHz (log spaced).
hp_level() {
  LC_ALL=C awk -v off="$2" '
    function bq(t, f, g, q,   A, w, c, al, s) {
      A = 10 ^ (g / 40); w = 2 * 3.141592653589793 * f / 48000; c = cos(w); al = sin(w) / (2 * q)
      if (t == "PK") { b0 = 1 + al * A; b1 = -2 * c; b2 = 1 - al * A; a0 = 1 + al / A; a1 = -2 * c; a2 = 1 - al / A }
      else { s = 2 * sqrt(A) * al
        if (t == "LSC") { b0 = A * ((A + 1) - (A - 1) * c + s); b1 = 2 * A * ((A - 1) - (A + 1) * c); b2 = A * ((A + 1) - (A - 1) * c - s)
                          a0 = (A + 1) + (A - 1) * c + s; a1 = -2 * ((A - 1) + (A + 1) * c); a2 = (A + 1) + (A - 1) * c - s }
        else            { b0 = A * ((A + 1) + (A - 1) * c + s); b1 = -2 * A * ((A - 1) + (A + 1) * c); b2 = A * ((A + 1) + (A - 1) * c - s)
                          a0 = (A + 1) - (A - 1) * c + s; a1 = 2 * ((A - 1) - (A + 1) * c); a2 = (A + 1) - (A - 1) * c - s } }
      n++; B0[n] = b0; B1[n] = b1; B2[n] = b2; A0[n] = a0; A1[n] = a1; A2[n] = a2
    }
    /^Preamp:/ { pre = $2 }
    /^Filter/ { bq($4, $6, $9, $12) }
    END {
      peak = -999; sum = 0; cnt = 0
      for (k = 0; k < 2000; k++) {
        f = 20 * 1000 ^ (k / 1999); w = 2 * 3.141592653589793 * f / 48000; db = pre + off
        for (i = 1; i <= n; i++) {
          nr = B0[i] + B1[i] * cos(w) + B2[i] * cos(2 * w); ni = -B1[i] * sin(w) - B2[i] * sin(2 * w)
          dr = A0[i] + A1[i] * cos(w) + A2[i] * cos(2 * w); di = -A1[i] * sin(w) - A2[i] * sin(2 * w)
          db += 10 * log((nr * nr + ni * ni) / (dr * dr + di * di)) / log(10)
        }
        if (db > peak) peak = db
        if (f >= 200 && f <= 2000) { sum += db; cnt++ }
      }
      printf "%.2f %.2f\n", peak, sum / cnt
    }' "$1"
}
# All profiles at the same midrange level (within 0.5 dB) and none above 0 dB.
hp_matched() {
  local lv
  lv=$(printf '%s\n' "$hpprofiles" | while IFS='|' read -r _ _ f o; do hp_level "$f" "$o"; done)
  [ "$(printf '%s\n' "$lv" | wc -l)" -ge 2 ] &&
    printf '%s\n' "$lv" | LC_ALL=C awk 'NR == 1 { lo = hi = $2 } { if ($2 < lo) lo = $2; if ($2 > hi) hi = $2; if ($1 > 0.1) bad = 1 }
      END { exit (bad || hi - lo > 0.5) }'
}
check "hp-profiles" test "$(printf '%s\n' "$hpprofiles" | grep -c '|')" -ge 4
while IFS='|' read -r hpid _ hpf _; do
  [ -n "$hpid" ] && check "hp-profile-$hpid-parses" hp_parses "$hpf"
done <<<"$hpprofiles"
check "hp-profiles-level-matched" hp_matched
check "hp-profile-cli" asuser forge-audio profiles
hpconf=$(grep -o '/nix/store/[^ ]*forge-headphones.conf' "$(readlink -f "/etc/profiles/per-user/$U/bin/forge-audio")" | head -1)
check "hp-conf" test -s "$hpconf"
check "hp-conf-hrir" test -s "$(grep -o '/nix/store/[^"]*hrir.sofa' "$hpconf" | head -1)"
check "hp-unit-enabled" test -e "$H/.config/systemd/user/pipewire.service.wants/forge-headphones.service"
check "pw-rates" grep -Rqs 96000 /etc/pipewire/pipewire.conf.d/
hpcard=$(asuser forge-audio card 2>/dev/null)
if [ -n "$hpcard" ]; then
  # The config parses: the process stays up and both outputs are linked.
  check "hp-unit-active" asuser systemctl --user is-active forge-headphones.service
  check "hp-sink-eq" hp_sink forge_hp_eq
  check "hp-sink-crossfeed" hp_sink forge_hp_crossfeed
  check "hp-sink-surround" hp_sink forge_hp_surround
  check "hp-card-no-suspend" hp_card_prop session.suspend-timeout-seconds 0
  check "hp-card-s32" hp_card_prop audio.format S32LE
  check "hp-eq-linked-to-card" hp_link forge_hp_eq_out "$hpcard"
  check "hp-crossfeed-into-eq" hp_link forge_hp_crossfeed_out forge_hp_eq
  check "hp-surround-into-eq" hp_link forge_hp_surround_out forge_hp_eq
else
  echo "skip hp-sinks (onboard card not present)"
fi
