# Headphones on the motherboard's analog output (rear green jack or front
# panel): a correction EQ, a crossfeed output and a virtual 7.1 surround
# output, all PipeWire filter chains in one small process, no resident app.
# See desktop/forge-audio.sh.
{ pkgs, lib, ... }:

let
  # Correction EQ profiles. The published ones are AutoEq parametric EQs
  # copied unchanged (same format the param_eq filter reads), all from one
  # commit of https://github.com/jaakkopasanen/AutoEq (crinacle has not
  # measured these headphones there).
  #
  # The profiles are level-matched: `offset` (dB) is added after each file's
  # own preamp so that all of them have the same mean level between 200 Hz
  # and 2 kHz (-6.44 dB, the quietest one). With the preamps alone the peaks
  # already match (0.04 to -0.07 dB, at 20 Hz), but the midrange differs by
  # up to 4 dB, which is what a switch makes audible. Being cuts only, no
  # profile goes above 0 dB. tests/checks/headphones.sh recomputes it.
  profiles = [
    {
      id = "oratory1990";
      label = "oratory1990";
      # https://github.com/jaakkopasanen/AutoEq/blob/7ae0f56d53074872b028649617a22bbb4232feb7/results/oratory1990/over-ear/Beyerdynamic%20DT%20900%20Pro%20X/Beyerdynamic%20DT%20900%20Pro%20X%20ParametricEQ.txt
      file = ./headphones/DT900-PRO-X-ParametricEQ.txt;
      offset = "-1.50";
    }
    {
      id = "rtings";
      label = "RTINGS";
      # https://github.com/jaakkopasanen/AutoEq/blob/7ae0f56d53074872b028649617a22bbb4232feb7/results/Rtings/HMS%20II.3%20over-ear/Beyerdynamic%20DT%20900%20Pro%20X/Beyerdynamic%20DT%20900%20Pro%20X%20ParametricEQ.txt
      file = ./headphones/DT900-PRO-X-Rtings-ParametricEQ.txt;
      offset = "-1.26";
    }
    {
      id = "kuulokenurkka";
      label = "Kuulokenurkka";
      # https://github.com/jaakkopasanen/AutoEq/blob/7ae0f56d53074872b028649617a22bbb4232feb7/results/Kuulokenurkka/over-ear/Beyerdynamic%20DT%20900%20Pro%20X/Beyerdynamic%20DT%20900%20Pro%20X%20ParametricEQ.txt
      file = ./headphones/DT900-PRO-X-Kuulokenurkka-ParametricEQ.txt;
      offset = "-0.67";
    }
    {
      id = "superreview";
      label = "Super Review";
      # https://github.com/jaakkopasanen/AutoEq/blob/7ae0f56d53074872b028649617a22bbb4232feb7/results/Super%20Review/over-ear/Beyerdynamic%20DT%20900%20Pro%20X/Beyerdynamic%20DT%20900%20Pro%20X%20ParametricEQ.txt
      file = ./headphones/DT900-PRO-X-SuperReview-ParametricEQ.txt;
      offset = "0.00";
    }
    {
      # Not published: derived here from the oratory1990 file, with the
      # preamp and every filter gain halved (same frequencies and Q). A
      # gentler version of the same correction.
      id = "suave";
      label = "Suave";
      file = ./headphones/DT900-PRO-X-Suave-ParametricEQ.txt;
      offset = "-3.97";
    }
  ];
  # id|label|file|offset, one per line; the first one is the default
  profileTable = lib.concatMapStringsSep "\n" (
    p: "${p.id}|${p.label}|${p.file}|${p.offset}"
  ) profiles;

  # Crossfeed (after Linkwitz and Meier, as in bs2b with its default 700 Hz
  # and 4.5 dB): each ear also gets the other channel, low-passed and lower,
  # the way speakers reach both ears. Cross path: 2nd-order low-pass at
  # 1087 Hz, Q 0.5 (-3 dB at 700 Hz), whose group delay (0.29 ms) is the
  # interaural delay, so no delay line is needed; -4.5 dB against the direct
  # path at low frequencies. Direct path: +2.25 dB high shelf at 1 kHz, like
  # bs2b's high boost. Both are lowered 1.8 dB so that mono bass, where the
  # two paths add up, stays at 0 dB. Then it goes through the EQ output.
  xfeed = {
    directGain = "0.6273"; # -4.05 dB
    crossGain = "0.3736"; # -8.55 dB
  };
  xNodes = side: ''
    { type = builtin label = copy name = in${side} }
    { type = builtin label = bq_highshelf name = dir${side} control = { "Freq" = 1000.0 "Q" = 0.707 "Gain" = 2.25 } }
    { type = builtin label = bq_lowpass name = x${side} control = { "Freq" = 1087.0 "Q" = 0.5 } }
    { type = builtin label = mixer name = out${side} control = { "Gain 1" = ${xfeed.directGain} "Gain 2" = ${xfeed.crossGain} } }
  '';
  xLinks = side: other: ''
    { output = "in${side}:Out" input = "dir${side}:In" }
    { output = "in${side}:Out" input = "x${side}:In" }
    { output = "dir${side}:Out" input = "out${side}:In 1" }
    { output = "x${other}:Out" input = "out${side}:In 2" }
  '';

  # Head-related impulse responses: SADIE II database, subject D2 (KEMAR
  # dummy head), 48 kHz, University of York, Apache License 2.0.
  # https://www.york.ac.uk/sadie-project/database.html
  hrtf =
    pkgs.runCommand "sadie-ii-d2-hrir-48k"
      {
        src = pkgs.fetchurl {
          name = "D2_HRIR_SOFA.zip";
          url = "https://zenodo.org/records/12092466/files/D2_HRIR_SOFA.zip?download=1";
          hash = "sha256-JWGvLAlojJXzkJMDzSrFHLjBWrtXSQPxf2NeE3bLzpQ=";
        };
        nativeBuildInputs = [ pkgs.unzip ];
      }
      ''
        mkdir -p $out
        unzip -p $src D2_HRIR_SOFA/D2_48K_24bit_256tap_FIR_SOFA.sofa > $out/hrir.sofa
      '';

  # Speaker positions of a 7.1 layout (degrees, anticlockwise from the front).
  speakers = [
    {
      ch = "FL";
      az = 30;
      el = 0;
    }
    {
      ch = "FR";
      az = 330;
      el = 0;
    }
    {
      ch = "FC";
      az = 0;
      el = 0;
    }
    {
      ch = "LFE";
      az = 0;
      el = -60;
    }
    {
      ch = "RL";
      az = 150;
      el = 0;
    }
    {
      ch = "RR";
      az = 210;
      el = 0;
    }
    {
      ch = "SL";
      az = 90;
      el = 0;
    }
    {
      ch = "SR";
      az = 270;
      el = 0;
    }
  ];
  idx = lib.imap1 (i: s: s // { inherit i; }) speakers;
  spNode = s: ''
    { type = sofa label = spatializer name = sp${s.ch}
      config = { filename = "${hrtf}/hrir.sofa" gain = 0.5 }
      control = { "Azimuth" = ${toString s.az}.0 "Elevation" = ${toString s.el}.0 "Radius" = 3.0 } }
  '';
  spLinks = s: ''
    { output = "sp${s.ch}:Out L" input = "mixL:In ${toString s.i}" }
    { output = "sp${s.ch}:Out R" input = "mixR:In ${toString s.i}" }
  '';

  # Filled in when the unit starts: @TARGET@ the card's node name, @EQ*@ the
  # chosen profile (file, name, level offset as a linear gain).
  conf = pkgs.writeText "forge-headphones.conf" ''
    context.properties = { log.level = 0 }
    context.spa-libs = {
      audio.convert.* = audioconvert/libspa-audioconvert
      support.* = support/libspa-support
    }
    context.modules = [
      { name = libpipewire-module-rt flags = [ ifexists nofail ] }
      { name = libpipewire-module-protocol-native }
      { name = libpipewire-module-client-node }
      { name = libpipewire-module-adapter }
      { name = libpipewire-module-filter-chain
        args = {
          node.description = "Auriculares (EQ · @EQLABEL@)"
          media.name = "Auriculares (EQ · @EQLABEL@)"
          filter.graph = {
            nodes = [
              { type = builtin name = eq label = param_eq config = { filename = "@EQFILE@" } }
              { type = builtin name = gainL label = mixer control = { "Gain 1" = @EQGAIN@ } }
              { type = builtin name = gainR label = mixer control = { "Gain 1" = @EQGAIN@ } }
            ]
            links = [
              { output = "eq:Out 1" input = "gainL:In 1" }
              { output = "eq:Out 2" input = "gainR:In 1" }
            ]
            inputs = [ "eq:In 1" "eq:In 2" ]
            outputs = [ "gainL:Out" "gainR:Out" ]
          }
          audio.channels = 2
          audio.position = [ FL FR ]
          capture.props = {
            node.name = "forge_hp_eq"
            media.class = Audio/Sink
            device.icon-name = "audio-headphones"
          }
          playback.props = {
            node.name = "forge_hp_eq_out"
            node.passive = true
            target.object = "@TARGET@"
            node.dont-fallback = true
            node.dont-reconnect = true
            node.dont-move = true
          }
        }
      }
      { name = libpipewire-module-filter-chain
        args = {
          node.description = "Auriculares (crossfeed)"
          media.name = "Auriculares (crossfeed)"
          filter.graph = {
            nodes = [
    ${xNodes "L"}
    ${xNodes "R"}
            ]
            links = [
    ${xLinks "L" "R"}
    ${xLinks "R" "L"}
            ]
            inputs = [ "inL:In" "inR:In" ]
            outputs = [ "outL:Out" "outR:Out" ]
          }
          audio.channels = 2
          audio.position = [ FL FR ]
          capture.props = {
            node.name = "forge_hp_crossfeed"
            media.class = Audio/Sink
            device.icon-name = "audio-headphones"
          }
          playback.props = {
            node.name = "forge_hp_crossfeed_out"
            node.passive = true
            target.object = "forge_hp_eq"
            node.dont-fallback = true
            node.dont-reconnect = true
            node.dont-move = true
          }
        }
      }
      { name = libpipewire-module-filter-chain
        args = {
          node.description = "Auriculares (envolvente)"
          media.name = "Auriculares (envolvente)"
          filter.graph = {
            nodes = [
    ${lib.concatMapStrings spNode idx}
              { type = builtin label = mixer name = mixL }
              { type = builtin label = mixer name = mixR }
            ]
            links = [
    ${lib.concatMapStrings spLinks idx}
            ]
            inputs = [ ${lib.concatMapStringsSep " " (s: ''"sp${s.ch}:In"'') speakers} ]
            outputs = [ "mixL:Out" "mixR:Out" ]
          }
          capture.props = {
            node.name = "forge_hp_surround"
            media.class = Audio/Sink
            device.icon-name = "audio-headphones"
            audio.channels = 8
            audio.position = [ ${lib.concatMapStringsSep " " (s: s.ch) speakers} ]
          }
          playback.props = {
            node.name = "forge_hp_surround_out"
            node.passive = true
            audio.channels = 2
            audio.position = [ FL FR ]
            target.object = "forge_hp_eq"
            node.dont-fallback = true
            node.dont-reconnect = true
            node.dont-move = true
          }
        }
      }
    ]
  '';

  forgeAudio = pkgs.writeShellScriptBin "forge-audio" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          pipewire
          pulseaudio
          jq
          coreutils
          gnugrep
          gnused
          gawk
          systemd
          libnotify
        ]
      )
    }:$PATH"
    FORGE_HP_CONF=${conf}
    FORGE_CODEC="Realtek ALC1220"
    FORGE_HP_PROFILES="${profileTable}"
    ${builtins.readFile ./desktop/forge-audio.sh}
  '';
in
{
  home.packages = [
    forgeAudio
    # For manual tweaking; not started on login. Its equaliser imports the
    # same presets: Equalizer > Import APO preset > ~/.local/share/forge/headphones.
    pkgs.easyeffects
  ];

  xdg.dataFile = lib.listToAttrs (
    map (p: lib.nameValuePair "forge/headphones/${baseNameOf p.file}" { source = p.file; }) profiles
  );

  systemd.user.services.forge-headphones = {
    Unit = {
      Description = "Headphone EQ, crossfeed and virtual surround outputs";
      After = [
        "pipewire.service"
        "wireplumber.service"
      ];
      Wants = [ "wireplumber.service" ];
      # A rebuild doesn't cut the sound: the running outputs are kept and the
      # new version starts with the next session.
      X-SwitchMethod = "keep-old";
      X-RestartIfChanged = false;
    };
    Service = {
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-audio start";
      ExecStartPost = "-/etc/profiles/per-user/%u/bin/forge-audio first";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = [ "pipewire.service" ];
  };
}
