# "Restore earlier version…" in Dolphin's context menu.
#
# Lists the hourly/daily snapper snapshots of /home that hold a different
# version of the file (or folder) and copies the chosen one next to the
# original as "name (snapshot date).ext". Nothing is ever overwritten.
# The home snapshots are readable by the user (ALLOW_USERS + SYNC_ACL in
# modules/core/snapshots.nix), so no root access is needed.
{ lib, pkgs, ... }:

let
  restore = pkgs.writeShellApplication {
    name = "forge-restore";
    runtimeInputs = with pkgs; [
      coreutils
      diffutils
      jq
      libnotify
      rofi
      snapper
    ];
    text = ''
      notify() { notify-send -a "Earlier versions" -i document-revert "$@"; }

      target=$(realpath -s -- "''${1:?usage: forge-restore FILE}")
      case "$target" in
        /home/*) ;;
        *) notify "Only files in /home have earlier versions"; exit 0 ;;
      esac
      rel=''${target#/home/}
      dir=$(dirname "$target")
      name=$(basename "$target")

      # Newest first; keep one entry per distinct content.
      declare -A seen=()
      entries=()
      while IFS=$'\t' read -r num date; do
        snap="/home/.snapshots/$num/snapshot/$rel"
        [ -e "$snap" ] || continue
        if [ -f "$snap" ]; then
          sum=$(cksum < "$snap")
          [ -f "$target" ] && cmp -s "$snap" "$target" && continue
          [ -n "''${seen[$sum]:-}" ] && continue
          seen[$sum]=1
          size=$(numfmt --to=iec --suffix=B "$(stat -c %s "$snap")")
        else
          size=folder
        fi
        entries+=("$num"$'\t'"$date"$'\t'"$size")
      done < <(snapper -c home --jsonout list --disable-used-space \
        | jq -r '.home[] | select(.number > 0) | "\(.number)\t\(.date)"' | sort -rn)

      if [ ''${#entries[@]} -eq 0 ]; then
        notify "No earlier version of $name" "The snapshots hold no copy that differs from the current one."
        exit 0
      fi

      choice=$(printf '%s\n' "''${entries[@]}" \
        | awk -F'\t' '{ printf "%s   ·   %s   ·   #%s\n", $2, $3, $1 }' \
        | rofi -dmenu -i -p "Restore $name" -theme forge-launcher) || exit 0
      num=''${choice##*#}
      date=$(printf '%s\n' "''${entries[@]}" | awk -F'\t' -v n="$num" '$1 == n { print $2 }')
      [ -n "$date" ] || exit 1

      # "report.pdf" -> "report (2026-12-23 14.00).pdf"; folders keep no suffix.
      stamp=$(date -d "$date" '+%Y-%m-%d %H.%M')
      base=$name ext=""
      if [ -f "$target" ] && [[ $name == ?*.* ]]; then
        base=''${name%.*} ext=.''${name##*.}
      fi
      dest="$dir/$base ($stamp)$ext"
      i=2
      while [ -e "$dest" ]; do
        dest="$dir/$base ($stamp, $i)$ext"
        i=$((i + 1))
      done

      cp -a --no-preserve=ownership -- "/home/.snapshots/$num/snapshot/$rel" "$dest"
      notify "Restored $name" "Saved as $(basename "$dest")"
    '';
  };
in
{
  home.packages = [ restore ];

  # KIO only loads user service menus that are executable.
  xdg.dataFile."kio/servicemenus/forge-restore.desktop" = {
    executable = true;
    text = ''
      [Desktop Entry]
      Type=Service
      MimeType=all/all;
      Actions=restore

      [Desktop Action restore]
      Name=Restore earlier version…
      Icon=document-revert
      Exec=${lib.getExe restore} %f
    '';
  };
}
