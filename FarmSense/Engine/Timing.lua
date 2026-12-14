-- FarmSense: when to sell, and what you pick up regularly.
--
-- Built only from data FarmSense already has or can read:
--   * daily auction price per item (own samples + Auctionator's history),
--     detrended, to find the weekday an item usually sells highest;
--   * one price point per Auctionator scan with its time of day, for the
--     part of the day prices run highest;
--   * units listed per day (Auctionator's history) against the usual, so a
--     thin market says "list now" and a crowded one says "wait";
--   * your own sales: the time each sale mail arrived (≈ when it sold), and
--     your Auctionator posts, for when your auctions actually sell and how
--     long they take.
-- Every answer carries how much evidence it rests on.
local ADDON, ns = ...
local C, U, I = ns.Compat, ns.Util, ns.Items
local Tm = ns:Module("Timing")

Tm.BLOCKS = { { 0, 6, "night" }, { 6, 12, "morning" }, { 12, 18, "afternoon" }, { 18, 24, "evening" } }

function Tm:OnLogin()
  self:SeedPicks()
  self:BackfillSaleTimes()
  self:ImportPosts()
  ns.Events:On("AUCTION_HOUSE_CLOSED", function() C.Timer(2, function() Tm:ImportPosts() end) end)
end

-- ------------------------------------------------------------- seeding ---
-- One-off: build the daily pickup log from saved sessions.
function Tm:SeedPicks()
  local db = ns.db
  if db.meta.picksSeeded then return end
  db.meta.picksSeeded = true
  local cut = U.day() - 120
  for _, r in ipairs(db.sessions) do
    local d = U.day(r.start or 0)
    if d >= cut then
      for id, n in pairs(r.items or {}) do
        local days = db.picks[id]
        if not days then days = {}; db.picks[id] = days end
        days[d] = (days[d] or 0) + n
      end
    end
  end
end

-- Sales saved before 4.5 only have the time you opened the mail. The mail
-- key FarmSense kept for de-duplication holds the arrival hour: recover it.
function Tm:BackfillSaleTimes()
  local au = ns.db.auctions
  local pat = ns.Mail.patSold
  if not pat then return end
  local byKey = {}
  for key in pairs(au.seen) do
    local subject, money, hour = tostring(key):match("^.-|(.-)|(%d+)|(%d+)$")
    local item = subject and subject:match(pat)
    if item then
      local k = item .. "|" .. money
      byKey[k] = byKey[k] or {}
      table.insert(byKey[k], tonumber(hour))
    end
  end
  for _, s in ipairs(au.sales) do
    if not s.at then
      local list = byKey[tostring(s.item) .. "|" .. tostring(s.net)]
      if list and #list > 0 then
        table.sort(list)
        -- Take the latest arrival at or before the time it was read.
        local pick
        for i = #list, 1, -1 do if list[i] * 3600 <= (s.t or 0) then pick = i; break end end
        pick = pick or 1
        s.at = list[pick] * 3600 + 1800
        table.remove(list, pick)
      end
    end
  end
end

-- Auctionator logs every post it makes (price, quantity, time). Copy new
-- ones so time-to-sell and sell-through can be measured.
function Tm:ImportPosts()
  local hist = _G.AUCTIONATOR_POSTING_HISTORY
  if type(hist) ~= "table" then return 0 end
  local posts = ns.db.auctions.posts
  local have = {}
  for _, p in ipairs(posts) do have[p.id .. ":" .. p.t] = true end
  local added = 0
  for key, list in pairs(hist) do
    local id = tonumber(key) or tonumber(tostring(key):match("^gr:(%d+)"))
    if id and type(list) == "table" then
      for _, e in ipairs(list) do
        local t, price, qty = type(e) == "table" and tonumber(e.time), tonumber(e and e.price), tonumber(e and e.quantity)
        if t and price and not have[id .. ":" .. t] then
          posts[#posts + 1] = { t = t, id = id, count = qty or 1, unit = price }
          have[id .. ":" .. t] = true
          added = added + 1
        end
      end
    end
  end
  if added > 0 then
    table.sort(posts, function(a, b) return a.t < b.t end)
    U.trimList(posts, 3000)
  end
  return added
end

-- ------------------------------------------------------------- helpers ---
function Tm.SaleTime(s) return s.at or s.t end

local function hourOf(t) return tonumber(date("%H", t)) end
local function wdayOf(t) return tonumber(date("%w", t)) end

-- Best circular window of `width` hours in a 24-slot histogram.
local function bestWindow(hours, width)
  local best, bestSum, total = 0, -1, 0
  for h = 0, 23 do total = total + (hours[h] or 0) end
  for h = 0, 23 do
    local sum = 0
    for k = 0, width - 1 do sum = sum + (hours[(h + k) % 24] or 0) end
    if sum > bestSum then best, bestSum = h, sum end
  end
  return best, (best + width) % 24, total > 0 and bestSum / total or 0
end

function Tm.HourRange(from, to) return ("%02d:00-%02d:00"):format(from, to) end

-- -------------------------------------------------------------- sales ----
-- When your auctions sell. With an item id, that item's sales if there
-- are at least 6, else all your sales. Last 120 days. Only sales with a
-- known sale time count (older ones only know when the mail was opened).
function Tm:SalesProfile(id)
  local from = U.now() - 120 * 86400
  local function collect(only)
    local hours, wd, n, units = {}, {}, 0, 0
    for _, s in ipairs(ns.db.auctions.sales) do
      local t = s.at
      if t and t >= from and (not only or s.id == only) then
        local h, w = hourOf(t), wdayOf(t)
        hours[h] = (hours[h] or 0) + 1
        wd[w] = (wd[w] or 0) + 1
        n, units = n + 1, units + (s.count or 1)
      end
    end
    return hours, wd, n, units
  end
  local hours, wd, n, units = collect(id)
  local scope = "item"
  if not id or n < 6 then hours, wd, n, units = collect(nil); scope = "all" end
  if n < 8 then return { n = n, scope = scope } end
  local hFrom, hTo, share = bestWindow(hours, 4)
  local bestWd, bestN = nil, -1
  for w = 0, 6 do if (wd[w] or 0) > bestN then bestWd, bestN = w, wd[w] or 0 end end
  return { n = n, units = units, scope = scope, hours = hours, wd = wd,
           from = hFrom, to = hTo, share = share, bestWd = bestWd, wdShare = bestN / n }
end

-- Posted-to-sold: median hours an auction of this item took to sell, and
-- how many of your posts sold.
function Tm:SellSpeed(id)
  local posts, waits = {}, {}
  for _, p in ipairs(ns.db.auctions.posts) do if p.id == id then posts[#posts + 1] = p end end
  local sold = 0
  for _, s in ipairs(ns.db.auctions.sales) do
    if s.id == id then
      local t = Tm.SaleTime(s)
      local best
      for _, p in ipairs(posts) do if p.t <= t and t - p.t <= 72 * 3600 then best = p end end
      if best then waits[#waits + 1] = (t - best.t) / 3600; sold = sold + 1 end
    end
  end
  local expired = 0
  local name = I:Name(id)
  for _, e in ipairs(ns.db.auctions.expired) do
    if e.id == id or (e.item and name and tostring(e.item):find(name, 1, true) == 1) then
      if not e.cancelled then expired = expired + 1 end
    end
  end
  table.sort(waits)
  return {
    posts = #posts, sold = sold, expired = expired,
    medianHours = #waits > 0 and waits[math.floor((#waits + 1) / 2)] or nil,
    sellThrough = (sold + expired) > 0 and sold / (sold + expired) or nil,
  }
end

-- -------------------------------------------------------------- prices ---
-- Weekday effect with the trend taken out: each day's price against the
-- mean of the days around it. Needs 14+ price days over 4+ weekdays.
function Tm:WeekdayPrice(id)
  local series = ns.Prices:Series(id, 120)
  if #series < 14 then return nil end
  local byDay = {}
  for _, pt in ipairs(series) do byDay[pt[1]] = pt[2] end
  local sum, cnt = {}, {}
  for _, pt in ipairs(series) do
    local s, n = 0, 0
    for d = pt[1] - 3, pt[1] + 3 do if byDay[d] then s, n = s + byDay[d], n + 1 end end
    if n >= 3 and s > 0 then
      local w = U.weekday(pt[1])
      sum[w], cnt[w] = (sum[w] or 0) + pt[2] / (s / n), (cnt[w] or 0) + 1
    end
  end
  local best, worst, bv, wv, covered = nil, nil, nil, nil, 0
  for w = 0, 6 do
    if (cnt[w] or 0) >= 2 then
      covered = covered + 1
      local v = sum[w] / cnt[w]
      if not bv or v > bv then bv, best = v, w end
      if not wv or v < wv then wv, worst = v, w end
    end
  end
  if covered < 4 or not wv or wv <= 0 then return nil end
  return { best = best, worst = worst, lift = bv / wv - 1, days = #series, high = bv - 1, low = wv - 1 }
end

-- Time-of-day effect from per-scan prices (6-hour blocks). Needs 12+ scan
-- points over 3+ blocks.
function Tm:HourPrice(id)
  local p = ns.db.prices[id]
  local pts = p and p.s
  if not pts or #pts < 12 then return nil end
  local sum, cnt = {}, {}
  for i, pt in ipairs(pts) do
    local s, n = 0, 0
    for j = math.max(1, i - 4), math.min(#pts, i + 4) do
      if math.abs(pts[j][1] - pt[1]) <= 3 * 86400 then s, n = s + pts[j][2], n + 1 end
    end
    if n >= 3 and s > 0 then
      local b = math.floor(hourOf(pt[1]) / 6) + 1
      sum[b], cnt[b] = (sum[b] or 0) + pt[2] / (s / n), (cnt[b] or 0) + 1
    end
  end
  local best, bv, wv, covered = nil, nil, nil, 0
  for b = 1, 4 do
    if (cnt[b] or 0) >= 2 then
      covered = covered + 1
      local v = sum[b] / cnt[b]
      if not bv or v > bv then bv, best = v, b end
      if not wv or v < wv then wv = v end
    end
  end
  if covered < 3 or not wv or wv <= 0 then return nil end
  local blk = self.BLOCKS[best]
  return { from = blk[1], to = blk[2] % 24, label = blk[3], lift = bv / wv - 1, points = #pts }
end

-- ------------------------------------------------------------- advice ----
-- Should you sell this now? Returns
--   { verdict = "sell"|"ok"|"wait"|"unknown", text, reasons = {}, best = "Sun 18:00-22:00",
--     evidence = n, trend, supply, weekday, hours, sales, speed }
function Tm:Advice(id)
  local P = ns.Prices
  local t = P:Trend(id)
  local sup = P:Supply(id)
  local wd = self:WeekdayPrice(id)
  local hp = self:HourPrice(id)
  local sp = self:SalesProfile(id)
  local speed = self:SellSpeed(id)
  local reasons, score, evidence = {}, 0, 0
  local now = U.now()
  local today, hour = wdayOf(now), hourOf(now)

  if t and (t.n30 or 0) >= 4 and t.change30 then
    evidence = evidence + 1
    if t.change30 >= 0.10 then score = score + 2; reasons[#reasons + 1] = ("Price is %s above its 30-day average."):format(U.pct(t.change30))
    elseif t.change30 <= -0.10 then score = score - 2; reasons[#reasons + 1] = ("Price is %s below its 30-day average."):format(U.pct(-t.change30))
    else reasons[#reasons + 1] = "Price is near its 30-day average." end
  end
  if sup and sup.change then
    evidence = evidence + 1
    if sup.change <= -0.25 then score = score + 1; reasons[#reasons + 1] = ("Few listed: %d now against a usual %d."):format(sup.now, sup.median)
    elseif sup.change >= 0.40 then score = score - 1; reasons[#reasons + 1] = ("Crowded: %d listed against a usual %d."):format(sup.now, sup.median) end
  end
  if wd and wd.lift >= 0.05 then
    evidence = evidence + 1
    if today == wd.best then score = score + 1; reasons[#reasons + 1] = ("%s is usually its best day (%s over its worst)."):format(U.WEEKDAYS[wd.best], U.pct(wd.lift))
    elseif today == wd.worst then score = score - 1; reasons[#reasons + 1] = ("%s is usually its cheapest day."):format(U.WEEKDAYS[wd.worst]) end
  end
  if hp and hp.lift >= 0.05 then
    evidence = evidence + 1
    if hour >= hp.from and hour < (hp.to == 0 and 24 or hp.to) then score = score + 1; reasons[#reasons + 1] = ("Prices usually run highest in the %s."):format(hp.label) end
  end
  if sp.from then
    evidence = evidence + 1
    -- Listing a couple of hours before the busy window gets it seen.
    local lead = (sp.from - hour) % 24
    if lead <= 2 or (hour - sp.from) % 24 < 4 then
      score = score + 1
      reasons[#reasons + 1] = ("%s sell most %s: list now to be up for it."):format(sp.scope == "item" and "Yours" or "Your auctions", Tm.HourRange(sp.from, sp.to))
    end
  end

  local bestDay = (wd and wd.lift >= 0.05 and wd.best) or (sp.bestWd and sp.wdShare and sp.wdShare >= 0.25 and sp.bestWd) or nil
  local bestHours = (sp.from and Tm.HourRange(sp.from, sp.to)) or (hp and hp.lift >= 0.05 and Tm.HourRange(hp.from, hp.to)) or nil
  local best = (bestDay and U.WEEKDAYS[bestDay] or "") .. ((bestDay and bestHours) and " " or "") .. (bestHours or "")

  local verdict
  if evidence == 0 then verdict = "unknown"
  elseif score >= 2 then verdict = "sell"
  elseif score <= -2 then verdict = "wait"
  else verdict = "ok" end
  local text = ({ sell = "Good time to sell", ok = "OK to sell", wait = "Better to wait", unknown = "Not enough data yet" })[verdict]
  return { verdict = verdict, text = text, score = score, reasons = reasons, best = best ~= "" and best or nil,
           evidence = evidence, trend = t, supply = sup, weekday = wd, hours = hp, sales = sp, speed = speed }
end

-- ------------------------------------------------------------ regulars ---
-- Items you pick up on at least `minDays` different days in the last
-- `window` days (farmable, auctionable ones only: no gear, junk or soulbound).
function Tm:Regulars(window, minDays)
  window, minDays = window or 30, minDays or 3
  local first = U.day() - window + 1
  local out = {}
  for id, days in pairs(ns.db.picks) do
    local f = I:Get(id)
    if f and not f.soulbound and (f.quality or 1) >= 1 and not I:IsGear(id) then
      local nd, total, last = 0, 0, nil
      for d, n in pairs(days) do
        if d >= first then nd, total = nd + 1, total + n; if not last or d > last then last = d end end
      end
      if nd >= minDays then
        out[#out + 1] = { id = id, days = nd, total = total, perDay = total / nd, lastDay = last }
      end
    end
  end
  table.sort(out, function(a, b) return a.days > b.days or (a.days == b.days and a.total > b.total) end)
  return out
end

function Tm:IsRegular(id, window, minDays)
  local days = ns.db.picks[id]
  if not days then return false end
  local first, nd = U.day() - (window or 30) + 1, 0
  for d in pairs(days) do if d >= first then nd = nd + 1 end end
  return nd >= (minDays or 3)
end
