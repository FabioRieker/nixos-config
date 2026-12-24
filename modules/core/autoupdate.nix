# Weekly automatic update, applied at the next boot.
#
# forge-autoupdate.timer (weekly, caught up after the PC was off) runs
# forge-autoupdate:
#   1. waits while a game, game mode or a film is on (up to six hours);
#   2. updates the flake inputs in the local checkout (flake.lock only; it is
#      never committed anywhere by this);
#   3. builds the new system at idle priority, two jobs of two cores, and makes
#      it the default for the next boot (`nixos-rebuild boot`; it never
#      switches the running system);
#   4. tells the desktop user: "Actualización lista — se aplica al reiniciar",
#      or, when anything fails, why; then flake.lock is put back as it was.
# The result is kept in /var/lib/forge-autoupdate/status.json for the
# system popover (forge-status health).
#
# Old generations: the store is collected weekly (older than 7 days), the
# boot menu keeps 5, and identical files are deduplicated (nix.nix).
{
  pkgs,
  lib,
  user,
  config,
  ...
}:
let
  flake = "/home/${user}/nixos-config";
  host = config.networking.hostName;
  autoupdate = pkgs.writeShellApplication {
    name = "forge-autoupdate";
    runtimeInputs = with pkgs; [
      coreutils
      procps
      util-linux
      libnotify
      jq
      nix
      nixos-rebuild
      gnugrep
    ];
    text = ''
      state=/var/lib/forge-autoupdate
      mkdir -p "$state"
      uid=$(id -u ${user})
      log="$state/last.log"
      : >"$log"

      status() {
        jq -n --arg s "$1" --arg m "$2" --arg t "$(date +%s)" \
          '{state: $s, message: $m, time: ($t | tonumber)}' >"$state/status.json.tmp"
        chmod 644 "$state/status.json.tmp"
        mv -f "$state/status.json.tmp" "$state/status.json"
      }
      tell() {
        runuser -u ${user} -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
          notify-send -a "Actualizaciones" -i system-software-update "$@" 2>/dev/null || true
      }
      busy() {
        [ -e "/run/user/$uid/forge/gamemode" ] ||
          pgrep -f '/bin/(mpv|vlc|gamescope)( |$)' >/dev/null ||
          pgrep -f '[s]teamapps/common' >/dev/null
      }

      # 1. never during a game or a film
      for _ in $(seq 36); do
        busy || break
        status waiting "Esperando a que termine el juego o la película"
        sleep 600
      done
      if busy; then
        status postponed "Pospuesta: el equipo estuvo ocupado"
        exit 0
      fi

      cd ${flake}
      cp -p flake.lock "$state/flake.lock.before"
      restore() { cp -p "$state/flake.lock.before" ${flake}/flake.lock; }

      # 2. newer inputs, written by the owner of the checkout
      status running "Buscando actualizaciones"
      if ! runuser -u ${user} -- nix flake update --flake "path:${flake}" >>"$log" 2>&1; then
        restore
        reason=$(grep -m1 -i 'error' "$log" || tail -n1 "$log")
        status failed "No se pudieron descargar: ''${reason:0:200}"
        tell -u normal "Actualización fallida" "No se pudieron descargar las novedades. Todo sigue igual."
        exit 1
      fi
      if cmp -s flake.lock "$state/flake.lock.before"; then
        status current "El sistema ya estaba al día"
        exit 0
      fi

      # 3. build, then make it the next boot's default
      status running "Construyendo la actualización"
      if ! nixos-rebuild boot --flake "path:${flake}#${host}" \
        --option max-jobs 2 --option cores 2 >>"$log" 2>&1; then
        restore
        reason=$(grep -m1 -E '^error|error:' "$log" || tail -n1 "$log")
        status failed "La construcción falló: ''${reason:0:200}"
        tell -u normal "Actualización fallida" "La construcción falló (''${reason:0:120}). Todo sigue igual."
        exit 1
      fi

      # 4. ready
      status ready "Lista: se aplica al reiniciar"
      tell "Actualización lista — se aplica al reiniciar" "El sistema actual no ha cambiado."
    '';
  };
in
{
  systemd.services.forge-autoupdate = {
    description = "Weekly system update, applied at the next boot";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe autoupdate;
      Nice = 19;
      IOSchedulingClass = "idle";
      CPUSchedulingPolicy = "idle";
      CPUQuota = "200%";
      TimeoutStartSec = "12h";
    };
  };
  systemd.timers.forge-autoupdate = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Sun 11:00";
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
  };
  systemd.tmpfiles.rules = [ "d /var/lib/forge-autoupdate 0755 root root -" ];
}
