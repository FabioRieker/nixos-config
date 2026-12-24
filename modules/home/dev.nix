# Programming tools: languages, build tools, databases, containers.
#
# Nothing here runs in the background: the Docker engine starts on first use
# (modules/core/containers.nix), the IDEs and language servers only while
# open. Per-project versions go in a flake dev shell (templates/, used with
# `nix flake init -t ~/nixos-config#<name>` and direnv).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Both LTS JDKs, with JavaFX built in (DAM coursework uses it): `java`,
  # `javac` and JAVA_HOME are 21; IntelliJ and Android Studio find both in
  # ~/.jdks. Zulu's FX builds come prebuilt and carry the GTK libraries
  # JavaFX loads at run time.
  jdk21 = pkgs.zulu21.override { enableJavaFX = true; };
  jdk25 = pkgs.zulu25.override { enableJavaFX = true; };

  # Big, rebuildable caches on the games disk, out of the /home snapshots:
  # the Android SDK and emulator images, and Gradle's downloads.
  bulk = "/games/dev";
  moved = {
    "Android" = "Android";
    ".android" = "android";
    ".gradle" = "gradle";
  };
in
{
  # --- Java and Android ------------------------------------------------------
  programs.java = {
    enable = true;
    package = jdk21;
  };
  home.file.".jdks/zulu-fx-21".source = jdk21.home or jdk21;
  home.file.".jdks/zulu-fx-25".source = jdk25.home or jdk25;
  home.sessionVariables = {
    JAVA_21_HOME = "${jdk21.home or jdk21}";
    JAVA_25_HOME = "${jdk25.home or jdk25}";
    ANDROID_HOME = "${config.home.homeDirectory}/Android/Sdk";
  };

  home.packages = with pkgs; [
    maven
    gradle
    kotlin
    scenebuilder # JavaFX form designer

    # --- Python: uv makes projects and venvs (`uv init`, `uv add`), and
    # installs Python CLI tools (`uv tool install jupyterlab`).
    python3
    uv
    ruff
    pyright

    # --- Rust: rustup manages the toolchain in ~/.rustup (stable, with
    # rust-analyzer, clippy and rustfmt); links with clang + mold.
    rustup
    cargo-watch
    bacon
    mold

    # --- C and C++ (gcc is `cc`), Go, JavaScript
    (lib.hiPrio gcc)
    clang
    clang-tools # clangd, clang-format
    cmake
    gnumake
    ninja
    gdb
    lldb
    go
    nodejs_24
    pnpm

    # --- Databases: clients here, servers in Docker
    dbeaver-bin
    sqlite
    mariadb.client
    postgresql

    # --- Everyday helpers
    httpie
    yq-go
    gh
    pre-commit
    just
    lazydocker
    postman # API client (sign-in optional: "Lightweight API Client")
  ];

  # rustup-managed cargo links with clang and mold (much faster links).
  home.file.".cargo/config.toml".text = ''
    [target.x86_64-unknown-linux-gnu]
    linker = "clang"
    rustflags = ["-C", "link-arg=-fuse-ld=mold"]
  '';
  home.sessionPath = [ "${config.home.homeDirectory}/.cargo/bin" ];

  # `docker compose` and `docker buildx`: the CLI looks for its plugins here.
  home.file.".docker/cli-plugins/docker-compose".source = "${pkgs.docker-compose}/bin/docker-compose";
  home.file.".docker/cli-plugins/docker-buildx".source = "${pkgs.docker-buildx}/bin/docker-buildx";

  # Link the cache folders to the games disk, once. A folder that already
  # holds files is left alone.
  home.activation.devCaches = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    lib.concatStrings (
      lib.mapAttrsToList (home: target: ''
        if [ -d ${bulk} ] && [ ! -e "$HOME/${home}" ] && [ ! -L "$HOME/${home}" ]; then
          run mkdir -p "${bulk}/${target}"
          run ln -s "${bulk}/${target}" "$HOME/${home}"
        fi
      '') moved
    )
  );
}
