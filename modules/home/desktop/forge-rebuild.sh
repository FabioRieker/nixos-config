#!/usr/bin/env bash
# forge-rebuild: the shell's rebuild, rebuild-boot, rebuild-test and update,
# with a clean view in a terminal.
#
#   forge-rebuild switch|boot|test|build [--update] [nh arguments...]
#
# nh builds exactly as before (same flake, same inputs, its own progress
# view); around it, in a terminal: a small logo, and at the end a summary in
# Spanish (packages updated, added and removed, and how the system's size
# changed, from nvd) or, when it fails, only the lines that say why.
# Without a terminal (scripts, logs) it is plain `nh os ...`.
set -u

mode=${1:-}
case "$mode" in
  switch | boot | test | build) shift ;;
  *)
    echo "usage: forge-rebuild switch|boot|test|build [--update] [nh arguments...]" >&2
    exit 2
    ;;
esac

if [ ! -t 1 ] || [ ! -t 2 ]; then
  exec nh os "$mode" "$@"
fi

# terminal colours: the terminal's own palette (the wallpaper's, via kitty)
c() { printf '\e[%sm' "$1"; }
R=$(c 0) B=$(c 1) DIM=$(c 2) ACC=$(c 33) ACC2=$(c 35) OK=$(c 32) BAD=$(c 31) INFO=$(c 36)

cols=$(tput cols 2>/dev/null || echo 80)
rule() { printf '%s%*s%s\n' "$DIM" "$cols" '' "$R" | tr ' ' '─'; }

header() {
  local what
  case "$mode" in
    switch) what="Reconstruir y aplicar ahora" ;;
    boot) what="Reconstruir para el próximo arranque" ;;
    test) what="Probar hasta el próximo reinicio" ;;
    build) what="Solo construir" ;;
  esac
  case " $* " in *" --update "* | *" -u "*) what="Actualizar todo · $what" ;; esac
  printf '\n'
  printf '  %s%s█▀▀ █   █▀ █▀▀ ▀█▀ █▀█%s\n' "$B" "$ACC" "$R"
  printf '  %s%s██▄ █▄▄ ▄█ ██▄  █  █▄█%s   %s%s%s\n' "$B" "$ACC2" "$R" "$DIM" "$what" "$R"
  printf '\n'
  rule
}

# "1.2 GiB" from bytes
human() { numfmt --to=iec-i --suffix=B --format='%.1f' -- "${1#-}" 2>/dev/null || echo "$1 B"; }

size_of() { nix path-info -S "$1" 2>/dev/null | awk '{ print $2 }'; }

summary() { # OLD NEW
  local old=$1 new=$2 diff up add del so sn delta sign
  rule
  if [ "$old" = "$new" ]; then
    printf '  %s%s✔ Nada que cambiar%s %s(el sistema ya era este)%s\n\n' "$B" "$OK" "$R" "$DIM" "$R"
    return
  fi
  diff=$(nvd --color never diff "$old" "$new" 2>/dev/null)
  up=$(grep -cE '^\[U' <<<"$diff")
  add=$(grep -cE '^\[A' <<<"$diff")
  del=$(grep -cE '^\[R' <<<"$diff")
  so=$(size_of "$old") sn=$(size_of "$new")
  printf '  %s%s✔ Hecho%s\n\n' "$B" "$OK" "$R"
  printf '  %s↑ actualizados%s %s%3d%s    %s+ nuevos%s %s%3d%s    %s− quitados%s %s%3d%s\n' \
    "$ACC" "$R" "$B" "$up" "$R" "$OK" "$R" "$B" "$add" "$R" "$BAD" "$R" "$B" "$del" "$R"
  if [ -n "$so" ] && [ -n "$sn" ]; then
    delta=$((sn - so))
    sign=+
    [ "$delta" -lt 0 ] && sign=−
    printf '  %stamaño%s %s → %s %s(%s%s)%s\n' "$INFO" "$R" "$(human "$so")" "$(human "$sn")" "$DIM" "$sign" "$(human "$delta")" "$R"
  fi
  # the package lines themselves, at most 25, version changes first
  local lines
  lines=$(grep -E '^\[[UAR]' <<<"$diff" | sort -k1,1r)
  if [ -n "$lines" ]; then
    printf '\n'
    head -25 <<<"$lines" | awk -v u="$ACC" -v a="$OK" -v r="$BAD" -v d="$DIM" -v z="$R" '
      {
        tag = substr($1, 2, 1); name = $3; $1 = $2 = $3 = ""; sub(/^ +/, ""); gsub(/<none>/, "")
        col = (tag == "U") ? u : (tag == "A") ? a : r
        sym = (tag == "U") ? "↑" : (tag == "A") ? "+" : "−"
        printf "    %s%s%s %-34s %s%s%s\n", col, sym, z, name, d, $0, z
      }'
    local n
    n=$(wc -l <<<"$lines")
    [ "$n" -gt 25 ] && printf '    %s… y %d más (nvd diff %s %s)%s\n' "$DIM" $((n - 25)) "$old" "$new" "$R"
  fi
  case "$mode" in
    boot) printf '\n  %sSe aplica al reiniciar.%s\n' "$DIM" "$R" ;;
    test) printf '\n  %sActivo hasta el próximo reinicio.%s\n' "$DIM" "$R" ;;
    build) printf '\n  %sConstruido, sin aplicar: %s%s\n' "$DIM" "$new" "$R" ;;
  esac
  printf '\n'
}

# The lines that matter from a failed build: nix's "error:" blocks, without
# colours or the progress view, at most 30 lines.
failure() { # LOG STATUS
  rule
  printf '  %s%s✘ Algo falló%s %s(código %s)%s\n\n' "$B" "$BAD" "$R" "$DIM" "$2" "$R"
  sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/\x1b\][^\a]*\a//g; s/\r//g' "$1" |
    awk '
      # an error can sit at the end of a progress line
      /error:/ { sub(/.*error:/, "error:"); on = 1; print; if (++n >= 30) exit; next }
      # the progress view, and nh restating that the build failed
      /^[┏┃┗╺┕┢│╭├╰]/ || /^(Error: Command exited|Context:|Location:|Script done)/ || /^ +([0-9]+: Failed|at crates|crates\/)/ { next }
      on && NF { print; if (++n >= 30) exit }
    ' | sed "s/^/    /" | grep . || tail -n 15 "$1" | sed "s/^/    /"
  printf '\n  %sEl registro completo: %s%s\n\n' "$DIM" "$1" "$R"
}

header "$@"
old=$(readlink -f /run/current-system)
tmp=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/forge-rebuild.XXXXXX")
log="$tmp/registro.log"
extra=()
[ "$mode" = build ] && extra=(--out-link "$tmp/result")
# script(1) keeps the terminal for nh's progress view and writes a copy of it
script -qefc "$(printf '%q ' nh os "$mode" --diff never "${extra[@]}" "$@")" "$log"
status=$?
if [ "$status" -ne 0 ]; then
  failure "$log" "$status"
  exit "$status"
fi
case "$mode" in
  build) new=$(readlink -f "$tmp/result" 2>/dev/null || echo "$old") ;;
  boot) new=$(readlink -f /nix/var/nix/profiles/system) ;;
  *) new=$(readlink -f /run/current-system) ;;
esac
summary "$old" "$new"
rm -rf "$tmp"
