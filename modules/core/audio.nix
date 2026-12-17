# PipeWire for everything (ALSA, PulseAudio and JACK clients) with a smaller
# buffer than the default 1024 frames: ~5 ms at 48 kHz instead of ~21 ms.
let
  rate = 48000;
  quantum = 256;
  latency = "${toString quantum}/${toString rate}";
in
{
  security.rtkit.enable = true; # realtime priority for the audio threads

  services.pulseaudio.enable = false;

  services.pipewire = {
    enable = true;
    alsa = {
      enable = true;
      support32Bit = true; # 32-bit games
    };
    pulse.enable = true;
    # JACK clients are served too: start them with `pw-jack <app>`. The global
    # `jack.enable` switch is deprecated (it sets LD_LIBRARY_PATH system-wide).

    extraConfig.pipewire."92-low-latency"."context.properties" = {
      "default.clock.rate" = rate;
      # 44.1 kHz content plays without resampling.
      "default.clock.allowed-rates" = [
        44100
        48000
      ];
      "default.clock.quantum" = quantum;
      "default.clock.min-quantum" = 64;
      # Apps that ask for more (music players on battery-saving defaults) may
      # still get it; games and voice chat stay at the low default.
      "default.clock.max-quantum" = 1024;
    };

    # Most games talk PulseAudio; cap what they can request.
    extraConfig.pipewire-pulse."92-low-latency" = {
      "pulse.properties" = {
        "pulse.min.req" = "64/${toString rate}";
        "pulse.default.req" = latency;
        "pulse.min.quantum" = "64/${toString rate}";
        "pulse.max.quantum" = "1024/${toString rate}";
      };
      "stream.properties" = {
        "node.latency" = latency;
      };
    };
  };
}
