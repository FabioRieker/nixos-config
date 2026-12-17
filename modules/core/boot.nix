{
  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 10; # last 10 generations stay bootable
      editor = false;
    };
    efi.canTouchEfiVariables = true;
    timeout = 3;
  };
  boot.tmp.useTmpfs = true;
}
