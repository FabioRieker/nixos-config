_: {
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;
    # Only root may change how the store builds and what it trusts; rebuilds
    # go through sudo (or root over ssh).
    trusted-users = [ "root" ];
    # Builds use part of the 12 threads so the desktop stays responsive.
    max-jobs = 3;
    cores = 4;
    # Collect garbage when the disk runs low during a build.
    min-free = 5 * 1024 * 1024 * 1024;
    max-free = 15 * 1024 * 1024 * 1024;
  };
  # The build daemon only gets CPU and disk time nothing else wants.
  nix.daemonCPUSchedPolicy = "idle";
  nix.daemonIOSchedClass = "idle";
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
    randomizedDelaySec = "1h";
    persistent = false;
  };
  nixpkgs.config.allowUnfree = true;
}
