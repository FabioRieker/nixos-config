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
      # The graph follows the source rate when nothing else is playing, so
      # 44.1, 88.2 and 96 kHz content reaches the card without resampling.
      "default.clock.allowed-rates" = [
        44100
        48000
        88200
        96000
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

    wireplumber.extraConfig."60-onboard-analog"."monitor.alsa.rules" = [
      {
        # Cards on the PCI bus stay open while idle: no click or pop in the
        # headphones when a sound starts after a pause.
        matches = [ { "node.name" = "~alsa_output.pci-.*"; } ];
        actions.update-props."session.suspend-timeout-seconds" = 0;
      }
      {
        # The motherboard's analog output: 32-bit samples (24 bits of real
        # resolution on the codec) instead of the 16-bit default.
        matches = [ { "node.name" = "~alsa_output.pci-.*analog.*"; } ];
        actions.update-props = {
          "audio.format" = "S32LE";
          # Named like the two filtered outputs, so all three read alike in
          # the sound menu.
          "node.description" = "Auriculares (sin efectos)";
          # A passed-through card answers a little late now and then; a
          # larger safety margin stops the crackle that causes.
          "api.alsa.headroom" = 1024;
        };
      }
    ];
  };
}
