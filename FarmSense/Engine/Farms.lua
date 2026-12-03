-- FarmSense: farm catalogue, saved farms, generated loops and named routes.
--
-- Reference farms are bundled imported spawn clusters. Observed farms are
-- built from the player's own loot/kill windows. Saved farms are full copies,
-- so a saved farm survives reference-data rebuilds. Routes are named point
-- lists stored account-wide and can belong to a farm or stand alone.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local F = { observedCache = nil, observedRevision = nil }
F.Data = ns.Data
ns.Farms = F

local function ensure()
  ns.db.savedFarms = ns.db.savedFarms or {}
  ns.db.routes = ns.db.routes or {}
end

function F:Init()
  ensure()
  self.observedCache, self.observedRevision = nil, nil
end

function F:InvalidateObserved()
  self.observedCache, self.observedRevision = nil, nil
  ns:Emit("FARMS_UPDATED")
end

function F:GetObserved()
  local rev = ns.Observed and ns.Observed:Revision() or 0
  if self.observedCache and self.observedRevision == rev then return self.observedCache end
  self.observedCache = ns.Observed and ns.Observed:GetObservedFarms() or {}
  self.observedRevision = rev
  return self.observedCache
end

function F:Get(id)
  if not id then return nil end
  ensure()
  if ns.db.savedFarms[id] then return ns.db.savedFarms[id] end
  if ns.db.autoFarms and ns.db.autoFarms[id] then
    local auto = ns.db.autoFarms[id]
    if ns.db.settings.autoGenerateRoutes == false then return nil end
    return auto
  end
  if self.Data and self.Data.ByID and self.Data.ByID[id] then return self.Data.ByID[id] end
  if self.Data and self.Data.LegacyFarms and self.Data.LegacyFarms[id] then return self.Data.LegacyFarms[id] end
  for _, farm in ipairs(self:GetObserved()) do if farm.id == id then return farm end end
  return nil
end

function F:IsSaved(id)
  return id and ns.db.savedFarms and ns.db.savedFarms[id] ~= nil
end

function F:SaveFarm(farm)
  if type(farm) ~= "table" or type(farm.id) ~= "string" then return false, "invalid farm" end
  if not (farm.map and farm.hub and farm.hub.x and farm.hub.y) then return false, "farm has no usable location" end
  ensure()
  local copy = U.copy(farm)
  copy.savedAt = U.now()
  copy.userSaved = true
  ns.db.savedFarms[farm.id] = copy
  ns:Emit("FARMS_UPDATED")
  return true
end

function F:SaveReference(id)
  local farm = self.Data and self.Data.ByID and self.Data.ByID[id]
  if not farm and self.Data and self.Data.LegacyFarms then farm = self.Data.LegacyFarms[id] end
  if not farm then
    for _, f in ipairs(self:GetObserved()) do if f.id == id then farm = f; break end end
  end
  if not farm then return false, "unknown farm" end
  return self:SaveFarm(farm)
end

function F:RemoveSaved(id)
  ensure()
  if ns.db.savedFarms[id] then
    ns.db.savedFarms[id] = nil
    ns:Emit("FARMS_UPDATED")
    return true
  end
  return false
end

function F:All()
  ensure()
  local out, seen = {}, {}
  for _, farm in ipairs(self.Data.Farms or {}) do
    local use = ns.db.savedFarms[farm.id] or farm
    out[#out + 1] = use; seen[use.id] = true
  end
  for _, farm in ipairs(self:GetObserved()) do
    if not seen[farm.id] then
      out[#out + 1] = ns.db.savedFarms[farm.id] or farm
      seen[farm.id] = true
    end
  end
  for id, farm in pairs(ns.db.savedFarms) do
    if not seen[id] then out[#out + 1] = farm; seen[id] = true end
  end
  return out
end

function F:GetAuto()
  local out = {}
  if ns.db.settings.autoGenerateRoutes == false then return out end
  for _, farm in pairs(ns.db.autoFarms or {}) do
    out[#out + 1] = farm
  end
  table.sort(out, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
  return out
end

function F:DeleteAuto(id)
  if ns.AutoRoutes then return ns.AutoRoutes:Delete(id) end
  return false
end

function F:GetSaved()
  ensure()
  local out = {}
  for _, farm in pairs(ns.db.savedFarms) do out[#out + 1] = farm end
  table.sort(out, function(a, b) return (a.savedAt or 0) > (b.savedAt or 0) end)
  return out
end

function F:GetByMap(mapID)
  local out = {}
  for _, farm in ipairs(self:All()) do if farm.map == mapID then out[#out + 1] = farm end end
  return out
end

-- --- Generated farm loop ---------------------------------------------------

local function addPoint(points, seen, x, y, title, kind)
  if not (x and y) then return end
  local key = ("%d:%d"):format(math.floor(x * 8 + 0.5), math.floor(y * 8 + 0.5))
  if seen[key] then return end
  seen[key] = true
  points[#points + 1] = { x = U.round(x, 2), y = U.round(y, 2), title = title or kind or "Farm stop", kind = kind or "waypoint" }
end

function F:GetFarmNodes(farm)
  local out, seen = {}, {}
  local function add(n)
    if not (n and n.x and n.y) then return end
    local key = ("%d:%d:%s"):format(math.floor(n.x * 8 + 0.5), math.floor(n.y * 8 + 0.5), tostring(n.kind or ""))
    if seen[key] then return end
    seen[key] = true
    out[#out + 1] = n
  end
  if ns.Gathering and farm.hub then
    for _, n in ipairs(ns.Gathering:NodesNear(farm.map, farm.hub.x, farm.hub.y, 0.09, 10)) do
      add({ id = n.id, name = n.name, kind = n.kind, x = n.x, y = n.y,
        observed = true, visits = n.visits, revisitMedian = n.revisitMedian, source = "observed" })
    end
  end
  table.sort(out, function(a, b)
    if a.observed ~= b.observed then return a.observed end
    return U.distance2(a.x, a.y, farm.hub.x, farm.hub.y) < U.distance2(b.x, b.y, farm.hub.x, farm.hub.y)
  end)
  return out
end

function F:GetFarmMobs(farm)
  local out, seen = {}, {}
  for _, npc in ipairs(farm.npcs or {}) do
    if npc.id then
      seen[npc.id] = true
      out[#out + 1] = {
        id = npc.id, name = npc.name, min = npc.min, max = npc.max, rank = npc.rank,
        spawns = npc.spawns, kills = 0, loots = 0, observed = false, source = "reference",
      }
    end
  end
  if ns.Observed and farm.hub then
    for _, mob in ipairs(ns.Observed:GetMobPointsNear(farm.map, farm.hub.x, farm.hub.y, 0.11, 12)) do
      local rec = ns.Observed:GetMob(mob.npcID)
      if rec then
        local existing = nil
        for _, e in ipairs(out) do if e.id == mob.npcID then existing = e; break end end
        if existing then
          existing.kills = (existing.kills or 0) + (mob.kills or 0)
          existing.loots = (existing.loots or 0) + (mob.loots or 0)
          existing.observed = true
        elseif not seen[mob.npcID] then
          seen[mob.npcID] = true
          out[#out + 1] = {
            id = mob.npcID, name = rec.name, min = rec.levelMin, max = rec.levelMax,
            rank = rec.rank, kills = mob.kills or 0, loots = mob.loots or 0,
            observed = true, source = "observed",
          }
        end
      end
    end
  end
  -- Resolve missing levels from optional data libraries once, so difficulty
  -- and the farm detail do not depend on which addon loaded first.
  for _, e in ipairs(out) do
    if (e.min == nil or e.max == nil) and e.id then
      local lo, hi, rank = ns:GetMobLevels(e.id)
      e.min = e.min or lo
      e.max = e.max or hi
      e.rank = e.rank or rank
    end
  end
  table.sort(out, function(a, b)
    if (a.observed ~= b.observed) then return a.observed end
    return (a.kills or 0) + (a.loots or 0) > (b.kills or 0) + (b.loots or 0)
  end)
  return out
end

function F:GetFarmDrops(farm)
  local out, byID = {}, {}
  local function add(d)
    if not d or not d.id then return end
    local e = byID[d.id]
    if not e then
      local info = C.GetItemInfo(d.id)
      e = { id = d.id, name = d.name or C.GetItemName(d.id), chance = d.chance, maxChance = d.maxChance,
        quest = d.quest == true or (info and info.classID == 12) == true,
        count = d.count, observed = d.quality == "OBSERVED", quality = d.quality }
      byID[d.id] = e; out[#out + 1] = e
    else
      if d.chance and (not e.chance or d.chance > e.chance) then e.chance = d.chance end
      if d.maxChance and (not e.maxChance or d.maxChance > e.maxChance) then e.maxChance = d.maxChance end
      if d.count then e.count = (e.count or 0) + d.count end
    end
  end
  for _, d in ipairs(farm.drops or {}) do add(d) end
  for _, d in ipairs(farm.questDrops or {}) do add(d) end
  -- Observed drops from nearby mobs supersede reference chances for their item.
  if ns.Observed and farm.hub then
    local counts, windows = {}, 0
    for _, mob in ipairs(ns.Observed:GetMobPointsNear(farm.map, farm.hub.x, farm.hub.y, 0.11, 12)) do
      local rec = ns.Observed:GetMob(mob.npcID)
      if rec then
        windows = windows + (mob.loots or 0)
        for id, n in pairs(rec.items or {}) do counts[id] = (counts[id] or 0) + n end
      end
    end
    for id, n in pairs(counts) do
      local e = byID[id]
      if not e then
        local info = C.GetItemInfo(id)
        e = { id = id, name = C.GetItemName(id), observed = true, count = n, quality = "OBSERVED",
          quest = (info and info.classID == 12) == true }
        byID[id] = e; out[#out + 1] = e
      else
        e.observedCount = n
        e.observed = true
        if windows > 0 then e.observedChance = U.round(n / windows * 100, 2) end
      end
    end
  end
  table.sort(out, function(a, b)
    if (a.observed or false) ~= (b.observed or false) then return a.observed end
    return (a.chance or a.observedChance or 0) > (b.chance or b.observedChance or 0)
  end)
  return out
end

function F:BuildFarmRoute(farm)
  if not (farm and farm.map and farm.hub) then return nil end
  local points, seen = {}, {}
  addPoint(points, seen, farm.hub.x, farm.hub.y, farm.name or "Farm", "hub")
  -- A recorded route is the player's exact walk: keep every observed point.
  -- Generated/reference farms still use a local radius so they do not pull in
  -- unrelated observations from the rest of the zone.
  local recorded = farm.recorded == true
  local LOCAL = (recorded or farm.generated) and 100 or 15
  local function localPoint(p)
    return p and p.x and p.y and U.distance(p.x, p.y, farm.hub.x, farm.hub.y) <= LOCAL
  end
  for _, p in ipairs(farm.route or {}) do
    if localPoint(p) then addPoint(points, seen, p.x, p.y, farm.name or "Farm stop", "route") end
  end
  if #points <= 1 then
    for _, p in ipairs(farm.spots or {}) do
      if localPoint(p) then addPoint(points, seen, p.x, p.y, farm.name or "Farm spot", "route") end
    end
  end
  -- Generated farms already carry a clustered, ordered route from the Route
  -- builder. Do not append every nearby resource point to it: that was what
  -- made the loop touch far more locations than the player selected.
  if not farm.generated then
    for _, n in ipairs(self:GetFarmNodes(farm)) do
      addPoint(points, seen, n.x, n.y, (n.observed and "Observed node: " or "Node: ") .. tostring(n.name or n.kind), "node")
    end
    if ns.Observed and farm.hub then
      for _, mob in ipairs(ns.Observed:GetMobPointsNear(farm.map, farm.hub.x, farm.hub.y, 0.11, 6)) do
        addPoint(points, seen, mob.x, mob.y, "Kill area: " .. tostring(mob.name), "mob")
      end
    end
  end
  if #points == 0 then return nil, "this farm has no route or known points" end
  -- Collapse points that are so close together that navigating to each one is
  -- just busywork. The hub is always kept; the cap keeps the on-map loop
  -- readable and the traversal sensible.
  local compacted = { points[1] }
  local minDistance = recorded and 0.2 or (farm.generated and 1.5 or 1.8)
  local maxPoints = recorded and 64 or (farm.generated and 18 or 14)
  for i = 2, #points do
    local p = points[i]
    local keep = true
    for _, q in ipairs(compacted) do
      if U.distance(p.x, p.y, q.x, q.y) < minDistance then keep = false; break end
    end
    if keep then compacted[#compacted + 1] = p end
    if #compacted >= maxPoints then break end
  end
  points = compacted
  for _, p in ipairs(points) do p.map = farm.map end
  -- Close the loop at the hub for map display; navigation wraps without
  -- immediately re-arriving because it advances after a dwell.
  local last = points[#points]
  if #points > 1 and not (last and last.x == points[1].x and last.y == points[1].y) then
    points[#points + 1] = { map = farm.map, x = U.round(farm.hub.x, 2), y = U.round(farm.hub.y, 2), title = "Loop return", kind = "hub" }
  end
  return {
    name = (farm.name or "Farm") .. " loop",
    farmID = farm.id, map = farm.map, points = points, loop = true, generated = true,
  }
end

-- --- Named routes ----------------------------------------------------------

function F:GetRoute(id)
  ensure()
  local r = ns.db.routes[id]
  if r and r.auto and ns.db.settings.autoGenerateRoutes == false then return nil end
  return r
end

function F:GetRoutes(farmID)
  ensure()
  local out = {}
  for _, r in pairs(ns.db.routes) do
    if (not r.auto or ns.db.settings.autoGenerateRoutes ~= false)
      and (not farmID or r.farmID == farmID) then out[#out + 1] = r end
  end
  table.sort(out, function(a, b) return (a.updatedAt or a.createdAt or 0) > (b.updatedAt or b.createdAt or 0) end)
  return out
end

local function validateRoute(route)
  if type(route) ~= "table" then return false, "invalid route" end
  if not route.map then return false, "route has no map" end
  if type(route.points) ~= "table" or #route.points == 0 then return false, "route has no points" end
  for _, p in ipairs(route.points) do
    if not (p.x and p.y and p.x >= 0 and p.x <= 100 and p.y >= 0 and p.y <= 100) then return false, "invalid route point" end
  end
  if type(route.name) ~= "string" or U.trim(route.name) == "" then route.name = "Unnamed route" end
  return true
end

function F:SaveRoute(route)
  ensure()
  local ok, err = validateRoute(route)
  if not ok then return nil, err end
  local now = U.now()
  local copy = U.copy(route)
  copy.points = U.copy(route.points)
  copy.name = U.trim(route.name)
  copy.loop = route.loop == true
  if not copy.id then
    copy.id = "route_" .. tostring(U.hash(copy.name .. ":" .. tostring(now) .. ":" .. tostring(#copy.points)))
    copy.createdAt = now
  end
  copy.updatedAt = now
  ns.db.routes[copy.id] = copy
  ns:Emit("ROUTES_UPDATED", copy)
  return copy
end

function F:DeleteRoute(id)
  ensure()
  if ns.db.routes[id] then
    local old = ns.db.routes[id]
    if old.auto and old.farmID then
      ns.db.autoDismissed[old.farmID] = true
      ns.db.autoFarms[old.farmID] = nil
    end
    ns.db.routes[id] = nil
    ns:Emit("ROUTES_UPDATED")
    return true
  end
  return false
end

function F:GetRoutePoints(route)
  if not route then return {} end
  return route.points or {}
end

function F:AddRoutePoint(routeID, x, y, title, kind)
  local route = self:GetRoute(routeID)
  if not route then return false, "route not found" end
  local ok, err = validateRoute({ map = route.map, name = route.name, points = { { x = x, y = y } } })
  if not ok then return false, err end
  route.points[#route.points + 1] = { x = U.round(x, 2), y = U.round(y, 2), title = title or "Waypoint", kind = kind or "waypoint" }
  route.autoEdited = route.auto == true or nil
  route.updatedAt = U.now()
  ns:Emit("ROUTES_UPDATED", route)
  return true
end

function F:RemoveRoutePoint(routeID, index)
  local route = self:GetRoute(routeID)
  if not route then return false, "route not found" end
  index = tonumber(index)
  if not index or not route.points[index] then return false, "invalid point" end
  if #route.points <= 1 then return false, "a route needs at least one point" end
  table.remove(route.points, index)
  route.autoEdited = route.auto == true or nil
  route.updatedAt = U.now()
  ns:Emit("ROUTES_UPDATED", route)
  return true
end

function F:MoveRoutePoint(routeID, index, direction)
  local route = self:GetRoute(routeID)
  if not route then return false, "route not found" end
  index = tonumber(index); direction = tonumber(direction) or -1
  local target = index + direction
  if not route.points[index] or not route.points[target] then return false, "cannot move" end
  route.points[index], route.points[target] = route.points[target], route.points[index]
  route.autoEdited = route.auto == true or nil
  route.updatedAt = U.now()
  ns:Emit("ROUTES_UPDATED", route)
  return true
end

function F:SetRouteLoop(routeID, loop)
  local route = self:GetRoute(routeID)
  if not route then return false, "route not found" end
  route.loop = loop == true
  route.autoEdited = route.auto == true or nil
  route.updatedAt = U.now()
  ns:Emit("ROUTES_UPDATED", route)
  return true
end

function F:RenameRoute(routeID, name)
  local route = self:GetRoute(routeID)
  if not route then return false, "route not found" end
  name = U.trim(name)
  if name == "" then return false, "name cannot be empty" end
  route.name = name
  route.autoEdited = route.auto == true or nil
  route.updatedAt = U.now()
  ns:Emit("ROUTES_UPDATED", route)
  return true
end

-- --- Stats / activity ------------------------------------------------------

function F:GetFarmStats(farmID, charKey)
  local out = { sessions = 0, seconds = 0, kills = 0, xp = 0, cash = 0, vendor = 0, market = 0, best = 0, lastAt = 0, chars = {},
    fullSessions = 0, fullSeconds = 0, fullKills = 0, fullXp = 0, fullCash = 0, fullVendor = 0, fullMarket = 0, fullBest = 0 }
  local seen = {}
  for _, s in ipairs(ns.db.history or {}) do
    if s.farmID == farmID and (not charKey or s.charKey == charKey) then
      out.sessions = out.sessions + 1
      out.seconds = out.seconds + (s.seconds or 0)
      out.kills = out.kills + (s.kills or 0)
      out.xp = out.xp + (s.xp or 0)
      out.cash = out.cash + (s.cash or 0)
      out.vendor = out.vendor + (s.vendor or 0)
      out.market = out.market + (s.market or 0)
      out.best = out.best + (s.best or 0)
      if s.fullLoop then
        out.fullSessions = out.fullSessions + 1
        out.fullSeconds = out.fullSeconds + (s.seconds or 0)
        out.fullKills = out.fullKills + (s.kills or 0)
        out.fullXp = out.fullXp + (s.xp or 0)
        out.fullCash = out.fullCash + (s.cash or 0)
        out.fullVendor = out.fullVendor + (s.vendor or 0)
        out.fullMarket = out.fullMarket + (s.market or 0)
        out.fullBest = out.fullBest + (s.best or 0)
      end
      out.lastAt = math.max(out.lastAt, s.endedAt or 0)
      if s.charName and not seen[s.charKey] then
        seen[s.charKey] = true
        out.chars[#out.chars + 1] = s.charName
      end
    end
  end
  if out.sessions == 0 and charKey == ns.DB:GetCharKey() then
    local st = ns.char.stats and ns.char.stats[farmID]
    if st then
      out.sessions = st.sessions or 0; out.seconds = st.seconds or 0; out.kills = st.kills or 0
      out.xp = st.xp or 0; out.cash = st.cash or 0; out.vendor = st.vendor or 0
      out.market = st.market or 0; out.lastAt = st.lastAt or 0
    end
  end
  out.xpPerHour = out.seconds > 0 and out.xp * 3600 / out.seconds or 0
  out.killsPerHour = out.seconds > 0 and out.kills * 3600 / out.seconds or 0
  out.cashPerHour = out.seconds > 0 and out.cash * 3600 / out.seconds or 0
  out.gold = out.cash + (out.best > 0 and out.best or out.vendor)
  out.goldPerHour = out.seconds > 0 and out.gold * 3600 / out.seconds or 0
  -- Average kills and duration are defined over completed loops only. Partial
  -- runs still appear in the recent-run table and in period totals, but they
  -- must not drag these two averages down.
  out.allAvgKills = out.sessions > 0 and out.kills / out.sessions or 0
  out.allAvgSeconds = out.sessions > 0 and out.seconds / out.sessions or 0
  out.avgKills = out.fullSessions > 0 and out.fullKills / out.fullSessions or 0
  out.avgSeconds = out.fullSessions > 0 and out.fullSeconds / out.fullSessions or 0
  out.fullGold = out.fullCash + (out.fullBest > 0 and out.fullBest or out.fullVendor)
  out.fullGoldPerHour = out.fullSeconds > 0 and out.fullGold * 3600 / out.fullSeconds or 0
  out.fullAvgKills = out.fullSessions > 0 and out.fullKills / out.fullSessions or 0
  out.fullAvgSeconds = out.fullSessions > 0 and out.fullSeconds / out.fullSessions or 0
  return out
end

function F:IsFavorite(id) return ns.db.favoriteFarms[id] == true end

function F:ToggleFavorite(id)
  if not id then return false end
  if ns.db.favoriteFarms[id] then ns.db.favoriteFarms[id] = nil else ns.db.favoriteFarms[id] = true end
  ns:Emit("FARMS_UPDATED")
  return ns.db.favoriteFarms[id] == true
end

local function levelTier(level, playerLevel)
  -- Standard tiers, inclusive at the boundaries:
  --   Easy    level <= player - 2
  --   Normal  player - 1 .. player + 1
  --   Hard    level >= player + 2
  if level <= playerLevel - 2 then return "Easy", 1 end
  if level >= playerLevel + 2 then return "Hard", 3 end
  return "Normal", 2
end

function F:GetFarmDifficulty(farm, playerLevel)
  playerLevel = tonumber(playerLevel) or ns:GetPlayer().level or 1
  if type(farm) ~= "table" then return "Unknown", 4 end
  local lo, hi = nil, nil
  local function add(minLevel, maxLevel)
    minLevel, maxLevel = tonumber(minLevel), tonumber(maxLevel)
    if minLevel and not maxLevel then maxLevel = minLevel end
    if maxLevel and not minLevel then minLevel = maxLevel end
    if minLevel and maxLevel then
      if minLevel > maxLevel then minLevel, maxLevel = maxLevel, minLevel end
      lo = math.min(lo or minLevel, minLevel)
      hi = math.max(hi or maxLevel, maxLevel)
    end
  end

  -- 1. Actual NPC records attached to the farm (reference/generated/new
  --    recordings). These are the most specific evidence.
  for _, npc in ipairs(farm.npcs or {}) do add(npc.min, npc.max) end

  -- 2. Mob levels recorded during the route itself. A recorded farm used to
  --    have no NPC data, so it fell through to the whole-zone maximum (for
  --    example Durotar 30) and was wrongly labelled Hard even for low-level
  --    boars. The route's own kills are the correct evidence.
  local killRows = farm.overview and farm.overview.killRows or {}
  for _, row in pairs(killRows) do
    if type(row) == "table" then
      local minLevel, maxLevel = tonumber(row.levelMin), tonumber(row.levelMax)
      if (not minLevel or not maxLevel) and row.npcID then
        local lo2, hi2 = ns:GetMobLevels(row.npcID)
        minLevel, maxLevel = minLevel or lo2, maxLevel or hi2
      end
      add(minLevel, maxLevel)
    end
  end

  -- 3. Explicit route level range (imported/shared or generated farms).
  --    Only when there is no more specific NPC/kill evidence. A saved farm
  --    can carry the zone's full span as a fallback (e.g. Durotar 3-30); that
  --    must not widen a known 5-6 camp into Hard.
  if not lo then
    local fl = tonumber(farm.levelMin) or tonumber(farm.avgLevel) or tonumber(farm.levelMax)
    local fh = tonumber(farm.levelMax) or tonumber(farm.avgLevel) or tonumber(farm.levelMin)
    local zone = ns.Data and ns.Data.Zones and ns.Data.Zones[farm.map]
    local broadZone = zone and fl == tonumber(zone.minLevel) and fh == tonumber(zone.maxLevel)
    if not broadZone then add(fl, fh) end
  end

  -- 4. Nearby observed mobs are a last resort; only used when the route has
  --    no specific mob/level/range evidence.
  if not lo then
    for _, npc in ipairs(self:GetFarmMobs(farm)) do add(npc.min, npc.max) end
  end

  -- Never substitute the entire zone level span. Durotar spans 3–30, so its
  -- maximum says nothing about the mobs in one camp and produced false Hard
  -- ratings. If no evidence exists, say Unknown.
  if not lo or not hi then return "Unknown", 4 end
  return levelTier(hi, playerLevel)
end

function F:GetFarmMaterials(farm, limit)
  local counts = {}
  if farm and farm.overview then
    for _, row in pairs(farm.overview.lootRows or {}) do
      if row.id then counts[row.id] = (counts[row.id] or 0) + (row.count or 0) end
    end
  end
  for _, s in ipairs(ns.db.history or {}) do
    if s.farmID == (farm and farm.id) then
      for _, m in ipairs(s.materials or {}) do
        if m.id then counts[m.id] = (counts[m.id] or 0) + (m.count or 0) end
      end
    end
  end
  local out = {}
  for id, n in pairs(counts) do out[#out + 1] = { id = id, name = C.GetItemName(id), count = n } end
  table.sort(out, function(a, b) return (a.count or 0) > (b.count or 0) end)
  local top = {}
  for i = 1, math.min(limit or 5, #out) do top[i] = out[i] end
  return top
end

function F:GetFarmActivity(farm)
  if not (farm and farm.hub) then return { kills = 0, loots = 0, mobs = 0 } end
  local kills, loots, mobs = 0, 0, 0
  if ns.Observed then
    for _, mob in ipairs(ns.Observed:GetMobPointsNear(farm.map, farm.hub.x, farm.hub.y, 0.11, 20)) do
      kills = kills + (mob.kills or 0); loots = loots + (mob.loots or 0); mobs = mobs + 1
    end
  end
  return { kills = kills, loots = loots, mobs = mobs }
end

function F:GetRecentSessions(farmID, limit)
  local out = {}
  for i = #(ns.db.history or {}), 1, -1 do
    local s = ns.db.history[i]
    if not farmID or s.farmID == farmID then
      out[#out + 1] = s
      if #out >= (limit or 10) then break end
    end
  end
  return out
end

function F:GetLevelRange(farm)
  if not farm then return nil, nil end
  return farm.levelMin, farm.levelMax
end

function F:GetRelatedReferenceFarm(observed)
  if not (observed and observed.hub) then return nil end
  local best, bestD
  for _, farm in ipairs(self.Data.Farms or {}) do
    if farm.map == observed.map and farm.hub then
      local d = U.distance2(farm.hub.x, farm.hub.y, observed.hub.x, observed.hub.y)
      if d <= 8 * 8 and (not bestD or d < bestD) then best, bestD = farm, d end
    end
  end
  return best
end
