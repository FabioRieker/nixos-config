# Headphones on the motherboard's analog output (rear green jack or front
# panel): a correction EQ and a virtual 7.1 surround output, both as PipeWire
# filter chains, no resident app. See desktop/forge-audio.sh.
{ pkgs, lib, ... }:

let
  # Parametric EQ from the AutoEq project, oratory1990 measurement, copied
  # unchanged:
  # https://github.com/jaakkopasanen/AutoEq/blob/853360a1626b387e1d3d87f3f7ad8c7514d30839/results/oratory1990/over-ear/Beyerdynamic%20DT%20900%20Pro%20X/Beyerdynamic%20DT%20900%20Pro%20X%20ParametricEQ.txt
  eqFile = ./headphones/DT900-PRO-X-ParametricEQ.txt;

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

  # @TARGET@ becomes the card's node name when the unit starts.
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
          node.description = "Auriculares (EQ)"
          media.name = "Auriculares (EQ)"
          filter.graph = {
            nodes = [
              { type = builtin name = eq label = param_eq config = { filename = "${eqFile}" } }
            ]
            inputs = [ "eq:In 1" "eq:In 2" ]
            outputs = [ "eq:Out 1" "eq:Out 2" ]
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
          libnotify
        ]
      )
    }:$PATH"
    FORGE_HP_CONF=${conf}
    FORGE_CODEC="Realtek ALC1220"
    ${builtins.readFile ./desktop/forge-audio.sh}
  '';
in
{
  home.packages = [
    forgeAudio
    # For manual tweaking; not started on login. Its equaliser imports the
    # same preset: Equalizer > Import APO preset > ~/.local/share/forge/headphones.
    pkgs.easyeffects
  ];

  xdg.dataFile."forge/headphones/DT900-PRO-X-ParametricEQ.txt".source = eqFile;

  systemd.user.services.forge-headphones = {
    Unit = {
      Description = "Headphone EQ and virtual surround outputs";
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
