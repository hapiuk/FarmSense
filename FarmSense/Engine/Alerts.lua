-- FarmSense: price alerts (buy and sell targets).
--
-- For any item you can set "buy at or below" and/or "sell at or above" a
-- price. When Auctionator's price (the lowest buyout from your last scan)
-- crosses a target, FarmSense alerts once: a HUD line, a chat line and a
-- sound. It stays quiet until the price moves back past the target and
-- crosses it again, so a price that sits under your target for days, or
-- time logged out, never repeats the alert.
--
-- db.alerts[itemID] = { buy = copper, sell = copper, buyHit, sellHit,
--                       firedAt, created }
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local A = ns:Module("Alerts")

function A:Init()
  local E = ns.Events
  E:Listen("PRICES_UPDATED", function() A:Check() end)
  E:Listen("AH_SCANNED", function() A:Check() end)
  E:Listen("DATA_RESET", function() A.active = {} end)
  self.active = {}
end

function A:OnLogin()
  if type(ns.db.alerts) ~= "table" then ns.db.alerts = {} end
  C.Timer(30, function() A:Check() end)
end

function A:Get(id) return ns.db.alerts[id] end

-- Set targets (nil clears one side). Removes the alert when both are empty.
function A:Set(id, buy, sell)
  if not id then return end
  buy, sell = tonumber(buy), tonumber(sell)
  if buy and buy <= 0 then buy = nil end
  if sell and sell <= 0 then sell = nil end
  if not buy and not sell then
    ns.db.alerts[id] = nil
  else
    local a = ns.db.alerts[id] or { created = U.now() }
    if a.buy ~= buy then a.buyHit = nil end
    if a.sell ~= sell then a.sellHit = nil end
    a.buy, a.sell = buy, sell
    ns.db.alerts[id] = a
    ns.Prices:Sample(id)
  end
  self.active[id] = nil
  self:Check(true)
  ns.Events:Emit("ALERTS")
end

-- Current state of one alert: "buy", "sell" or nil, with the price.
function A:State(id)
  local a = ns.db.alerts[id]
  if not a then return nil end
  local price = ns.Prices:Auction(id)
  if not price then return nil end
  if a.buy and price <= a.buy then return "buy", price end
  if a.sell and price >= a.sell then return "sell", price end
  return nil, price
end

function A:Text(id, kind, price)
  local a = ns.db.alerts[id]
  local name = ns.Items:Colored(id, true)
  if kind == "buy" then
    return ("|cff4ade80Buy|r %s at %s (target %s)"):format(name, U.money(price, true), U.money(a.buy, true))
  end
  return ("|cfff2c45aSell|r %s at %s (target %s)"):format(name, U.money(price, true), U.money(a.sell, true))
end

-- `quiet`: update the HUD without new notifications (after editing).
function A:Check(quiet)
  if not (ns.db and ns.db.alerts) then return end
  local on = ns.db.settings.alertsOn
  local fired = {}
  for id, a in pairs(ns.db.alerts) do
    local kind, price = self:State(id)
    -- Re-arm a side once the price is back past its target.
    if kind ~= "buy" then a.buyHit = nil end
    if kind ~= "sell" then a.sellHit = nil end
    if kind and on then
      local flag = kind == "buy" and "buyHit" or "sellHit"
      if not a[flag] then
        a[flag] = true
        a.firedAt = U.now()
        if not quiet then fired[#fired + 1] = { id = id, kind = kind, price = price } end
        self.active[id] = { kind = kind, price = price }
      end
    else
      self.active[id] = nil
    end
  end
  if #fired > 0 then self:Notify(fired) end
  self:ShowHUD()
end

function A:Notify(list)
  for _, f in ipairs(list) do ns:Print(self:Text(f.id, f.kind, f.price) .. ".") end
  if ns.db.settings.alertSound then ns.Scans:PlaySound(ns.db.settings.alertSoundKind) end
end

-- One HUD line for all alerts that fired and were not dismissed.
function A:ShowHUD()
  if not (ns.HUD and ns.HUD.SetNotice) then return end
  local list = {}
  for id, v in pairs(self.active) do list[#list + 1] = { id = id, kind = v.kind, price = v.price } end
  table.sort(list, function(a, b) return a.id < b.id end)
  if #list == 0 or not ns.db.settings.alertsOn then ns.HUD:SetNotice("alerts", nil); return end
  local text = self:Text(list[1].id, list[1].kind, list[1].price)
  if #list > 1 then text = text .. ("  |cff767d8a(%d alerts)|r"):format(#list) end
  local lines = {}
  for _, f in ipairs(list) do lines[#lines + 1] = self:Text(f.id, f.kind, f.price) end
  lines[#lines + 1] = "Click to dismiss. Set or change targets on the Market page."
  ns.HUD:SetNotice("alerts", text, function() A.active = {} end, { "Price alerts", lines })
end

-- Rows for the Market page's Alerts tab.
function A:List()
  local out = {}
  for id, a in pairs(ns.db.alerts) do
    local kind, price = self:State(id)
    out[#out + 1] = { id = id, buy = a.buy, sell = a.sell, kind = kind, price = price }
  end
  return out
end

-- Auctionator shopping list of everything with a buy target.
function A:ShoppingList()
  local ids = {}
  for id, a in pairs(ns.db.alerts) do if a.buy then ids[#ids + 1] = id end end
  if #ids == 0 then return false, "no buy targets set" end
  return ns.Prices:MakeShoppingList("FarmSense: buy targets", ids)
end
