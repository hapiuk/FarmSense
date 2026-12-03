-- FarmSense: passive observations of mobs, loot and regions.
--
-- Everything here comes from events the client already fires. No combat-log or
-- chat parsing, no scanning of the world, no invented locations. Observed
-- drop rates are counts / observed loot windows, never provider reference data.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local O = { revision = 0 }
ns.Observed = O

local function db()
  ns.db.observed = ns.db.observed or { mobs = {}, loot = {}, regions = {}, revision = 0 }
  local o = ns.db.observed
  o.mobs = o.mobs or {}
  o.loot = o.loot or {}
  o.regions = o.regions or {}
  o.revision = tonumber(o.revision) or 0
  return o
end

local function bump()
  local o = db()
  o.revision = (o.revision or 0) + 1
  O.revision = o.revision
  ns:Emit("OBSERVED_UPDATED", o.revision)
end

local function npcIDFromGUID(guid)
  if type(guid) ~= "string" then return nil end
  if not (guid:match("^Creature%-") or guid:match("^Vehicle%-")) then return nil end
  local parts = {}
  for p in guid:gmatch("[^-]+") do parts[#parts + 1] = p end
  return tonumber(parts[#parts - 1]) or tonumber(parts[#parts])
end

function O:NpcIDFromGUID(guid) return npcIDFromGUID(guid) end

function O:Init()
  db()
  self.revision = db().revision
end

function O:Revision() return db().revision end

function O:ResolveNPC(id)
  id = tonumber(id)
  if not id then return nil end
  local d = ns.Data.NpcByID and ns.Data.NpcByID[id]
  if d then
    return { id = id, name = d.name, min = d.min, max = d.max, rank = d.rank, source = "reference" }
  end
  if ns.Questie and ns.Questie.available then
    local q = ns.Questie:GetNPC(id)
    if q then return q end
  end
  if ns.ForeverData and ns.ForeverData.available then
    local f = ns.ForeverData:GetNPC(id)
    if f then return f end
  end
  return { id = id, name = "NPC " .. tostring(id), source = "unknown" }
end

local function zoneOf(map)
  local r = db().regions[map]
  return r and r.zone or C.GetMapName(map)
end

function O:Region(map)
  if not map then return nil end
  local o = db()
  local r = o.regions[map]
  if not r then
    r = { map = map, zone = C.GetMapName(map), kills = 0, loots = 0, items = {}, mobs = {}, firstAt = U.now(), lastAt = 0 }
    o.regions[map] = r
  end
  return r
end

local function ensureMob(id)
  local o = db()
  local mob = o.mobs[id]
  if not mob then
    local info = O:ResolveNPC(id)
    mob = {
      id = id, name = info and info.name or ("NPC " .. tostring(id)),
      levelMin = info and info.min, levelMax = info and info.max, rank = info and info.rank,
      kills = 0, loots = 0, locations = {}, items = {},
      xpTotal = 0, xpSamples = 0, killIntervals = {},
      firstAt = U.now(), lastAt = 0, sources = {},
    }
    o.mobs[id] = mob
  end
  return mob
end

local function location(mob, map, x, y)
  local loc = mob.locations[map]
  if not loc then
    loc = { map = map, zone = zoneOf(map), x = x, y = y, kills = 0, loots = 0, items = {}, lastAt = 0 }
    mob.locations[map] = loc
  end
  if x and y then
    local n = (loc.kills or 0) + (loc.loots or 0)
    if n <= 0 then loc.x, loc.y = x, y
    else loc.x = ((loc.x or x) * (n - 1) + x) / n; loc.y = ((loc.y or y) * (n - 1) + y) / n end
  end
  return loc
end

local function pointList(mob, map)
  mob.points = mob.points or {}
  local list = mob.points[map]
  if not list then list = {}; mob.points[map] = list end
  return list
end

local function addOrMergePoint(mob, map, x, y, kills, loots, items)
  if not (x and y) then return nil end
  local list = pointList(mob, map)
  local best, bestD
  for _, p in ipairs(list) do
    local d = U.distance2(x, y, p.x, p.y)
    if d < (bestD or 0.25) then best, bestD = p, d end
  end
  if not best then
    best = { map = map, x = x, y = y, kills = 0, loots = 0, items = {}, lastAt = 0 }
    list[#list + 1] = best
    while #list > 60 do table.remove(list, 1) end
  end
  local n = (best.kills or 0) + (best.loots or 0)
  if n <= 0 then best.x, best.y = x, y else best.x = (best.x * n + x) / (n + 1); best.y = (best.y * n + y) / (n + 1) end
  best.kills = (best.kills or 0) + (kills or 0)
  best.loots = (best.loots or 0) + (loots or 0)
  best.lastAt = U.now()
  for id, v in pairs(items or {}) do
    id = tonumber(id)
    if id then best.items[id] = (best.items[id] or 0) + (U.safeNum(v) or 0) end
  end
  return best
end

function O:RecordKill(npcID, name, map, x, y, guid)
  npcID = tonumber(npcID)
  if not npcID or not map then return end
  local mob = ensureMob(npcID)
  if name and name ~= "" and (not mob.name or mob.name:find("^NPC ")) then mob.name = name end
  local now = U.now()
  mob.killIntervals = mob.killIntervals or {}
  if mob.lastKillAt and now > mob.lastKillAt then
    local delta = now - mob.lastKillAt
    if delta >= 3 and delta <= 3600 then
      mob.killIntervals[#mob.killIntervals + 1] = delta
      while #mob.killIntervals > 20 do table.remove(mob.killIntervals, 1) end
    end
  end
  mob.lastKillAt = now
  mob.kills = (mob.kills or 0) + 1
  mob.lastAt = now
  local loc = location(mob, map, x, y)
  loc.kills = (loc.kills or 0) + 1
  loc.lastAt = now
  addOrMergePoint(mob, map, x, y, 1, 0)
  local r = self:Region(map)
  r.kills = (r.kills or 0) + 1
  r.lastAt = now
  r.mobs[npcID] = mob.name
  bump()
end

-- items = { [itemID] = count }; opts = { kill = boolean, source = "loot"|"pickpocket" }
function O:RecordLootWindow(npcID, map, x, y, items, opts)
  opts = opts or {}
  npcID = tonumber(npcID)
  if not npcID or not map then return end
  local mob = ensureMob(npcID)
  local now = U.now()
  mob.loots = (mob.loots or 0) + 1
  mob.lastAt = now
  local loc = location(mob, map, x, y)
  loc.loots = (loc.loots or 0) + 1
  loc.lastAt = now
  addOrMergePoint(mob, map, x, y, 0, 1, items)
  local r = self:Region(map)
  r.loots = (r.loots or 0) + 1
  r.lastAt = now
  for id, n in pairs(items or {}) do
    id = tonumber(id); n = U.safeNum(n) or 0
    if id and n > 0 then
      mob.items[id] = (mob.items[id] or 0) + n
      loc.items[id] = (loc.items[id] or 0) + n
      r.items[id] = (r.items[id] or 0) + n
      local loot = db().loot[id]
      if not loot then loot = { id = id, name = C.GetItemName(id), count = 0, firstAt = now }; db().loot[id] = loot end
      loot.count = (loot.count or 0) + n
      loot.lastAt = now
    end
  end
  if opts.kill then
    mob.kills = (mob.kills or 0) + 1
    loc.kills = (loc.kills or 0) + 1
    r.kills = (r.kills or 0) + 1
  end
  bump()
end

function O:RecordLootItem(itemID, count, map, x, y, source)
  local o = db()
  itemID = tonumber(itemID); count = U.safeNum(count) or 0
  if not itemID or count <= 0 then return end
  local loot = o.loot[itemID]
  if not loot then loot = { id = itemID, name = C.GetItemName(itemID), count = 0, firstAt = U.now() }; o.loot[itemID] = loot end
  loot.count = (loot.count or 0) + count
  loot.lastAt = U.now()
  if map then
    local r = self:Region(map)
    r.items[itemID] = (r.items[itemID] or 0) + count
    r.lastAt = U.now()
  end
  bump()
end

function O:RecordXP(npcID, xp)
  npcID = tonumber(npcID); xp = U.safeNum(xp)
  if not npcID or not xp or xp <= 0 then return end
  local mob = ensureMob(npcID)
  mob.xpTotal = (mob.xpTotal or 0) + xp
  mob.xpSamples = (mob.xpSamples or 0) + 1
  mob.lastXPAt = U.now()
end

function O:ForgetMob(query)
  query = tostring(query or ""):lower()
  if query == "" then return nil end
  local o = db()
  local matches = {}
  for id, mob in pairs(o.mobs or {}) do
    local name = tostring(mob.name or ""):lower()
    if tostring(id) == query or name == query or name:find(query, 1, true) then
      matches[#matches + 1] = { id = id, mob = mob }
    end
  end
  if #matches == 0 then return nil end
  -- Exact matches win; otherwise require a unique fuzzy match.
  local exact = {}
  for _, m in ipairs(matches) do if tostring(m.id) == query or tostring(m.mob.name or ""):lower() == query then exact[#exact + 1] = m end end
  if #exact == 1 then matches = exact
  elseif #matches > 1 then return false, matches end
  local m = matches[1]
  o.mobs[m.id] = nil
  for _, r in pairs(o.regions or {}) do if r.mobs then r.mobs[m.id] = nil end end
  bump()
  return m.mob.name or tostring(m.id)
end

function O:GetMob(id) return db().mobs[tonumber(id)] end

function O:GetMobs(map)
  local out = {}
  for _, mob in pairs(db().mobs) do
      local any = false
      for m, list in pairs(mob.points or {}) do
        if not map or m == map then
          for _, p in ipairs(list) do
            any = true
            out[#out + 1] = {
              id = mob.id, name = mob.name, map = m, zone = zoneOf(m),
              x = p.x, y = p.y, kills = p.kills or 0, loots = p.loots or 0,
              levelMin = mob.levelMin, levelMax = mob.levelMax, rank = mob.rank,
              items = p.items or mob.items,
            }
          end
        end
      end
      if not any then
        for m, loc in pairs(mob.locations or {}) do
          if not map or m == map then
            out[#out + 1] = {
              id = mob.id, name = mob.name, map = m, zone = loc.zone,
              x = loc.x, y = loc.y, kills = loc.kills or 0, loots = loc.loots or 0,
              levelMin = mob.levelMin, levelMax = mob.levelMax, rank = mob.rank,
              items = loc.items or mob.items,
            }
          end
        end
      end
  end
  table.sort(out, function(a, b) return (a.kills or 0) + (a.loots or 0) > (b.kills or 0) + (b.loots or 0) end)
  return out
end

function O:GetMobPointsNear(map, x, y, radius, limit)
  local out, r2 = {}, (radius or 0.1) ^ 2
  for _, mob in pairs(db().mobs) do
      local list = (mob.points or {})[map]
      if not list or #list == 0 then
        local legacy = (mob.locations or {})[map]
        if legacy then list = { legacy } end
      end
      for _, p in ipairs(list or {}) do
        if p.x and p.y then
          local d = U.distance2(p.x, p.y, x, y)
          if d <= r2 then out[#out + 1] = { mob = mob, loc = p, d = d } end
        end
      end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  local result = {}
  for i = 1, math.min(limit or 8, #out) do
    local o = out[i]
    result[#result + 1] = {
      map = map, x = o.loc.x, y = o.loc.y, name = o.mob.name,
      npcID = o.mob.id, kills = o.loc.kills, loots = o.loc.loots,
    }
  end
  return result
end

function O:GetLoot()
  local out = {}
  for _, rec in pairs(db().loot) do out[#out + 1] = rec end
  table.sort(out, function(a, b) return (a.count or 0) > (b.count or 0) end)
  return out
end

function O:GetRegionOverview(map)
  local r = self:Region(map)
  local mobTypes, lootTypes = 0, 0
  for _ in pairs(r.mobs or {}) do mobTypes = mobTypes + 1 end
  for _ in pairs(r.items or {}) do lootTypes = lootTypes + 1 end
  return {
    map = map, zone = r.zone, kills = r.kills or 0, loots = r.loots or 0,
    mobTypes = mobTypes, lootTypes = lootTypes, items = r.items,
    firstAt = r.firstAt, lastAt = r.lastAt,
  }
end

function O:GetObservedRate(npcID)
  local mob = db().mobs[tonumber(npcID)]
  if not mob then return nil end
  local avgXP = (mob.xpSamples or 0) > 0 and ((mob.xpTotal or 0) / mob.xpSamples) or nil
  local interval = U.median(mob.killIntervals)
  local killsPerHour = interval and interval > 0 and (3600 / interval) or nil
  return {
    xpPerKill = avgXP, xpSamples = mob.xpSamples or 0,
    killInterval = interval, killsPerHour = killsPerHour,
    killSamples = #(mob.killIntervals or {}),
    kills = mob.kills or 0, loots = mob.loots or 0,
  }
end

local function newObservedFarm(map, cellX, cellY, mobs, nodes)
  local zone = C.GetMapName(map)
  local totalW, sumX, sumY = 0, 0, 0
  local spots = {}
  local cell = {}
  for _, m in ipairs(mobs) do
    local w = (m.kills or 0) + (m.loots or 0)
    if w <= 0 then w = 1 end
    totalW = totalW + w
    sumX = sumX + (m.x or 0) * w
    sumY = sumY + (m.y or 0) * w
    local key = ("%d:%d"):format(math.floor((m.x or 0) / 6), math.floor((m.y or 0) / 6))
    local c = cell[key]
    if not c then c = { x = 0, y = 0, n = 0 }; cell[key] = c end
    c.x = (c.x * c.n + (m.x or 0)) / (c.n + 1)
    c.y = (c.y * c.n + (m.y or 0)) / (c.n + 1)
    c.n = c.n + w
  end
  for _, c in pairs(cell) do spots[#spots + 1] = { x = U.round(c.x, 2), y = U.round(c.y, 2), n = c.n } end
  table.sort(spots, function(a, b) return a.n > b.n end)
  spots = { unpack(spots, 1, math.min(6, #spots)) }
  local hub = spots[1] or { x = U.round(sumX / totalW, 2), y = U.round(sumY / totalW, 2) }
  -- nearest-neighbour route
  local route, remaining = {}, {}
  for i = 2, #spots do remaining[#remaining + 1] = spots[i] end
  if hub then route[1] = { x = hub.x, y = hub.y } end
  local cur = route[1]
  while cur and #remaining > 0 do
    local bi, bd
    for i, p in ipairs(remaining) do
      local d = U.distance2(cur.x, cur.y, p.x, p.y)
      if not bd or d < bd then bd, bi = d, i end
    end
    cur = table.remove(remaining, bi)
    route[#route + 1] = { x = cur.x, y = cur.y }
  end
  local totalLoots, totalKills = 0, 0
  local drops, mobList = {}, {}
  local items = {}
  local lo, hi, levelW, levelSum = nil, nil, 0, 0
  for _, m in ipairs(mobs) do
    totalLoots = totalLoots + (m.loots or 0)
    totalKills = totalKills + (m.kills or 0)
    mobList[#mobList + 1] = { id = m.id, name = m.name, kills = m.kills, loots = m.loots, min = m.levelMin, max = m.levelMax }
    for id, n in pairs(m.items or {}) do items[id] = (items[id] or 0) + n end
    if m.levelMin then lo = math.min(lo or m.levelMin, m.levelMin) end
    if m.levelMax then hi = math.max(hi or m.levelMax, m.levelMax) end
    local lv = m.levelMin and m.levelMax and (m.levelMin + m.levelMax) / 2 or nil
    if lv then local w = math.max(1, (m.kills or 0) + (m.loots or 0)); levelSum = levelSum + lv * w; levelW = levelW + w end
  end
  for id, n in pairs(items) do
    drops[#drops + 1] = {
      id = id, name = C.GetItemName(id), count = n,
      chance = totalLoots > 0 and U.round(n / totalLoots * 100, 2) or nil,
      quest = false, quality = "OBSERVED",
    }
  end
  table.sort(drops, function(a, b) return (a.count or 0) > (b.count or 0) end)
  drops = { unpack(drops, 1, math.min(10, #drops)) }
  local nodeList = {}
  for _, n in ipairs(nodes or {}) do
    nodeList[#nodeList + 1] = { id = n.id, name = n.name, kind = n.kind, x = n.x, y = n.y }
  end
  local activity = totalKills + totalLoots
  return {
    id = "obs_" .. tostring(U.hash(("%d:%d:%d"):format(map, cellX, cellY))),
    name = ("Observed: %s — %s"):format(zone, mobList[1] and mobList[1].name or "area"),
    zone = zone, map = map, side = "any", faction = "Any",
    levelMin = lo, levelMax = hi,
    avgLevel = levelW > 0 and U.round(levelSum / levelW, 1) or nil,
    spawnCount = activity, density = math.max(1, math.min(5, math.ceil(math.sqrt(activity) / 2))),
    solo = nil, group = nil,
    hub = { x = hub.x, y = hub.y }, spots = spots, route = route,
    spawns = {}, npcs = mobList, drops = drops, questDrops = {},
    nodes = nodeList,
    kills = totalKills, loots = totalLoots,
    derived = "observed-cluster", confidence = "OBSERVED",
    notes = "Observed from your own loot/kill windows. Drop rates use observed loot windows; no respawn or yield is inferred.",
    source = { observations = "FarmSense" },
  }
end

function O:GetObservedFarms()
  local o = db()
  local byZone = {}
  for _, mob in pairs(o.mobs) do
      local pointSet = {}
      for map, list in pairs(mob.points or {}) do for _, p in ipairs(list) do pointSet[#pointSet + 1] = { map = map, loc = p } end end
      if #pointSet == 0 then for map, loc in pairs(mob.locations or {}) do pointSet[#pointSet + 1] = { map = map, loc = loc } end end
      for _, item in ipairs(pointSet) do
        local map, loc = item.map, item.loc
        local activity = (loc.kills or 0) + (loc.loots or 0)
        if activity > 0 and loc.x and loc.y then
          local cx = math.floor(loc.x / 8)
          local cy = math.floor(loc.y / 8)
          local key = ("%d:%d:%d"):format(map, cx, cy)
          local z = byZone[key]
          if not z then z = { map = map, cx = cx, cy = cy, mobs = {}, activity = 0 }; byZone[key] = z end
          z.mobs[#z.mobs + 1] = {
            id = mob.id, name = mob.name, kills = loc.kills or 0, loots = loc.loots or 0,
            x = loc.x, y = loc.y, levelMin = mob.levelMin, levelMax = mob.levelMax,
            items = loc.items or mob.items,
          }
          z.activity = z.activity + activity
        end
      end
  end
  local farms = {}
  for key, z in pairs(byZone) do
    if #z.mobs >= 2 and z.activity >= 4 then
      local nodes = {}
      if ns.Gathering then
        nodes = ns.Gathering:NodesNear(z.map, (z.cx + 0.5) * 8, (z.cy + 0.5) * 8, 0.08, 6)
      end
      local f = newObservedFarm(z.map, z.cx, z.cy, z.mobs, nodes)
      f.observedActivity = z.activity
      farms[#farms + 1] = f
    end
  end
  table.sort(farms, function(a, b) return (a.observedActivity or 0) > (b.observedActivity or 0) end)
  return farms
end

function O:GetRegions()
  local out = {}
  for _, r in pairs(db().regions) do
    out[#out + 1] = self:GetRegionOverview(r.map)
  end
  table.sort(out, function(a, b) return (a.lastAt or 0) > (b.lastAt or 0) end)
  return out
end
