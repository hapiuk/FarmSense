-- FarmSense: item valuation. Vendor-sell is the guaranteed floor; Auctionator
-- market data is an optional estimate and is never called a sale.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local V = { cache = {}, cacheAt = {} }
ns.Valuation = V

local MARKET_TTL = 60 -- fresh Auctionator reads; never persist market estimates

function V:Init()
  self:Invalidate()
end

function V:Invalidate()
  self.cache = {}
  self.cacheAt = {}
end

function V:OnItemDataLoaded(itemID)
  if itemID then
    self.cache[itemID] = nil
    self.cacheAt[itemID] = nil
  end
end

local function freshness(ageDays, staleDays)
  if not ageDays then return "unknown" end
  if ageDays <= 2 then return "fresh" end
  if ageDays <= (staleDays or 7) then return "usable" end
  if ageDays <= (staleDays or 7) * 2 then return "stale" end
  return "expired"
end

function V:GetItemFacts(itemID, itemLink)
  itemID = tonumber(itemID)
  if not itemID then return nil end
  local now = U.now()
  local cached = self.cache[itemID]
  if cached and (now - (self.cacheAt[itemID] or 0)) < MARKET_TTL then return cached end

  local info = C.GetItemInfo(itemID)
  if not info and itemLink then info = C.GetItemInfo(itemLink) end
  local vendor, vendorSource = C.GetItemVendorPrice(itemID)
  local isQuest = info and info.classID == 12
  local name = info and info.name or C.GetItemName(itemID)
  local icon = info and info.icon or C.GetItemIcon(itemID)

  local market, marketSource, ageDays, exact, marketReason
  if ns.db and ns.db.settings.useAuctionator ~= false and ns.Auctionator then
    local price, reason = ns.Auctionator:GetPrice(itemID, itemLink)
    if price then
      market = price.value
      marketSource = price.source
      ageDays = price.ageDays
      exact = price.exact
      marketReason = price.freshness
    else
      marketReason = reason
    end
  else
    marketReason = "Auctionator disabled"
  end

  -- Deliberately do not suppress quest-item prices. Items such as Sunscale
  -- Feather may have no vendor value but can still have a real Auctionator
  -- price; all loot must be valued dynamically.
  local staleDays = tonumber(ns.db and ns.db.settings.staleDays) or 7
  local cut = tonumber(ns.db and ns.db.settings.ahCutPercent) or 5
  local deposit = tonumber(ns.db and ns.db.settings.depositPercent) or 0
  local netMarket
  if market and market > 0 then
    netMarket = math.max(0, math.floor(market * (1 - cut / 100 - deposit / 100) + 0.5))
  end
  local marketFresh = freshness(ageDays, staleDays)
  local best, bestSource
  if netMarket and (marketFresh == "fresh" or marketFresh == "usable") and netMarket > (vendor or 0) then
    best, bestSource = netMarket, "market"
  elseif vendor and vendor > 0 then
    best, bestSource = vendor, "vendor"
  elseif netMarket then
    best, bestSource = netMarket, "market"
  end
  local facts = {
    id = itemID, name = name, icon = icon,
    vendor = vendor, vendorSource = vendorSource,
    market = market, netMarket = netMarket, marketSource = marketSource,
    marketAgeDays = ageDays, marketExact = exact, marketFreshness = marketFresh,
    marketReason = marketReason,
    best = best, bestSource = bestSource,
    quest = isQuest == true, at = now,
  }
  -- Persist a timestamped sample when a real Auctionator price was read. This
  -- is what makes the Stats -> Prices history and the current-value route
  -- ranking possible later; it is local-only and bounded by Finance:Prune.
  if market and ns.Finance and ns.Finance.SamplePrice then ns.Compat.Safe(ns.Finance.SamplePrice, ns.Finance, itemID, facts) end
  self.cache[itemID] = facts
  self.cacheAt[itemID] = now
  return facts
end

function V:GetValue(itemID, itemLink)
  return self:GetItemFacts(itemID, itemLink)
end

-- items = { [itemID] = count }
function V:ValueItems(items, sourceMode)
  local out = { vendor = 0, market = 0, netMarket = 0, best = 0, unknown = 0, count = 0, rows = {} }
  for id, qty in pairs(items or {}) do
    local n = U.safeNum(qty) or 0
    id = tonumber(id)
    if id and n > 0 then
      local f = self:GetItemFacts(id)
      local row = { id = id, count = n, name = f and f.name or C.GetItemName(id), facts = f }
      if f then
        if f.vendor then out.vendor = out.vendor + f.vendor * n; row.vendor = f.vendor * n end
        if f.market then out.market = out.market + f.market * n; row.market = f.market * n end
        if f.netMarket then out.netMarket = out.netMarket + f.netMarket * n; row.netMarket = f.netMarket * n end
        if f.best then out.best = out.best + f.best * n; row.best = f.best * n end
        if not f.best then out.unknown = out.unknown + n end
      else
        out.unknown = out.unknown + n
      end
      out.count = out.count + n
      out.rows[#out.rows + 1] = row
    end
  end
  table.sort(out.rows, function(a, b) return (a.best or 0) > (b.best or 0) end)
  return out
end

function V:GetStatus()
  return {
    auctionator = ns.Auctionator and ns.Auctionator:GetStatus() or { available = false, reason = "not installed" },
    useAuctionator = ns.db and ns.db.settings.useAuctionator ~= false,
    staleDays = ns.db and ns.db.settings.staleDays or 7,
    cut = ns.db and ns.db.settings.ahCutPercent or 5,
  }
end
