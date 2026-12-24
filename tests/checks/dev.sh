# shellcheck shell=bash
# --- development: languages, Docker, office and notes apps ---
H=/home/$U
R=/run/user/$(id -u "$U")

for bin in java javac mvn gradle kotlin scenebuilder python3 uv ruff pyright rustup cargo-watch bacon mold \
  gcc clang clangd cmake gdb lldb go node pnpm dbeaver sqlite3 mariadb psql http yq gh pre-commit just \
  lazydocker docker postman soffice obsidian qbittorrent; do
  check "bin-$bin" asuser bash -lc "command -v $bin"
done

# Java: JAVA_HOME is JDK 21 (shell session variables), both JDKs with JavaFX for the IDEs
check "java-home-21" asuser zsh -ic '[[ $JAVA_HOME == *jdk-21* ]] && "$JAVA_HOME/bin/java" -version'
check "java-javafx" asuser bash -c 'java --list-modules | grep -q ^javafx.controls'
check "jdks-dir" bash -c "test -x $H/.jdks/zulu-fx-21/bin/java && test -x $H/.jdks/zulu-fx-25/bin/java"

# Rust toolchain from rustup (stable), linking through clang + mold
check "rustc" asuser bash -c 'rustc --version && cargo clippy --version && rust-analyzer --version'
check "cargo-linker" grep -q 'fuse-ld=mold' "$H/.cargo/config.toml"
check "uv" asuser uv --version

# Big caches live on the games disk
for d in Android .android .gradle; do
  check "cache-on-games-$d" bash -c "readlink '$H/$d' | grep -q '^/games/dev/'"
done

# Docker: rootless, idle until the socket is used, data on the games disk
check "docker-socket" asuser env XDG_RUNTIME_DIR="$R" systemctl --user is-active docker-proxy.socket
check "docker-not-at-login" bash -c "! test -e /etc/systemd/user/default.target.wants/docker.service"
check "docker-hello" asuser env DOCKER_HOST="unix://$R/docker.sock" timeout 120 docker run --rm hello-world
check "docker-rootless" asuser env DOCKER_HOST="unix://$R/docker.sock" bash -c 'docker info 2>/dev/null | grep -q rootless'
check "docker-data-root" asuser env DOCKER_HOST="unix://$R/docker.sock" bash -c 'docker info -f "{{.DockerRootDir}}" | grep -qx /games/dev/docker'
check "docker-compose" asuser docker compose version

# Apps: launcher entries, Spanish dictionaries, notes vault themed from the wallpaper
apps=/etc/profiles/per-user/$U/share/applications
for f in dbeaver postman scenebuilder md.obsidian.Obsidian org.qbittorrent.qBittorrent startcenter writer; do
  check "desktop-$f" test -e "$apps/$f.desktop"
done
check "hunspell-es" test -e "/etc/profiles/per-user/$U/share/hunspell/es_ES.dic"
check "libreoffice-spanish" grep -q 'es-ES' "$H/.config/libreoffice/4/user/registrymodifications.xcu"
check "obsidian-vault" test -e "$H/.config/obsidian/obsidian.json"
check "obsidian-snippet" grep -q -- '--background-primary: #[0-9A-Fa-f]\{6\}' "$H/Notes/.obsidian/snippets/forge-wallbash.css"
check "wallbash-forge-obsidian" test -e "$H/.local/share/wallbash/always/forge-obsidian.dcol"

# Project templates in the flake
check "flake-templates" bash -c "cd /etc/nixos && nix eval --raw path:.#templates.rust.description"
