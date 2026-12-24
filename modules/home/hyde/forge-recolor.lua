-- Applies the wallpaper colours just written by wallbash to Hyprland's
-- borders and group bars, in place. HyDE reloaded the whole configuration
-- for this after every wallpaper change, which re-ran every rule and could
-- make the screen hitch; this only touches the colours (same choices as
-- HyDE's dynamic.lua). Run with: hyprctl eval 'dofile(".../forge-recolor.lua")'
package.loaded["lua_state.colors"] = nil
local ok, c = pcall(require, "lua_state.colors")
if not ok or type(c) ~= "table" or not next(c) then
	return
end
local wallbash_mode = (hyde and hyde.config and hyde.config.wallbash and hyde.config.wallbash.mode) or "auto"
if wallbash_mode == "theme" then
	return
end
local function g(list)
	return { colors = list, angle = 45 }
end
local active, inactive = g({ c._pry4_rgba, c._4xa1_rgba }), g({ c._pry1_rgba, c._pry2_rgba })
hl.config({
	general = {
		col = {
			active_border = active,
			inactive_border = inactive,
			nogroup_border_active = active,
			nogroup_border = inactive,
		},
	},
	group = {
		groupbar = {
			col = {
				active = g({ c._pry3_rgba }),
				inactive = g({ c._pry1_rgba }),
				locked_active = g({ c._pry2_rgba }),
				locked_inactive = g({ c._pry4_rgba }),
			},
			text_color = "rgba(" .. c._txt3 .. "ee)",
			text_color_inactive = "rgba(" .. c._txt1 .. "ee)",
		},
		col = {
			border_active = g({ c._pry4_rgba, c._pry2_rgba }),
			border_inactive = g({ c._pry1_rgba, c._pry3_rgba }),
			border_locked_active = g({ c._txt3_rgba, c._txt4_rgba }),
			border_locked_inactive = g({ c._txt1_rgba, c._txt2_rgba }),
		},
	},
})
-- color.set.sh turned file watching off while it writes; the early call (made
-- before the other templates are written) leaves it off, the exit call turns
-- it back on
if not forge_recolor_early then
	hl.config({ misc = { disable_autoreload = false } })
end
forge_recolor_early = nil
