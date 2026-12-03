-- FarmSense: optional Auctionator market-price adapter (public API v1 only).
--
-- Auctionator is optional. Core valuation is vendor-sell only. Never read
-- Auctionator's internal database, never call protected functions, and never
-- present a market estimate as a completed sale.
local ADDON, ns = ...
local A = {
  available = false, ready = false, enabled = true,
  reason = "not detected", version = nil, api = nil, caller = "FarmSense",
}
ns.Auctionator = A

local function apiTable()
  local root = _G.Auctionator
  local api = root and root.API and root.API.v1
  if type(api) ~= "table" then return nil end
  if type(api.GetAuctionPriceByItemID) ~= "function" then return nil end
  return api
end

function A:Init()
  self:Refresh()
end

function A:Refresh()
  local api = apiTable()
  self.api = api
  self.available = api ~= nil
  self.ready = api ~= nil and _G.Auctionator and _G.Auctionator.Database ~= nil
  self.version = _G.Auctionator and _G.Auctionator.version or nil
  if not api then
    self.reason = "Auctionator not installed"
  elseif not self.ready then
    self.reason = "Auctionator API present; price database not ready"
  else
    self.reason = "ready"
  end
  self.enabled = not (ns.db and ns.db.settings and ns.db.settings.useAuctionator == false)
  return self.available
end

function A:GetPrice(itemID, itemLink)
  self.enabled = not (ns.db and ns.db.settings and ns.db.settings.useAuctionator == false)
  if not self.enabled then return nil, "disabled in FarmSense settings" end
  local api = self.api or apiTable()
  if not api then return nil, "Auctionator not installed" end
  if not (ns.db and ns.db.settings and ns.db.settings.useAuctionator ~= false) then return nil, "disabled" end
  if type(itemID) ~= "number" then return nil, "no item id" end

  local ok, raw = pcall(api.GetAuctionPriceByItemID, self.caller, itemID)
  if (not ok or type(raw) ~= "number") and itemLink and type(api.GetAuctionPriceByItemLink) == "function" then
    local ok2, raw2 = pcall(api.GetAuctionPriceByItemLink, self.caller, itemLink)
    if ok2 then raw = raw2 end
  end
  if type(raw) ~= "number" or ns.Compat.IsSecret(raw) then return nil, "no price data" end
  local okPos, positive = pcall(function() return raw > 0 end)
  if not okPos or not positive then return nil, "no price data" end
  local okFloor, value = pcall(function() return math.floor(raw + 0.5) end)
  if not okFloor then return nil, "unreadable price" end

  local ageDays, exact
  if type(api.GetAuctionAgeByItemID) == "function" then
    local okAge, age = pcall(api.GetAuctionAgeByItemID, self.caller, itemID)
    if okAge and type(age) == "number" and not ns.Compat.IsSecret(age) then ageDays = age end
  end
  if type(api.IsAuctionDataExactByItemID) == "function" then
    local okExact, isExact = pcall(api.IsAuctionDataExactByItemID, self.caller, itemID)
    if okExact then exact = isExact == true end
  end
  local staleDays = tonumber(ns.db and ns.db.settings and ns.db.settings.staleDays) or 7
  local freshness
  if not ageDays then freshness = "unknown"
  elseif ageDays <= 2 then freshness = "fresh"
  elseif ageDays <= staleDays then freshness = "usable"
  elseif ageDays <= staleDays * 2 then freshness = "stale"
  else freshness = "expired" end
  return {
    value = value,
    unit = "copper",
    source = "auctionator.api",
    ageDays = ageDays,
    exact = exact,
    freshness = freshness,
  }
end

function A:GetStatus()
  return {
    available = self.available,
    ready = self.ready,
    enabled = self.enabled,
    reason = self.reason,
    version = self.version,
  }
end
