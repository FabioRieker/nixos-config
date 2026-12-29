-- Text-mode pieces (modules/home/ascii.nix): the system monitor, the
-- shortcuts overlay, the screenshot flash and the session menu prototype.

-- SUPER+SHIFT+Escape: the system monitor (CTRL+SHIFT+Escape stays HyDE's).
hl.bind("SUPER + SHIFT + Escape", hl.dsp.exec_cmd("forge-sysmon"), {
	description = "[Utilities] monitor del sistema (btop)",
})
hl.window_rule({ name = "forge_sysmon", match = { class = "^forge-sysmon$" }, float = true, center = true })

-- SUPER+SHIFT+H: every shortcut on one screen (SUPER+H stays HyDE's list).
-- Holding Super alone shows it too after `forge-atajos hold-on`.
hl.bind("SUPER + SHIFT + H", hl.dsp.exec_cmd("forge-atajos"), {
	description = "[Utilities] atajos de teclado",
})
hl.window_rule({ name = "forge_atajos", match = { class = "^forge-atajos(-hold)?$" }, float = true, center = true, dim_around = true })
-- the held one takes no keys: Super+key combos keep working under it
hl.window_rule({ name = "forge_atajos_hold", match = { class = "^forge-atajos-hold$" }, no_focus = true, no_anim = true })

-- The screenshot flash: over the whole screen, see-through, never focused,
-- drawn as it is.
hl.window_rule({
	name = "forge_shotfx",
	match = { class = "^forge-shotfx$" },
	float = true,
	move = "0 0",
	pin = true,
	no_focus = true,
	no_anim = true,
	no_blur = true,
	no_shadow = true,
	no_dim = true,
	border_size = 0,
	rounding = 0,
	opacity = "1.0 override 1.0 override",
})

-- The session menu (forge-powermenu, a prototype): full screen, drawn as it
-- is, its own fade instead of the compositor's.
hl.window_rule({
	name = "forge_powermenu",
	match = { class = "^forge-powermenu$" },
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
