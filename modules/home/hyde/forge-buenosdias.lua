-- The first-login-of-the-day card (forge-buenosdias): small, floating in the
-- middle, above everything, closed by any key.
hl.window_rule({
	name = "forge_buenosdias",
	match = { class = "^forge-buenosdias$" },
	float = true,
	center = true,
	pin = true,
	dim_around = true,
})
