-- FarmSense: two themes (Dark default, WoW native-looking).
local ADDON, ns = ...
local T = { mode = "dark", source = "dark", colors = {} }
ns.Theme = T

local DARK = {
  bg = { 0.028, 0.032, 0.042, 0.97 }, panel = { 0.062, 0.070, 0.086, 0.98 },
  panelAlt = { 0.095, 0.108, 0.132, 0.98 }, border = { 0.22, 0.25, 0.31, 1 },
  accent = { 0.94, 0.74, 0.35, 1 }, accent2 = { 0.95, 0.58, 0.25, 1 },
  teal = { 0.32, 0.82, 0.76, 1 }, text = { 0.94, 0.95, 0.97, 1 },
  dim = { 0.64, 0.68, 0.75, 1 }, muted = { 0.46, 0.50, 0.57, 1 },
  good = { 0.38, 0.85, 0.55, 1 }, warn = { 0.98, 0.65, 0.28, 1 }, bad = { 0.90, 0.34, 0.30, 1 },
  editBg = { 0.030, 0.035, 0.045, 1 }, editBorder = { 0.30, 0.34, 0.42, 1 },
  scrollTrack = { 0.035, 0.040, 0.052, 1 }, scrollThumb = { 0.43, 0.47, 0.56, 1 },
  card = { 0.080, 0.092, 0.112, 1 }, cardBorder = { 0.17, 0.20, 0.26, 1 },
}
local WOW = {
  bg = { 0.055, 0.035, 0.020, 0.97 }, panel = { 0.110, 0.075, 0.042, 0.98 },
  panelAlt = { 0.165, 0.118, 0.066, 0.98 }, border = { 0.58, 0.44, 0.21, 1 },
  accent = { 1.00, 0.82, 0.25, 1 }, accent2 = { 0.95, 0.60, 0.25, 1 },
  teal = { 0.55, 0.85, 0.65, 1 }, text = { 1.00, 0.95, 0.84, 1 },
  dim = { 0.80, 0.72, 0.58, 1 }, muted = { 0.64, 0.57, 0.45, 1 },
  good = { 0.35, 0.85, 0.45, 1 }, warn = { 1.00, 0.65, 0.25, 1 }, bad = { 0.90, 0.30, 0.20, 1 },
  editBg = { 0.075, 0.050, 0.028, 1 }, editBorder = { 0.62, 0.47, 0.22, 1 },
  scrollTrack = { 0.085, 0.058, 0.032, 1 }, scrollThumb = { 0.64, 0.49, 0.24, 1 },
  card = { 0.135, 0.092, 0.050, 1 }, cardBorder = { 0.43, 0.32, 0.16, 1 },
}

local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = { v[1], v[2], v[3], v[4] or 1 } end
  return out
end

function T:Init()
  self.mode = (ns.db and ns.db.settings.theme == "wow") and "wow" or "dark"
  self:Resolve()
end

function T:Resolve()
  self.colors = copy(self.mode == "wow" and WOW or DARK)
  self.source = self.mode
  return self.mode
end

function T:Get(name) return self.colors[name] or { 1, 1, 1, 1 } end
function T:Label() return self.mode == "wow" and "WoW" or "Dark" end

function T:SetMode(mode)
  if mode ~= "dark" and mode ~= "wow" then return false end
  ns.db.settings.theme = mode
  self.mode = mode
  self:Resolve()
  if ns.Widgets and ns.Widgets.SyncTheme then ns.Widgets:SyncTheme() end
  if ns.UI and ns.UI.Recreate then
    if C_Timer and C_Timer.After then C_Timer.After(0, function() ns.UI:Recreate() end) else ns.UI:Recreate() end
  end
  if ns.HUD then if ns.HUD.Reset then ns.HUD:Reset() elseif ns.HUD.Refresh then ns.HUD:Refresh() end end
  ns:Emit("THEME_CHANGED", mode)
  return true
end

function T:Toggle()
  return self:SetMode(self.mode == "dark" and "wow" or "dark")
end

function T:Refresh()
  self:Resolve()
  if ns.Widgets and ns.Widgets.SyncTheme then ns.Widgets:SyncTheme() end
end
