-- Desktop settings owned by the NixOS configuration (modules/home/hyde.nix).
-- Loaded after HyDE's defaults and the active theme, so these win.

-- Input: Spanish layout.
hl.config({ input = { kb_layout = "es" } })

-- Display. A 34" 3440x1440 panel is about 110 PPI: at scale 1 text is tiny
-- from a normal seating distance. 1.25 gives a 2752x1152 logical desktop (both
-- whole numbers, so nothing lands between pixels). "highrr" picks the highest
-- refresh rate: some monitors advertise a 50 Hz mode as preferred.
hl.monitor({ output = "", mode = "highrr", position = "auto", scale = 1.25 })

-- X11 apps (Steam, games through Proton, some IDEs) are not scaled by the
-- compositor: they stay sharp and see the real 3440x1440 mode, so games run
-- at native resolution. Their UI is enlarged by the toolkits instead (Xft.dpi
-- below, STEAM_FORCE_DESKTOPUI_SCALING).
hl.config({ xwayland = { force_zero_scaling = true } })
hl.env("STEAM_FORCE_DESKTOPUI_SCALING", "1.25")
hl.on("hyprland.start", function()
	hl.exec_cmd("sh -c 'printf \"Xft.dpi: 120\\n\" | xrdb -merge'")
end)

-- Geometry shared by every theme: gaps sized for an ultrawide, one corner
-- radius everywhere (rofi and the bar read it back from Hyprland), a soft
-- shadow for depth instead of heavy borders.
hl.config({
	general = {
		gaps_in = 5,
		gaps_out = 12,
		border_size = 2,
	},
	decoration = {
		rounding = 12,
		rounding_power = 2.6,
		active_opacity = 1.0,
		dim_inactive = false,
		shadow = {
			enabled = true,
			range = 24,
			render_power = 3,
			offset = "0 6",
			color = "rgba(0a0a0f70)",
			color_inactive = "rgba(0a0a0f40)",
		},
		blur = {
			enabled = true,
			size = 7,
			passes = 3,
			noise = 0.015,
			contrast = 1.0,
			brightness = 1.0,
			vibrancy = 0.18,
			popups = true,
		},
	},
	misc = {
		disable_hyprland_logo = true,
		disable_splash_rendering = true,
		animate_manual_resizes = false,
	},
})

-- Apps: open Dolphin for SUPER+E without asking the MIME database, which
-- may point directories at an IDE.
hyde.config.app.explorer = "hyde-shell app -- dolphin"

-- Wallpaper changes: a short cross-fade at the monitor's refresh rate.
hl.env("wallFramerate", "144")
hl.env("wallTransDuration", "0.45")
hl.env("WALLPAPER_AWWW_TRANSITION_DEFAULT", "fade")

-- SUPER+H: an easier key for the keybinding list (SUPER+/ still works).
hl.bind("SUPER + H", hl.dsp.exec_cmd(hyde.sh.menu.binds()), {
	description = "[Launcher|Rofi menus] keybindings hint",
})

-- SUPER+SHIFT+W: wallpapers by category, then a grid (forge-wallpicker).
-- SUPER+ALT+Left/Right still step through all of them.
hl.bind("SUPER + SHIFT + W", hl.dsp.exec_cmd("forge-wallpicker"), {
	description = "[Theming and Wallpaper] select a global wallpaper",
})

-- Bar popovers (forge-pop, eww): the bubble is blurred like the bar, and
-- ignore_alpha keeps the blur off the transparent shadow margin around it.
-- Escape closes them; the full-screen click catcher behind is not animated.
hl.layer_rule({ name = "forge_pop_blur", match = { namespace = "^forge-pop$" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ name = "forge_pop_closer", match = { namespace = "^forge-pop-closer$" }, no_anim = true })
hl.define_submap("forgepop", function()
	hl.bind("Escape", hl.dsp.exec_cmd("forge-pop close"))
end)

-- Run the chosen animation preset again: HyDE loads it with require, which is
-- cached, so after a config reload its hl.animation calls would be skipped
-- and Hyprland's defaults would come back.
pcall(dofile, (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/hyde/lua_state/animations.lua")

-- Notifications: swaync (a panel with history, click or swipe to dismiss)
-- instead of dunst, started the same way under HyDE's unit name.
hyde.config.start.notifications = (hyde.config.start.notifications or ""):gsub("%-%- dunst$", "-- swaync")
hl.layer_rule({ name = "forge_swaync_blur", match = { namespace = "^swaync-control-center$" }, blur = true, ignore_alpha = 0.5 })
hl.bind("SUPER + N", hl.dsp.exec_cmd("swaync-client -t -sw"), {
	description = "[Utilities] notification centre",
})
