-- FarmSense: item valuation and market history.
--
-- Vendor prices come from the client. Auction prices come from Auctionator's
-- public API (Auctionator.API.v1), the supported way for other addons to read
-- them. Auctionator keeps only the latest scan per item through that API, so
-- FarmSense records one point per item per scan day; that history powers the
-- trend, mover and "when to farm" views.
local ADDON, ns = ...
local C, U, I = ns.Compat, ns.Util, ns.Items
local P = ns:Module("Prices")

local CALLER = "FarmSense"

local function api()
  local a = _G.Auctionator
  a = a and a.API and a.API.v1
  if type(a) == "table" and type(a.GetAuctionPriceByItemID) == "function" then return a end
  return nil
end
P.api = api

function P:HasAuctionator() return api() ~= nil end

-- Latest Auctionator price, age in days and exactness.
function P:Auction(id)
  local a = api()
  if not a or not id then return nil end
  local ok, price = pcall(a.GetAuctionPriceByItemID, CALLER, id)
  price = ok and C.Num(price) or nil
  if not price or price <= 0 then return nil end
  local age
  if type(a.GetAuctionAgeByItemID) == "function" then
    local ok2, v = pcall(a.GetAuctionAgeByItemID, CALLER, id)
    age = ok2 and C.Num(v) or nil
  end
  return math.floor(price + 0.5), age
end

-- Value of one unit. Returns value, source ("auction"/"vendor"/nil) and the
-- facts used. Mode "best" takes the auction price net of the AH cut when it
-- is fresh and beats the vendor price; "vendor" and "auction" force a side.
-- Cached for 15s: the HUD revalues every looted item once a second.
P.memo, P.memoAt = {}, 0
function P:Invalidate() self.memo = {} end

function P:Init()
  ns.Events:Listen("SETTING", function() P:Invalidate() end)
  ns.Events:Listen("ITEMS_LOADED", function() P:Invalidate() end)
end

function P:Unit(id)
  local now = C.GetTime()
  if now - self.memoAt > 15 then self.memo, self.memoAt = {}, now end
  local m = self.memo[id]
  if m then return m[1], m[2], m[3], m[4], m[5] end
  local v, src, vendor, net, age = self:UnitRaw(id)
  self.memo[id] = { v, src, vendor, net, age }
  return v, src, vendor, net, age
end

function P:UnitRaw(id)
  local s = ns.db.settings
  local f = I:Get(id)
  local vendor = f and f.sell or 0
  local ah, age = nil, nil
  if not (f and f.soulbound) then ah, age = self:Auction(id) end
  -- Fall back to our own last sample when Auctionator is not loaded.
  if not ah then
    local p = ns.db.prices[id]
    if p and p.last then ah = p.last; age = p.lastDay and (U.day() - p.lastDay) or nil end
  end
  local net = ah and math.floor(ah * (1 - (tonumber(s.ahCut) or 5) / 100) + 0.5) or nil
  -- Auctionator reports no age once a scan is over 21 days old: treat as stale.
  local fresh = net and age ~= nil and age <= (tonumber(s.staleDays) or 10)
  local mode = s.valueMode
  if mode == "vendor" then return vendor, vendor > 0 and "vendor" or nil, vendor, net, age end
  if mode == "auction" then
    if net then return net, "auction", vendor, net, age end
    return vendor, vendor > 0 and "vendor" or nil, vendor, net, age
  end
  if net and fresh and net > vendor then return net, "auction", vendor, net, age end
  if vendor > 0 then return vendor, "vendor", vendor, net, age end
  if net then return net, "auction", vendor, net, age end
  return 0, nil, vendor, net, age
end

function P:Value(id, count) return (self:Unit(id)) * (count or 1) end

-- Value a { [itemID] = count } table: total, vendorTotal, auctionTotal.
function P:ValueItems(items)
  local total, vendor, auction = 0, 0, 0
  for id, n in pairs(items or {}) do
    local v, src, ven, net = self:Unit(id)
    total = total + v * n
    vendor = vendor + (ven or 0) * n
    auction = auction + (net or ven or 0) * n
  end
  return total, vendor, auction
end

-- ------------------------------------------------------------ history ---
function P:Sample(id)
  if not ns.db.settings.priceSampling then return end
  local price, age = self:Auction(id)
  if not price or not age then return end
  local day = U.day() - math.floor(age or 0)
  local p = ns.db.prices[id]
  if not p then p = { d = {} }; ns.db.prices[id] = p end
  p.d[day] = price
  if not p.lastDay or day >= p.lastDay then p.last, p.lastDay = price, day end
end

-- Everything worth tracking: looted items, items held on any character,
-- drops seen on mobs and the manual watch list.
function P:Watchlist()
  local db, set = ns.db, {}
  for id in pairs(db.items) do set[id] = true end
  for id in pairs(db.watch) do set[id] = true end
  for id in pairs(db.alerts or {}) do set[id] = true end
  for _, c in pairs(db.chars) do
    for id in pairs(c.bags or {}) do set[id] = true end
    for id in pairs(c.bank or {}) do set[id] = true end
  end
  for _, m in pairs(db.mobs) do for id in pairs(m.drops or {}) do set[id] = true end end
  return set
end

-- Sample the whole watch list a slice per frame so a big list never hitches.
function P:SampleAll()
  if not self:HasAuctionator() or self.sampling then return end
  local ids = U.keys(self:Watchlist())
  local i = 0
  self.sampling = true
  local function step()
    for _ = 1, 60 do
      i = i + 1
      local id = ids[i]
      if not id then P.sampling = false; ns.db.meta.lastPriceSample = U.now(); ns.Events:Emit("PRICES_UPDATED"); return end
      P:Sample(id)
    end
    if not C.Timer(0, step) then step() end
  end
  step()
end

function P:OnLogin()
  C.Timer(20, function() P:SampleAll() end)
  ns.Events:On("AUCTION_HOUSE_CLOSED", function() C.Timer(3, function() P:SampleAll() end) end)
  C.Ticker(1800, function() P:SampleAll() end)
end

-- Daily series for an item over the last n days: { {day, price}, ... }.
function P:Series(id, days)
  local p = ns.db.prices[id]
  local out = {}
  if not p then return out end
  local first = days and (U.day() - days + 1) or -math.huge
  for d, v in pairs(p.d) do if d >= first then out[#out + 1] = { d, v } end end
  table.sort(out, function(a, b) return a[1] < b[1] end)
  return out
end

-- Trend summary. change7/change30 compare the latest price with the average
-- of the window; vol is the coefficient of variation over 30 days.
function P:Trend(id)
  local s30 = self:Series(id, 30)
  local cur = self:Auction(id) or (ns.db.prices[id] and ns.db.prices[id].last)
  if not cur then return nil end
  local function avg(days)
    local first, sum, n = U.day() - days + 1, 0, 0
    for _, pt in ipairs(s30) do if pt[1] >= first then sum, n = sum + pt[2], n + 1 end end
    return n > 0 and sum / n or nil, n
  end
  local a7, n7 = avg(7)
  local a30, n30 = avg(30)
  local vals, lo, hi = {}, nil, nil
  for _, pt in ipairs(s30) do
    vals[#vals + 1] = pt[2]
    lo = (not lo or pt[2] < lo) and pt[2] or lo
    hi = (not hi or pt[2] > hi) and pt[2] or hi
  end
  local sd = U.stdev(vals)
  -- Weekday profile over all history (needs ~3 weeks to mean anything).
  local all, wk, wn = self:Series(id), {}, {}
  for _, pt in ipairs(all) do
    local w = U.weekday(pt[1])
    wk[w], wn[w] = (wk[w] or 0) + pt[2], (wn[w] or 0) + 1
  end
  local bestDay, worstDay, bestV, worstV
  if #all >= 21 then
    for w = 0, 6 do
      if wn[w] and wn[w] > 0 then
        local v = wk[w] / wn[w]
        if not bestV or v > bestV then bestV, bestDay = v, w end
        if not worstV or v < worstV then worstV, worstDay = v, w end
      end
    end
  end
  return {
    cur = cur, avg7 = a7, avg30 = a30, n7 = n7, n30 = n30, min30 = lo, max30 = hi,
    change7 = (a7 and a7 > 0) and (cur / a7 - 1) or nil,
    change30 = (a30 and a30 > 0) and (cur / a30 - 1) or nil,
    vol = (sd and a30 and a30 > 0) and sd / a30 or nil,
    points = #all, bestDay = bestDay, worstDay = worstDay,
    weekdayLift = (bestV and worstV and worstV > 0) and (bestV / worstV - 1) or nil,
  }
end

-- Items whose price moved most against their 30-day average.
function P:Movers(minPoints, ids)
  local out = {}
  for id in pairs(ids or self:Watchlist()) do
    local t = self:Trend(id)
    if t and t.change30 and (t.n30 or 0) >= (minPoints or 3) then
      out[#out + 1] = { id = id, trend = t }
    end
  end
  table.sort(out, function(a, b) return math.abs(a.trend.change30) > math.abs(b.trend.change30) end)
  return out
end

-- Auctionator conveniences (public API only).
function P:MakeShoppingList(name, ids)
  local a = api()
  if not (a and type(a.CreateShoppingList) == "function") then return false, "Auctionator not available" end
  local terms = {}
  for _, id in ipairs(ids) do
    local n = I:Name(id)
    if n and not n:find("^item:") then terms[#terms + 1] = '"' .. n .. '"' end
  end
  if #terms == 0 then return false, "no item names loaded yet" end
  local ok, err = pcall(a.CreateShoppingList, CALLER, name, terms)
  return ok, err
end

function P:SearchAH(ids)
  local a = api()
  local fn = a and (a.MultiSearchExact or a.MultiSearch)
  if type(fn) ~= "function" then return false, "Auctionator not available" end
  local terms = {}
  for _, id in ipairs(ids) do terms[#terms + 1] = I:Name(id) end
  local ok, err = pcall(fn, CALLER, terms)
  return ok, err
end
