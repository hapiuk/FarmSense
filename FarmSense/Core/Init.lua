-- FarmSense 4: namespace, module registry and bootstrap.
--
-- Every module registers itself with ns:Module(name, tbl). Modules may define
-- :Init() (called once after SavedVariables load, in TOC order) and
-- :OnLogin() (called at PLAYER_LOGIN / first PLAYER_ENTERING_WORLD, in order).
local ADDON, ns = ...
_G.FarmSense = ns

ns.name = ADDON
ns.version = "4.5.1"
ns.released = "14 Dec 2026"
ns.LINKS = {
  releases = "https://github.com/hapiuk/FarmSense/releases",
  repo = "https://github.com/hapiuk/FarmSense",
  issues = "https://github.com/hapiuk/FarmSense/issues",
  coffee = "https://www.paypal.com/donate/?business=aaron%40hapitech.dev&no_recurring=0&item_name=Buy+me+a+coffee+%28FarmSense%29&currency_code=GBP",
}
ns.modules = {}
ns.order = {}

function ns:Module(name, tbl)
  tbl = tbl or {}
  if not self.modules[name] then self.order[#self.order + 1] = name end
  self.modules[name] = tbl
  self[name] = tbl
  return tbl
end

local PREFIX = "|cff8eb0ffFarmSense|r "

function ns:Print(msg, ...)
  if select("#", ...) > 0 then msg = msg:format(...) end
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg)) end
end

function ns:Debug(msg, ...)
  if not (self.db and self.db.settings and self.db.settings.debug) then return end
  if select("#", ...) > 0 then msg = msg:format(...) end
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff888888FS debug|r " .. tostring(msg)) end
end

local function callAll(method)
  for _, name in ipairs(ns.order) do
    local m = ns.modules[name]
    if type(m[method]) == "function" then
      local ok, err = pcall(m[method], m)
      if not ok then
        ns.errors = ns.errors or {}
        table.insert(ns.errors, name .. ":" .. method .. " " .. tostring(err))
        if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "|cffff5555" .. name .. " failed to start:|r " .. tostring(err)) end
      end
    end
  end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
boot:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    ns.DB:Load()
    callAll("Init")
    ns.initialized = true
  elseif (event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD") and ns.initialized and not ns.loggedIn then
    ns.loggedIn = true
    callAll("OnLogin")
    ns.Events:Emit("READY")
  elseif event == "PLAYER_ENTERING_WORLD" and ns.loggedIn and ns.DB:CharKey() ~= ns.DB.key then
    -- Some Forever builds keep addons loaded across a character switch.
    ns.DB:Rebind()
    ns.Events:Emit("CHAR_SWITCH")
  end
end)
