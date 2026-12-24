-- forge motion: short, decelerating animations that never bounce.
--   windows    open 200 ms (scale from 88 % + fade), close 140 ms, move 200 ms
--   workspaces slide with a fade, 250 ms; the special workspace (the drop-down
--   terminal) slides down from the top
--   menus, notifications, popovers, the power menu: fade + a slight scale,
--   150 ms in, 120 ms out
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
	local scale = (hyde and hyde.config and hyde.config.anim and tonumber(hyde.config.anim.duration_scale)) or 1
	if scale <= 0 then
		scale = 1
	end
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
anim("windowsIn", 2.0, "forge_out", "popin 88%")
anim("windowsOut", 1.4, "forge_in", "popin 90%")
anim("windowsMove", 2.0, "forge_out", "slide")
anim("layersIn", 1.5, "forge_out", "popin 94%")
anim("layersOut", 1.2, "forge_in", "popin 96%")
anim("fadeIn", 1.8, "forge_soft")
anim("fadeOut", 1.3, "forge_in")
anim("fadeSwitch", 1.6, "forge_soft")
anim("fadeShadow", 1.6, "forge_soft")
anim("fadeDim", 2.0, "forge_soft")
anim("fadeLayersIn", 1.5, "forge_soft")
anim("fadeLayersOut", 1.2, "forge_in")
anim("fadePopupsIn", 1.2, "forge_soft")
anim("fadePopupsOut", 1.0, "forge_in")
anim("fadeDpms", 3.0, "forge_inout")
anim("border", 2.5, "forge_soft")
anim("borderangle", 6.0, "forge_inout", "once")
anim("workspaces", 2.5, "forge_out", "slidefade 20%")
anim("specialWorkspace", 2.5, "forge_out", "slidevert")
anim("zoomFactor", 3.0, "forge_out")
anim("monitorAdded", 3.0, "forge_out")

return animation
