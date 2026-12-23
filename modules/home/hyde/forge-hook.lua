-- Loads the Hyprland snippets that the NixOS configuration writes to
-- ~/.config/hypr/forge/, in name order. ~/.config/hypr/hyprland.lua runs this
-- file last, so the snippets override HyDE's defaults and the user's settings.
--
--   *.lua   run as they are (full Lua API).
--   *.conf  small hyprlang subset, for snippets written by other modules:
--           bind[l|e|r] = MODS, KEY, exec, CMD   unbind = MODS, KEY
--           bindd = MODS, KEY, DESCRIPTION, exec, CMD (shown in SUPER+H)
--           exec-once = CMD   exec = CMD   env = NAME,VALUE   source = FILE
--
-- Each file runs on its own, so a broken snippet cannot take the session down;
-- its error is shown as a notification instead.
do
	local function quote(s)
		return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
	end
	local function warn(title, msg)
		hl.exec_cmd("notify-send -u critical " .. quote("forge: " .. title) .. " " .. quote(msg))
	end
	local function trim(s)
		return (s:gsub("^%s+", ""):gsub("%s+$", ""))
	end

	local bind_flags = { l = "locked", e = "repeating", r = "release" }

	local function combo(mods, key)
		local parts = {}
		for mod in mods:gmatch("[^%s_+]+") do
			table.insert(parts, mod:upper())
		end
		table.insert(parts, key)
		return table.concat(parts, " + ")
	end

	local function load_conf(path, depth)
		local file = io.open(path, "r")
		if not file then
			return
		end
		for raw in file:lines() do
			local line = trim(raw)
			local keyword, value = line:match("^([%w_-]+)%s*=%s*(.*)$")
			if line == "" or line:sub(1, 1) == "#" then
				-- blank or comment
			elseif keyword == "source" and depth < 4 then
				load_conf(value, depth + 1)
			elseif keyword == "env" then
				local name, val = value:match("^([^,]+),%s*(.*)$")
				hl.env(trim(name), val)
			elseif keyword == "exec-once" then
				hl.on("hyprland.start", function()
					hl.exec_cmd(value)
				end)
			elseif keyword == "exec" then
				hl.exec_cmd(value)
			elseif keyword == "unbind" then
				local mods, key = value:match("^([^,]*),%s*([^,]+)$")
				hl.unbind(combo(mods, trim(key)))
			elseif keyword and keyword:match("^bind%a*$") then
				local flags = keyword:sub(5)
				local mods, key, desc, dispatcher, arg
				if flags:find("d", 1, true) then
					mods, key, desc, dispatcher, arg = value:match("^([^,]*),%s*([^,]+),%s*([^,]+),%s*([^,]+),?%s*(.*)$")
				else
					mods, key, dispatcher, arg = value:match("^([^,]*),%s*([^,]+),%s*([^,]+),?%s*(.*)$")
				end
				local opts = { description = desc and trim(desc) or nil }
				for flag in flags:gsub("d", ""):gmatch(".") do
					if not bind_flags[flag] then
						error("unsupported bind flag '" .. flag .. "' in: " .. line)
					end
					opts[bind_flags[flag]] = true
				end
				if trim(dispatcher or "") ~= "exec" then
					error("only exec binds are supported: " .. line)
				end
				hl.bind(combo(mods, trim(key)), hl.dsp.exec_cmd(arg), opts)
			else
				error("unsupported line: " .. line)
			end
		end
		file:close()
	end

	local forge_dir = (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/forge"
	local names = {}
	local listing = io.popen('ls -1 "' .. forge_dir .. '" 2>/dev/null')
	if listing then
		for name in listing:lines() do
			if name:match("%.lua$") or name:match("%.conf$") then
				table.insert(names, name)
			end
		end
		listing:close()
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local path = forge_dir .. "/" .. name
		local ok, err
		if name:match("%.lua$") then
			ok, err = pcall(dofile, path)
		else
			ok, err = pcall(load_conf, path, 0)
		end
		if not ok then
			warn(name, err)
		end
	end
end
