# Headless test of the lock screen: its own sway (no screen, no input
# devices) in its own runtime folder; PAM through a test folder with
# pam_permit or pam_deny. Never touches the running desktop.
# usage: lock-headless.sh BIN FONT|"" PAMLIB SWAY WTYPE [GRIM OUTDIR]
# (with grim, screenshots and logs go to OUTDIR)
set -u
BIN=$1 FONT=$2 PAMLIB=$3 SWAY=$4 WTYPE=$5 GRIM=${6:-} OUT=${7:-}
T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T/pam"
printf 'auth required %s/pam_permit.so\naccount required %s/pam_permit.so\n' "$PAMLIB" "$PAMLIB" >"$T/pam/permit"
printf 'auth required %s/pam_deny.so\naccount required %s/pam_deny.so\n' "$PAMLIB" "$PAMLIB" >"$T/pam/deny"
: >"$T/sway.conf"
E="env -i HOME=$T XDG_RUNTIME_DIR=$T PATH=/run/current-system/sw/bin"
fails=0
# sway is a wrapper: stop the compositor itself (only this test's, by its folder)
stop_sway() { pkill -u "$(id -u)" -f "$T/sway.conf"; sleep 0.3; }
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
start_sway() {
  $E WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_HEADLESS_OUTPUTS=1 WLR_LIBINPUT_NO_DEVICES=1 "$SWAY/bin/sway" -c "$T/sway.conf" >"$T/sway.log" 2>&1 &
  SP=$!
  for _ in $(seq 50); do [ -S "$T/wayland-1" ] && break; sleep 0.1; done
  $E WAYLAND_DISPLAY=wayland-1 SWAYSOCK=$(ls "$T"/sway-ipc.* 2>/dev/null | head -1) "$SWAY/bin/swaymsg" output HEADLESS-1 resolution 1720x720 >/dev/null 2>&1
}
run_lock() { # SERVICE LOG
  $E WAYLAND_DISPLAY=wayland-1 ${FONT:+FORGE_SCREENSAVER_FONT=$FONT} FORGE_LOCK_DEBUG=1 FORGE_LOCK_READY="$T/ready" \
    FORGE_LOCK_PAM_CONFDIR="$T/pam" FORGE_LOCK_PAM_SERVICE="$1" "$BIN" --fps 30 2>"$2" &
  LP=$!
}
# wtype sends its own keymap first, and the first key after a keymap
# change can be lost: lead with a key that types nothing
shot() { [ -n "$GRIM" ] && $E WAYLAND_DISPLAY=wayland-1 "$GRIM/bin/grim" "$@"; }
key() { $E WAYLAND_DISPLAY=wayland-1 "$WTYPE/bin/wtype" -k Left "$@"; }

# 1: lock, draw, prompt, right password (permit)
start_sway
run_lock permit "$T/a.log"
sleep 3
[ -e "$T/ready" ] && grep -q '^locked' "$T/a.log" && ok lock-acquired || bad lock-acquired
grep -q '^surface 1720x720' "$T/a.log" && ok lock-surface || bad lock-surface
sleep 8
grep -q '^frames ' "$T/a.log" && ok frames-drawn || bad frames-drawn
shot "$OUT/lock-saver.png" 2>/dev/null
key xyz
sleep 0.6
grep -q '^prompt' "$T/a.log" && ok input-shows-prompt || bad input-shows-prompt
shot "$OUT/lock-prompt.png" 2>/dev/null
key -k Return
for _ in $(seq 30); do kill -0 $LP 2>/dev/null || break; sleep 0.1; done
if kill -0 $LP 2>/dev/null; then bad permit-unlocks; kill -9 $LP; else wait $LP; rc=$?; grep -q '^unlocked' "$T/a.log" && [ $rc -eq 0 ] && ok permit-unlocks || bad "permit-unlocks rc=$rc"; fi
stop_sway

# 2: wrong password (deny) keeps it locked
rm -f "$T/ready"
start_sway
run_lock deny "$T/b.log"
sleep 2
key abc -s 100 -k Return
sleep 2.5
grep -q '^auth failed' "$T/b.log" && kill -0 $LP 2>/dev/null && ok deny-stays-locked || bad deny-stays-locked
shot "$OUT/lock-failed.png" 2>/dev/null
# typing in the pause is ignored, then another attempt also fails
sleep 2.5
key def -s 100 -k Return
for _ in $(seq 50); do [ "$(grep -c '^auth failed' "$T/b.log")" -ge 2 ] && break; sleep 0.1; done
[ "$(grep -c '^auth failed' "$T/b.log")" -ge 2 ] && kill -0 $LP 2>/dev/null && ok deny-twice || bad deny-twice
# a second lock screen is refused while this one holds the lock
L1=$LP
run_lock deny "$T/c.log"
L2=$LP
LP=$L1
sleep 1.5
if kill -0 $L2 2>/dev/null; then bad second-refused; kill -9 $L2; else wait $L2; rc=$?; [ $rc -eq 2 ] && ok second-refused || bad "second-refused rc=$rc"; fi
kill -9 $LP 2>/dev/null
stop_sway
[ -n "$OUT" ] && cp "$T"/*.log "$OUT/" 2>/dev/null
rm -rf "$T"
echo "$fails failed"
[ $fails -eq 0 ]
