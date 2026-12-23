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

    -- Colour helpers: the wallpaper's four colours are often close in hue,
    -- which made every syntax colour the same pale tint. The syntax slots
    -- (base08-0F) get fixed hues instead, with the palette's lightness and a
    -- touch of the accent, so code stays readable on any wallpaper.
    local function rgb(h)
      return tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255
    end
    local function hex(r, g, b)
      local c = function(x) return math.floor(math.max(0, math.min(1, x)) * 255 + 0.5) end
      return string.format("#%02x%02x%02x", c(r), c(g), c(b))
    end
    local function hsl(h)
      local r, g, b = rgb(h)
      local mx, mn = math.max(r, g, b), math.min(r, g, b)
      local l = (mx + mn) / 2
      if mx == mn then return 0, 0, l end
      local d = mx - mn
      local s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
      local hue
      if mx == r then hue = (g - b) / d + (g < b and 6 or 0)
      elseif mx == g then hue = (b - r) / d + 2
      else hue = (r - g) / d + 4 end
      return hue * 60, s, l
    end
    local function from_hsl(h, s, l)
      local function f(n)
        local k = (n + h / 30) % 12
        local a = s * math.min(l, 1 - l)
        return l - a * math.max(-1, math.min(k - 3, 9 - k, 1))
      end
      return hex(f(0), f(8), f(4))
    end
    local function mix(a, b, t)
      local r1, g1, b1 = rgb(a)
      local r2, g2, b2 = rgb(b)
      return hex(r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t)
    end
    local function spread(p)
      local ah = hsl(p.base0D)
      local hues = { base08 = 355, base09 = 25, base0A = 45, base0B = 110, base0C = 175, base0D = 215, base0E = 285, base0F = 15 }
      for k, hue in pairs(hues) do
        local _, _, l = hsl(p[k])
        -- a fifth of the way towards the accent hue, the shorter way round
        local d = ((ah - hue + 540) % 360) - 180
        p[k] = from_hsl((hue + d * 0.2) % 360, 0.55, math.max(0.62, math.min(0.78, l)))
      end
      p.base01 = mix(p.base00, p.base05, 0.06) -- cursor line, gutter: just above the background
      p.base02 = mix(p.base00, p.base05, 0.16) -- selection
      return p
    end

    local function apply()
      local ok, palette = pcall(dofile, file)
      if ok and type(palette) == "table" then
        require("mini.base16").setup({ palette = spread(palette) })
        vim.g.colors_name = "wallbash"
        for _, g in ipairs({ "LineNr", "SignColumn", "FoldColumn", "CursorLineNr", "CursorLineSign" }) do
          vim.api.nvim_set_hl(0, g, vim.tbl_extend("force", vim.api.nvim_get_hl(0, { name = g }), { bg = "NONE" }))
        end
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
