{ lib, ... }:
# Remote play and controllers.
let
  # Sunshine's default base port is 47989; every other port is an offset of it.
  sunshineTcp = [
    47984 # HTTPS (pairing)
    47989 # HTTP
    48010 # RTSP
    # 47990 (the web UI) stays closed: it is only used from this PC.
  ];
  sunshineUdp = [
    47998 # video
    47999 # control
    48000 # audio
    48002 # microphone
    48010 # RTSP
  ];
in
{
  # Bluetooth for wireless pads and headsets (the adapter is a passed-through USB
  # dongle; the service simply idles until one is present).
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings.General = {
      Experimental = true; # battery level of controllers/headsets in the UI
      FastConnectable = true; # quicker reconnects for gamepads
    };
  };
  services.blueman.enable = true;

  # Xbox One/Series pads over Bluetooth (rumble, correct button mapping).
  # PlayStation pads are handled by the in-kernel hid-playstation driver.
  hardware.xpadneo.enable = true;

  # udev rules for Steam Controller, Steam Deck, Valve Index and common pads.
  hardware.steam-hardware.enable = true;

  # Sunshine game-stream host (Moonlight on the client side).
  services.sunshine = {
    enable = true;
    autoStart = true; # user service, starts with the graphical session
    capSysAdmin = true; # KMS capture on Wayland needs CAP_SYS_ADMIN
    openFirewall = false; # ports are opened on the tailnet only, see below
    settings = {
      encoder = "nvenc";
      # Capture straight from the GPU (needs capSysAdmin). Without this Sunshine
      # also probes the screencast portal at start-up, which pops up a
      # "select what to share" dialog on every login.
      capture = "kms";
      # Low-latency NVENC preset tuned for game streaming.
      nvenc_preset = 1;
      nvenc_twopass = "quarter_res";
      # No tray icon: it only links to the web UI, which is reachable at
      # https://localhost:47990 anyway. Streaming itself is unaffected.
      system_tray = "disabled";
      # The web UI answers only on this PC, not to other tailnet devices.
      origin_web_ui_allowed = "pc";
    };
  };

  # Reachable only through Tailscale: never on the LAN or any other interface.
  networking.firewall.interfaces."tailscale0" = {
    allowedTCPPorts = sunshineTcp;
    allowedUDPPorts = sunshineUdp;
  };

  # Sunshine pulls in Avahi to advertise itself; that only matters on a LAN, and
  # Moonlight reaches this host by its tailnet address. Do not open mDNS.
  services.avahi.openFirewall = lib.mkDefault false;
}
