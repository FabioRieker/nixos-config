# Nightly backup of the home folder to a server, with restic over SFTP.
#
# forge-home-backup.timer (03:30, caught up after the PC was off) runs
# forge-home-backup:
#   1. waits while a game, game mode or a film is on (up to six hours);
#   2. backs up /home/<user> (plus the machine's local secrets in
#      /var/lib/forge) at idle priority, encrypted, skipping caches, game
#      installs and build output that can be downloaded or rebuilt;
#   3. keeps only the newest snapshot and prunes the rest, so the backup
#      never grows past one copy;
#   4. tells the desktop user only when something fails.
# The result is kept in /var/lib/forge-home-backup/status.json.
#
# Nothing about the server lives in this repo. The private part is in
# /var/lib/forge/home-backup (root only):
#   id_ed25519   key for the SFTP user (created on this machine)
#   known_hosts  the server's host key
#   ssh_config   "Host home-backup" with HostName, User, IdentityFile,
#                UserKnownHostsFile and IdentitiesOnly yes
#   password     the restic repository password (keep a copy elsewhere)
# Without those files the backup is simply skipped.
#
# Restore after a reinstall (with the private folder put back first):
#   restic -r sftp:home-backup:/restic --password-file /var/lib/forge/home-backup/password \
#     restore latest --target /
{
  pkgs,
  user,
  ...
}:
let
  dir = "/var/lib/forge/home-backup";
  home = "/home/${user}";
  excludes = pkgs.writeText "home-backup-excludes" ''
    ${home}/.cache
    ${home}/.local/share/Steam
    ${home}/.steam
    ${home}/.local/share/Trash
    ${home}/.local/share/containers
    ${home}/.local/share/docker
    ${home}/.cargo/registry
    ${home}/.cargo/git
    ${home}/.rustup
    ${home}/.gradle/caches
    ${home}/.gradle/wrapper
    ${home}/.m2/repository
    ${home}/.jdks
    ${home}/.android/avd
    ${home}/Android/Sdk
    ${home}/.npm
    ${home}/.local/share/pnpm
    ${home}/go/pkg
    ${home}/.nv
    ${home}/.local/share/baloo
    ${home}/.snapshots
    ${home}/**/node_modules
    ${home}/**/target/debug
    ${home}/**/target/release
    ${home}/**/.venv
    ${home}/**/__pycache__
    ${home}/**/build/intermediates
    ${home}/.config/**/Cache
    ${home}/.config/**/Code Cache
    ${home}/.config/**/GPUCache
    ${home}/.zen/**/cache2
  '';
  backup = pkgs.writeShellApplication {
    name = "forge-home-backup";
    runtimeInputs = with pkgs; [
      restic
      openssh
      coreutils
      procps
      jq
      libnotify
      util-linux
    ];
    text = ''
      state=/var/lib/forge-home-backup
      mkdir -p "$state"
      uid=$(id -u ${user})
      log="$state/last.log"
      : >"$log"
      export RESTIC_REPOSITORY="sftp:home-backup:/restic"
      export RESTIC_PASSWORD_FILE="${dir}/password"
      export RESTIC_CACHE_DIR="$state/cache"

      status() {
        jq -n --arg s "$1" --arg m "$2" --arg t "$(date +%s)" \
          '{state: $s, message: $m, time: ($t | tonumber)}' >"$state/status.json.tmp"
        chmod 644 "$state/status.json.tmp"
        mv -f "$state/status.json.tmp" "$state/status.json"
      }
      tell() {
        runuser -u ${user} -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
          notify-send -a "Copia de seguridad" -i drive-harddisk "$@" 2>/dev/null || true
      }
      busy() {
        [ -e "/run/user/$uid/forge/gamemode" ] ||
          pgrep -f '/bin/(mpv|vlc|gamescope)( |$)' >/dev/null ||
          pgrep -f '[s]teamapps/common' >/dev/null
      }
      fail() {
        status failed "$1"
        tell -u critical "La copia de seguridad ha fallado" "$1"
        exit 1
      }

      for f in ssh_config id_ed25519 known_hosts password; do
        [ -s "${dir}/$f" ] || { status skipped "falta ${dir}/$f"; exit 0; }
      done

      waited=0
      while busy; do
        [ "$waited" -ge 21600 ] && { status skipped "juego o película durante seis horas"; exit 0; }
        sleep 300
        waited=$((waited + 300))
      done

      status running "haciendo la copia"
      if ! restic cat config >/dev/null 2>>"$log"; then
        restic init >>"$log" 2>&1 || fail "no se pudo preparar el destino (ver $log)"
      fi
      restic unlock >>"$log" 2>&1 || true

      rc=0
      restic backup --one-file-system --exclude-caches \
        --exclude-file=${excludes} --tag nightly \
        ${home} /var/lib/forge >>"$log" 2>&1 || rc=$?
      # 3 = some files could not be read (open sockets, locked files): the
      # snapshot is still written and usable.
      [ "$rc" -eq 0 ] || [ "$rc" -eq 3 ] || fail "la copia no terminó (código $rc, ver $log)"

      restic forget --keep-last 1 --prune >>"$log" 2>&1 ||
        fail "no se pudieron borrar las copias antiguas (ver $log)"

      size=$(restic stats --mode raw-data --json 2>>"$log" | jq -r '.total_size // 0' | numfmt --to=iec)
      status ok "copia terminada, ocupa $size"
    '';
  };
in
{
  environment.systemPackages = [ pkgs.restic ];

  # A missing include file is ignored by ssh, so this is harmless without it.
  programs.ssh.extraConfig = ''
    Include ${dir}/ssh_config
  '';

  systemd.tmpfiles.rules = [ "d ${dir} 0700 root root -" ];

  systemd.services.forge-home-backup = {
    description = "Nightly backup of the home folder";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${backup}/bin/forge-home-backup";
      Nice = 19;
      IOSchedulingClass = "idle";
      CPUSchedulingPolicy = "idle";
      CPUQuota = "200%";
      MemoryHigh = "1G";
      TimeoutStartSec = "8h";
    };
  };

  systemd.timers.forge-home-backup = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 03:30:00";
      Persistent = true;
      RandomizedDelaySec = "10min";
    };
  };
}
