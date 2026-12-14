-- FarmSense: "what should I farm right now?"
--
-- Every suggestion is built from your own measured results (sessions, kills,
-- drops, nodes) valued at current prices, then adjusted for where those
-- prices sit against their 30-day average. Each carries its evidence so a
-- thin sample never looks like a fact.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local A = ns:Module("Advisor")

-- How a basket of items is priced today versus its 30-day average:
-- weighted by current value. Returns lift (e.g. 0.12 = 12% above usual), and
-- the item contributing most to the move.
function A:BasketLift(items)
  local now, usual, driver, driverMove = 0, 0, nil, 0
  for id, n in pairs(items or {}) do
    local t = ns.Prices:Trend(id)
    local unit = ns.Prices:Unit(id)
    if t and t.avg30 and (t.n30 or 0) >= 3 and t.cur and t.cur > 0 then
      local share = unit * n
      now = now + share
      usual = usual + share * (t.avg30 / t.cur)
      local move = share * (t.change30 or 0)
      if math.abs(move) > math.abs(driverMove) then driver, driverMove = id, move end
    end
  end
  if usual <= 0 or now <= 0 then return nil end
  return now / usual - 1, driver
end

-- Your saved farms ranked by what they are worth today.
function A:Farms()
  local out = {}
  for _, f in pairs(ns.db.farms) do
    local st = ns.Stats:Farm(f.id)
    local row = { farm = f, stats = st, runs = st.runs, hours = st.sec / 3600 }
    if st.runs > 0 and st.sec >= 300 then
      row.gph = st.gph
      row.xph = st.xph
      row.lift, row.driver = self:BasketLift(st.items)
      row.confidence = (st.sec >= 3600 and st.runs >= 3) and "high" or (st.sec >= 1200 and "medium" or "low")
    elseif f.shared and f.shared.gph then
      row.gph, row.xph, row.sharedOnly, row.confidence = f.shared.gph, f.shared.xph, true, "shared"
    end
    out[#out + 1] = row
  end
  table.sort(out, function(a, b) return (a.gph or -1) > (b.gph or -1) end)
  return out
end

-- Typical kills per hour from your farming sessions (default 60).
function A:KillRate()
  local kills, sec = 0, 0
  for _, r in ipairs(ns.db.sessions) do
    if r.char == ns.DB.key and (r.kills or 0) > 5 then kills, sec = kills + r.kills, sec + r.sec end
  end
  if sec < 900 then return 60, false end
  return kills / (sec / 3600), true
end

-- Mobs worth farming at your level, from your own kills and drops.
function A:Mobs(limit)
  local level = C.Level()
  local kph, measured = self:KillRate()
  local out = {}
  for key, m in pairs(ns.db.mobs) do
    if (m.kills or 0) >= 8 and (m.loots or 0) >= 5 then
      local okLevel = not m.lmax or (m.lmax >= level - 6 and (m.lmin or m.lmax) <= level + 2)
      if okLevel then
        local st = ns.Combat:MobStats(key)
        local items = {}
        for _, d in ipairs(st.drops) do items[d.id] = d.n end
        local lift = self:BasketLift(items)
        local zone
        local bestN = 0
        for map, p in pairs(m.places or {}) do if p.n > bestN then bestN, zone = p.n, C.MapName(map) end end
        out[#out + 1] = {
          key = key, name = st.name, stats = st, zone = zone, gph = st.valuePerKill * kph,
          xph = st.xpPerKill and st.xpPerKill * kph or nil, lift = lift, measuredRate = measured,
          confidence = m.kills >= 50 and "high" or (m.kills >= 20 and "medium" or "low"),
        }
      end
    end
  end
  table.sort(out, function(a, b) return a.gph > b.gph end)
  if limit then while #out > limit do table.remove(out) end end
  return out
end

-- Where each item comes from in your data: best mob or node.
function A:SourcesOf(id)
  local out = {}
  for key, m in pairs(ns.db.mobs) do
    local d = m.drops and m.drops[id]
    if d and (m.loots or 0) > 0 then out[#out + 1] = { kind = "mob", key = key, name = m.name or tostring(key), rate = d.w / m.loots, perKill = d.n / m.loots, seen = d.w, tries = m.loots } end
    local p = m.pp and m.pp.drops and m.pp.drops[id]
    if p and (m.pp.a or 0) > 0 then out[#out + 1] = { kind = "pickpocket", key = key, name = m.name or tostring(key), rate = p.w / m.pp.a, perKill = p.n / m.pp.a, seen = p.w, tries = m.pp.a } end
  end
  for name, n in pairs(ns.db.nodes) do
    local c = n.drops[id]
    if c and n.n > 0 then out[#out + 1] = { kind = n.kind or "node", key = name, name = name, rate = 1, perKill = c / n.n, seen = c, tries = n.n } end
  end
  table.sort(out, function(a, b) return a.perKill > b.perKill end)
  return out
end

-- How fast you could farm one item, from your own data: its best source
-- (mob, pickpocket target or node) and what that yields per hour of
-- farming it. Kill, pickpocket and gather rates are your measured ones.
function A:ItemRate(id)
  local unit = ns.Prices:SteadyUnit(id)
  local kph = self:KillRate()
  local ppA, nodes, sec = 0, 0, 0
  for _, r in ipairs(ns.db.sessions) do
    ppA, sec = ppA + (r.ppA or 0), sec + (r.sec or 0)
    for _, n in pairs(r.nodes or {}) do nodes = nodes + n end
  end
  local hours = sec / 3600
  local pph = (hours > 0.25 and ppA / hours > 20) and ppA / hours or 120
  local nph = (hours > 0.25 and nodes / hours > 5) and nodes / hours or 30
  -- A source counts once the item dropped 3+ times from 10+ kills or
  -- picks (3+ nodes): one lucky drop never tops the list.
  local best
  for _, s in ipairs(self:SourcesOf(id)) do
    local per, rate, enough = s.perKill, nil, (s.seen or 0) >= 3
    if s.kind == "mob" then rate, enough = kph, enough and (s.tries or 0) >= 10
    elseif s.kind == "pickpocket" then rate, enough = pph, enough and (s.tries or 0) >= 10
    else rate, enough = nph, enough and (s.tries or 0) >= 3 end
    if enough then
      local qph = per * rate
      if not best or qph * unit > best.gph then
        best = { source = s, qph = qph, gph = qph * unit,
                 confidence = ((s.seen or 0) >= 20 and "high") or ((s.seen or 0) >= 8 and "medium") or "low" }
      end
    end
  end
  return best
end

-- Market signals for items you can get or already hold.
function A:Signals()
  local out = {}
  local farmable = {}
  for key, m in pairs(ns.db.mobs) do for id in pairs(m.drops or {}) do farmable[id] = true end end
  for _, n in pairs(ns.db.nodes) do for id in pairs(n.drops) do farmable[id] = true end end
  for id in pairs(ns.Prices:Watchlist()) do
    local t = ns.Prices:Trend(id)
    if t and t.change30 and (t.n30 or 0) >= 4 then
      local held = ns.Characters:Holdings(id)
      local signal
      if t.change30 >= 0.2 then
        signal = held > 0 and "sell" or (farmable[id] and "farm" or nil)
      elseif t.change30 <= -0.2 then
        signal = (held > 0 or farmable[id]) and "hold" or nil
      end
      if signal then
        out[#out + 1] = { id = id, trend = t, held = held, farmable = farmable[id] == true, signal = signal,
                          heldValue = held * (t.cur or 0) }
      end
    end
  end
  table.sort(out, function(a, b) return math.abs(a.trend.change30) * math.max(a.heldValue, a.trend.cur) >
                                        math.abs(b.trend.change30) * math.max(b.heldValue, b.trend.cur) end)
  return out
end

-- One headline recommendation for the dashboard and HUD tooltip.
function A:Headline()
  local farms = self:Farms()
  local best = farms[1]
  if best and best.gph and not best.sharedOnly then
    local liftText = best.lift and (" (prices " .. U.signedPct(best.lift) .. " vs usual)") or ""
    return ("Best farm now: |cffffffff%s|r at %s/h%s"):format(best.farm.name, U.money(best.gph, true), liftText), best
  end
  local mobs = self:Mobs(1)
  if mobs[1] then
    return ("Best mob for you: |cffffffff%s|r in %s, about %s/h"):format(mobs[1].name, mobs[1].zone or "?", U.money(mobs[1].gph, true)), mobs[1]
  end
  return "Farm for a while and FarmSense will start ranking what pays best for you.", nil
end
