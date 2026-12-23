-- forge motion: short, decelerating animations that never bounce.
--   windows   open 280 ms (scale from 88 % + fade), close 180 ms, move 250 ms
--   workspaces slide with a fade, 300 ms; the special workspace slides down
--   menus, notifications, the power menu: fade + a slight scale, 200 ms
--   borders: colour cross-fade and one sweep of the gradient on focus
-- Nothing loops, so a fullscreen game draws no animation frames.
local animation = {
	name = "Forge",
	icon = "",
	description = "Quick, decelerating motion without overshoot",
}

if not hl then
	return animation
end

-- HyDE scales every duration by this factor (1 unless changed in its config).
local function d(ds)
	local scale = (hyde and hyde.config and hyde.config.anim and hyde.config.anim.duration_scale) or 1
	return ds * scale
end

hl.curve("forge_out", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } }) -- easeOutQuint
hl.curve("forge_soft", { type = "bezier", points = { { 0.25, 1 }, { 0.5, 1 } } }) -- easeOutQuart, for fades
hl.curve("forge_inout", { type = "bezier", points = { { 0.65, 0 }, { 0.35, 1 } } }) -- easeInOutCubic
hl.curve("forge_in", { type = "bezier", points = { { 0.55, 0 }, { 1, 0.45 } } }) -- easeInCirc, for exits
hl.curve("linear", { type = "bezier", points = { { 0, 0 }, { 1, 1 } } })

local function anim(leaf, speed, bezier, style)
	hl.animation({ leaf = leaf, enabled = true, speed = d(speed), bezier = bezier, style = style })
end

-- speed is in tenths of a second
anim("windowsIn", 2.8, "forge_out", "popin 88%")
anim("windowsOut", 1.8, "forge_in", "popin 90%")
anim("windowsMove", 2.5, "forge_out", "slide")
anim("layersIn", 2.0, "forge_out", "popin 94%")
anim("layersOut", 1.5, "forge_in", "popin 96%")
anim("fadeIn", 2.2, "forge_soft")
anim("fadeOut", 1.6, "forge_in")
anim("fadeSwitch", 2.0, "forge_soft")
anim("fadeShadow", 2.0, "forge_soft")
anim("fadeDim", 2.5, "forge_soft")
anim("fadeLayersIn", 2.0, "forge_soft")
anim("fadeLayersOut", 1.4, "forge_in")
anim("fadePopupsIn", 1.5, "forge_soft")
anim("fadePopupsOut", 1.2, "forge_in")
anim("fadeDpms", 3.0, "forge_inout")
anim("border", 3.0, "forge_soft")
anim("borderangle", 6.0, "forge_inout", "once")
anim("workspaces", 3.0, "forge_out", "slidefade 15%")
anim("specialWorkspace", 2.8, "forge_out", "slidefadevert 20%")
anim("zoomFactor", 3.0, "forge_out")
anim("monitorAdded", 3.0, "forge_out")

return animation
end

-- HyDE scales every duration by this factor (1 unless changed in its config).
local function d(ds)
	local scale = (hyde and hyde.config and hyde.config.anim and hyde.config.anim.duration_scale) or 1
	return ds * scale
end

hl.curve("forge_out", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } }) -- ease-out quint
hl.curve("forge_inout", { type = "bezier", points = { { 0.65, 0 }, { 0.35, 1 } } })
hl.curve("forge_in", { type = "bezier", points = { { 0.55, 0 }, { 1, 0.45 } } })
hl.curve("linear", { type = "bezier", points = { { 0, 0 }, { 1, 1 } } })

-- speed is in tenths of a second
hl.animation({ leaf = "windowsIn", enabled = true, speed = d(2.6), bezier = "forge_out", style = "popin 92%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = d(1.8), bezier = "forge_in", style = "popin 92%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = d(2.6), bezier = "forge_out", style = "slide" })
hl.animation({ leaf = "layersIn", enabled = true, speed = d(2.2), bezier = "forge_out", style = "popin 96%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = d(1.6), bezier = "forge_in", style = "fade" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = d(2), bezier = "forge_out" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = d(1.6), bezier = "forge_in" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = d(2), bezier = "forge_out" })
hl.animation({ leaf = "fadeShadow", enabled = true, speed = d(2), bezier = "forge_out" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = d(2), bezier = "forge_out" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = d(2), bezier = "forge_out" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = d(1.6), bezier = "forge_in" })
hl.animation({ leaf = "fadePopupsIn", enabled = true, speed = d(1.6), bezier = "forge_out" })
hl.animation({ leaf = "fadePopupsOut", enabled = true, speed = d(1.2), bezier = "forge_in" })
hl.animation({ leaf = "fadeDpms", enabled = true, speed = d(3), bezier = "forge_inout" })
hl.animation({ leaf = "border", enabled = true, speed = d(3), bezier = "forge_out" })
hl.animation({ leaf = "borderangle", enabled = false })
hl.animation({ leaf = "workspaces", enabled = true, speed = d(3), bezier = "forge_out", style = "slide" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = d(2.6), bezier = "forge_out", style = "slidevert" })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = d(3), bezier = "forge_out" })

return animation
