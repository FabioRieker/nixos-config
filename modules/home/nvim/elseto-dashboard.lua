-- The dashboard's header: one of the ElSeto logos (a different one of the
-- chosen ones each time), in the wallpaper's colours. Written by the NixOS
-- configuration (modules/home/ascii.nix). LazyVim's keys and start-up
-- line stay as they are; without forge-ascii nothing changes.
local function header()
  if vim.fn.executable("forge-ascii") ~= 1 then
    return nil
  end
  local out = vim.fn.system({ "forge-ascii", "logo", "--json", "--max-width", "60", "--max-height", "10" })
  if vim.v.shell_error ~= 0 then
    return nil
  end
  local ok, logo = pcall(vim.json.decode, out)
  if not ok or type(logo) ~= "table" or type(logo.lines) ~= "table" or #logo.lines == 0 then
    return nil
  end
  local function colours()
    for i, c in ipairs(logo.face) do
      vim.api.nvim_set_hl(0, "ElSetoLogo" .. i, { fg = c })
    end
    vim.api.nvim_set_hl(0, "ElSetoLogoShade", { fg = logo.shade })
  end
  colours()
  vim.api.nvim_create_autocmd("ColorScheme", { callback = colours })
  local items = {}
  for i, line in ipairs(logo.lines) do
    local chunks = {}
    for _, p in ipairs(line) do
      local hl = nil
      if p[2] == "f" then
        hl = "ElSetoLogo" .. math.min(i, #logo.face)
      elseif p[2] == "s" then
        hl = "ElSetoLogoShade"
      end
      table.insert(chunks, { p[1], hl = hl })
    end
    table.insert(items, { text = chunks, align = "center" })
  end
  items[#items].padding = 2
  return items
end

return {
  "folke/snacks.nvim",
  opts = function(_, opts)
    local items = header()
    if not items then
      return
    end
    -- a section of its own in the first place: snacks merges this list
    -- with its defaults entry by entry, so the header entry is renamed
    -- rather than replaced
    local ok, dashboard = pcall(require, "snacks.dashboard")
    if not ok then
      return
    end
    dashboard.sections.elseto = function()
      return items
    end
    opts.dashboard = opts.dashboard or {}
    opts.dashboard.sections = {
      { section = "elseto" },
      { section = "keys", gap = 1, padding = 1 },
      { section = "startup" },
    }
  end,
}
