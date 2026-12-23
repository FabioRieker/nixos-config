-- forge motion: short, decelerating animations. Windows settle in about
-- 250 ms, workspaces slide in 300 ms, fades take 200 ms; nothing bounces or
-- overshoots. Selected by default on this machine; any other preset can be
-- picked from HyDE's animation menu.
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
