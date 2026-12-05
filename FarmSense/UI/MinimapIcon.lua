-- FarmSense: minimap icon (LibDBIcon) and data broker feed. Using the
-- standard library means the icon works on round, square and reskinned
-- minimaps and in minimap button collectors.
local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local MI = ns:Module("MinimapIcon")

local ICON = "Interface\\Icons\\INV_Misc_Bag_10_Green"

function MI:OnLogin()
  local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
  local DBI = LibStub and LibStub("LibDBIcon-1.0", true)
  if not LDB then return end
  self.obj = LDB:NewDataObject("FarmSense", {
    type = "data source", text = "FarmSense", label = "FarmSense", icon = ICON,
    OnClick = function(_, button)
      if button == "RightButton" then ns.HUD:Toggle()
      elseif IsShiftKeyDown and IsShiftKeyDown() then ns.HUD:ToggleFarm()
      else ns.Main:Toggle() end
    end,
    OnTooltipShow = function(tt) MI:Tooltip(tt) end,
  })
  if DBI then
    DBI:Register("FarmSense", self.obj, ns.db.settings.minimap)
    self.dbi = DBI
  end
  ns.Events:Listen("TRACK_UPDATE", function() MI:UpdateText() end)
  ns.Events:Listen("TRACK_STATE", function() MI:UpdateText() end)
end

function MI:UpdateText()
  if not self.obj then return end
  local r = ns.Tracker:Rates()
  self.obj.text = r.gph > 0 and (U.moneyPlain(r.gph) .. "/h") or "FarmSense"
end

function MI:Refresh()
  if not self.dbi then return end
  if ns.db.settings.minimap.hide then self.dbi:Hide("FarmSense") else self.dbi:Show("FarmSense") end
end

function MI:Tooltip(tt)
  local T = ns.Tracker
  local r = T:Rates()
  tt:AddLine("FarmSense", 1, 0.82, 0.3)
  local state = T:State()
  tt:AddDoubleLine("Status", state:upper(), 0.8, 0.82, 0.86, 1, 1, 1)
  if state ~= "idle" then
    tt:AddDoubleLine("Gold / hour", U.money(r.gph, true), 0.8, 0.82, 0.86, 1, 1, 1)
    tt:AddDoubleLine("XP / hour", U.number(r.xph), 0.8, 0.82, 0.86, 1, 1, 1)
    tt:AddDoubleLine("Earned this session", U.money(r.earned, true), 0.8, 0.82, 0.86, 1, 1, 1)
  end
  local today = ns.Stats:Totals(ns.Stats:Sessions({ period = "today", scope = "current" }))
  tt:AddDoubleLine("Farmed today", U.money(today.earned, true), 0.8, 0.82, 0.86, 1, 1, 1)
  local gold = 0
  for _, c in pairs(ns.db.chars) do gold = gold + (c.gold or 0) end
  tt:AddDoubleLine("Gold on all characters", U.money(gold, true), 0.8, 0.82, 0.86, 1, 1, 1)
  local head = ns.Advisor:Headline()
  if head then tt:AddLine(" "); tt:AddLine(head, 0.85, 0.87, 0.9, true) end
  tt:AddLine(" ")
  tt:AddLine("|cffffffffLeft-click|r open  ·  |cffffffffRight-click|r HUD  ·  |cffffffffShift-click|r start/stop", 0.6, 0.63, 0.7)
end
