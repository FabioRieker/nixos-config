# Zen Browser through its home-manager module, hardened with enterprise
# policies and tinted to the wallpaper.
#
# Theming: Zen keeps its own design (gradient background, grain, rounded
# content frame, see-through window) and is only given the colours. On every
# wallpaper change forge-contrast writes the bar's palette as the three
# stops of a Zen workspace theme plus an accent
# (~/.cache/hyde/wallbash/zen-theme.json). A small startup script (extraPrefs,
# run by the browser with its own rights) reads that file every few seconds
# and hands it to Zen's theme engine, the same way Zen's colour picker does:
# every space takes the new colours at once, without a restart.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  themeFile = "${config.xdg.cacheHome}/hyde/wallbash/zen-theme.json";
  autoconfigPrefs = pkgs.writeText "zen-autoconfig.js" ''
    pref("general.config.filename", "forge.cfg");
    pref("general.config.obscure_value", 0);
    pref("general.config.sandbox_enabled", false);
  '';
  # Hands the wallpaper palette to Zen's theme engine (see the top of this
  # file). Wrapped in try blocks: a change inside Zen only stops the
  # tinting, never the browser.
  themeScript = pkgs.writeText "zen-mozilla.cfg" (
    "// forge: Zen's workspace theme follows the wallpaper\n"
    + ''
    try {
      (function () {
        var file = "${themeFile}";
        // a failure is noted in the forge.theme.error pref (about:config)
        var note = function (win, e) {
          try { win.Services.prefs.setStringPref("forge.theme.error", String(e)); } catch (e2) {}
        };
        var apply = async function (win) {
          try {
            var picker = win.gZenThemePicker;
            var spaces = win.gZenWorkspaces;
            if (!picker || !spaces || !picker.promiseInitialized) return;
            await picker.promiseInitialized;
            var info = await win.IOUtils.stat(file);
            if (info.lastModified === win.forgeThemeStamp) return;
            win.forgeThemeStamp = info.lastModified;
            var p = JSON.parse(await win.IOUtils.readUTF8(file));
            var dots = p.colors.map(function (c, i) {
              return {
                c: c, isCustom: false, algorithm: "floating", isPrimary: i === 0,
                lightness: 50, position: picker.calculateInitialPosition(c), type: "undefined",
              };
            });
            win.Services.prefs.setStringPref("zen.theme.accent-color", p.accent);
            spaces.getWorkspaces().forEach(function (ws) {
              ws.theme = picker.constructor.getTheme(dots, p.opacity, p.texture);
              spaces.saveWorkspace(ws);
            });
            picker.onWorkspaceChange(spaces.getActiveWorkspace());
            win.Services.prefs.setStringPref("forge.theme.applied", p.accent + " " + new Date().toISOString());
          } catch (e) {
            note(win, e);
          }
        };
        var obs = Components.classes["@mozilla.org/observer-service;1"]
          .getService(Components.interfaces.nsIObserverService);
        obs.addObserver({
          observe: function (win) {
            // the theme picker comes a little later, once the spaces are read
            win.setTimeout(function () { apply(win); }, 1500);
            win.setInterval(function () { apply(win); }, 3000);
          },
        }, "browser-delayed-startup-finished");
      })();
    } catch (e) {}
    ''
  );
in
{
  # Pywalfox themed the browser before Zen's own theme engine was used: its
  # add-on goes (the browser drops a missing add-on at its next start)
  home.activation.forgeDropPywalfox = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run rm -f "${config.xdg.configHome}"/zen/*/extensions/pywalfox*.xpi
  '';
  imports = [ inputs.zen-browser.homeModules.beta ];

  programs.zen-browser = {
    enable = true;

    # Hands the wallpaper palette to Zen's theme engine (see the top of this
    # file). Wrapped in try blocks: a change inside Zen only stops the
    # tinting, never the browser.
    # Gecko reads its startup script and prefs next to the real binary (the
    # unwrapped package), not next to the wrapper, so they go there, under
    # names of their own (the wrapper links its own autoconfig.js and
    # mozilla.cfg over the same folder).
    unwrappedPackage =
      (inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.beta-unwrapped.override {
        inherit (config.programs.zen-browser) policies;
      }).overrideAttrs
        (old: {
          postInstall = (old.postInstall or "") + ''
            for d in "$out"/lib/zen-bin-*; do
              chmod u+w "$d" "$d/defaults" "$d/defaults/pref"
              install -Dm644 ${autoconfigPrefs} "$d/defaults/pref/forge-autoconfig.js"
              install -Dm644 ${themeScript} "$d/forge.cfg"
            done
          '';
        });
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
        # see-through window and sidebar, so the panel is glass like the
        # bar's popovers (Hyprland blurs what is behind)
        "zen.widget.linux.transparency" = true;
        "zen.theme.acrylic-sidebar" = true;
        # dark, whatever the wallpaper's colours
        "zen.view.window.scheme" = 0;
        "layout.css.prefers-color-scheme.content-override" = 0;
      };

      # Zen draws everything else; only the tab in use gets the accent edge
      userChrome = ''
        .tabbrowser-tab[selected] .tab-background {
          box-shadow: inset 2px 0 0 var(--zen-primary-color) !important;
        }
      '';
    };
  };
}
