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
# every space takes the new colours at once, without a restart. The same
# script restyles some sites in those colours (one file per site in
# zen-sites/, each switched on or off in ~/.config/forge/web-theme.toml;
# more can be added as ~/.config/forge/web-theme.d/NAME.css).
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  themeFile = "${config.xdg.cacheHome}/hyde/wallbash/zen-theme.json";
  # sites restyled in the desktop's colours, one file each (zen-sites/)
  webThemeToml = "${config.xdg.configHome}/forge/web-theme.toml";
  siteNames = map (lib.removeSuffix ".css") (builtins.attrNames (builtins.readDir ./zen-sites));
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
        var toml = "${webThemeToml}";
        var dir = "${./zen-sites}";
        var local = "${config.xdg.configHome}/forge/web-theme.d";
        var names = ${builtins.toJSON siteNames};
        var sss = Components.classes["@mozilla.org/content/style-sheet-service;1"]
          .getService(Components.interfaces.nsIStyleSheetService);
        var USER = sss.USER_SHEET;
        var varsSheet = null;
        var varsText = "";
        var on = {};
        // the palette as variables, then each site that is switched on in
        // web-theme.toml (a site missing there counts as on)
        var sites = async function (win, page) {
          var io = win.Services.io;
          var text = ":root{" + Object.keys(page).map(function (k) {
            return "--forge-" + k + ":" + page[k] + ";";
          }).join("") +
            "--forge-page:color-mix(in srgb,var(--forge-bg) 84%,transparent);" +
            "--forge-raised:color-mix(in srgb,var(--forge-fg) 8%,var(--forge-bg));" +
            "--forge-hover:color-mix(in srgb,var(--forge-fg) 14%,var(--forge-bg));" +
            "--forge-line:color-mix(in srgb,var(--forge-fg) 14%,transparent);}";
          if (text !== varsText) {
            var next = io.newURI("data:text/css;charset=utf-8," + encodeURIComponent(text));
            sss.loadAndRegisterSheet(next, USER);
            if (varsSheet && sss.sheetRegistered(varsSheet, USER)) sss.unregisterSheet(varsSheet, USER);
            varsSheet = next;
            varsText = text;
          }
          var off = {};
          try {
            (await win.IOUtils.readUTF8(toml)).split("\n").forEach(function (line) {
              var m = line.match(/^\s*([\w-]+)\s*=\s*(true|false)\b/);
              if (m) off[m[1]] = m[2] === "false";
            });
          } catch (e) {}
          // own sheets for more sites: ~/.config/forge/web-theme.d/NAME.css
          var files = names.map(function (n) { return [n, dir + "/" + n + ".css"]; });
          try {
            (await win.IOUtils.getChildren(local)).forEach(function (f) {
              if (f.endsWith(".css")) files.push([f.split("/").pop().slice(0, -4), f]);
            });
          } catch (e) {}
          files.forEach(function (nf) {
            var n = nf[0];
            var uri = io.newURI("file://" + nf[1]);
            // the catch-all only when switched on
            var want = n === "generic-dark" ? off[n] === false : !off[n];
            if (want && !on[n]) sss.loadAndRegisterSheet(uri, USER);
            if (!want && on[n] && sss.sheetRegistered(uri, USER)) sss.unregisterSheet(uri, USER);
            on[n] = want;
          });
        };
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
            var conf = 0;
            try { conf = (await win.IOUtils.stat(toml)).lastModified; } catch (e) {}
            var stamp = info.lastModified + "/" + conf;
            if (stamp === win.forgeThemeStamp) return;
            win.forgeThemeStamp = stamp;
            var p = JSON.parse(await win.IOUtils.readUTF8(file));
            var dots = p.colors.map(function (c, i) {
              return {
                c: c, isCustom: false, algorithm: "floating", isPrimary: i === 0,
                lightness: 50, position: picker.calculateInitialPosition(c), type: "undefined",
              };
            });
            win.Services.prefs.setStringPref("zen.theme.accent-color", p.accent);
            if (p.page) await sites(win, p.page);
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
  # Which sites are restyled: written once with every site on, then the
  # owner's to edit (a change applies within seconds, no restart)
  home.activation.forgeWebTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    f="${webThemeToml}"
    # every site on, except the catch-all for other dark sites
    default() { case "$1" in generic-dark) echo false ;; *) echo true ;; esac; }
    if [ ! -e "$f" ]; then
      run mkdir -p "$(dirname "$f")"
      {
        echo "# Sites shown in the desktop's colours in Zen. Set one to false to"
        echo "# leave it as the site draws it (applies within a few seconds)."
        for n in ${lib.concatStringsSep " " siteNames}; do echo "$n = $(default "$n")"; done
      } >"$f"
    else
      # sites added later are listed too
      for n in ${lib.concatStringsSep " " siteNames}; do
        grep -q "^$n[[:space:]]*=" "$f" || echo "$n = $(default "$n")" >>"$f"
      done
    fi
  '';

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
        # restyled pages (zen-sites/) let the glass show through
        "browser.tabs.allow_transparent_browser" = true;
        # dark, whatever the wallpaper's colours
        "zen.view.window.scheme" = 0;
        "layout.css.prefers-color-scheme.content-override" = 0;

        # memory: tabs left alone for 20 min are unloaded once free memory
        # runs low (pinned tabs and tabs playing sound are kept); fewer
        # content processes, one per site (sites stay isolated); no pages
        # kept in memory for back/forward; a small memory cache
        "browser.tabs.unloadOnLowMemory" = true;
        "browser.tabs.min_inactive_duration_before_unload" = 1200000;
        # "low" means under 15 % of the RAM free (the default, 5 %, is too late)
        "browser.low_commit_space_threshold_percent" = 15;
        "dom.ipc.processCount" = 4;
        "dom.ipc.processCount.webIsolated" = 1;
        "browser.sessionhistory.max_total_viewers" = 0;
        "browser.cache.memory.capacity" = 32768;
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
