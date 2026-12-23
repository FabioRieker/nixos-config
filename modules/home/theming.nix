# The wallpaper's palette in more apps. HyDE's wallbash already recolours
# GTK 3/4 (libadwaita included), Qt through Kvantum/qt6ct, kitty, rofi, waybar
# and the notification daemon; Zen has its own template in browser.nix. This
# module covers what is left: Discord (Vesktop), Neovim and the JetBrains
# IDEs. Icons, Dolphin and Spotify have their own modules.
#
# Every *.dcol in ~/.local/share/wallbash/always is rendered on each wallpaper
# or theme change: the first line is `target[|command to run afterwards]`, the
# rest is copied with <wallbash_*> placeholders replaced by colours.
#
# Steam is left alone on purpose: its skins need an injector (Millennium) that
# breaks with Steam client updates.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cache = "${config.xdg.cacheHome}/hyde/wallbash";

  # Installs the generated editor scheme into every IntelliJ IDEA and Android
  # Studio config dir (one per version). Both read new schemes at startup.
  ideaInstall = pkgs.writeShellScript "wallbash-idea" ''
    for dir in "${config.xdg.configHome}"/JetBrains/*/ "${config.xdg.configHome}"/Google/AndroidStudio*/; do
      [ -d "$dir" ] || continue
      mkdir -p "$dir/colors"
      cp -f "${cache}/Wallbash.icls" "$dir/colors/Wallbash.icls"
    done
  '';
  # HyDE's VS Code theme extension. It watches the code.json palette that
  # wallbash renders and rewrites its own theme file, so colours change live.
  codeWallbash = pkgs.fetchurl {
    url = "https://github.com/HyDE-Project/code-wallbash/raw/152977b6a9623f3c647c29af3a75e622cfb5c1c2/release/Code_Wallbash.vsix";
    hash = "sha256-7OWxnfp7mtRaB+r4f5qiDEzPr2sP6YzJYIwniN9yuo8=";
  };
in
{
  # --- Discord (Vesktop) ---------------------------------------------------
  # HyDE's discord.dcol writes a recolour theme and copies it to Vesktop's
  # Quick CSS, but only when the settings folder exists, i.e. after the first
  # launch. Creating it up front themes the very first start as well.
  home.activation.vesktopQuickCss = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${config.xdg.configHome}/vesktop/settings"
  '';

  # --- Neovim --------------------------------------------------------------
  # A base16 palette for mini.base16, which themes the editor, treesitter and
  # LazyVim's plugins from 16 colours. Dark backgrounds come from the primary
  # colour, the syntax colours from the accent curves of the other three.
  xdg.dataFile."wallbash/always/forge-nvim.dcol".text = ''
    ${cache}/nvim-base16.lua
    return {
      base00 = "#<wallbash_pry1>",
      base01 = "#<wallbash_pry2>",
      base02 = "#<wallbash_1xa2>",
      base03 = "#<wallbash_1xa5>",
      base04 = "#<wallbash_1xa6>",
      base05 = "#<wallbash_1xa9>",
      base06 = "#<wallbash_txt1>",
      base07 = "#<wallbash_txt1>",
      base08 = "#<wallbash_2xa7>",
      base09 = "#<wallbash_3xa7>",
      base0A = "#<wallbash_4xa8>",
      base0B = "#<wallbash_1xa7>",
      base0C = "#<wallbash_3xa8>",
      base0D = "#<wallbash_2xa8>",
      base0E = "#<wallbash_4xa7>",
      base0F = "#<wallbash_2xa6>",
    }
  '';

  # A single plugin spec in the otherwise hand-managed LazyVim config.
  xdg.configFile."nvim/lua/plugins/wallbash.lua".text = ''
    -- Colours follow the wallpaper: HyDE writes the palette below on every
    -- change and running editors pick it up live. Falls back to tokyonight
    -- until the palette exists.
    local file = vim.fn.expand("${cache}/nvim-base16.lua")

    local function apply()
      local ok, palette = pcall(dofile, file)
      if ok and type(palette) == "table" then
        require("mini.base16").setup({ palette = palette })
        vim.g.colors_name = "wallbash"
      else
        vim.cmd.colorscheme("tokyonight")
      end
    end

    return {
      {
        "nvim-mini/mini.base16",
        lazy = false,
        priority = 1000,
        config = function()
          apply()
          local watcher = vim.uv.new_fs_event()
          if watcher then
            watcher:start(vim.fn.fnamemodify(file, ":h"), {}, vim.schedule_wrap(function(_, name)
              if name == "nvim-base16.lua" then
                apply()
              end
            end))
          end
        end,
      },
      -- LazyVim would set its own colorscheme after ours.
      { "LazyVim/LazyVim", opts = { colorscheme = function() end } },
    }
  '';

  # --- IntelliJ IDEA -------------------------------------------------------
  # An editor colour scheme on top of Darcula: only the surfaces (background,
  # gutter, current line, selection, caret) follow the wallpaper, so syntax
  # colours keep their tested contrast. Pick "Wallbash" once in
  # Settings > Editor > Color Scheme.
  xdg.dataFile."wallbash/always/forge-idea.dcol".text = ''
    ${cache}/Wallbash.icls|${ideaInstall}
    <scheme name="Wallbash" version="142" parent_scheme="Darcula">
      <colors>
        <option name="CARET_COLOR" value="<wallbash_1xa7>" />
        <option name="CARET_ROW_COLOR" value="<wallbash_pry2>" />
        <option name="GUTTER_BACKGROUND" value="<wallbash_pry1>" />
        <option name="INDENT_GUIDE" value="<wallbash_1xa2>" />
        <option name="LINE_NUMBERS_COLOR" value="<wallbash_1xa4>" />
        <option name="LINE_NUMBER_ON_CARET_ROW_COLOR" value="<wallbash_1xa8>" />
        <option name="SELECTION_BACKGROUND" value="<wallbash_1xa2>" />
        <option name="SELECTED_INDENT_GUIDE" value="<wallbash_1xa5>" />
        <option name="TEARLINE_COLOR" value="<wallbash_1xa1>" />
        <option name="RIGHT_MARGIN_COLOR" value="<wallbash_1xa1>" />
      </colors>
      <attributes>
        <option name="TEXT">
          <value>
            <option name="FOREGROUND" value="<wallbash_1xa9>" />
            <option name="BACKGROUND" value="<wallbash_pry1>" />
          </value>
        </option>
      </attributes>
    </scheme>
  '';

}
