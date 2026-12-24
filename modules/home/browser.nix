# Zen Browser through its home-manager module, hardened with enterprise
# policies and themed from HyDE's live palette.
#
# Theming: the browser wears the same colours as the bar and the control
# centre. On every wallpaper change forge-contrast writes the bar's palette
# (panel, text, accent) as a tiny CSS file of variables, which userChrome
# and userContent import, and as pywal's colors.json. Every variable has a
# dark fallback, so Zen still looks right before the first run.
#
# Live: userChrome is only read at startup, so the colours also go through
# the browser's theme API: the Pywalfox add-on gets colors.json from its
# native host, and every wallpaper change runs `pywalfox update`. userChrome
# maps Zen's own surfaces (vertical tabs, sidebar, address field, menus)
# onto those live colours.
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
  # where Pywalfox looks for colors.json
  home.activation.forgeWalDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${config.xdg.cacheHome}/wal"
  '';

  # The palette itself (pywal's colors.json for Pywalfox and the variables
  # in ~/.cache/hyde/wallbash/zen.css) is written by forge-contrast from the bar's colours
  # on every wallpaper change, so the browser matches the bar and the
  # control centre (see the waybar.dcol hook in hyde/package.nix).

  imports = [ inputs.zen-browser.homeModules.beta ];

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
        # see-through window, so the panel is glass like the bar's popovers
        "zen.widget.linux.transparency" = true;
      };

      userChrome = ''
        @import url("file://${paletteCss}");

        /* Theme API colours first (live, from Pywalfox), then the palette
           file read at startup, then a dark fallback. Pywalfox gives the
           panel colour as the frame and the bar's text as the tab text. */
        :root {
          --forge-live-bg: var(--lwt-accent-color, var(--forge-bg, #1e1e2e));
          --forge-live-text: var(--lwt-text-color, var(--forge-text, #cdd6f4));
          --forge-live-accent: var(--toolbarbutton-icon-fill-attention, var(--forge-accent, #b4befe));
          --forge-live-glass: color-mix(in srgb, var(--forge-live-bg) 86%, transparent);
          --forge-live-surface: color-mix(in srgb, var(--forge-live-text) 8%, var(--forge-live-bg));
          --forge-live-hover: color-mix(in srgb, var(--forge-live-text) 12%, var(--forge-live-bg));
          --forge-live-line: color-mix(in srgb, var(--forge-live-text) 12%, transparent);

          /* Pywalfox lightens the panel colour 2.25x for the toolbar, menus
             and sidebar and 2.85x for the address field: on a coloured
             wallpaper that is a bright tint, so these follow the bar too. */
          --toolbar-bgcolor: transparent !important;
          --toolbar-color: var(--forge-live-text) !important;
          --toolbarbutton-icon-fill: var(--forge-live-text) !important;
          --toolbarbutton-hover-background: var(--forge-live-line) !important;
          --toolbarbutton-active-background: color-mix(in srgb, var(--forge-live-text) 18%, transparent) !important;
          --toolbar-field-background-color: var(--forge-live-surface) !important;
          --toolbar-field-color: var(--forge-live-text) !important;
          --toolbar-field-border-color: var(--forge-live-line) !important;
          --toolbar-field-focus-background-color: var(--forge-live-hover) !important;
          --toolbar-field-focus-color: var(--forge-live-text) !important;
          --toolbar-field-focus-border-color: var(--forge-live-accent) !important;
          --arrowpanel-background: var(--forge-live-bg) !important;
          --arrowpanel-color: var(--forge-live-text) !important;
          --arrowpanel-border-color: var(--forge-live-line) !important;
          --sidebar-background-color: var(--forge-live-bg) !important;
          --sidebar-text-color: var(--forge-live-text) !important;
          --sidebar-border-color: var(--forge-live-line) !important;
          --tab-selected-bgcolor: var(--forge-live-surface) !important;
          --tab-selected-textcolor: var(--forge-live-text) !important;
          --chrome-content-separator-color: var(--forge-live-line) !important;

          --zen-colors-primary: var(--forge-live-surface) !important;
          --zen-primary-color: var(--forge-live-accent) !important;
          --zen-colors-secondary: var(--forge-live-surface) !important;
          --zen-colors-tertiary: var(--forge-live-bg) !important;
          --zen-colors-border: var(--forge-live-line) !important;
          --zen-main-browser-background: var(--forge-live-glass) !important;
          --zen-main-browser-background-toolbar: var(--forge-live-glass) !important;
          --zen-themed-toolbar-bg-transparent: var(--forge-live-glass) !important;
        }

        #zen-main-app-wrapper,
        #navigator-toolbox {
          background: var(--forge-live-glass) !important;
          color: var(--forge-live-text) !important;
        }

        /* the accent only marks the tab in use and the focused field */
        .tabbrowser-tab[selected] .tab-background {
          background: var(--forge-live-surface) !important;
          box-shadow: inset 2px 0 0 var(--forge-live-accent) !important;
        }
        .tabbrowser-tab:not([selected]):hover .tab-background {
          background: var(--forge-live-line) !important;
        }

        #urlbar[focused] #urlbar-background {
          outline: 1px solid var(--forge-live-accent) !important;
        }
      '';

      # Blank and new tab pages in the panel colour (web pages keep theirs).
      userContent = ''
        @import url("file://${paletteCss}");

        @-moz-document url("about:blank"), url("about:newtab"), url("about:home"), url("about:privatebrowsing") {
          :root, body {
            background-color: var(--forge-bg, #1e1e2e) !important;
            color: var(--forge-text, #cdd6f4) !important;
          }
        }
      '';
    };
  };
}
