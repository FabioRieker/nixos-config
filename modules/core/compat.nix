{ pkgs, ... }:
{
  # Some apps download their own helper binaries built for generic Linux
  # (the editor's language server, CLI tools, game tools). NixOS has
  # no /lib64 loader for those, so they fail with "could not start dynamically
  # linked executable". nix-ld provides that loader and a set of common
  # libraries, only for such binaries.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      zlib
      zstd
      openssl
      curl
      glib
      libgcc
      icu
      libsecret
      krb5
      util-linux
      xz
      bzip2
      libxml2
      expat
      nss
      nspr
      dbus
      libuuid
    ];
  };
}
