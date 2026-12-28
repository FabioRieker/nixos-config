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
