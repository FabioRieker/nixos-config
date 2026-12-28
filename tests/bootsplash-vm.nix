# The boot splash in a throwaway QEMU machine (the PC itself is never
# rebooted for this). It starts Plymouth with the theme, lets the letters
# form, asks for a password as a disk unlock would, and keeps screenshots.
#
#   nix build -L --impure --expr \
#     'import ./tests/bootsplash-vm.nix { flake = builtins.getFlake "path:'"$PWD"'"; }'
#
# The screenshots end up in ./result: formed.png, glow.png, password.png.
{ flake }:
let
  forge = flake.nixosConfigurations.forge;
  inherit (forge) pkgs;
  theme = builtins.head forge.config.boot.plymouth.themePackages;
in
pkgs.testers.runNixOSTest {
  name = "bootsplash";
  nodes.machine = {
    boot.plymouth = {
      enable = true;
      theme = "elseto";
      themePackages = [ theme ];
    };
    # the test machine logs to a serial console, which would make Plymouth
    # fall back to text; the PC has none
    boot.kernelParams = [
      "splash"
      "plymouth.ignore-serial-consoles"
    ];
    virtualisation.qemu.options = [ "-vga std" ];
    virtualisation.resolution = {
      x = 1920;
      y = 1080;
    };
    documentation.enable = false;
    i18n.supportedLocales = [ "C.UTF-8/UTF-8" ];
  };
  testScript = ''
    machine.wait_for_unit("multi-user.target")
    # the boot's own splash is gone by now; show it again on the same screen
    machine.succeed("systemctl stop getty@tty1")
    machine.succeed(
        "plymouthd --mode=boot --tty=tty1"
        " --pid-file=/run/plymouth/pid </dev/null >/dev/null 2>&1"
    )
    machine.succeed("timeout 10 plymouth show-splash </dev/null >/dev/null 2>&1")
    machine.sleep(2)
    machine.screenshot("forming")
    machine.sleep(5)
    machine.screenshot("formed")
    machine.sleep(2)
    machine.screenshot("glow")
    machine.succeed("timeout 5 plymouth --ping")
    machine.execute("(plymouth ask-for-password --prompt='Disk password' </dev/null >/dev/null 2>&1 &)")
    machine.sleep(1)
    machine.send_chars("secret")
    machine.sleep(1)
    machine.screenshot("password")
    # the script never stopped: plymouthd still answers
    machine.succeed("timeout 5 plymouth --ping")
    machine.succeed("timeout 10 plymouth quit")
  '';
}
