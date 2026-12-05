-- FarmSense: saved farms (routes).
--
-- farm = { id, name, kind = "recorded"|"built"|"imported", map, zone,
--          points = { {x, y [, map]} ... } (0..1), loop, created, updated,
--          notes, fav, levelMin, levelMax, targets = { mobs = {}, nodes = {} },
--          share = { id, version, author, imported } }
local ADDON, ns = ...
local C, U, M = ns.Compat, ns.Util, ns.Mapping
local R = ns:Module("Routes")

function R:All()
  local out = {}
  for _, f in pairs(ns.db.farms) do out[#out + 1] = f end
  table.sort(out, function(a, b)
    if (a.fav and 1 or 0) ~= (b.fav and 1 or 0) then return a.fav == true end
    return (a.updated or 0) > (b.updated or 0)
  end)
  return out
end

function R:Get(id) return id and ns.db.farms[id] end

function R:Create(t)
  t.id = t.id or ("farm:" .. U.id())
  t.created = t.created or U.now()
  t.updated = U.now()
  t.points = t.points or {}
  if t.loop == nil then t.loop = true end
  t.map = t.map or (t.points[1] and t.points[1].map) or C.MapID()
  t.zone = t.zone or C.MapName(t.map)
  t.length = M:PathLength(self:Points(t), t.loop)
  ns.db.farms[t.id] = t
  ns.Events:Emit("FARMS")
  return t
end

function R:Delete(id)
  ns.db.farms[id] = nil
  if ns.Navigation:FarmID() == id then ns.Navigation:Stop() end
  ns.Events:Emit("FARMS")
end

function R:Rename(id, name)
  local f = self:Get(id)
  if not f then return end
  f.name = U.trim(name):sub(1, 60)
  f.updated = U.now()
  ns.Events:Emit("FARMS")
end

function R:ToggleFav(id)
  local f = self:Get(id)
  if f then f.fav = not f.fav or nil; ns.Events:Emit("FARMS") end
end

-- Points with their map filled in.
function R:Points(f)
  local out = {}
  for i, p in ipairs(f.points or {}) do
    out[i] = { map = p.map or p[3] or f.map, x = p.x or p[1], y = p.y or p[2] }
  end
  return out
end

-- ------------------------------------------------------------ examples ---
-- Example routes shipped with FarmSense so a new install has something to
-- try. Each is added once per account; deleting it is permanent. An account
-- that already has the same route (the one it was made from) is skipped.
R.EXAMPLES = {
  {
    id = "example:boar-durotar", name = "Example: Boar Farm", kind = "example",
    map = 1411, zone = "Durotar", levelMin = 6, levelMax = 11, loop = true,
    notes = "Example route included with FarmSense, recorded in Durotar for levels 6-11 (Horde). "
      .. "It is a template to try or learn from: farm it, rename it, or delete it. Deleted examples do not come back. "
      .. "It has no runs until you farm it, so its numbers are yours.",
    share = { author = "HapiTech", example = true },
    points = {
      { x = 0.5218, y = 0.1528 },
      { x = 0.5438, y = 0.1554 },
      { x = 0.5548, y = 0.1728 },
      { x = 0.5719, y = 0.1863 },
      { x = 0.5609, y = 0.2128 },
      { x = 0.5799, y = 0.2733 },
      { x = 0.5455, y = 0.2917 },
      { x = 0.5317, y = 0.3123 },
      { x = 0.5506, y = 0.3369 },
      { x = 0.5551, y = 0.3906 },
      { x = 0.5599, y = 0.4223 },
      { x = 0.498, y = 0.4565 },
      { x = 0.4607, y = 0.4727 },
      { x = 0.427, y = 0.4711 },
      { x = 0.4042, y = 0.4749 },
      { x = 0.4053, y = 0.4958 },
      { x = 0.376, y = 0.4779 },
      { x = 0.3504, y = 0.4544 },
      { x = 0.3739, y = 0.4513 },
      { x = 0.3851, y = 0.4341 },
      { x = 0.4153, y = 0.4489 },
      { x = 0.4293, y = 0.4344 },
      { x = 0.4649, y = 0.4451 },
      { x = 0.4693, y = 0.4251 },
      { x = 0.4996, y = 0.3812 },
      { x = 0.4815, y = 0.3697 },
      { x = 0.4523, y = 0.411 },
      { x = 0.4568, y = 0.3722 },
      { x = 0.4335, y = 0.333 },
      { x = 0.3987, y = 0.3498 },
      { x = 0.3805, y = 0.294 },
      { x = 0.3656, y = 0.2453 },
      { x = 0.4077, y = 0.2214 },
      { x = 0.4393, y = 0.2221 },
      { x = 0.4344, y = 0.1919 }
    },
  },
}

local function sameRoute(a, b)
  local pa, pb = a.points or {}, b.points or {}
  if #pa ~= #pb or #pa == 0 then return false end
  local function x(p) return p.x or p[1] end
  local function y(p) return p.y or p[2] end
  return math.abs(x(pa[1]) - x(pb[1])) < 0.001 and math.abs(y(pa[1]) - y(pb[1])) < 0.001
     and math.abs(x(pa[#pa]) - x(pb[#pb])) < 0.001 and math.abs(y(pa[#pa]) - y(pb[#pb])) < 0.001
end

function R:SeedExamples()
  local meta = ns.db.meta
  meta.examples = type(meta.examples) == "table" and meta.examples or {}
  for _, ex in ipairs(self.EXAMPLES) do
    if not meta.examples[ex.id] then
      meta.examples[ex.id] = true
      local dup = ns.db.farms[ex.id] ~= nil
      for _, f in pairs(ns.db.farms) do if sameRoute(f, ex) then dup = true end end
      if not dup then
        local f = U.copy(ex)
        f.created = U.now()
        self:Create(f)
      end
    end
  end
end

function R:OnLogin() self:SeedExamples() end

-- ------------------------------------------------------------ building ---
-- Order points into a short closed loop: nearest neighbour from the point
-- closest to the player, then 2-opt improvement.
function R:OrderLoop(points, start)
  local n = #points
  if n <= 3 then return points end
  local function d(a, b) return M:Yards(a, b) or 1e9 end
  local first = 1
  if start then
    local best
    for i, p in ipairs(points) do local x = d(start, p); if not best or x < best then best, first = x, i end end
  end
  local used, order = { [first] = true }, { points[first] }
  for _ = 2, n do
    local last, best, bi = order[#order], nil, nil
    for i, p in ipairs(points) do
      if not used[i] then local x = d(last, p); if not best or x < best then best, bi = x, i end end
    end
    used[bi] = true
    order[#order + 1] = points[bi]
  end
  -- 2-opt on the closed tour.
  local improved, guard = true, 0
  while improved and guard < 50 do
    improved, guard = false, guard + 1
    for i = 1, n - 2 do
      for j = i + 2, n do
        local a, b = order[i], order[i + 1]
        local c2, e = order[j], order[(j % n) + 1]
        if e ~= a then
          local delta = d(a, c2) + d(b, e) - d(a, b) - d(c2, e)
          if delta < -1 then
            local lo, hi = i + 1, j
            while lo < hi do order[lo], order[hi] = order[hi], order[lo]; lo, hi = lo + 1, hi - 1 end
            improved = true
          end
        end
      end
    end
  end
  return order
end

-- Merge points closer than `yards` into their centroid (keeps loops readable).
function R:Cluster(points, yards)
  local clusters = {}
  for _, p in ipairs(points) do
    local hit
    for _, c in ipairs(clusters) do
      if c.map == p.map and (M:Yards(c, p) or 1e9) < yards then hit = c; break end
    end
    if hit then
      hit.n = hit.n + 1
      hit.sx, hit.sy = hit.sx + p.x, hit.sy + p.y
      hit.x, hit.y = hit.sx / hit.n, hit.sy / hit.n
    else
      clusters[#clusters + 1] = { map = p.map, x = p.x, y = p.y, sx = p.x, sy = p.y, n = 1 }
    end
  end
  local out = {}
  for _, c in ipairs(clusters) do out[#out + 1] = { map = c.map, x = c.x, y = c.y, weight = c.n } end
  return out
end

-- Build a loop through the places you killed the given mobs / gathered the
-- given nodes. Only real observations are used; nothing is invented.
function R:BuildFrom(targets, name)
  local pts = {}
  local map = C.MapID()
  local function add(places)
    for m, p in pairs(places or {}) do
      for _, xy in ipairs(p.pts or {}) do pts[#pts + 1] = { map = m, x = xy[1], y = xy[2] } end
    end
  end
  for _, key in ipairs(targets.mobs or {}) do local m = ns.db.mobs[key]; if m then add(m.places) end end
  for _, key in ipairs(targets.nodes or {}) do local n = ns.db.nodes[key]; if n then add(n.places) end end
  if #pts < 2 then return nil, "not enough recorded locations yet (need at least 2)" end
  -- Use the map with the most observations.
  local counts = {}
  for _, p in ipairs(pts) do counts[p.map] = (counts[p.map] or 0) + 1 end
  local best, bestN = nil, 0
  for m, n in pairs(counts) do if n > bestN then best, bestN = m, n end end
  local same = {}
  for _, p in ipairs(pts) do if p.map == best then same[#same + 1] = p end end
  local clustered = self:Cluster(same, 60)
  while #clustered > 24 do
    -- Too many stops: merge more aggressively.
    clustered = self:Cluster(clustered, 60 + 20 * (#clustered - 24))
  end
  if #clustered < 2 then clustered = self:Cluster(same, 25) end
  if #clustered < 2 then return nil, "all locations are in one spot" end
  local ordered = self:OrderLoop(clustered, M:Player())
  local points = {}
  for i, p in ipairs(ordered) do points[i] = { x = U.round(p.x, 4), y = U.round(p.y, 4) } end
  return self:Create({
    name = name or ("Farm " .. C.MapName(best)), kind = "built", map = best, zone = C.MapName(best),
    points = points, loop = true, targets = U.copy(targets),
  })
end
