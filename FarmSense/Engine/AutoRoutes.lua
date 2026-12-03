-- FarmSense: turn repeated observations into automatic farm suggestions.
-- Stable cluster ids mean the same area is updated, never duplicated.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local A = { pending = false }
ns.AutoRoutes = A

local function cellKey(x, y, size)
  size = size or 8
  return ("%d:%d"):format(math.floor((x or 0) / size), math.floor((y or 0) / size))
end

local function routePoints(points, map, label)
  local ordered = ns.Path:NearestNeighbour(points)
  local out = {}
  for _, p in ipairs(ordered) do
    out[#out + 1] = { map = map, x = p.x, y = p.y, title = p.title or label, kind = p.kind or "auto" }
  end
  if #out > 1 then out[#out + 1] = { map = map, x = out[1].x, y = out[1].y, title = "Loop return", kind = "hub" } end
  return out
end

function A:Init()
  ns.db.autoFarms = ns.db.autoFarms or {}
  ns.db.autoDismissed = ns.db.autoDismissed or {}
  ns:On("OBSERVED_UPDATED", function() self:Schedule() end)
  ns:On("GATHERING_UPDATED", function() self:Schedule() end)
  ns:On("PLAYER_ENTERING_WORLD", function() self:Schedule() end)
end

function A:Schedule()
  if self.pending then return end
  self.pending = true
  local function run()
    self.pending = false
    if ns.AutoRoutes then ns.AutoRoutes:Update() end
  end
  if C_Timer and C_Timer.After then C_Timer.After(3, run) else run() end
end

function A:Update()
  if ns.db.settings.autoGenerateRoutes == false then return 0 end
  local candidates = {}
  local function candidate(map, kind, cell, label, points, evidence, items, extra)
    if #points < 2 then return end
    if evidence < 3 then return end
    local id = ("auto:%d:%s:%s"):format(map or 0, kind, cell)
    if ns.db.autoDismissed[id] then return end
    candidates[id] = {
      id = id, map = map, kind = kind, label = label, points = points, evidence = evidence,
      items = items or {}, extra = extra or {},
    }
  end

  -- Mobs: group by map + 8% cell.
  local mobGroups = {}
  for _, m in ipairs(ns.Observed:GetMobs()) do
    local k = ("%d:%s"):format(m.map or 0, cellKey(m.x, m.y))
    local g = mobGroups[k]
    if not g then g = { map = m.map, zone = m.zone, points = {}, evidence = 0, items = {}, names = {}, lo = nil, hi = nil }; mobGroups[k] = g end
    g.points[#g.points + 1] = { x = m.x, y = m.y, title = m.name or "mob", kind = "mob" }
    g.evidence = g.evidence + (m.kills or 0) + (m.loots or 0)
    g.names[m.name or "mob"] = (g.names[m.name or "mob"] or 0) + (m.kills or 0) + (m.loots or 0)
    g.npcs = g.npcs or {}
    if m.id and not g.npcs[m.id] then g.npcs[m.id] = { id = m.id, name = m.name, min = m.levelMin, max = m.levelMax, rank = m.rank } end
    if m.levelMin then g.lo = math.min(g.lo or m.levelMin, m.levelMin) end
    if m.levelMax then g.hi = math.max(g.hi or m.levelMax, m.levelMax) end
    for id, n in pairs(m.items or {}) do g.items[id] = (g.items[id] or 0) + n end
  end
  for k, g in pairs(mobGroups) do
    local top, topN
    for name, n in pairs(g.names) do if not topN or n > topN then top, topN = name, n end end
    candidate(g.map, "mob", cellKey(g.points[1].x, g.points[1].y), top or "mob area", g.points, g.evidence, g.items,
      { zone = g.zone, levelMin = g.lo, levelMax = g.hi, npcs = g.npcs })
  end

  -- Gathering nodes: group by map + kind + 8% cell.
  local nodeGroups = {}
  for _, n in ipairs(ns.Gathering:GetNodes()) do
    local k = ("%d:%s:%s"):format(n.map or 0, n.kind or "node", cellKey(n.x, n.y))
    local g = nodeGroups[k]
    if not g then g = { map = n.map, kind = n.kind, points = {}, evidence = 0, items = {}, names = {} }; nodeGroups[k] = g end
    g.points[#g.points + 1] = { x = n.x, y = n.y, title = n.name or n.kind, kind = n.kind }
    g.evidence = g.evidence + (n.visits or 1) + math.max(0, (n.count or 1) - 1)
    g.names[n.name or n.kind] = (g.names[n.name or n.kind] or 0) + (n.count or 1)
    g.nodes = g.nodes or {}
    g.nodes[#g.nodes + 1] = { id = n.id or n.name, name = n.name, kind = n.kind, x = n.x, y = n.y, observed = true }
    for id, count in pairs(n.items or {}) do g.items[id] = (g.items[id] or 0) + count end
  end
  for k, g in pairs(nodeGroups) do
    local top, topN
    for name, n in pairs(g.names) do if not topN or n > topN then top, topN = name, n end end
    local zone = C.GetMapName(g.map)
    candidate(g.map, g.kind or "node", cellKey(g.points[1].x, g.points[1].y), top or "gathering area", g.points, g.evidence, g.items, { zone = zone, nodes = g.nodes })
  end

  local made = 0
  local sorted = {}
  for _, c in pairs(candidates) do sorted[#sorted + 1] = c end
  table.sort(sorted, function(a, b) return (a.evidence or 0) > (b.evidence or 0) end)
  for i = 1, math.min(40, #sorted) do
    local c = sorted[i]
    local zone = c.extra.zone or C.GetMapName(c.map)
    local hub = c.points[1]
    local pts = routePoints(c.points, c.map, c.label)
    if #pts >= 2 then
      local farm = ns.db.autoFarms[c.id]
      if not farm then
        farm = { id = c.id, auto = true, name = ("Auto: %s — %s"):format(zone or "area", c.label), zone = zone,
          map = c.map, side = "any", faction = "Any", hub = { x = hub.x, y = hub.y }, route = pts, spots = {},
          levelMin = c.extra.levelMin, levelMax = c.extra.levelMax, spawnCount = #c.points, density = math.max(1, math.min(5, math.ceil(math.sqrt(#c.points) / 1.5))),
          solo = nil, group = nil, confidence = "OBSERVED", derived = "auto-observations",
          generated = true, source = { observations = "FarmSense" },
          notes = "Automatically generated from your collected gameplay observations. Edit it or turn auto-generation off in Settings.",
          nodes = {}, npcs = {}, drops = {}, questDrops = {},
        }
        ns.db.autoFarms[c.id] = farm
        made = made + 1
      else
        farm.name = ("Auto: %s — %s"):format(zone or "area", c.label)
        farm.zone, farm.hub = zone, { x = hub.x, y = hub.y }
        farm.route, farm.spawnCount = pts, #c.points
        farm.levelMin, farm.levelMax = c.extra.levelMin, c.extra.levelMax
      end
      farm.npcs = c.extra.npcs or {}
      farm.nodes = c.extra.nodes or {}
      farm.evidence = c.evidence
      farm.updatedAt = U.now()
      farm.drops = {}
      for id, n in pairs(c.items or {}) do
        farm.drops[#farm.drops + 1] = { id = id, name = C.GetItemName(id), count = n, quality = "OBSERVED", observed = true }
      end
    end
  end
  if made > 0 or #sorted > 0 then
    ns:Emit("AUTOROUTES_UPDATED")
  end
  return made
end

function A:GetFarms()
  local out = {}
  if ns.db.settings.autoGenerateRoutes == false then return out end
  for _, farm in pairs(ns.db.autoFarms or {}) do
    out[#out + 1] = farm
  end
  table.sort(out, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
  return out
end

function A:Delete(id)
  if not id then return false end
  ns.db.autoFarms[id] = nil
  ns.db.autoDismissed[id] = true
  ns:Emit("AUTOROUTES_UPDATED")
  return true
end
