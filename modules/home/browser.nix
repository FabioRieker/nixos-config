# Zen Browser through its home-manager module, hardened with enterprise
# policies and themed from HyDE's live palette.
#
# Theming: HyDE's wallbash renders every *.dcol template in
# ~/.config/hyde/wallbash/always/ whenever the wallpaper or theme changes,
# replacing <wallbash_*> placeholders with the current colours. We ship one
# template that writes a tiny CSS file of variables to ~/.cache/hyde/wallbash/,
# and userChrome.css imports it. Every variable has a dark fallback, so Zen
# still looks right before wallbash has run once.
#
# Live: userChrome is only read at startup, so the colours also go through
# the browser's theme API. A second template writes the palette in pywal's
# colors.json format, the Pywalfox add-on gets it from its native host, and
# every wallpaper change runs `pywalfox update`: toolbar, tabs, URL bar,
# menus and the new tab page change at once, without a restart. userChrome
# maps Zen's own surfaces (vertical tabs, sidebar) onto the theme colours.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  paletteCss = "${config.xdg.cacheHome}/hyde/wallbash/zen.css";
  # pywalfox's own host manifest, pointed at the packaged program
  pywalfoxHost = pkgs.runCommand "pywalfox-host" { } ''
    mkdir -p $out/lib/mozilla/native-messaging-hosts
    sed 's|<path>|${pkgs.pywalfox-native}/bin/pywalfox|' \
      ${pkgs.pywalfox-native}/${pkgs.python3.sitePackages}/pywalfox/assets/manifest.json \
      > $out/lib/mozilla/native-messaging-hosts/pywalfox.json
  '';
in
{
  home.packages = [ pkgs.pywalfox-native ];
  # Zen looks for native hosts in the per-user Mozilla folder (the module's
  # nativeMessagingHosts option does not reach this wrapped build)
  home.file.".mozilla/native-messaging-hosts/pywalfox.json".source =
    "${pywalfoxHost}/lib/mozilla/native-messaging-hosts/pywalfox.json";
  # wallbash skips a template whose target folder does not exist
  home.activation.forgeWalDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${config.xdg.cacheHome}/wal"
  '';

  # The palette as pywal's colors.json, in the order Pywalfox reads it:
  # 0 background, 1-6 accents, 7 and 15 text, 8 a lighter surface.
  xdg.configFile."hyde/wallbash/always/forge-wal.dcol".text = ''
    ${config.xdg.cacheHome}/wal/colors.json
    {
      "wallpaper": "${config.xdg.cacheHome}/hyde/wall.set",
      "alpha": "100",
      "special": { "background": "#<wallbash_pry1>", "foreground": "#<wallbash_txt1>", "cursor": "#<wallbash_1xa5>" },
      "colors": {
        "color0": "#<wallbash_pry1>",
        "color1": "#<wallbash_1xa5>",
        "color2": "#<wallbash_2xa5>",
        "color3": "#<wallbash_3xa5>",
        "color4": "#<wallbash_4xa5>",
        "color5": "#<wallbash_1xa7>",
        "color6": "#<wallbash_2xa7>",
        "color7": "#<wallbash_txt1>",
        "color8": "#<wallbash_pry2>",
        "color9": "#<wallbash_1xa6>",
        "color10": "#<wallbash_2xa6>",
        "color11": "#<wallbash_3xa6>",
        "color12": "#<wallbash_4xa6>",
        "color13": "#<wallbash_1xa8>",
        "color14": "#<wallbash_2xa8>",
        "color15": "#<wallbash_txt1>"
      }
    }
  '';

  imports = [ inputs.zen-browser.homeModules.beta ];

  xdg.configFile."hyde/wallbash/always/zen.dcol".text = ''
    ${paletteCss}
    :root {
      --forge-bg: #<wallbash_pry1>;
      --forge-surface: #<wallbash_pry2>;
      --forge-text: #<wallbash_txt1>;
      --forge-muted: #<wallbash_2xa7>;
      --forge-accent: #<wallbash_1xa5>;
      --forge-accent-soft: #<wallbash_1xa3>;
    }
  '';

  programs.zen-browser = {
    enable = true;
    setAsDefaultBrowser = true;

    # https://mozilla.github.io/policy-templates/
    policies = {
      DisableAppUpdate = true; # updates come from the flake
      DisableTelemetry = true;
      DisableFirefoxStudies = true;
      DisableFeedbackCommands = true;
      DisablePocket = true;
      DontCheckDefaultBrowser = true;
      NoDefaultBookmarks = true;
      OfferToSaveLogins = false; # use a password manager
      PasswordManagerEnabled = false;
      AutofillCreditCardEnabled = false;
      HttpsOnlyMode = "enabled";
      DNSOverHTTPS.Enabled = false; # keep the system resolver (private DNS on the tailnet)
      EnableTrackingProtection = {
        Value = true;
        Locked = true;
        Cryptomining = true;
        Fingerprinting = true;
        EmailTracking = true;
      };
      FirefoxHome = {
        SponsoredTopSites = false;
        SponsoredPocket = false;
        Pocket = false;
      };
      UserMessaging = {
        ExtensionRecommendations = false;
        FeatureRecommendations = false;
        SkipOnboarding = true;
      };
      # Installed once from AMO, then updated by the browser like any add-on
      Extensions.Install = [
        "https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi"
        "https://addons.mozilla.org/firefox/downloads/latest/pywalfox/latest.xpi"
      ];
    };

    profiles.default = {
      isDefault = true;
      settings = {
        "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
        "browser.aboutConfig.showWarning" = false;
        "privacy.globalprivacycontrol.enabled" = true;
        "network.http.referer.XOriginTrimmingPolicy" = 2;
        "widget.use-xdg-desktop-portal.file-picker" = 1;
      };

      userChrome = ''
        @import url("file://${paletteCss}");

        /* Theme API colours first (live, from Pywalfox), then the palette
           file read at startup, then a dark fallback. */
        :root {
          --forge-live-bg: var(--lwt-accent-color, var(--forge-bg, #1e1e2e));
          --forge-live-surface: var(--toolbar-bgcolor, var(--forge-surface, #313244));
          --forge-live-text: var(--lwt-text-color, var(--forge-text, #cdd6f4));
          --forge-live-accent: var(--toolbarbutton-icon-fill-attention, var(--forge-accent, #b4befe));
          --zen-colors-primary: var(--forge-live-surface) !important;
          --zen-primary-color: var(--forge-live-accent) !important;
          --zen-colors-secondary: var(--forge-live-surface) !important;
          --zen-colors-tertiary: var(--forge-live-bg) !important;
          --zen-colors-border: color-mix(in srgb, var(--forge-live-text) 14%, transparent) !important;
          --zen-main-browser-background: var(--forge-live-bg) !important;
          --zen-main-browser-background-toolbar: var(--forge-live-bg) !important;
        }

        #zen-main-app-wrapper,
        #navigator-toolbox {
          background: var(--forge-live-bg) !important;
        }

        .tabbrowser-tab[selected] .tab-background {
          box-shadow: inset 2px 0 0 var(--forge-live-accent) !important;
        }

        #urlbar[focused] #urlbar-background {
          outline: 1px solid var(--forge-live-accent) !important;
        }
      '';
    };
  };
}
