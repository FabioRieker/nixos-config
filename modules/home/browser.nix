# Zen Browser through its home-manager module, hardened with enterprise
# policies and themed from HyDE's live palette.
#
# Theming: HyDE's wallbash renders every *.dcol template in
# ~/.config/hyde/wallbash/always/ whenever the wallpaper or theme changes,
# replacing <wallbash_*> placeholders with the current colours. We ship one
# template that writes a tiny CSS file of variables to ~/.cache/hyde/wallbash/,
# and userChrome.css imports it. Every variable has a dark fallback, so Zen
# still looks right before wallbash has run once. userChrome is read at
# startup: restart Zen to pick up a new theme.
{
  config,
  inputs,
  ...
}:

let
  paletteCss = "${config.xdg.cacheHome}/hyde/wallbash/zen.css";
in
{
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

        :root {
          --zen-colors-primary: var(--forge-surface, #313244) !important;
          --zen-primary-color: var(--forge-accent, #b4befe) !important;
          --zen-colors-secondary: var(--forge-surface, #313244) !important;
          --zen-colors-tertiary: var(--forge-bg, #1e1e2e) !important;
          --zen-colors-border: var(--forge-accent-soft, #45475a) !important;
          --zen-main-browser-background: var(--forge-bg, #1e1e2e) !important;
          --zen-main-browser-background-toolbar: var(--forge-bg, #1e1e2e) !important;
          --toolbar-bgcolor: var(--forge-bg, #1e1e2e) !important;
          --toolbar-color: var(--forge-text, #cdd6f4) !important;
          --toolbar-field-background-color: var(--forge-surface, #313244) !important;
          --toolbar-field-color: var(--forge-text, #cdd6f4) !important;
          --tab-selected-bgcolor: var(--forge-surface, #313244) !important;
          --tab-selected-textcolor: var(--forge-text, #cdd6f4) !important;
          --arrowpanel-background: var(--forge-bg, #1e1e2e) !important;
          --arrowpanel-color: var(--forge-text, #cdd6f4) !important;
        }

        #zen-main-app-wrapper,
        #navigator-toolbox {
          background: var(--forge-bg, #1e1e2e) !important;
        }

        .tabbrowser-tab[selected] .tab-background {
          box-shadow: inset 2px 0 0 var(--forge-accent, #b4befe) !important;
        }

        #urlbar[focused] #urlbar-background {
          outline: 1px solid var(--forge-accent, #b4befe) !important;
        }
      '';
    };
  };
}
