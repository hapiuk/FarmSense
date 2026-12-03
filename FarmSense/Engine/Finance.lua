-- FarmSense: local finance tracking.
--
-- Three kinds of data feed the finance views:
--   * purseHistory - timestamped carried-gold snapshots (account-wide, per char)
--   * priceHistory - timestamped Auctionator price samples per item
--   * projectedSales - automatic loot-time valuations (not cash, not a sale)
--   * mailGold     - actual mailbox gold collected (real cash, unallocated)
--   * vendorGold   - actual vendor sales/purchases (part of session cash)
--   * sales        - legacy manual ledger (migration only; not used)
--
-- Nothing here talks to a server. Auctionator remains optional; without it the
-- price views stay empty and every value falls back to vendor prices.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local F = {}
ns.Finance = F

local PRICE_MAX_PER_ITEM = 60
local PRICE_MAX_ITEMS = 1000
local PRICE_MAX_SAMPLES = 8000
local PURSE_MAX = 8000
local PURSE_KEEP_DAYS = 400
local SALES_MAX_PER_ITEM = 100
local SALES_MAX = 5000
local PROJECTED_MAX = 6000
local PROJECTED_KEEP_DAYS = 365
local MAIL_MAX = 5000
local MAIL_KEEP_DAYS = 400
local VENDOR_MAX = 5000
local VENDOR_KEEP_DAYS = 400

local function db() return ns.db end
local function settings() return (ns.db and ns.db.settings) or {} end
local function num(v) return U.safeNum(v) or 0 end

local function dayStart(offset)
  local t = date("*t")
  t.hour, t.min, t.sec = 0, 0, 0
  return time(t) - (offset or 0) * 86400
end

function F:Init()
  local d = db()
  if not d then return end
  if type(d.priceHistory) ~= "table" then d.priceHistory = {} end
  if type(d.purseHistory) ~= "table" then d.purseHistory = {} end
  if type(d.sales) ~= "table" then d.sales = {} end
  if type(d.projectedSales) ~= "table" then d.projectedSales = {} end
  if type(d.mailGold) ~= "table" then d.mailGold = {} end
  if type(d.vendorGold) ~= "table" then d.vendorGold = {} end
  self.priceSampleCount = self:CountPriceSamples()
end

function F:CountPriceSamples()
  local n = 0
  for _, list in pairs((db() or {}).priceHistory or {}) do
    if type(list) == "table" then n = n + #list end
  end
  return n
end

-- Keep the account-wide price history bounded even when a player scans many
-- Auctionator items. Drops the oldest samples first.
function F:TrimPriceSamples(max)
  max = max or PRICE_MAX_SAMPLES
  local flat = {}
  for id, list in pairs((db() or {}).priceHistory or {}) do
    if type(list) == "table" then
      for _, e in ipairs(list) do flat[#flat + 1] = { id = id, entry = e } end
    end
  end
  if #flat <= max then return #flat end
  table.sort(flat, function(a, b) return num(a.entry.at) < num(b.entry.at) end)
  for i = 1, #flat - max do
    local item = flat[i]
    local list = ns.db.priceHistory[item.id]
    if list then
      for j = #list, 1, -1 do
        if list[j] == item.entry then table.remove(list, j); break end
      end
      if #list == 0 then ns.db.priceHistory[item.id] = nil end
    end
  end
  return max
end

function F:GetStatus()
  local d = db() or {}
  local samples, tracked, lastAt = 0, 0, 0
  for _, list in pairs(d.priceHistory or {}) do
    if type(list) == "table" and #list > 0 then
      tracked = tracked + 1
      samples = samples + #list
      local at = num(list[#list].at)
      if at > lastAt then lastAt = at end
    end
  end
  local saleCount = 0
  for _, list in pairs(d.sales or {}) do
    if type(list) == "table" then saleCount = saleCount + #list end
  end
  return {
    priceItems = tracked, priceSamples = samples, lastPriceAt = lastAt,
    purseSamples = #(d.purseHistory or {}), sales = saleCount,
    projected = #(d.projectedSales or {}), mail = #(d.mailGold or {}),
    vendor = #(d.vendorGold or {}),
  }
end

-- --- Carried gold over time ------------------------------------------------

function F:SamplePurse(force)
  local d = db()
  if not (d and ns.player and ns.Characters) then return false end
  local gold = ns.Characters:GetCurrentPurse()
  if type(gold) ~= "number" then return false end
  local key = ns.DB:GetCharKey()
  local hist = d.purseHistory
  if type(hist) ~= "table" then hist = {}; d.purseHistory = hist end
  local now = U.now()
  local last = hist[#hist]
  if last then
    local same = num(last.gold) == num(gold) and last.charKey == key
    if same and now == num(last.at) then return false end
    local interval = math.max(60, (tonumber(settings().goldSampleMinutes) or 30) * 60)
    if not force and same and (now - num(last.at)) < interval then return false end
  end
  hist[#hist + 1] = { at = now, gold = math.floor(num(gold) + 0.5), charKey = key }
  while #hist > PURSE_MAX do table.remove(hist, 1) end
  ns:Emit("GOLD_SAMPLED", key, gold)
  return true
end

function F:GetPurseSamples(charKey, cutoff)
  local out = {}
  for _, s in ipairs((db() or {}).purseHistory or {}) do
    if (not charKey or s.charKey == charKey) and num(s.at) >= (cutoff or 0) then
      out[#out + 1] = s
    end
  end
  table.sort(out, function(a, b) return num(a.at) < num(b.at) end)
  return out
end

-- All-character view: sum each character's latest known purse at every sample,
-- so a switch does not look like a sudden loss of gold.
function F:GetGoldSeries(charKey, period, cutoff)
  local all = self:GetPurseSamples(nil, 0)
  if charKey then
    local samples = {}
    for _, s in ipairs(all) do
      if s.charKey == charKey then samples[#samples + 1] = { at = s.at, value = s.gold } end
    end
    return self:BucketSeries(samples, period, cutoff)
  end
  local latest, total = {}, {}
  for _, s in ipairs(all) do
    latest[s.charKey] = num(s.gold)
    local sum = 0
    for _, g in pairs(latest) do sum = sum + g end
    total[#total + 1] = { at = s.at, value = sum }
  end
  return self:BucketSeries(total, period, cutoff)
end

-- --- Item price history ----------------------------------------------------

function F:SamplePrice(itemID, facts)
  itemID = tonumber(itemID)
  if not itemID or type(facts) ~= "table" then return false end
  if settings().trackPriceHistory == false then return false end
  local price = tonumber(facts.market)
  if not price or price <= 0 then return false end
  local d = db()
  if not d then return false end
  local hist = d.priceHistory[itemID]
  if type(hist) ~= "table" then hist = {}; d.priceHistory[itemID] = hist end
  local now = U.now()
  local interval = math.max(60, (tonumber(settings().priceSampleMinutes) or 60) * 60)
  local last = hist[#hist]
  if last and (now - num(last.at)) < interval then return false end
  hist[#hist + 1] = {
    at = now,
    price = math.floor(price + 0.5),
    ageDays = tonumber(facts.marketAgeDays),
    exact = facts.marketExact == true,
    source = facts.marketSource or "auctionator",
  }
  while #hist > PRICE_MAX_PER_ITEM do table.remove(hist, 1) end
  self.priceSampleCount = (self.priceSampleCount or 0) + 1
  if self.priceSampleCount > PRICE_MAX_SAMPLES then
    self.priceSampleCount = self:TrimPriceSamples(PRICE_MAX_SAMPLES)
  end
  ns:Emit("PRICE_SAMPLED", itemID, hist[#hist].price)
  return true
end

-- Read and sample every item the player already tracks: known price history,
-- session materials, saved-farm loot and observed loot. Used by the Prices
-- Settings -> Refresh prices, so a scan can be turned into timestamped history
-- without opening each item separately.
function F:SampleTrackedItems(limit)
  limit = tonumber(limit) or 200
  local d = db()
  if not d then return 0, 0 end
  local auctionator = ns.Auctionator and ns.Auctionator:GetStatus() or nil
  if not (auctionator and auctionator.available and auctionator.enabled) then return 0, 0 end
  local ids, seen = {}, {}
  local function add(id)
    id = tonumber(id)
    if id and id > 0 and not seen[id] then seen[id] = true; ids[#ids + 1] = id end
  end
  for id in pairs(d.priceHistory or {}) do add(id) end
  for _, s in ipairs(d.history or {}) do
    for _, m in ipairs(s.materials or {}) do add(m.id) end
  end
  for _, farm in pairs(d.savedFarms or {}) do
    if type(farm) == "table" then
      if type(farm.overview) == "table" then
        for _, row in pairs(farm.overview.lootRows or {}) do add(row.id) end
      end
      for _, row in ipairs(farm.drops or {}) do add(row.id) end
      for _, row in ipairs(farm.questDrops or {}) do add(row.id) end
    end
  end
  for id in pairs((d.observed and d.observed.loot) or {}) do add(id) end
  local before = self.priceSampleCount or self:CountPriceSamples()
  local checked = 0
  for i = 1, #ids do
    if checked >= limit then break end
    checked = checked + 1
    ns.Valuation:GetItemFacts(ids[i])
  end
  local after = self:CountPriceSamples()
  self.priceSampleCount = after
  return after - before, checked
end

-- Called from the loot collector for every item picked up. It only reads the
-- valuation once and lets Valuation's SamplePrice hook store the history; no
-- manual capture action is needed.
function F:SamplePickupPrice(itemID)
  if settings().trackPriceHistory == false then return false end
  itemID = tonumber(itemID)
  if not itemID or itemID <= 0 then return false end
  local facts = ns.Valuation:GetItemFacts(itemID)
  return facts ~= nil
end

function F:GetPriceHistory(itemID, cutoff)
  itemID = tonumber(itemID)
  local out = {}
  for _, s in ipairs(((db() or {}).priceHistory or {})[itemID] or {}) do
    if num(s.at) >= (cutoff or 0) then out[#out + 1] = s end
  end
  table.sort(out, function(a, b) return num(a.at) < num(b.at) end)
  return out
end

function F:GetPriceSeries(itemID, period, cutoff)
  itemID = tonumber(itemID)
  local samples = {}
  for _, s in ipairs(((db() or {}).priceHistory or {})[itemID] or {}) do
    samples[#samples + 1] = { at = s.at, value = s.price }
  end
  return self:BucketSeries(samples, period, cutoff)
end

function F:GetPriceItems(cutoff)
  local out = {}
  for id, list in pairs((db() or {}).priceHistory or {}) do
    if type(list) == "table" and #list > 0 then
      local filtered = {}
      for _, s in ipairs(list) do
        if num(s.at) >= (cutoff or 0) then filtered[#filtered + 1] = s end
      end
      if #filtered > 0 then
        table.sort(filtered, function(a, b) return num(a.at) < num(b.at) end)
        local first, last = filtered[1], filtered[#filtered]
        local minP, maxP, sum = nil, 0, 0
        for _, s in ipairs(filtered) do
          local p = num(s.price)
          if not minP or p < minP then minP = p end
          if p > maxP then maxP = p end
          sum = sum + p
        end
        local lastP, firstP = num(last.price), num(first.price)
        local projected = self:GetLastProjected(id)
        out[#out + 1] = {
          id = id, name = C.GetItemName(id),
          last = lastP, first = firstP,
          min = minP or 0, max = maxP, avg = sum / #filtered,
          samples = #filtered,
          lastAt = num(last.at), firstAt = num(first.at),
          change = lastP - firstP,
          changePct = firstP > 0 and (lastP - firstP) / firstP * 100 or 0,
          ageDays = tonumber(last.ageDays), exact = last.exact == true,
          source = last.source,
          lastProjected = projected,
        }
      end
    end
  end
  table.sort(out, function(a, b)
    if (a.lastAt or 0) ~= (b.lastAt or 0) then return (a.lastAt or 0) > (b.lastAt or 0) end
    return (a.last or 0) > (b.last or 0)
  end)
  return out
end

-- --- Projected sales (automatic loot valuation) ---------------------------

function F:RecordProjectedSale(itemID, count, meta)
  if settings().trackProjectedSales == false then return false end
  itemID = tonumber(itemID)
  count = tonumber(count)
  if not itemID or itemID <= 0 or not count or count <= 0 then return false end
  local info = C.GetItemInfo(itemID)
  if info and (info.classID == 12 or info.bindType == 1) then return false end
  local facts = ns.Valuation:GetItemFacts(itemID)
  if not facts or facts.quest then return false end
  local unit = facts.netMarket or facts.vendor or facts.best or 0
  local basis = facts.netMarket and "market" or (facts.vendor and "vendor" or "unpriced")
  local d = db()
  if not d then return false end
  local list = d.projectedSales
  if type(list) ~= "table" then list = {}; d.projectedSales = list end
  local entry = {
    at = (meta and tonumber(meta.at)) or U.now(),
    itemID = itemID,
    count = count,
    unitPrice = math.floor(unit + 0.5),
    total = math.floor(count * unit + 0.5),
    marketUnit = facts.netMarket and math.floor(facts.netMarket + 0.5) or nil,
    vendorUnit = facts.vendor and math.floor(facts.vendor + 0.5) or nil,
    basis = basis,
    source = facts.marketSource,
    ageDays = facts.marketAgeDays,
    exact = facts.marketExact,
    charKey = ns.DB:GetCharKey(),
    map = meta and meta.map,
    npcID = meta and meta.npcID,
    zone = meta and meta.zone,
  }
  list[#list + 1] = entry
  while #list > PROJECTED_MAX do table.remove(list, 1) end
  ns:Emit("PROJECTED_SALE_RECORDED", itemID, count)
  return entry
end

function F:GetProjectedSales(cutoff, charKey)
  local out = {}
  for _, e in ipairs((db() or {}).projectedSales or {}) do
    if num(e.at) >= (cutoff or 0) and (not charKey or e.charKey == charKey) then
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b)
    if num(a.at) ~= num(b.at) then return num(a.at) > num(b.at) end
    return (a.itemID or 0) < (b.itemID or 0)
  end)
  return out
end

function F:GetLastProjected(itemID)
  itemID = tonumber(itemID)
  local last
  for _, e in ipairs((db() or {}).projectedSales or {}) do
    if e.itemID == itemID and (not last or num(e.at) >= num(last.at)) then last = e end
  end
  return last
end

function F:GetProjectedSummary(cutoff, charKey)
  local summary = { entries = 0, qty = 0, total = 0, pricedQty = 0, unpricedQty = 0, byItem = {} }
  local byItem = {}
  for _, e in ipairs((db() or {}).projectedSales or {}) do
    if num(e.at) >= (cutoff or 0) and (not charKey or e.charKey == charKey) then
      local count = num(e.count)
      local value = num(e.total)
      summary.entries = summary.entries + 1
      summary.qty = summary.qty + count
      summary.total = summary.total + value
      if num(e.unitPrice) > 0 then summary.pricedQty = summary.pricedQty + count
      else summary.unpricedQty = summary.unpricedQty + count end
      local row = byItem[e.itemID]
      if not row then
        row = { id = e.itemID, name = C.GetItemName(e.itemID), count = 0, total = 0, last = nil, basis = e.basis }
        byItem[e.itemID] = row
      end
      row.count = row.count + count
      row.total = row.total + value
      if not row.last or num(e.at) >= num(row.last.at) then row.last = e end
    end
  end
  summary.coverage = summary.qty > 0 and summary.pricedQty / summary.qty or 0
  for _, row in pairs(byItem) do
    row.avg = row.count > 0 and row.total / row.count or 0
    summary.byItem[#summary.byItem + 1] = row
  end
  table.sort(summary.byItem, function(a, b)
    if (a.total or 0) ~= (b.total or 0) then return (a.total or 0) > (b.total or 0) end
    return (a.count or 0) > (b.count or 0)
  end)
  return summary
end

function F:GetProjectedSeries(cutoff, period, charKey)
  local samples = {}
  for _, e in ipairs((db() or {}).projectedSales or {}) do
    if not charKey or e.charKey == charKey then
      samples[#samples + 1] = { at = e.at, value = num(e.total) }
    end
  end
  return self:BucketSeries(samples, period, cutoff, "sum")
end

-- --- Actual mail gold (automatic) -----------------------------------------

function F:RecordMailGold(amount, at)
  amount = tonumber(amount)
  if not amount or amount == 0 then return false end
  local d = db()
  if not d then return false end
  local list = d.mailGold
  if type(list) ~= "table" then list = {}; d.mailGold = list end
  list[#list + 1] = {
    at = tonumber(at) or U.now(),
    amount = math.floor(amount + 0.5),
    charKey = ns.DB:GetCharKey(),
  }
  while #list > MAIL_MAX do table.remove(list, 1) end
  ns:Emit("MAIL_GOLD_RECORDED", amount)
  return true
end

function F:GetMailGold(cutoff, charKey)
  local out = {}
  for _, e in ipairs((db() or {}).mailGold or {}) do
    if num(e.at) >= (cutoff or 0) and (not charKey or e.charKey == charKey) then
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b) return num(a.at) > num(b.at) end)
  return out
end

function F:GetMailSummary(cutoff, charKey)
  local summary = { collected = 0, paid = 0, net = 0, entries = 0, positive = 0, negative = 0 }
  for _, e in ipairs((db() or {}).mailGold or {}) do
    if num(e.at) >= (cutoff or 0) and (not charKey or e.charKey == charKey) then
      local amount = num(e.amount)
      summary.entries = summary.entries + 1
      if amount > 0 then
        summary.collected = summary.collected + amount
        summary.positive = summary.positive + 1
      elseif amount < 0 then
        summary.paid = summary.paid + (-amount)
        summary.negative = summary.negative + 1
      end
    end
  end
  summary.net = summary.collected - summary.paid
  return summary
end

function F:GetMailSeries(cutoff, period, charKey)
  local samples = {}
  for _, e in ipairs((db() or {}).mailGold or {}) do
    if (not charKey or e.charKey == charKey) and num(e.amount) > 0 then
      samples[#samples + 1] = { at = e.at, value = num(e.amount) }
    end
  end
  return self:BucketSeries(samples, period, cutoff, "sum")
end

function F:RecordVendorGold(amount, at)
  amount = tonumber(amount)
  if not amount or amount == 0 then return false end
  local d = db()
  if not d then return false end
  local list = d.vendorGold
  if type(list) ~= "table" then list = {}; d.vendorGold = list end
  list[#list + 1] = {
    at = tonumber(at) or U.now(),
    amount = math.floor(amount + 0.5),
    charKey = ns.DB:GetCharKey(),
  }
  while #list > VENDOR_MAX do table.remove(list, 1) end
  ns:Emit("VENDOR_GOLD_RECORDED", amount)
  return true
end

function F:GetVendorSummary(cutoff, charKey)
  local summary = { sales = 0, purchases = 0, entries = 0, positive = 0, negative = 0 }
  for _, e in ipairs((db() or {}).vendorGold or {}) do
    if num(e.at) >= (cutoff or 0) and (not charKey or e.charKey == charKey) then
      local amount = num(e.amount)
      summary.entries = summary.entries + 1
      if amount > 0 then
        summary.sales = summary.sales + amount
        summary.positive = summary.positive + 1
      elseif amount < 0 then
        summary.purchases = summary.purchases + (-amount)
        summary.negative = summary.negative + 1
      end
    end
  end
  return summary
end

-- Combined actual-cash ledger: mailbox gold + vendor sales/purchases. Vendor
-- gold is already part of session cash/GPH; mailbox gold is not.
function F:GetActualGold(cutoff, charKey)
  local out = {}
  for _, e in ipairs((db() or {}).mailGold or {}) do
    if num(e.at) >= (cutoff or 0) and (not charKey or e.charKey == charKey) then
      out[#out + 1] = { at = num(e.at), amount = num(e.amount), charKey = e.charKey, source = "mail" }
    end
  end
  for _, e in ipairs((db() or {}).vendorGold or {}) do
    if num(e.at) >= (cutoff or 0) and (not charKey or e.charKey == charKey) then
      out[#out + 1] = { at = num(e.at), amount = num(e.amount), charKey = e.charKey, source = "vendor" }
    end
  end
  table.sort(out, function(a, b)
    if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end
    return (a.source or "") < (b.source or "")
  end)
  return out
end

function F:GetActualSummary(cutoff, charKey)
  local mail = self:GetMailSummary(cutoff, charKey)
  local vendor = self:GetVendorSummary(cutoff, charKey)
  local totalSales = (mail.collected or 0) + (vendor.sales or 0)
  local totalPaid = (mail.paid or 0) + (vendor.purchases or 0)
  return {
    mailCollected = mail.collected or 0, mailPaid = mail.paid or 0,
    vendorSales = vendor.sales or 0, vendorPaid = vendor.purchases or 0,
    totalSales = totalSales, totalPaid = totalPaid, net = totalSales - totalPaid,
    entries = (mail.entries or 0) + (vendor.entries or 0),
  }
end

function F:GetActualSeries(cutoff, period, charKey)
  local samples = {}
  for _, e in ipairs((db() or {}).mailGold or {}) do
    if (not charKey or e.charKey == charKey) and num(e.amount) > 0 then
      samples[#samples + 1] = { at = e.at, value = num(e.amount) }
    end
  end
  for _, e in ipairs((db() or {}).vendorGold or {}) do
    if (not charKey or e.charKey == charKey) and num(e.amount) > 0 then
      samples[#samples + 1] = { at = e.at, value = num(e.amount) }
    end
  end
  return self:BucketSeries(samples, period, cutoff, "sum")
end

-- --- Current value of a saved farm ----------------------------------------

-- Reprices the loot the farm actually recorded with today's Auctionator
-- prices (vendor fallback). Returns nil when the farm has no loop evidence.
function F:GetFarmCurrentValue(farm)
  if type(farm) ~= "table" then return nil end
  local counts, seconds, source, sessions = {}, nil, nil, 0

  local ov = farm.overview
  if type(ov) == "table" and type(ov.lootRows) == "table" then
    local n = 0
    for _, row in pairs(ov.lootRows) do
      if type(row) == "table" and row.id and num(row.count) > 0 then
        counts[row.id] = (counts[row.id] or 0) + num(row.count)
        n = n + num(row.count)
      end
    end
    if n > 0 then
      seconds = tonumber(ov.seconds)
      source = "recorded run"
      sessions = 1
    end
  end

  if not source then
    local totals, n = {}, 0
    for _, s in ipairs((db() or {}).history or {}) do
      if s.farmID == farm.id then
        n = n + 1
        for _, m in ipairs(s.materials or {}) do
          if m.id and num(m.count) > 0 then totals[m.id] = (totals[m.id] or 0) + num(m.count) end
        end
      end
    end
    if n > 0 and next(totals) then
      for id, c in pairs(totals) do counts[id] = c / n end
      sessions = n
      local stats = ns.Farms and ns.Farms:GetFarmStats(farm.id) or {}
      seconds = num(stats.allAvgSeconds) > 0 and stats.allAvgSeconds or stats.avgSeconds
      source = "recorded sessions"
    end
  end

  if not source or not next(counts) then return nil end
  local value = ns.Valuation:ValueItems(counts)
  local items = num(value.count)
  if items <= 0 then return nil end
  local priced = items - num(value.unknown)
  local perLoop = num(value.best)
  local secs = num(seconds)
  return {
    value = perLoop,
    vendor = num(value.vendor), market = num(value.market), netMarket = num(value.netMarket),
    items = items, priced = priced,
    coverage = items > 0 and priced / items or 0,
    seconds = secs,
    goldPerHour = secs > 0 and perLoop * 3600 / secs or 0,
    source = source, sessions = sessions,
    rows = value.rows,
  }
end

function F:GetFarmRanking(limit)
  local rows = {}
  for _, farm in ipairs((ns.Farms and ns.Farms:GetSaved()) or {}) do
    local stats = ns.Farms:GetFarmStats(farm.id)
    local current = self:GetFarmCurrentValue(farm)
    rows[#rows + 1] = {
      id = farm.id, name = farm.name or farm.id, zone = farm.zone,
      current = current,
      currentGPH = current and current.goldPerHour or 0,
      historicalGPH = num(stats.fullGoldPerHour) > 0 and stats.fullGoldPerHour or num(stats.goldPerHour),
      sessions = num(stats.fullSessions) > 0 and stats.fullSessions or stats.sessions,
      seconds = current and current.seconds or 0,
      coverage = current and current.coverage or 0,
      source = current and current.source or "no loop data",
    }
  end
  table.sort(rows, function(a, b)
    local av, bv = a.currentGPH or 0, b.currentGPH or 0
    if (av > 0) ~= (bv > 0) then return av > 0 end
    if av ~= bv then return av > bv end
    if (a.historicalGPH or 0) ~= (b.historicalGPH or 0) then return (a.historicalGPH or 0) > (b.historicalGPH or 0) end
    return (a.name or "") < (b.name or "")
  end)
  local out = {}
  for i = 1, math.min(limit or #rows, #rows) do out[i] = rows[i] end
  return out
end

-- --- Generic bucket series -------------------------------------------------

-- samples: { { at = timestamp, value = number }, ... }. The value is carried
-- forward between samples, so a chart shows the last known price/purse rather
-- than dropping to zero on days without a sample.
function F:BucketSeries(samples, period, cutoff, mode)
  period = period or "7"
  cutoff = tonumber(cutoff) or 0
  local ordered = {}
  for _, s in ipairs(samples or {}) do ordered[#ordered + 1] = s end
  table.sort(ordered, function(a, b) return num(a.at) < num(b.at) end)
  local buckets, byKey = {}, {}
  local function add(key, label)
    local b = { key = key, label = label }
    buckets[#buckets + 1] = b
    byKey[key] = b
  end
  local title
  if period == "1" then
    local start = dayStart(0)
    for h = 0, 23 do add(date("%Y-%m-%d %H", start + h * 3600), ("%02d"):format(h)) end
    title = "Today by hour"
  elseif period == "7" or period == "30" then
    local days = period == "7" and 7 or 30
    for i = days - 1, 0, -1 do
      local ts = dayStart(0) - i * 86400
      add(date("%Y-%m-%d", ts), date("%d %b", ts))
    end
    title = ("Last %d days"):format(days)
  elseif period == "month" then
    local t = date("*t")
    local start = time({ year = t.year, month = t.month, day = 1, hour = 0, min = 0, sec = 0 })
    for i = 0, t.day - 1 do add(date("%Y-%m-%d", start + i * 86400), date("%d", start + i * 86400)) end
    title = "This month by day"
  else
    local earliest
    for _, s in ipairs(ordered) do
      local at = num(s.at)
      if at > 0 and (not earliest or at < earliest) then earliest = at end
    end
    if not earliest then earliest = time() end
    local t = date("*t", earliest)
    local monthStart = time({ year = t.year, month = t.month, day = 1, hour = 0, min = 0, sec = 0 })
    local now = time()
    local all = {}
    local cursor = monthStart
    while cursor <= now and #all < 60 do
      all[#all + 1] = cursor
      local d = date("*t", cursor)
      local nm, ny = d.month + 1, d.year
      if nm > 12 then nm, ny = 1, ny + 1 end
      cursor = time({ year = ny, month = nm, day = 1, hour = 0, min = 0, sec = 0 })
    end
    if #all == 0 then all[1] = now end
    local months = all
    if #all > 12 then
      months = {}
      for i = #all - 11, #all do months[#months + 1] = all[i] end
    end
    for _, ts in ipairs(months) do add(date("%Y-%m", ts), date("%b %y", ts)) end
    title = (#all > 12 and "All time (last 12 months)" or "All time by month")
  end
  local function keyFor(at)
    if period == "1" then return date("%Y-%m-%d %H", at) end
    if period == "month" or period == "7" or period == "30" then return date("%Y-%m-%d", at) end
    return date("%Y-%m", at)
  end
  local sumMode = mode == "sum"
  local carry
  for _, s in ipairs(ordered) do
    local at, v = num(s.at), tonumber(s.value)
    if at > 0 and v ~= nil then
      if at < cutoff then
        if not sumMode then carry = v end
      else
        local b = byKey[keyFor(at)]
        if b then
          if sumMode then b.value = (b.value or 0) + v else b.value = v end
        end
      end
    end
  end
  local values, labels = {}, {}
  for _, b in ipairs(buckets) do
    if sumMode then
      values[#values + 1] = b.value or 0
    else
      if b.value ~= nil then carry = b.value end
      values[#values + 1] = carry or 0
    end
    labels[#labels + 1] = b.label
  end
  return { values = values, labels = labels, buckets = buckets, title = title }
end

-- --- Retention / clearing --------------------------------------------------

function F:Prune(now)
  local d = db()
  if not d then return end
  now = now or U.now()
  d.priceHistory = type(d.priceHistory) == "table" and d.priceHistory or {}
  d.purseHistory = type(d.purseHistory) == "table" and d.purseHistory or {}
  d.projectedSales = type(d.projectedSales) == "table" and d.projectedSales or {}
  d.mailGold = type(d.mailGold) == "table" and d.mailGold or {}
  d.sales = type(d.sales) == "table" and d.sales or {}

  local priceDays = tonumber(settings().priceHistoryDays) or 180
  local priceCutoff = priceDays > 0 and (now - priceDays * 86400) or nil
  local tracked = {}
  for id, list in pairs(d.priceHistory) do
    if type(list) ~= "table" then
      d.priceHistory[id] = nil
    else
      if priceCutoff then
        for i = #list, 1, -1 do
          if num(list[i].at) < priceCutoff then table.remove(list, i) end
        end
      end
      while #list > PRICE_MAX_PER_ITEM do table.remove(list, 1) end
      if #list == 0 then
        d.priceHistory[id] = nil
      else
        tracked[#tracked + 1] = { id = id, at = num(list[#list].at) }
      end
    end
  end
  if #tracked > PRICE_MAX_ITEMS then
    table.sort(tracked, function(a, b) return (a.at or 0) < (b.at or 0) end)
    for i = 1, #tracked - PRICE_MAX_ITEMS do d.priceHistory[tracked[i].id] = nil end
  end
  self.priceSampleCount = self:TrimPriceSamples(PRICE_MAX_SAMPLES)

  local purseCutoff = now - PURSE_KEEP_DAYS * 86400
  for i = #d.purseHistory, 1, -1 do
    if num(d.purseHistory[i].at) < purseCutoff then table.remove(d.purseHistory, i) end
  end
  while #d.purseHistory > PURSE_MAX do table.remove(d.purseHistory, 1) end

  local projectedCutoff = now - PROJECTED_KEEP_DAYS * 86400
  for i = #d.projectedSales, 1, -1 do
    local e = d.projectedSales[i]
    if type(e) ~= "table" or not tonumber(e.itemID) or num(e.at) < projectedCutoff then
      table.remove(d.projectedSales, i)
    end
  end
  while #d.projectedSales > PROJECTED_MAX do table.remove(d.projectedSales, 1) end

  local mailCutoff = now - MAIL_KEEP_DAYS * 86400
  for i = #d.mailGold, 1, -1 do
    local e = d.mailGold[i]
    if type(e) ~= "table" or num(e.at) < mailCutoff then table.remove(d.mailGold, i) end
  end
  while #d.mailGold > MAIL_MAX do table.remove(d.mailGold, 1) end

  local vendorCutoff = now - VENDOR_KEEP_DAYS * 86400
  for i = #d.vendorGold, 1, -1 do
    local e = d.vendorGold[i]
    if type(e) ~= "table" or num(e.at) < vendorCutoff then table.remove(d.vendorGold, i) end
  end
  while #d.vendorGold > VENDOR_MAX do table.remove(d.vendorGold, 1) end

  local flat = {}
  for id, list in pairs(d.sales) do
    if type(list) ~= "table" then
      d.sales[id] = nil
    else
      while #list > SALES_MAX_PER_ITEM do table.remove(list, 1) end
      if #list == 0 then
        d.sales[id] = nil
      else
        for _, e in ipairs(list) do flat[#flat + 1] = { id = id, entry = e } end
      end
    end
  end
  if #flat > SALES_MAX then
    table.sort(flat, function(a, b) return num(a.entry.at) < num(b.entry.at) end)
    for i = 1, #flat - SALES_MAX do
      local item = flat[i]
      for j = #d.sales[item.id], 1, -1 do
        if d.sales[item.id][j] == item.entry then table.remove(d.sales[item.id], j); break end
      end
      if #d.sales[item.id] == 0 then d.sales[item.id] = nil end
    end
  end
end

function F:ClearHistory()
  local d = db()
  if not d then return false end
  d.priceHistory = {}
  d.purseHistory = {}
  d.projectedSales = {}
  d.mailGold = {}
  d.vendorGold = {}
  d.sales = {}
  self.priceSampleCount = 0
  ns.DB:Save()
  ns:Emit("FINANCE_UPDATED")
  return true
end
