-- The screensaver (forge-screensaver): one window per screen, fullscreen,
-- shown as it is: no animation, blur, shadow, dimming, border or rounding.
hl.window_rule({
	name = "forge_screensaver",
	match = { class = "^forge\\.screensaver$" },
	fullscreen = true,
	no_anim = true,
	no_blur = true,
	no_shadow = true,
	no_dim = true,
	border_size = 0,
	rounding = 0,
	opaque = true,
	opacity = "1.0 override 1.0 override",
})

-- The lock screen (forge-lock): if it fails while the session is locked,
-- another one (hyprlock) may take over instead of the "lock screen
-- crashed" screen.
hl.config({ misc = { allow_session_lock_restore = true } })

-- The screensaver's scenes on the desktop (forge-layer-run): the login
-- intro over everything, the ASCII wallpapers and the ASCII wallpaper
-- change behind the windows. They fade by themselves; no extra animation.
hl.layer_rule({ name = "forge_scenes", match = { namespace = "^forge-(intro|asciiwall|walltrans)$" }, no_anim = true })

-- The login intro (forge-screensaver intro on|off); a login within a
-- minute of the last session's end skips it.
-- At login also the ASCII wallpapers of the wallpaper picker, the first
-- time (in the background, slowly).
hl.on("hyprland.start", function()
	hl.exec_cmd("forge-screensaver intro")
	hl.exec_cmd("nice -n 19 forge-screensaver walls --missing")
end)
hl.on("hyprland.shutdown", function()
	os.execute("forge-screensaver intro --bye")
end)
