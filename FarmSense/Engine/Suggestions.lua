-- FarmSense: evidence-gated route suggestions.
--
-- This module only aggregates observations the player already collected. It
-- never invents points, never uploads anything and never saves a farm until the
-- player clicks a suggestion. The gates are deliberately high: one mob or one
-- node must not produce a suggestion.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local S = { CELL = 10, maxSuggestions = 3, MIN_ROUTE_POINTS = 3 }
ns.Suggestions = S

local function cellOf(x, y)
  return math.floor((tonumber(x) or 0) / S.CELL), math.floor((tonumber(y) or 0) / S.CELL)
end

local function addItems(dst, items)
  for id, n in pairs(items or {}) do
    id = tonumber(id)
    n = U.safeNum(n) or 0
    if id and n > 0 then dst[id] = (dst[id] or 0) + n end
  end
end

local function addPoint(c, map, x, y, title, kind, data)
  if not (map and x and y) then return end
  c.points[#c.points + 1] = {
    map = map, x = U.round(x, 2), y = U.round(y, 2),
    title = title, kind = kind, data = data,
  }
end

local function candidate(kind, map, cx, cy)
  return {
    kind = kind, map = map, cx = cx, cy = cy,
    points = {}, npcs = {}, items = {}, kills = 0, loots = 0,
    nodes = 0, visits = 0, firstAt = 0, lastAt = 0,
  }
end

local function finish(c)
  if not c or #c.points == 0 then return nil end
  local value = ns.Valuation:ValueItems(c.items)
  c.observedValue = value.best or value.vendor or 0
  c.vendorValue = value.vendor or 0
  c.unknownItems = value.unknown or 0
  c.itemCount = value.count or 0
  local priced = math.max(0, (c.itemCount or 0) - (c.unknownItems or 0))
  c.priceCoverage = c.itemCount > 0 and priced / c.itemCount or 0
  c.centerX, c.centerY = 0, 0
  for _, p in ipairs(c.points) do c.centerX = c.centerX + p.x; c.centerY = c.centerY + p.y end
  c.centerX, c.centerY = c.centerX / #c.points, c.centerY / #c.points
  c.name = c.kind == "mob" and ((c.npcNames[1] or "Mob") .. (#c.npcNames > 1 and " camp" or " camp"))
    or c.kind == "ore" and "Ore cluster"
    or c.kind == "herb" and "Herb cluster"
    or c.kind == "skin" and "Skinning spot"
    or c.kind == "fish" and "Fishing spot"
    or (c.kind:sub(1, 1):upper() .. c.kind:sub(2) .. " cluster")
  c.zone = C.GetMapName(c.map) or ("Map " .. tostring(c.map))
  c.evidence = c.kind == "mob"
    and ("%d kills · %d points · %d loots"):format(c.kills or 0, #c.points, c.loots or 0)
    or ("%d gathers · %d points · %d visits"):format(c.nodes or 0, #c.points, c.visits or 0)
  local confidence = math.min(1, (c.kills or 0) / 100) * 0.55
    + math.min(1, #c.points / 5) * 0.25
    + math.min(1, (c.visits or 0) / 5) * 0.20
  c.confidence = confidence
  local perAction = c.kind == "mob" and c.kills or c.nodes
  local actionsPerHour = c.kind == "mob" and 60 or 20
  local valuePerAction = perAction > 0 and (c.observedValue or 0) / perAction or 0
  c.estimatedGPH = valuePerAction * actionsPerHour
  -- A two-point "route" is not a loop the player can run. Count the builder's
  -- actual spatial clusters, not raw observations, before offering it.
  c.routePointCount = #ns.RouteBuilder:ClusterPoints(c.points, 7, 10)
  c.score = confidence + math.min(1, (c.estimatedGPH or 0) / 200) * 0.45
  c.sortValue = c.estimatedGPH or 0
  return c
end

local function coveredByFarm(c)
  local saved = ns.Farms:GetSaved()
  for _, farm in ipairs(saved) do
    if farm.map == c.map and farm.hub then
      local d = U.distance(c.centerX, c.centerY, farm.hub.x, farm.hub.y)
      if d < 6 then return true end
      for _, p in ipairs(farm.route or {}) do
        if U.distance(c.centerX, c.centerY, p.x, p.y) < 3.5 then return true end
      end
    end
  end
  return false
end

function S:Get(limit)
  local out = {}
  local mobs, nodes = {}, {}

  for _, m in ipairs(ns.Observed:GetMobs()) do
    if m.map and m.x and m.y then
      local cx, cy = cellOf(m.x, m.y)
      local key = ("mob:%d:%d:%d"):format(m.map, cx, cy)
      local c = mobs[key]
      if not c then c = candidate("mob", m.map, cx, cy); c.npcNames = {}; mobs[key] = c end
      c.kills = c.kills + (m.kills or 0)
      c.loots = c.loots + (m.loots or 0)
      c.visits = c.visits + 1
      if m.id and not c.npcs[m.id] then
        c.npcs[m.id] = true
        c.npcNames[#c.npcNames + 1] = m.name or ("NPC " .. tostring(m.id))
      end
      addItems(c.items, m.items)
      addPoint(c, m.map, m.x, m.y, m.name, "mob", m)
    end
  end

  for _, n in ipairs(ns.Gathering:GetNodes()) do
    if n.map and n.x and n.y and n.kind then
      local cx, cy = cellOf(n.x, n.y)
      local key = ("node:%s:%d:%d:%d"):format(n.kind, n.map, cx, cy)
      local c = nodes[key]
      if not c then c = candidate(n.kind, n.map, cx, cy); c.npcNames = {}; nodes[key] = c end
      c.nodes = c.nodes + (n.count or 0)
      c.visits = c.visits + (n.visits or 0)
      addItems(c.items, n.items)
      addPoint(c, n.map, n.x, n.y, n.name, n.kind, n)
    end
  end

  for _, rec in ipairs(ns.Gathering:GetSkins()) do
    if rec.map and rec.x and rec.y then
      local cx, cy = cellOf(rec.x, rec.y)
      local key = ("skin:%d:%d:%d"):format(rec.map, cx, cy)
      local c = nodes[key]
      if not c then c = candidate("skin", rec.map, cx, cy); c.npcNames = {}; nodes[key] = c end
      c.nodes = c.nodes + (rec.count or 1)
      c.visits = c.visits + 1
      addItems(c.items, rec.items)
      addPoint(c, rec.map, rec.x, rec.y, rec.name, "skin", rec)
    end
  end

  for _, rec in ipairs(ns.Gathering:GetFish()) do
    if rec.map and rec.x and rec.y then
      local cx, cy = cellOf(rec.x, rec.y)
      local key = ("fish:%d:%d:%d"):format(rec.map, cx, cy)
      local c = nodes[key]
      if not c then c = candidate("fish", rec.map, cx, cy); c.npcNames = {}; nodes[key] = c end
      c.nodes = c.nodes + (rec.catches or 1)
      c.visits = c.visits + 1
      addItems(c.items, rec.items)
      addPoint(c, rec.map, rec.x, rec.y, "Fishing spot", "fish", rec)
    end
  end

  for _, c in pairs(mobs) do
    if (c.kills or 0) >= 25 and #c.points >= self.MIN_ROUTE_POINTS then
      local f = finish(c)
      if f and (f.routePointCount or 0) >= self.MIN_ROUTE_POINTS and not coveredByFarm(f) then out[#out + 1] = f end
    end
  end
  for _, c in pairs(nodes) do
    local gate = c.kind == "skin" and 10 or c.kind == "fish" and 10 or 12
    if (c.nodes or 0) >= gate and #c.points >= self.MIN_ROUTE_POINTS and (c.visits or 0) >= 2 then
      local f = finish(c)
      if f and (f.routePointCount or 0) >= self.MIN_ROUTE_POINTS and not coveredByFarm(f) then out[#out + 1] = f end
    end
  end

  table.sort(out, function(a, b)
    if (a.score or 0) ~= (b.score or 0) then return (a.score or 0) > (b.score or 0) end
    if (a.estimatedGPH or 0) ~= (b.estimatedGPH or 0) then return (a.estimatedGPH or 0) > (b.estimatedGPH or 0) end
    return (a.kills or 0) > (b.kills or 0)
  end)
  local result = {}
  for i = 1, math.min(limit or self.maxSuggestions, #out) do result[i] = out[i] end
  return result
end

function S:Generate(c)
  if not c or not c.points or #c.points < self.MIN_ROUTE_POINTS then return false, "suggestion needs at least three distinct points" end
  if (c.routePointCount or #c.points) < self.MIN_ROUTE_POINTS then return false, "suggestion is too tightly packed for a loop" end
  local target = {
    key = tostring(c.kind) .. ":suggest:" .. tostring(c.map) .. ":" .. tostring(c.cx) .. ":" .. tostring(c.cy),
    label = c.name, points = c.points,
  }
  return ns.RouteBuilder:BuildMulti(c.map, { target })
end

function S:Clear()
  -- Suggestions are derived on demand; no stored rows to clear yet. Exposing
  -- this makes future dismissal state easy to add without changing the UI.
  self.dismissed = {}
end
