-- FarmSense: build a farm + route from the player's collected observations.
-- Area -> category -> target -> generated farm/route. No static-data guessing:
-- every point comes from Observed/Gathering records collected by the player.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local RB = {}
ns.RouteBuilder = RB

local function mapZone(map) return C.GetMapName(map) end

local function pointKey(map, x, y)
  return ("%d:%d:%d"):format(map or 0, math.floor((x or 0) * 10 + 0.5), math.floor((y or 0) * 10 + 0.5))
end

local function addPoint(points, seen, map, x, y, title, kind, data)
  if not (map and x and y) then return end
  local key = pointKey(map, x, y)
  if seen[key] then return end
  seen[key] = true
  points[#points + 1] = { map = map, x = U.round(x, 2), y = U.round(y, 2), title = title, kind = kind, data = data }
end

local function order(points)
  if #points <= 1 then return points end
  local remaining, out = {}, {}
  for i = 2, #points do remaining[#remaining + 1] = points[i] end
  out[1] = points[1]
  while #remaining > 0 do
    local cur = out[#out]
    local best, bestI, bestD
    for i, p in ipairs(remaining) do
      local d = U.distance2(cur.x, cur.y, p.x, p.y)
      if not bestD or d < bestD then bestD, best, bestI = d, p, i end
    end
    out[#out + 1] = table.remove(remaining, bestI)
  end
  return out
end

function RB:GetAreas()
  local areas = {}
  local function ensure(map, zone)
    map = tonumber(map)
    if not map then return nil end
    local a = areas[map]
    if not a then
      a = { map = map, zone = zone or mapZone(map), mobs = 0, kills = 0, loots = 0, nodes = 0, fish = 0, skins = 0, saved = 0, points = 0 }
      areas[map] = a
    end
    if zone then a.zone = zone end
    return a
  end
  for _, m in ipairs(ns.Observed:GetMobs()) do
    local a = ensure(m.map, m.zone)
    if a then a.mobs = a.mobs + 1; a.kills = a.kills + (m.kills or 0); a.loots = a.loots + (m.loots or 0); a.points = a.points + 1 end
  end
  for _, n in ipairs(ns.Gathering:GetNodes()) do
    local a = ensure(n.map)
    if a then a.nodes = a.nodes + 1; a.points = a.points + 1 end
  end
  for _, f in ipairs(ns.Gathering:GetFish()) do
    local a = ensure(f.map)
    if a then a.fish = a.fish + 1; a.points = a.points + 1 end
  end
  for _, s in ipairs(ns.Gathering:GetSkins()) do
    local a = ensure(s.map)
    if a then a.skins = a.skins + 1; a.points = a.points + 1 end
  end
  for _, f in ipairs(ns.Farms:GetSaved()) do
    local a = ensure(f.map)
    if a then a.saved = a.saved + 1 end
  end
  local out = {}
  for _, a in pairs(areas) do out[#out + 1] = a end
  table.sort(out, function(a, b)
    local function score(x)
      local priority = (x.map == 1411 and 2 or x.map == 1413 and 1 or 0)
      return priority * 10000 + (x.points or 0)
    end
    if score(a) ~= score(b) then return score(a) > score(b) end
    return (a.zone or "") < (b.zone or "")
  end)
  return out
end

function RB:GetArea(map)
  for _, a in ipairs(self:GetAreas()) do if a.map == map then return a end end
  return nil
end

function RB:GetCategories(map)
  local out = {}
  local mobs = ns.Observed:GetMobs(map)
  local nodes = ns.Gathering:GetNodes()
  local itemCount, mapNodes = 0, 0
  local hasOre, hasHerb = false, false
  for _, n in ipairs(nodes) do
    if n.map == map then
      mapNodes = mapNodes + 1
      if n.kind == "ore" then hasOre = true elseif n.kind == "herb" then hasHerb = true end
      for _ in pairs(n.items or {}) do itemCount = itemCount + 1 end
    end
  end
  for _, m in ipairs(mobs) do for _ in pairs(m.items or {}) do itemCount = itemCount + 1 end end
  if #mobs > 0 then out[#out + 1] = { key = "mob", label = "Mobs", count = #mobs } end
  if hasOre then out[#out + 1] = { key = "ore", label = "Ore", count = 0 } end
  if hasHerb then out[#out + 1] = { key = "herb", label = "Herbs", count = 0 } end
  for _, f in ipairs(ns.Gathering:GetFish()) do if f.map == map then out[#out + 1] = { key = "fish", label = "Fishing", count = 1 }; break end end
  for _, s in ipairs(ns.Gathering:GetSkins()) do if s.map == map then out[#out + 1] = { key = "skin", label = "Skinning", count = 1 }; break end end
  if itemCount > 0 then out[#out + 1] = { key = "material", label = "Materials", count = itemCount } end
  if (#mobs > 0 or itemCount > 0) and mapNodes > 0 then out[#out + 1] = { key = "mixed", label = "Mixed area", count = #mobs + itemCount } end
  for _, c in ipairs(out) do
    if c.key == "ore" or c.key == "herb" then
      local n = 0
      for _, node in ipairs(nodes) do if node.map == map and node.kind == c.key then n = n + 1 end end
      c.count = n
    end
  end
  return out
end

function RB:GetTargets(map, category)
  local out = {}
  local function add(key, label, sub, points, icon)
    if #points == 0 then return end
    local t = { key = key, label = label, sub = sub, points = points, count = #points, icon = icon }
    out[#out + 1] = t
    return t
  end
  if category == "mob" then
    local groups = {}
    for _, m in ipairs(ns.Observed:GetMobs(map)) do
      local k = tostring(m.id or m.name)
      local g = groups[k]
      if not g then g = { key = k, label = m.name or ("NPC " .. tostring(m.id)), points = {}, seen = {}, kills = 0, loots = 0 }; groups[k] = g end
      g.kills = g.kills + (m.kills or 0); g.loots = g.loots + (m.loots or 0)
      addPoint(g.points, g.seen, map, m.x, m.y, g.label, "mob", m)
    end
    for _, g in pairs(groups) do add("mob:" .. g.key, g.label, ("%d kill%s · %d loot%s"):format(g.kills, g.kills == 1 and "" or "s", g.loots, g.loots == 1 and "" or "s"), g.points, "mob") end
  elseif category == "ore" or category == "herb" then
    local groups = {}
    for _, n in ipairs(ns.Gathering:GetNodes(category)) do
      if n.map == map then
        local g = groups[n.name] or { key = n.name, label = n.name or category, points = {}, seen = {} }
        groups[n.name] = g
        addPoint(g.points, g.seen, n.map, n.x, n.y, g.label, category, n)
      end
    end
    for _, g in pairs(groups) do add(category .. ":" .. tostring(g.key), g.label, ("%d point%s"):format(#g.points, #g.points == 1 and "" or "s"), g.points, category) end
  elseif category == "fish" then
    local points = {}
    for _, f in ipairs(ns.Gathering:GetFish()) do if f.map == map then addPoint(points, {}, f.map, f.x, f.y, "Fishing", "fish", f) end end
    add("fish", "Fishing spots", ("%d point%s"):format(#points, #points == 1 and "" or "s"), points, "fish")
  elseif category == "skin" then
    local groups = {}
    for _, s in ipairs(ns.Gathering:GetSkins()) do
      if s.map == map then
        local g = groups[tostring(s.npcID or s.name)] or { key = tostring(s.npcID or s.name), label = s.name or "Skinning", points = {}, seen = {} }
        groups[g.key] = g
        addPoint(g.points, g.seen, s.map, s.x, s.y, g.label, "skin", s)
      end
    end
    for _, g in pairs(groups) do add("skin:" .. tostring(g.key), g.label, ("%d point%s"):format(#g.points, #g.points == 1 and "" or "s"), g.points, "skin") end
  elseif category == "material" then
    local groups = {}
    local function ingest(items, mapID, x, y, title, data)
      for id in pairs(items or {}) do
        id = tonumber(id)
        if id then
          local g = groups[id] or { key = id, label = C.GetItemName(id), points = {}, seen = {} }
          groups[id] = g
          addPoint(g.points, g.seen, mapID, x, y, title, "material", data)
        end
      end
    end
    for _, m in ipairs(ns.Observed:GetMobs(map)) do ingest(m.items, map, m.x, m.y, m.name or "mob", m) end
    for _, n in ipairs(ns.Gathering:GetNodes()) do if n.map == map then ingest(n.items, n.map, n.x, n.y, n.name or "node", n) end end
    for _, g in pairs(groups) do
      local t = add("item:" .. tostring(g.key), g.label, ("%d source point%s"):format(#g.points, #g.points == 1 and "" or "s"), g.points, g.key)
      if out[#out] and out[#out].key == "item:" .. tostring(g.key) then out[#out].itemID = g.key end
    end
  elseif category == "mixed" then
    local points, seen = {}, {}
    for _, m in ipairs(ns.Observed:GetMobs(map)) do addPoint(points, seen, map, m.x, m.y, m.name or "mob", "mob", m) end
    for _, n in ipairs(ns.Gathering:GetNodes()) do if n.map == map then addPoint(points, seen, n.map, n.x, n.y, n.name or "node", n.kind, n) end end
    for _, f in ipairs(ns.Gathering:GetFish()) do if f.map == map then addPoint(points, seen, f.map, f.x, f.y, "Fishing", "fish", f) end end
    for _, s in ipairs(ns.Gathering:GetSkins()) do if s.map == map then addPoint(points, seen, s.map, s.x, s.y, s.name or "Skin", "skin", s) end end
    add("mixed", "Everything collected here", ("%d point%s"):format(#points, #points == 1 and "" or "s"), points, "mixed")
  end
  table.sort(out, function(a, b) return (a.count or 0) > (b.count or 0) end)
  return out
end

local function pathLength(points, closeLoop)
  local total = 0
  for i = 2, #points do total = total + U.distance2(points[i - 1].x, points[i - 1].y, points[i].x, points[i].y) end
  if closeLoop and #points > 1 then total = total + U.distance2(points[#points].x, points[#points].y, points[1].x, points[1].y) end
  return total
end

-- Small penalty for hairpin turns. Length alone can still choose a path that
-- doubles back on itself; the penalty makes the optimiser prefer a gentle
-- traversal when two paths are nearly the same length.
local function turnPenalty(a, b, c)
  local ux, uy = b.x - a.x, b.y - a.y
  local vx, vy = c.x - b.x, c.y - b.y
  local lu = math.sqrt(ux * ux + uy * uy)
  local lv = math.sqrt(vx * vx + vy * vy)
  if lu < 1e-9 or lv < 1e-9 then return 0 end
  local cos = (ux * vx + uy * vy) / (lu * lv)
  if cos < -0.15 then
    return (lu + lv) * 0.16 * (-cos)
  end
  return 0
end

local function tourCost(points, closeLoop)
  local n = #points
  if n < 2 then return 0 end
  local total = pathLength(points, closeLoop)
  for i = 2, n - 1 do total = total + turnPenalty(points[i - 1], points[i], points[i + 1]) end
  if closeLoop and n > 2 then
    total = total + turnPenalty(points[n - 1], points[n], points[1])
    total = total + turnPenalty(points[n], points[1], points[2])
  end
  return total
end

local function copyList(points)
  local out = {}
  for i = 1, #points do out[i] = points[i] end
  return out
end

local function reverseRange(points, first, last)
  local left, right = first, last
  while left < right do
    points[left], points[right] = points[right], points[left]
    left, right = left + 1, right - 1
  end
end

-- Open/closed tour improvement: nearest-neighbour seed, 2-opt (which removes
-- crossing legs), then Or-opt (which removes single-point backtracks). The
-- start stays fixed so the generated loop still begins at the hub/player.
function RB:Optimize(points, start, closeLoop)
  if #points <= 2 then return points end
  local remaining = copyList(points)
  local first
  if start and start.x and start.y then
    local best, bestD
    for i, p in ipairs(remaining) do
      local d = U.distance2(start.x, start.y, p.x, p.y)
      if not bestD or d < bestD then best, bestD = i, d end
    end
    if best then first = table.remove(remaining, best) end
  else
    -- For a closed tour start at a spatial extreme; this gives the
    -- nearest-neighbour pass a much better initial cycle than an arbitrary
    -- first observation.
    local best = 1
    if closeLoop then
      for i = 2, #remaining do
        local p, q = remaining[i], remaining[best]
        if p.x < q.x or (p.x == q.x and p.y < q.y) then best = i end
      end
    end
    first = table.remove(remaining, best)
  end
  local out = { first }
  while #remaining > 0 do
    local cur = out[#out]
    local best, bestI, bestD
    for i, p in ipairs(remaining) do
      local d = U.distance2(cur.x, cur.y, p.x, p.y)
      if not bestD or d < bestD then bestD, best, bestI = d, p, i end
    end
    out[#out + 1] = table.remove(remaining, bestI)
  end

  local n = #out
  if n >= 3 then
    local current = tourCost(out, closeLoop)
    for _ = 1, 8 do
      local bestCost, bestCandidate = current, nil
      -- 2-opt. For an open path the last edge is optimised when the loop is
      -- closed afterwards; for a closed loop the wrap edge is included.
      for i = 2, n - 1 do
        local jMax = closeLoop and n or (n - 1)
        for j = i + 1, jMax do
          local candidate = copyList(out)
          reverseRange(candidate, i, j)
          local cost = tourCost(candidate, closeLoop)
          if cost < bestCost - 1e-9 then bestCost, bestCandidate = cost, candidate end
        end
      end
      -- Or-opt: relocate one point to another position.
      for i = 2, n do
        for k = 2, n do
          if i ~= k then
            local candidate = copyList(out)
            local moved = table.remove(candidate, i)
            local insertAt = k
            if insertAt > #candidate then insertAt = #candidate + 1 end
            table.insert(candidate, insertAt, moved)
            local cost = tourCost(candidate, closeLoop)
            if cost < bestCost - 1e-9 then bestCost, bestCandidate = cost, candidate end
          end
        end
      end
      if bestCandidate then
        out, current = bestCandidate, bestCost
      else
        break
      end
    end
  end
  return out
end

-- Cluster collected points into farming areas, not individual nodes. Nearby
-- observations are merged by weighted centroid. When the area is dense the
-- closest two clusters are merged until the cap is reached, which preserves
-- outlying selected targets instead of keeping only the densest cells.
function RB:ClusterPoints(points, cellSize, maxPoints)
  cellSize = cellSize or 6
  maxPoints = maxPoints or 12
  local cells, order = {}, {}
  for _, p in ipairs(points or {}) do
    if p.x and p.y then
      local key = ("%d:%d"):format(math.floor(p.x / cellSize), math.floor(p.y / cellSize))
      local c = cells[key]
      if not c then c = { x = 0, y = 0, n = 0, kind = p.kind, title = p.title, data = p.data, items = {} }; cells[key] = c; order[#order + 1] = c end
      c.x = c.x + p.x; c.y = c.y + p.y; c.n = c.n + 1
      if not c.title and p.title then c.title = p.title end
      for id, n in pairs(p.data and p.data.items or {}) do c.items[id] = (c.items[id] or 0) + n end
    end
  end
  local out = {}
  for _, c in ipairs(order) do
    c.x, c.y = c.x / c.n, c.y / c.n
    c.data = c.data or {}
    if next(c.items) then c.data.items = c.items end
    out[#out + 1] = c
  end
  local function mergeClusters(a, b)
    local total = (a.n or 0) + (b.n or 0)
    if total <= 0 then return a end
    -- Always merge b into a so the caller can remove bestB safely. The
    -- centroid is weighted, so it does not matter which cell had more points.
    if (b.n or 0) > (a.n or 0) then
      if b.title then a.title = b.title end
      if b.kind then a.kind = b.kind end
      a.data = a.data or b.data
    end
    a.x = ((a.x or 0) * (a.n or 0) + (b.x or 0) * (b.n or 0)) / total
    a.y = ((a.y or 0) * (a.n or 0) + (b.y or 0) * (b.n or 0)) / total
    a.n = total
    a.data = a.data or b.data or {}
    for id, n in pairs(b.items or {}) do a.items[id] = (a.items[id] or 0) + n end
    if next(a.items) then a.data.items = a.items end
    return a
  end
  local minSep = cellSize * 0.8
  while #out > 1 do
    local bestA, bestB, bestD = 1, 2, math.huge
    for i = 1, #out - 1 do
      for j = i + 1, #out do
        local d = U.distance2(out[i].x, out[i].y, out[j].x, out[j].y)
        if d < bestD then bestA, bestB, bestD = i, j, d end
      end
    end
    local tooMany = #out > maxPoints
    if not tooMany and math.sqrt(bestD) >= minSep then break end
    mergeClusters(out[bestA], out[bestB])
    table.remove(out, bestB)
  end
  return out
end

function RB:BuildMulti(map, selections, startPoint)
  local targets = {}
  for _, sel in ipairs(selections or {}) do
    local category, key = sel.category, sel.key
    if not category and sel.points then
      targets[#targets + 1] = sel
    else
      for _, t in ipairs(self:GetTargets(map, category)) do
        if t.key == key then targets[#targets + 1] = t; t.category = category; break end
      end
    end
  end
  if #targets == 0 then return false, "No target selected." end
  local points, seen = {}, {}
  local categories, labels, keys = {}, {}, {}
  for _, target in ipairs(targets) do
    local cat = target.category or "mixed"
    categories[cat] = true
    labels[#labels + 1] = target.label
    keys[#keys + 1] = cat .. ":" .. tostring(target.key)
    for _, p in ipairs(target.points or {}) do addPoint(points, seen, map, p.x, p.y, p.title or target.label, p.kind or cat, p.data) end
  end
  if #points < 2 then return false, "Need at least two collected points to build a route." end
  local rawPoints = points
  -- Seven-percent cells give a practical farm loop: nearby nodes/resources
  -- merge into one traversal point, and the cap keeps the map readable even
  -- when the player has hundreds of observations in one zone.
  points = self:ClusterPoints(points, 7, 10)
  if #points < 2 and #rawPoints >= 2 then
    -- A small, dense camp can collapse into one cell. Keep a minimal loop
    -- through the two most distant observations instead of failing the build.
    local bestA, bestB, bestD = rawPoints[1], rawPoints[2], -1
    for i = 1, #rawPoints do
      for j = i + 1, #rawPoints do
        local d = U.distance2(rawPoints[i].x, rawPoints[i].y, rawPoints[j].x, rawPoints[j].y)
        if d > bestD then bestA, bestB, bestD = rawPoints[i], rawPoints[j], d end
      end
    end
    points = { bestA, bestB }
  end
  if #points < 2 then return false, "Need at least two collected route areas to build a route." end
  -- Optimise the generated loop as a closed tour: the return leg to the hub
  -- is part of the objective, so 2-opt removes crossings and backtracks on
  -- the final approach too.
  local pts = self:Optimize(points, startPoint, true)
  local hub = { x = pts[1].x, y = pts[1].y }
  local routePoints = {}
  for _, p in ipairs(pts) do routePoints[#routePoints + 1] = { map = map, x = p.x, y = p.y, title = p.title or "Target", kind = p.kind or "target" } end
  local last = routePoints[#routePoints]
  if not (last and last.x == hub.x and last.y == hub.y) then
    routePoints[#routePoints + 1] = { map = map, x = hub.x, y = hub.y, title = "Loop return", kind = "hub" }
  end
  local zone = mapZone(map)
  table.sort(keys)
  local label = table.concat(labels, " + ")
  if #labels > 3 then label = table.concat({ labels[1], labels[2], labels[3] }, " + ") .. (" +%d more"):format(#labels - 3) end
  local id = "gen:" .. tostring(map) .. ":multi:" .. tostring(U.hash(table.concat(keys, "|")))
  local farm = {
    id = id, name = ("Generated: %s — %s"):format(zone, label), zone = zone, map = map,
    side = "any", faction = "Any", hub = hub, route = routePoints, spots = {},
    levelMin = nil, levelMax = nil, avgLevel = nil, spawnCount = #rawPoints, density = 3,
    solo = nil, group = nil, confidence = "OBSERVED", derived = "player-observations",
    generated = true, kind = (#keys == 1) and targets[1].category or "mixed",
    source = { observations = "FarmSense collected observations" },
    notes = "Generated from your selected collected targets. Nearby observations are merged into area waypoints; the loop is ordered by nearest-neighbour plus closed-tour 2-opt/Or-opt improvement.",
    npcs = {}, nodes = {}, drops = {}, questDrops = {}, targets = {},
  }
  local evid, lo, hi = 0, nil, nil
  local npcSeen, nodeSeen, dropSeen = {}, {}, {}
  for _, p in ipairs(rawPoints) do
    if p.kind == "mob" then
      evid = evid + (p.data.kills or 0) + (p.data.loots or 0)
      if p.data.id and not npcSeen[p.data.id] then
        npcSeen[p.data.id] = true
        farm.npcs[#farm.npcs + 1] = { id = p.data.id, name = p.data.name, min = p.data.levelMin, max = p.data.levelMax, rank = p.data.rank }
      end
      if p.data.levelMin then lo = math.min(lo or p.data.levelMin, p.data.levelMin) end
      if p.data.levelMax then hi = math.max(hi or p.data.levelMax, p.data.levelMax) end
    elseif p.kind == "ore" or p.kind == "herb" then
      evid = evid + (p.data.visits or 1)
      local nk = ("%s:%s:%.1f:%.1f"):format(tostring(p.data.kind), tostring(p.data.name), p.data.x or 0, p.data.y or 0)
      if not nodeSeen[nk] then
        nodeSeen[nk] = true
        farm.nodes[#farm.nodes + 1] = { id = p.data.id, name = p.data.name, kind = p.data.kind, x = p.data.x, y = p.data.y, observed = true }
      end
    elseif p.kind == "skin" or p.kind == "fish" then evid = evid + 1 end
    for iid, n in pairs(p.data and p.data.items or {}) do
      iid = tonumber(iid)
      if iid then
        if not dropSeen[iid] then
          farm.drops[#farm.drops + 1] = { id = iid, name = C.GetItemName(iid), count = n, quality = "OBSERVED", observed = true }
          dropSeen[iid] = #farm.drops
        else
          farm.drops[dropSeen[iid]].count = (farm.drops[dropSeen[iid]].count or 0) + n
        end
      end
    end
  end
  for _, t in ipairs(targets) do farm.targets[#farm.targets + 1] = { category = t.category, key = t.key, label = t.label, points = #(t.points or {}) } end
  farm.evidence = evid
  farm.levelMin, farm.levelMax = lo, hi
  farm.density = math.max(1, math.min(5, math.ceil(math.sqrt(#pts) / 1.5)))
  local ok = ns.Farms:SaveFarm(farm)
  if not ok then return false, "farm could not be saved" end
  local route = ns.Farms:SaveRoute({
    id = "genroute:" .. tostring(U.hash(id .. ":" .. table.concat(keys, ","))),
    name = farm.name, map = map, points = routePoints, loop = true, farmID = farm.id, generated = true,
    selectedTargets = keys,
  })
  if not route then return false, "route could not be saved" end
  return true, { farm = farm, route = route, points = #pts, category = targets[1].category, target = label, targets = targets }
end

function RB:Build(map, category, targetKey)
  return self:BuildMulti(map, { { category = category, key = targetKey } })
end

function RB:BuildForMaterial(map, itemID)
  local targets = self:GetTargets(map, "material")
  local key = "item:" .. tostring(itemID)
  for _, t in ipairs(targets) do
    if t.key == key then return self:BuildMulti(map, { { category = "material", key = key } }) end
  end
  return false, "No collected material points in this area yet."
end

function RB:GetStatus()
  local areas = self:GetAreas()
  local points = 0
  for _, a in ipairs(areas) do points = points + (a.points or 0) end
  return { areas = #areas, points = points }
end
