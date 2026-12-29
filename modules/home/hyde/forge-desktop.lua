-- Desktop settings owned by the NixOS configuration (modules/home/hyde.nix).
-- Loaded after HyDE's defaults and the active theme, so these win.

-- Input: Spanish layout.
hl.config({ input = { kb_layout = "es" } })

-- Display. The monitor (3440x1440) is about 110 PPI. It runs at scale 1, so
-- every surface (including GTK3 ones like the bar, which cannot draw at a
-- fractional scale) maps pixel for pixel and stays sharp. Text is made about
-- 10 % larger by the toolkits instead (GTK text scaling, Qt and X11 DPI) and
-- the desktop's own panels are sized for it.
-- "highrr" picks the highest refresh rate: some monitors advertise a 50 Hz
-- mode as preferred. The main screen is pinned at 0x0: with "auto" it moved
-- aside whenever another output (a headless one, a TV) appeared, and the bar,
-- popovers and hot corners went with it.
hl.monitor({ output = "DP-1", mode = "highrr", position = "0x0", scale = 1 })
hl.monitor({ output = "", mode = "highrr", position = "auto", scale = 1 })

-- X11 apps (Steam, games through Proton, some IDEs) see the real 3440x1440
-- mode; their UI is enlarged by Xft.dpi (106 = 96 x 1.1) and Steam's own
-- setting, Qt apps by QT_FONT_DPI.
hl.config({ xwayland = { force_zero_scaling = true } })
hl.env("STEAM_FORCE_DESKTOPUI_SCALING", "1.1")
hl.env("QT_FONT_DPI", "106")
hl.on("hyprland.start", function()
	hl.exec_cmd("sh -c 'printf \"Xft.dpi: 106\\n\" | xrdb -merge'")
end)

-- Pointer a size up from HyDE's 24, in step with the text (GTK apps read the
-- same size from dconf, see hyde.nix).
if hyde and hyde.config and hyde.config.ui then
	hyde.config.ui.cursor_size = 28
	hl.exec_cmd("hyprctl setcursor " .. hyde.config.ui.cursor_theme .. " 28")
end

-- Geometry shared by every theme: gaps sized for a wide screen, one corner
-- radius everywhere (rofi and the bar read it back from Hyprland), a soft
-- shadow for depth instead of heavy borders.
hl.config({
	general = {
		gaps_in = 6,
		gaps_out = 13,
		border_size = 2,
	},
	decoration = {
		rounding = 13,
		rounding_power = 2.6,
		-- Every window is a little see-through, the ones not in use more,
		-- so the one in use stands out (HyDE's 0.75 washed out text on a
		-- busy wallpaper). Fullscreen windows, games, video, pictures and
		-- video sites in Zen stay solid (rules below).
		active_opacity = 0.85,
		inactive_opacity = 0.60,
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
			size = 8,
			passes = 3,
			noise = 0.02,
			contrast = 1.0,
			brightness = 1.0,
			vibrancy = 0.25,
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

-- The keybinding hint (SUPER+H) lines keys and descriptions up in columns,
-- which only works in a monospaced font.
hl.env("ROFI_KEYBIND_HINT_FONT", "JetBrainsMono Nerd Font")

-- Wallpaper changes: the new picture grows from where the click was, in
-- 0.7 s at a steady 60 fps (awww draws on the CPU; 144 at 3440x1440 dropped
-- frames and looked choppy). A cross-fade over a busy picture barely showed.
hl.env("wallFramerate", "60")
hl.env("wallTransDuration", "0.7")
hl.env("WALLPAPER_AWWW_TRANSITION_DEFAULT", "grow")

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
hl.layer_rule({ name = "forge_pop_blur", match = { namespace = "^forge-pop$" }, blur = true, ignore_alpha = 0.5, animation = "popin 96%" })
-- the colour cross-fade's still of the screen appears at once (forge-crossfade)
hl.layer_rule({ name = "forge_crossfade", match = { namespace = "^forge-crossfade$" }, no_anim = true })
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
-- Network and Bluetooth have their own pills and popovers in the bar, so
-- the applets' tray icons would only repeat them. nm-applet is not started
-- (wired, and nm-connection-editor opens from the popover); blueman-applet
-- still runs for pairing prompts, with its tray icon turned off (hyde.nix).
hyde.config.start.applet_network_manager = ""
hl.layer_rule({ name = "forge_swaync_blur", match = { namespace = "^swaync-(control-center|notification-window)$" }, blur = true, ignore_alpha = 0.5 })
hl.bind("SUPER + N", hl.dsp.exec_cmd("swaync-client -t -sw"), {
	description = "[Utilities] notification centre",
})

-- Keys. HyDE actions that had the keys below are moved, not lost:
--   SUPER+ALT+1..0   move window silently -> SUPER+CTRL+1..0
--   SUPER+G          toggle group         -> SUPER+CTRL+G
--   SUPER+SHIFT+S    move to scratchpad   -> SUPER+CTRL+SHIFT+S
--   F12              volume up            -> SUPER+F12 (the media keys still work)
for i = 1, 10 do
	hl.bind("SUPER + CONTROL + " .. ((i == 10) and 0 or i), hl.dsp.window.move({ workspace = i, follow = false }), {
		description = "[Workspaces|Move window (Don't follow)] move focused window to workspace " .. i,
	})
end
hl.bind("SUPER + CONTROL + G", hl.dsp.group.toggle(), { description = "[Window Management] toggle group" })
hl.bind("SUPER + CONTROL + SHIFT + S", hl.dsp.window.move({ workspace = "special" }), {
	description = "[Workspaces|Navigation|Special workspace] move focused window to scratchpad",
})
hl.bind("SUPER + F12", hl.dsp.exec_cmd("forge-osd up"), {
	description = "[Hardware Controls|Audio] increase volume",
	locked = true,
	repeating = true,
})

-- Optional, untracked additions for this machine (README, "Optional local
-- modules"): ~/.config/hypr/forge/local.lua may return { apps = fn, homes = fn },
-- each called with the table below so it can add or reorder entries.
local extra = {}
do
	local f = loadfile((os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/forge/local.lua")
	if f then
		local ok, t = pcall(f)
		if ok and type(t) == "table" then
			extra = t
		end
	end
end

-- SUPER+ALT+1..9: your apps. Focus the app's window if it has one (on any
-- workspace), start it if not.
local apps = {
	{ "Zen", "^zen", "zen-beta" },
	{ "kitty", "^kitty$", "kitty" },
	{ "Dolphin", "dolphin", "dolphin" },
	{ "IntelliJ IDEA", "jetbrains-idea", "gtk-launch intellij-idea" },
	{ "Vesktop", "^vesktop$", "vesktop" },
	{ "Steam", "^steam$", "steam" },
	{ "OBS", "obs", "obs" },
}
if extra.apps then
	pcall(extra.apps, apps)
end
for i, app in ipairs(apps) do
	hl.bind("SUPER + ALT + " .. i, hl.dsp.exec_cmd("forge-raise '" .. app[2] .. "' " .. app[3]), {
		description = "[Launcher|Apps] open or focus " .. app[1],
	})
end

-- F12 (and HyDE's SUPER+ALT+T): the drop-down terminal. A fullscreen
-- window keeps its F12 (Steam's screenshot key in games).
hl.window_rule({
	name = "forge_dropterm",
	match = { class = "^forge-dropterm$" },
	float = true,
	workspace = "special:dropterm silent",
})
hl.unbind("F12")
hl.bind("F12", hl.dsp.exec_cmd("forge-dropterm"), { description = "[Launcher|Apps] drop-down terminal" })
hl.bind("SUPER + ALT + T", hl.dsp.exec_cmd("forge-dropterm --force"), {
	description = "[Launcher|Apps] drop-down terminal",
})

-- Search, games, screenshots and recording.
hl.bind("SUPER + SPACE", hl.dsp.exec_cmd("forge-spotlight"), {
	description = "[Launcher|Rofi menus] search apps, files, sums and the web",
})
-- SUPER+A opens the app menu in the style picked with SUPER+SHIFT+A
-- (Launchpad grid by default).
hl.unbind("SUPER + A")
hl.bind("SUPER + A", hl.dsp.exec_cmd("hyde-shell rofilaunch d"), {
	description = "[Launcher|Rofi menus] app menu (style: SUPER+SHIFT+A)",
})
-- SUPER+V: clipboard history with previews and image thumbnails.
hl.unbind("SUPER + V")
hl.bind("SUPER + V", hl.dsp.exec_cmd("forge-clip"), { description = "[Launcher|Rofi menus] clipboard history" })
hl.bind("SUPER + G", hl.dsp.exec_cmd("forge-games"), { description = "[Launcher|Apps] game library" })
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd("forge-shot area"), {
	description = "[Utilities] screenshot an area and annotate it",
})
hl.bind("Print", hl.dsp.exec_cmd("forge-shot full"), { description = "[Utilities] screenshot the whole screen" })
-- Recording: SUPER+ALT+R starts (after a 3-2-1 count that Escape cancels)
-- and stops; it also stops from the bar's red dot, the notification and the
-- control centre. SUPER+SHIFT+R stays HyDE's wallbash mode menu.
hl.bind("SUPER + ALT + R", hl.dsp.exec_cmd("forge-shot record"), {
	description = "[Utilities] start or stop screen recording",
})
hl.define_submap("forgerec", function()
	hl.bind("Escape", hl.dsp.exec_cmd("forge-shot cancel"))
end)

-- Game mode: SUPER+F1, HyDE's SUPER+ALT+G, the control centre, or on its
-- own when a game goes fullscreen (forge-gamemode watch).
hl.bind("SUPER + F1", hl.dsp.exec_cmd("forge-gamemode toggle"), { description = "[Utilities] game mode" })
hl.bind("SUPER + SHIFT + F1", hl.dsp.exec_cmd("forge-gamemode hud"), {
	description = "[Utilities] in-game performance overlay (MangoHud)",
})
hl.bind("SUPER + F2", hl.dsp.exec_cmd("forge-focus toggle"), { description = "[Utilities] study mode (timer, no distractions)" })
hl.bind("SUPER + ALT + G", hl.dsp.exec_cmd("forge-gamemode toggle"), { description = "[Utilities] game mode" })
-- Headphones: EQ -> crossfeed -> virtual surround -> no processing
-- (forge-audio); the EQ profile is picked in the sound popover.
hl.bind("SUPER + F3", hl.dsp.exec_cmd("forge-audio toggle"), {
	description = "[Hardware Controls|Audio] headphones: EQ, crossfeed, surround or plain",
})

-- Volume, microphone and lock keys show an on-screen indicator (forge-osd).
local function osd(key, action, what, extra)
	local opts = { description = "[Hardware Controls|Audio] " .. what, locked = true }
	for k, v in pairs(extra or {}) do
		opts[k] = v
	end
	hl.bind(key, hl.dsp.exec_cmd("forge-osd " .. action), opts)
end
osd("XF86AudioRaiseVolume", "up", "increase volume", { repeating = true })
osd("XF86AudioLowerVolume", "down", "decrease volume", { repeating = true })
osd("XF86AudioMute", "mute", "un/mute output")
osd("XF86AudioMicMute", "mic", "un/mute microphone")
osd("F11", "down", "decrease volume", { repeating = true })
osd("F10", "mute", "un/mute output")
hl.layer_rule({ name = "forge_osd", match = { namespace = "^swayosd$" }, animation = "popin 90%", blur = true, ignore_alpha = 0.5 })
hl.bind("Caps_Lock", hl.dsp.exec_cmd("forge-osd caps"), { release = true, non_consuming = true, locked = true })
hl.bind("Num_Lock", hl.dsp.exec_cmd("forge-osd num"), { release = true, non_consuming = true, locked = true })

-- With the session: the dock, the indicators, the game-mode watcher, the
-- music spectrum if it is on (forge-visualizer), the day's first greeting
-- (forge-buenosdias), the
-- animated wallpaper's pause watcher (forge-wallpause), and
-- the apps from last time if that is turned on (forge-session). The open
-- apps are written down when Hyprland exits (and every 2 minutes).
hl.on("hyprland.start", function()
	hl.exec_cmd("forge-dock start")
	hl.exec_cmd("forge-osd start")
	hl.exec_cmd("systemctl --user start forge-switcher.service")
	hl.exec_cmd("systemctl --user restart forge-corners.service")
	hl.exec_cmd("forge-gamemode watch")
	hl.exec_cmd("forge-wallpause watch")
	hl.exec_cmd("forge-visualizer start")
	hl.exec_cmd("forge-buenosdias start")
	hl.exec_cmd("forge-session restore")
end)
-- An animated wallpaper is drawn on one screen; when a screen comes back
-- (switched off and on, another input) the video starts on it again.
hl.on("monitor.added", function()
	hl.exec_cmd("forge-wallapply --restore")
end)
hl.on("hyprland.shutdown", function()
	os.execute("forge-session save")
end)

-- Inactive windows dim slightly, so the focused one stands out.
hl.config({ decoration = { dim_inactive = true, dim_strength = 0.08 } })

-- Menus and panels move the same way (curves from forge-motion.lua): the
-- launcher and search grow from the centre, the notification panel and its
-- cards slide in from the right, the dock rises from the bottom.
-- the wallpaper picker is a translucent panel: blur what is behind it
hl.layer_rule({ name = "forge_wallpicker_blur", match = { namespace = "^forge-wallpicker$" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ name = "forge_rofi_anim", match = { namespace = "^rofi$" }, animation = "popin 92%" })
hl.layer_rule({ name = "forge_swaync_anim", match = { namespace = "^swaync-(control-center|notification-window)$" }, animation = "slide right" })
hl.layer_rule({ name = "forge_dock_anim", match = { namespace = "^nwg-dock$" }, animation = "slide bottom" })

-- After a config reload (a theme change) game mode stays lean.
hl.exec_cmd("forge-gamemode reapply")

-- Each app on its own workspace: opening one takes you there. kitty and
-- Dolphin open where you are. Dialogs float centred (HyDE's rules plus any
-- window that says it is modal); picture-in-picture stays small and on top
-- in the bottom-right corner.
local homes = {
	{ "zen", "^zen-beta$", 1 },
	{ "code", "^(jetbrains-.*|VSCodium|codium|DBeaver|Postman|postman|com\\.oracle\\.javafx\\.scenebuilder.*)$", 3 },
	{ "chat", "^(vesktop|Vesktop)$", 4 },
	{ "games", "^(steam|heroic|net\\.davidotek\\.pupgui2|lutris|net\\.lutris\\.Lutris|steam_app_[0-9]+|gamescope)$", 5 },
	{ "obs", "^(com\\.obsproject\\.Studio|obs)$", 6 },
	{ "music", "^(spotify|Spotify)$", 7 },
	{ "notes", "^(obsidian|md\\.obsidian\\.Obsidian)$", 9 },
	{ "torrents", "^(org\\.qbittorrent\\.qBittorrent|qbittorrent)$", 10 },
}
if extra.homes then
	pcall(extra.homes, homes)
end
for _, h in ipairs(homes) do
	hl.window_rule({ name = "forge_home_" .. h[1], match = { class = h[2] }, workspace = tostring(h[3]) })
end
hl.window_rule({ name = "forge_modal", match = { modal = true }, float = true, center = true })
hl.window_rule({
	name = "forge_pip",
	match = { title = "^([Pp]icture[- ]?[Ii]n[- ]?[Pp]icture)$" },
	float = true,
	pin = true,
	opaque = true,
	size = "(monitor_w*0.22) (monitor_w*0.22*0.5625)",
	move = "(monitor_w-monitor_w*0.22-13) (monitor_h-monitor_w*0.22*0.5625-13)",
})
-- Small settings windows open centred at a usable size, not in a corner.
hl.window_rule({
	name = "forge_settings_dialogs",
	match = { class = "^(org.pulseaudio.pavucontrol|pavucontrol|nm-connection-editor|blueman-manager|nwg-look)$" },
	float = true,
	size = "990 704",
	center = true,
})

-- Games: fullscreen games go straight to the screen (no compositing copy),
-- may tear instead of waiting a frame (lowest latency), and variable refresh
-- is used for fullscreen games when the monitor offers it (this one reports
-- no VRR through the virtual machine, so that setting is idle for now).
hl.config({
	render = { direct_scanout = 2 },
	general = { allow_tearing = true },
	misc = { vrr = 2 },
})
hl.window_rule({
	name = "forge_games_tearing",
	match = { class = "^(steam_app_[0-9]+|gamescope)$" },
	immediate = true,
	opaque = true,
})

-- Never see-through, focused or not: video, pictures, games (Steam, gamescope,
-- Windows games through Wine from Lutris or Heroic), picture-in-picture,
-- and fullscreen windows.
local solid = "1.0 override 1.0 override"
hl.window_rule({
	name = "forge_video",
	match = { class = "^(vlc|mpv|umpv|io.github.celluloid_player.Celluloid|org.kde.haruna|org.gnome.Totem|org.kde.gwenview)$" },
	opaque = true,
	opacity = solid,
})
hl.window_rule({
	name = "forge_games_solid",
	match = { class = "^(steam_app_[0-9]+|gamescope|.*\\.exe|steam_proton|wine)$" },
	opaque = true,
	opacity = solid,
})
hl.window_rule({ name = "forge_pip_solid", match = { title = "^([Pp]icture[- ]?[Ii]n[- ]?[Pp]icture)$" }, opacity = solid })
hl.window_rule({ name = "forge_fullscreen_solid", match = { fullscreen = true }, opaque = true, opacity = solid })
-- Zen: see-through like the rest, but solid while a video site is open
-- (the rule follows the window title as it changes)
hl.window_rule({
	name = "forge_zen_video_solid",
	match = { class = "^zen-beta$", title = ".*( - YouTube|Netflix|Prime Video|Twitch|Disney\\+|Crunchyroll| Max) — .*" },
	opacity = solid,
})
-- kitty draws its own see-through background (kitty/hyde.conf) and keeps
-- its text solid, so the focused one is not dimmed on top; one not in use
-- fades like every other window
hl.window_rule({
	name = "forge_kitty_own_glass",
	match = { class = "^(kitty|forge-dropterm)$" },
	opacity = "1.0 override 0.70 override",
})

-- ALT+TAB: hyprshell's switcher, a card for each window (hold ALT, TAB /
-- SHIFT+TAB to move, let go to switch). SUPER+TAB is its overview (every
-- workspace and window), also on the top-left hot corner; it replaces
-- HyDE's rofi window list there. SUPER+` stays as hyprshell's own key.
hl.layer_rule({ name = "forge_hyprshell", match = { namespace = "^hyprshell" }, animation = "popin 94%", blur = true, ignore_alpha = 0.4, dim_around = true })

-- Text from the screen: pick an area, its text goes to the clipboard.
-- SUPER+SHIFT+O ("OCR"): SUPER+SHIFT+T stays HyDE's theme picker.
hl.bind("SUPER + SHIFT + O", hl.dsp.exec_cmd("forge-ocr"), { description = "[Utilities] copy the text in an area" })

-- Spotlight (SUPER+Space) drops in from above, over a blurred background.
hl.layer_rule({ name = "forge_spotlight", match = { namespace = "^forge-spotlight$" }, animation = "popin 94%", blur = true, ignore_alpha = 0.3 })
hl.bind("SUPER + TAB", hl.dsp.exec_cmd("forge-switcher overview"), {
	description = "[Window Management] overview of every window",
})

-- SUPER+Q only closes the window; apps with a tray icon keep running.
-- SUPER+SHIFT+Q quits the focused app completely (games: window only).
hl.bind("SUPER + SHIFT + Q", hl.dsp.exec_cmd("forge-quit"), {
	description = "[Window Management] quit the focused app completely",
})
