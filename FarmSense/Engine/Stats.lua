-- FarmSense: read-only queries over the saved data, used by every page.
-- All money figures value items at current prices unless a field says
-- otherwise (vLoot = value at the moment it was looted).
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local S = ns:Module("Stats")

-- Sessions in a period for a character scope. opts: period, scope,
-- kinds = { live=true, farm=true, record=true }, farm = farmID.
function S:Sessions(opts)
  opts = opts or {}
  local from, to = U.periodRange(opts.period or ns.db.settings.period)
  local keys = ns.Characters:Scope(opts.scope)
  local out = {}
  for _, r in ipairs(ns.db.sessions) do
    if r.stop >= from and r.start <= to and (not keys or keys[r.char])
      and (not opts.kinds or opts.kinds[r.kind]) and (not opts.farm or r.farm == opts.farm) then
      out[#out + 1] = r
    end
  end
  -- Include the running segment so "today" is live.
  if opts.includeLive ~= false then
    local seg = ns.Tracker:Seg()
    if seg and seg.start and (not keys or keys[seg.char]) and (not opts.kinds or opts.kinds[seg.kind])
      and (not opts.farm or seg.farm == opts.farm) then
      out[#out + 1] = S:SegAsRecord(seg)
    end
  end
  return out
end

function S:SegAsRecord(seg)
  return {
    id = seg.id, kind = seg.kind, char = seg.char, farm = seg.farm, name = seg.name, map = seg.map, zone = seg.zone,
    start = seg.start, stop = U.now(), sec = ns.Tracker:Elapsed(seg), live = true,
    cLoot = seg.coin.loot, cPP = seg.coin.pickpocket, cBox = seg.coin.box,
    items = seg.items, src = seg.src, vLoot = seg.value, kills = seg.kills, mobs = seg.mobs, xp = seg.xp,
    xpKill = seg.xpKill, levels = seg.levels, ppA = seg.ppA, ppS = seg.ppS, nodes = seg.nodes, loots = seg.loots,
    loops = seg.loops, level = seg.level,
  }
end

-- Aggregate a list of session records.
function S:Totals(list)
  local t = {
    sessions = #list, sec = 0, coin = 0, cLoot = 0, cPP = 0, cBox = 0, xp = 0, kills = 0, levels = 0,
    ppA = 0, ppS = 0, loots = 0, items = {}, src = {}, mobs = {}, nodes = {}, vLoot = 0,
  }
  for _, r in ipairs(list) do
    t.sec = t.sec + (r.sec or 0)
    t.cLoot, t.cPP, t.cBox = t.cLoot + (r.cLoot or 0), t.cPP + (r.cPP or 0), t.cBox + (r.cBox or 0)
    t.xp, t.kills, t.levels = t.xp + (r.xp or 0), t.kills + (r.kills or 0), t.levels + (r.levels or 0)
    t.ppA, t.ppS, t.loots = t.ppA + (r.ppA or 0), t.ppS + (r.ppS or 0), t.loots + (r.loots or 0)
    t.vLoot = t.vLoot + (r.vLoot or 0)
    U.addAll(t.items, r.items)
    U.addAll(t.mobs, r.mobs)
    U.addAll(t.nodes, r.nodes)
    for src, items in pairs(r.src or {}) do
      t.src[src] = t.src[src] or {}
      U.addAll(t.src[src], items)
    end
  end
  t.coin = t.cLoot + t.cPP + t.cBox
  -- earned is everything you got; gph counts only coin and farmable items
  -- (gear is lucky, see Items:Kind) and gearph shows gear on its own.
  local farm, gear, all = ns.Prices:FarmValue(t.items)
  t.itemValue, t.farmValue, t.gearValue = all, farm, gear
  t.earned = t.coin + all
  t.counted = t.coin + farm
  local hours = math.max(t.sec, 60) / 3600
  t.gph = t.sec > 0 and t.counted / hours or 0
  t.gearph = t.sec > 0 and gear / hours or 0
  t.xph = t.sec > 0 and t.xp / hours or 0
  t.kph = t.sec > 0 and t.kills / hours or 0
  -- Item value by source (mob = everything not tagged with another source).
  local bySrc, tagged = {}, {}
  for src, items in pairs(t.src) do
    if src ~= "other" then
      bySrc[src] = ns.Prices:ValueItems(items)
      U.addAll(tagged, items)
    end
  end
  local mobItems = {}
  for id, n in pairs(t.items) do
    local rest = n - (tagged[id] or 0)
    if rest > 0 then mobItems[id] = rest end
  end
  bySrc.mob = ns.Prices:ValueItems(mobItems)
  t.valueBySource = bySrc
  return t
end

-- Day buckets for charts: { {day=, earned=, xp=, sec=, kills=} } covering
-- `days` days ending today (zero-filled).
function S:ByDay(list, days)
  local today = U.day()
  days = days or 30
  local first = today - days + 1
  local rows, index = {}, {}
  for d = first, today do
    local r = { day = d, earned = 0, coin = 0, items = 0, xp = 0, sec = 0, kills = 0 }
    rows[#rows + 1] = r
    index[d] = r
  end
  for _, s in ipairs(list) do
    local r = index[U.day(s.start)]
    if r then
      local coin = (s.cLoot or 0) + (s.cPP or 0) + (s.cBox or 0)
      local items = ns.Prices:FarmValue(s.items)
      r.coin, r.items = r.coin + coin, r.items + items
      r.earned = r.earned + coin + items
      r.xp, r.sec, r.kills = r.xp + (s.xp or 0), r.sec + (s.sec or 0), r.kills + (s.kills or 0)
    end
  end
  return rows
end

-- Item rows for a totals table: id, n, unit, value, share, perHour, sources.
function S:ItemRows(t)
  local rows, total = {}, 0
  for id, n in pairs(t.items) do
    local unit, src = ns.Prices:Unit(id)
    local r = { id = id, n = n, unit = unit, value = unit * n, priceSrc = src }
    total = total + r.value
    rows[#rows + 1] = r
  end
  local hours = math.max(t.sec, 60) / 3600
  for _, r in ipairs(rows) do
    r.share = total > 0 and r.value / total or 0
    r.perHour = r.n / hours
    r.name = ns.Items:Name(r.id)
  end
  table.sort(rows, function(a, b) return a.value > b.value end)
  return rows, total
end

-- Per-zone breakdown.
function S:Zones(list)
  local zones = {}
  for _, r in ipairs(list) do
    local z = r.zone ~= "" and r.zone or "Unknown"
    zones[z] = zones[z] or {}
    table.insert(zones[z], r)
  end
  local out = {}
  for z, l in pairs(zones) do
    local t = self:Totals(l)
    t.zone = z
    out[#out + 1] = t
  end
  table.sort(out, function(a, b) return a.earned > b.earned end)
  return out
end

-- Farm performance from its sessions (all characters, all time unless the
-- options say otherwise).
function S:Farm(farmID, opts)
  opts = opts or {}
  local list = self:Sessions({ period = opts.period or "all", scope = opts.scope or "all", farm = farmID, includeLive = false })
  local t = self:Totals(list)
  t.runs = #list
  local loops = 0
  for _, r in ipairs(list) do loops = loops + (r.loops or 0) end
  t.loops = loops
  t.loopSec = loops > 0 and t.sec / loops or nil
  t.last = list[#list] and list[#list].stop
  -- Historical rate at the prices of the day each run was saved (gear out
  -- unless counted; older records without vGear are split at today's prices).
  local hist, inGear = 0, ns.Prices:GearInRates()
  for _, r in ipairs(list) do
    local v = r.value or r.vLoot or 0
    if not inGear then
      local g = r.vGear
      if not g then local _, _, _, gg = ns.Prices:ValueItems(r.items); g = gg end
      v = math.max(0, v - g)
    end
    hist = hist + (r.cLoot or 0) + (r.cPP or 0) + (r.cBox or 0) + v
  end
  t.histGph = t.sec > 0 and hist / (math.max(t.sec, 60) / 3600) or nil
  t.list = list
  return t
end

-- Pickpocketing summary.
function S:Pickpocket(t)
  local items = t.src.pickpocket or {}
  local boxes, boxValue = 0, 0
  for id, n in pairs(items) do if ns.Items.LOCKBOXES[id] then boxes = boxes + n end end
  local itemValue = ns.Prices:ValueItems(items)
  local contents = ns.Prices:ValueItems(t.src.box or {})
  local earned = t.cPP + itemValue + contents + t.cBox
  local hours = math.max(t.sec, 60) / 3600
  return {
    attempts = t.ppA, success = t.ppS, rate = t.ppA > 0 and t.ppS / t.ppA or nil,
    coin = t.cPP, items = items, itemValue = itemValue, boxes = boxes,
    boxCoin = t.cBox, boxContents = contents, earned = earned,
    perAttempt = t.ppA > 0 and (t.cPP + itemValue) / t.ppA or nil,
    perHour = t.sec > 0 and earned / hours or 0,
  }
end

-- Best pickpocket targets across the account.
function S:PickTargets()
  local out = {}
  for key, m in pairs(ns.db.mobs) do
    if m.pp and (m.pp.a or 0) > 0 then
      local st = ns.Combat:MobStats(key)
      out[#out + 1] = st
    end
  end
  table.sort(out, function(a, b) return (a.pp.perAttempt or 0) > (b.pp.perAttempt or 0) end)
  return out
end

-- Gathering node rows: name, kind, n, value per node.
function S:Nodes()
  local out = {}
  for name, node in pairs(ns.db.nodes) do
    local value = ns.Prices:ValueItems(node.drops)
    out[#out + 1] = { name = name, kind = node.kind, n = node.n, value = value, perNode = node.n > 0 and value / node.n or 0,
                      drops = node.drops, places = node.places, last = node.last }
  end
  table.sort(out, function(a, b) return a.perNode * a.n > b.perNode * b.n end)
  return out
end

-- Mob rows sorted by value per kill.
function S:Mobs(filter)
  local out = {}
  for key, m in pairs(ns.db.mobs) do
    if (m.kills or 0) > 0 and (not filter or filter(m)) then out[#out + 1] = ns.Combat:MobStats(key) end
  end
  table.sort(out, function(a, b) return a.kills > b.kills end)
  return out
end

-- Previous-period totals for "vs last period" deltas.
function S:Previous(period, scope)
  local from, to, days = U.periodRange(period)
  if not days then return nil end
  local span = to - from
  local pfrom, pto = from - span, from
  local keys = ns.Characters:Scope(scope)
  local list = {}
  for _, r in ipairs(ns.db.sessions) do
    if r.stop >= pfrom and r.start < pto and (not keys or keys[r.char]) then list[#list + 1] = r end
  end
  return self:Totals(list)
end

function S:Change(cur, prev)
  if not prev or not prev or prev == 0 then return nil end
  return cur / prev - 1
end
