-- FarmSense: suggested routes, built from the spot log and the trail.
--
-- Three strategies, one result type:
--   Heatmap v1  the most valuable 40-yard cells (at today's prices) joined
--               into a loop of about the chosen length.
--   Replay v1   your best 10-20 minute stretches of real play, turned into
--               a loop along the path you actually walked.
--   Respawn v1  one target (a mob, or pickpocket targets) with a loop timed
--               to how fast it respawns, so each stop is back when you are.
--
-- Legs longer than 100 yards follow paths you have walked before (from the
-- trail) when one exists, so routes avoid cliffs and water you never cross.
-- Nothing is invented: a strategy with too little data says what it needs.
--
-- candidate = { id, strategy, version, label, name, map, zone,
--   points = { {map, x, y, stop} }, gph, loopSec, length, stops,
--   confidence = "low"|"medium"|"high", why = { lines }, spots = { {x, y, w} },
--   targets = { mobs = {}, nodes = {} } }
local ADDON, ns = ...
local C, U, M = ns.Compat, ns.Util, ns.Mapping
local G = ns:Module("Suggest")

G.VERSION = { heatmap = 1, replay = 1, respawn = 1 }
G.NAMES = { heatmap = "Heatmap", replay = "Replay", respawn = "Respawn" }
G.COLORS = { heatmap = "f2c45a", replay = "8eb0ff", respawn = "a78bfa" }
G.MAX = 5
G.DEFAULT_RESPAWN = 300
local GATHER_SEC, PICK_SEC = 5, 3
local CACHE_SEC = 120

function G:Init()
  ns.Events:Listen("SETTING", function(k)
    if k == "suggestGoal" or k == "suggestLoopMin" or k == "valueMode" or k == "ahCut" or k == "gearInGph" then G.cache = nil end
  end)
  ns.Events:Listen("DATA_RESET", function() G.cache = nil end)
  ns.Events:Listen("ITEM_KIND", function() G.cache = nil end)
end

function G:Label(strategy) return ("%s v%d"):format(self.NAMES[strategy] or strategy, self.VERSION[strategy] or 1) end

-- ------------------------------------------------------------- values ----
-- What a kill, a gather and a pickpocket attempt are worth today, for a goal.
function G:Values(goal)
  goal = goal or "all"
  local item = tonumber(tostring(goal):match("^item:(%d+)$"))
  local wantMob = item or goal == "all" or goal == "mobs"
  local wantPick = item or goal == "all" or goal == "pickpocket"
  local wantGather = item or goal == "all" or goal == "gather"
  local P = ns.Prices
  local ck, cp, cg = {}, {}, {}
  local V = { goal = goal, item = item }
  local function sum(drops, per)
    if per <= 0 then return 0 end
    local v = 0
    for id, d in pairs(drops or {}) do
      if id == item then v = v + P:Unit(id) * (type(d) == "table" and d.n or d)
      elseif not item then v = v + P:RateUnit(id) * (type(d) == "table" and d.n or d) end
    end
    return v / per
  end
  function V.kill(key)
    if ck[key] then return ck[key] end
    local v, m = 0, ns.db.mobs[key]
    if wantMob and m then
      local loots, kills = m.loots or 0, m.kills or 0
      v = sum(m.drops, loots)
      if not item and loots > 0 then v = v + (m.coin or 0) / loots end
      if m.skin and kills > 0 then v = v + sum(m.skin.drops, kills) end
    end
    ck[key] = v
    return v
  end
  function V.pick(key)
    if cp[key] then return cp[key] end
    local v, m = 0, ns.db.mobs[key]
    if wantPick and m and m.pp and (m.pp.a or 0) > 0 then
      v = sum(m.pp.drops, m.pp.a)
      if not item then v = v + (m.pp.coin or 0) / m.pp.a end
    end
    cp[key] = v
    return v
  end
  function V.gather(name)
    if cg[name] then return cg[name] end
    local v, n = 0, ns.db.nodes[name]
    if wantGather and n and (n.n or 0) > 0 then v = sum(n.drops, n.n) end
    cg[name] = v
    return v
  end
  return V
end

-- Seconds of fighting per kill: half of your measured time per kill
-- (the rest is walking, which the route length covers), 6-30 s.
function G:SecPerKill()
  local kph = ns.Advisor:KillRate()
  return U.clamp(0.5 * 3600 / math.max(kph, 1), 6, 30)
end

-- Per-visit value and work time of one cell. `only` limits to one mob.
function G:CellYield(c, ctx, only)
  local V = ctx.V
  local vis = math.max(c.vis or 1, 1)
  local val, work = 0, 0
  for key, n in pairs(c.k or {}) do
    if not only or key == only then
      local v = V.kill(key)
      if v > 0 then val, work = val + n * v, work + n * ctx.spk end
    end
  end
  for key, n in pairs(c.p or {}) do
    if not only or key == only then
      local v = V.pick(key)
      if v > 0 then val, work = val + n * v, work + n * PICK_SEC end
    end
  end
  if not only then
    for name, n in pairs(c.g or {}) do
      local v = V.gather(name)
      if v > 0 then val, work = val + n * v, work + n * GATHER_SEC end
    end
  end
  return val / vis, work / vis
end

-- Cells on a map merged into stops (cells within 70 yards join the most
-- valuable one near them). Returns up to `cap` stops, best first.
function G:Stops(map, ctx, only, cap)
  local cells = ns.db.spots[map]
  if not cells then return {} end
  local list = {}
  for _, c in pairs(cells) do
    local y, w = self:CellYield(c, ctx, only)
    if y > 0 then list[#list + 1] = { map = map, x = c.x, y = c.y, yield = y, work = w, vis = c.vis or 1, n = c.n or 0, seed = c.seed or 0 } end
  end
  table.sort(list, function(a, b) return a.yield > b.yield end)
  local stops = {}
  for i = 1, math.min(#list, 400) do
    local c = list[i]
    local hit
    for _, s in ipairs(stops) do
      if (M:Yards(s, c) or 1e9) < 70 then hit = s; break end
    end
    if hit then
      local tot = hit.yield + c.yield
      hit.x = (hit.x * hit.yield + c.x * c.yield) / tot
      hit.y = (hit.y * hit.yield + c.y * c.yield) / tot
      hit.yield, hit.work = tot, hit.work + c.work
      hit.vis, hit.n, hit.seed = math.max(hit.vis, c.vis), hit.n + c.n, hit.seed + c.seed
      hit.cells = hit.cells + 1
    elseif #stops < (cap or 60) then
      c.cells = 1
      stops[#stops + 1] = c
    end
  end
  table.sort(stops, function(a, b) return a.yield > b.yield end)
  return stops
end

-- ---------------------------------------------------------------- tour ----
-- Grow a loop from a seed stop by cheapest insertion, best value per added
-- second first, until the loop reaches `budget` seconds or more stops stop
-- paying. A loop is never counted as faster than `floor` seconds (mobs need
-- to respawn before you can kill them again).
function G:Grow(stops, seed, ctx, budget, floor)
  local n = #stops
  local dcache = {}
  local function dist(a, b)
    if a == b then return 0 end
    local k = a < b and (a * 1000 + b) or (b * 1000 + a)
    local d = dcache[k]
    if not d then d = M:Yards(stops[a], stops[b]) or 1e9; dcache[k] = d end
    return d
  end
  local tour, inTour = { seed }, { [seed] = true }
  local walk, work, value = 0, stops[seed].work, stops[seed].yield
  local function rate(v, w, k) return v / math.max(w / ctx.speed + k, floor) end
  while true do
    local best, bestPos, bestRatio, bestDw
    for i = 1, n do
      if not inTour[i] then
        local pos, dw
        if #tour == 1 then pos, dw = 2, 2 * dist(tour[1], i)
        else
          for j = 1, #tour do
            local a, b = tour[j], tour[(j % #tour) + 1]
            local d = dist(a, i) + dist(i, b) - dist(a, b)
            if not dw or d < dw then dw, pos = d, j + 1 end
          end
        end
        local total = (walk + dw) / ctx.speed + work + stops[i].work
        if dw < 1e8 and total <= budget then
          local r = stops[i].yield / math.max(dw / ctx.speed + stops[i].work, 1)
          if not bestRatio or r > bestRatio then best, bestPos, bestRatio, bestDw = i, pos, r, dw end
        end
      end
    end
    if not best then break end
    if #tour >= 3 and rate(value + stops[best].yield, walk + bestDw, work + stops[best].work) < rate(value, walk, work) then break end
    table.insert(tour, bestPos, best)
    inTour[best] = true
    walk, work, value = walk + bestDw, work + stops[best].work, value + stops[best].yield
  end
  local out = {}
  for i, idx in ipairs(tour) do out[i] = stops[idx] end
  return out, value, work
end

-- ------------------------------------------------------- walkable legs ----
-- A graph of 40-yard cells joined wherever the trail walked from one to the
-- next. Legs are routed through it when that is not a big detour.
function G:TrailGraph(map)
  self.graphs = self.graphs or {}
  local g = self.graphs[map]
  if g then return g end
  g = {}
  local pts = ns.db.trail.pts
  local S = ns.Spots
  local prevKey
  for i, p in ipairs(pts) do
    if p[2] == map then
      local key = S:KeyOf(map, p[3], p[4])
      local node = g[key]
      if not node then node = { x = p[3], y = p[4], map = map, nb = {} }; g[key] = node end
      if prevKey and prevKey ~= key and p[6] ~= 1 and pts[i - 1][2] == map then
        local a = g[prevKey]
        local d = M:Yards(a, node)
        if d and d < 90 then a.nb[key], node.nb[prevKey] = d, d end
      end
      prevKey = key
    else
      prevKey = nil
    end
  end
  self.graphs[map] = g
  return g
end

local function nearestNode(g, p, within)
  local best, bk
  for k, n in pairs(g) do
    if next(n.nb) then
      local d = M:Yards(n, p)
      if d and d < within and (not best or d < best) then best, bk = d, k end
    end
  end
  return bk
end

-- Dijkstra over the trail graph (small: a few thousand nodes at most).
local function shortest(g, from, to)
  local dist, prev, done = { [from] = 0 }, {}, {}
  local open = { from }
  while #open > 0 do
    local bi, bd = 1, dist[open[1]]
    for i = 2, #open do if dist[open[i]] < bd then bi, bd = i, dist[open[i]] end end
    local u = table.remove(open, bi)
    if u == to then break end
    if not done[u] then
      done[u] = true
      for v, w in pairs(g[u].nb) do
        local nd = bd + w
        if not dist[v] or nd < dist[v] then
          if not dist[v] then open[#open + 1] = v end
          dist[v], prev[v] = nd, u
        end
      end
    end
    if #open > 4000 then break end
  end
  if not dist[to] then return nil end
  local path, k = {}, to
  while k do table.insert(path, 1, k); k = prev[k] end
  return path, dist[to]
end

-- Insert walked-path points into long legs. Returns points and how many
-- legs were routed along the trail.
function G:Walkable(points, map, loop)
  local g = self:TrailGraph(map)
  if not next(g) then return points, 0 end
  local out, routed = {}, 0
  local n = #points
  local last = loop and n or n - 1
  for i = 1, n do
    out[#out + 1] = points[i]
    if i <= last then
      local a, b = points[i], points[(i % n) + 1]
      local straight = M:Yards(a, b) or 0
      if straight > 100 then
        local ka, kb = nearestNode(g, a, 60), nearestNode(g, b, 60)
        if ka and kb and ka ~= kb then
          local path, len = shortest(g, ka, kb)
          if path and len <= straight * 1.6 + 40 then
            local via = {}
            for _, k in ipairs(path) do via[#via + 1] = { map = map, x = g[k].x, y = g[k].y } end
            via = M:Simplify(via, 15)
            for j = 2, #via - 1 do out[#out + 1] = { map = map, x = via[j].x, y = via[j].y } end
            routed = routed + 1
          end
        end
      end
    end
  end
  return out, routed
end

-- ----------------------------------------------------------- building ----
local function zoneOf(map) return C.MapName(map) end

local function targetName(key)
  local m = ns.db.mobs[key]
  if m then return m.name or tostring(key) end
  return tostring(key)
end

-- The most valuable mob/node among a set of stops' cells (for naming).
function G:TopTarget(map, stops, ctx)
  local cells = ns.db.spots[map] or {}
  local score = {}
  for _, c in pairs(cells) do
    local here = { map = map, x = c.x, y = c.y }
    for _, s in ipairs(stops) do
      if (M:Yards(s, here) or 1e9) < 70 then
        for k, n in pairs(c.k or {}) do score["m:" .. tostring(k)] = (score["m:" .. tostring(k)] or 0) + n * ctx.V.kill(k) end
        for k, n in pairs(c.p or {}) do score["m:" .. tostring(k)] = (score["m:" .. tostring(k)] or 0) + n * ctx.V.pick(k) end
        for k, n in pairs(c.g or {}) do score["g:" .. k] = (score["g:" .. k] or 0) + n * ctx.V.gather(k) end
        break
      end
    end
  end
  local best, bk = 0, nil
  for k, v in pairs(score) do if v > best then best, bk = v, k end end
  if not bk then return nil end
  local kind, key = bk:sub(1, 1), bk:sub(3)
  if kind == "g" then return key, { nodes = { key } } end
  local mk = tonumber(key) or key
  return targetName(mk), { mobs = { mk } }
end

function G:Finish(c, ctx)
  c.version = self.VERSION[c.strategy]
  c.label = self:Label(c.strategy)
  c.zone = zoneOf(c.map)
  c.length = M:PathLength(c.points, true)
  c.id = ("sug:%s:%d:%d:%d"):format(c.strategy, c.map, math.floor(c.points[1].x * 1000), math.floor(c.points[1].y * 1000))
  c.gph = math.floor(c.gph or 0)
  return c
end

local function confidence(stops)
  local n, seed, minVis = 0, 0, math.huge
  for _, s in ipairs(stops) do n, seed = n + s.n, seed + s.seed; minVis = math.min(minVis, s.vis) end
  local live = n - seed
  if live >= 60 and minVis >= 3 then return "high", live, seed end
  if live >= 20 then return "medium", live, seed end
  return "low", live, seed
end

-- Heatmap ------------------------------------------------------------------
function G:Heatmap(ctx)
  local out, need = {}, nil
  local budget = (tonumber(ns.db.settings.suggestLoopMin) or 8) * 60
  local maps = {}
  for map in pairs(ns.db.spots) do
    local stops = self:Stops(map, ctx, nil, 60)
    local total = 0
    for _, s in ipairs(stops) do total = total + s.yield end
    if #stops > 0 then maps[#maps + 1] = { map = map, stops = stops, total = total } end
  end
  table.sort(maps, function(a, b) return a.total > b.total end)
  local most = 0
  for mi = 1, math.min(#maps, 3) do
    local mp = maps[mi]
    most = math.max(most, #mp.stops)
    if #mp.stops >= 3 then
      local seeds = {}
      for i, s in ipairs(mp.stops) do
        local far = true
        for _, j in ipairs(seeds) do if (M:Yards(mp.stops[j], s) or 0) < 250 then far = false end end
        if far then seeds[#seeds + 1] = i end
        if #seeds >= 2 then break end
      end
      local usedStops = {}
      for _, seed in ipairs(seeds) do
        local tour, value, work = self:Grow(mp.stops, seed, ctx, budget, self.DEFAULT_RESPAWN)
        -- Skip a loop that mostly repeats one already suggested.
        local shared = 0
        for _, st in ipairs(tour) do if usedStops[st] then shared = shared + 1 end end
        for _, st in ipairs(tour) do usedStops[st] = true end
        if #tour >= 3 and shared * 2 < #tour then
          local pts = {}
          for i, s in ipairs(tour) do pts[i] = { map = mp.map, x = s.x, y = s.y, stop = true } end
          pts = ns.Routes:OrderLoop(pts, M:Player())
          local walked, routed = self:Walkable(pts, mp.map, true)
          local walk = M:PathLength(walked, true)
          local loopSec = walk / ctx.speed + work
          local conf, live, seed2 = confidence(tour)
          local top, targets = self:TopTarget(mp.map, tour, ctx)
          local why = {
            ("%d stops picked from %d valuable spots in %s, valued at today's prices."):format(#tour, #mp.stops, zoneOf(mp.map)),
            ("About %s a loop: %s walking at %.0f yd/s, %s fighting and gathering."):format(
              U.duration(loopSec), U.duration(walk / ctx.speed), ctx.speed, U.duration(work)),
          }
          if loopSec < self.DEFAULT_RESPAWN then why[#why + 1] = "Shorter than a typical 5-minute respawn, so the rate assumes 5 minutes a loop." end
          if routed > 0 then why[#why + 1] = ("%d long legs follow paths you have walked."):format(routed) end
          if seed2 > live then why[#why + 1] = "Mostly from kill spots recorded before 4.2; it firms up as you play." end
          out[#out + 1] = self:Finish({
            strategy = "heatmap", map = mp.map, points = walked, stops = #tour,
            name = ("%s · %s"):format(zoneOf(mp.map), top or "hotspots"),
            gph = value / math.max(loopSec, self.DEFAULT_RESPAWN) * 3600, loopSec = loopSec,
            confidence = conf, why = why, spots = self:SpotMarks(mp.stops), targets = targets,
          }, ctx)
        end
      end
    end
  end
  if #out == 0 then
    need = ("Needs kills, gathers or pickpockets at 3+ spots in one zone (best zone has %d)."):format(most)
  end
  return out, need
end

function G:SpotMarks(stops)
  local marks, top = {}, (stops[1] and stops[1].yield) or 1
  for i = 1, math.min(#stops, 40) do
    local s = stops[i]
    marks[#marks + 1] = { x = s.x, y = s.y, w = math.max(0.15, s.yield / top) }
  end
  return marks
end

-- Replay -------------------------------------------------------------------
function G:Replay(ctx)
  local pts = ns.db.trail.pts
  local runs = ns.Spots:Runs()
  local windows = {}
  local longest = 0
  for _, run in ipairs(runs) do
    local i0, i1 = run[1], run[2]
    longest = math.max(longest, pts[i1][1] - pts[i0][1])
    if pts[i1][1] - pts[i0][1] >= 480 then
      local best = {}
      for _, dur in ipairs({ 600, 900, 1200 }) do
        local j = i0
        for i = i0, i1, 2 do
          while j <= i1 and pts[j][1] - pts[i][1] < dur do j = j + 1 end
          if j > i1 then break end
          local dt, dv = pts[j][1] - pts[i][1], pts[j][5] - pts[i][5]
          if dv > 0 and dt <= dur * 1.6 then best[#best + 1] = { i = i, j = j, dt = dt, dv = dv, rate = dv / dt } end
        end
      end
      table.sort(best, function(a, b) return a.rate > b.rate end)
      for k = 1, math.min(#best, 6) do windows[#windows + 1] = best[k] end
    end
  end
  table.sort(windows, function(a, b) return a.rate > b.rate end)
  local out, picked = {}, {}
  for _, w in ipairs(windows) do
    if #out >= 3 then break end
    local clash = false
    for _, p in ipairs(picked) do if w.i <= p.j and w.j >= p.i then clash = true end end
    if not clash then
      local map = pts[w.i][2]
      local path = {}
      for k = w.i, w.j do path[#path + 1] = { map = map, x = pts[k][3], y = pts[k][4] } end
      local walkedLen = M:PathLength(path, false)
      local cx, cy = 0, 0
      for _, p in ipairs(path) do cx, cy = cx + p.x, cy + p.y end
      local centre = { map = map, x = cx / #path, y = cy / #path }
      for _, c in ipairs(out) do
        if c.map == map and (M:Yards(c.centre, centre) or 1e9) < 200 then clash = true end
      end
      if not clash and walkedLen >= 120 then
        local tol, route = 20, nil
        repeat route = M:Simplify(path, tol); tol = tol + 10 until #route <= 30
        if #route >= 3 then
          for _, p in ipairs(route) do p.stop = true end
          local closing = M:Yards(route[#route], route[1]) or 0
          local walked, routed = self:Walkable(route, map, true)
          local loopSec = w.dt + closing / ctx.speed
          local repeats = self:Repeats(path, w)
          local conf = repeats >= 3 and "high" or (repeats >= 1 and "medium" or "low")
          local why = {
            ("Your stretch on %s: %s earned in %s, as earned at the time."):format(
              date("%d %b %H:%M", pts[w.i][1]), U.money(w.dv, true), U.duration(w.dt)),
            ("Follows the path you walked (%d yd)%s."):format(math.floor(walkedLen),
              closing > 60 and (", plus %d yd back to the start"):format(math.floor(closing)) or ""),
            repeats > 0 and ("You have covered this ground on %d other run%s."):format(repeats, repeats == 1 and "" or "s")
              or "Only walked once so far, so treat the rate as a single sample.",
          }
          if routed > 0 then why[#why + 1] = "The way back to the start follows a path you have walked." end
          picked[#picked + 1] = w
          local c = self:Finish({
            strategy = "replay", map = map, points = walked, stops = #route,
            name = ("%s · %s run"):format(zoneOf(map), date("%d %b", pts[w.i][1])),
            gph = w.dv / loopSec * 3600, loopSec = loopSec, confidence = conf, why = why,
          }, ctx)
          c.centre = centre
          out[#out + 1] = c
        end
      end
    end
  end
  local need
  if #out == 0 then
    need = ("Needs a 10+ minute stretch of play with loot (longest so far %s)."):format(U.duration(longest))
  end
  return out, need
end

-- How many other runs passed through at least 40% of this stretch's cells.
function G:Repeats(path, w)
  local S = ns.Spots
  local cells, total = {}, 0
  for _, p in ipairs(path) do
    local k = S:KeyOf(p.map, p.x, p.y)
    if not cells[k] then cells[k] = true; total = total + 1 end
  end
  if total == 0 then return 0 end
  local pts = ns.db.trail.pts
  local count = 0
  for _, run in ipairs(S:Runs()) do
    if run[2] < w.i or run[1] > w.j then
      local seen, hit = {}, 0
      for k = run[1], run[2] do
        local p = pts[k]
        if p[2] == path[1].map then
          local key = S:KeyOf(p[2], p[3], p[4])
          if cells[key] and not seen[key] then seen[key] = true; hit = hit + 1 end
        end
      end
      if hit / total >= 0.4 then count = count + 1 end
    end
  end
  return count
end

-- Respawn ------------------------------------------------------------------
-- Gaps between kills of one mob in one cell (45 s - 20 min); the 80th
-- percentile is taken as its respawn time once there are 5 gaps.
function G:RespawnOf(mob)
  local gaps = {}
  for _, cells in pairs(ns.db.spots) do
    for _, c in pairs(cells) do
      local kt = c.kt and c.kt[mob]
      if kt then
        for i = 2, #kt do
          local d = kt[i] - kt[i - 1]
          if d >= 45 and d <= 1200 then gaps[#gaps + 1] = d end
        end
      end
    end
  end
  if #gaps < 5 then return nil, #gaps end
  table.sort(gaps)
  return gaps[math.ceil(#gaps * 0.8)], #gaps
end

function G:Respawn(ctx)
  -- Rank targets by their total value at today's prices, best map each.
  local score = {}
  for map, cells in pairs(ns.db.spots) do
    for _, c in pairs(cells) do
      for k, n in pairs(c.k or {}) do
        local s = score[k] or { maps = {} }
        local v = n * ctx.V.kill(k)
        s.maps[map] = (s.maps[map] or 0) + v
        score[k] = s
      end
      for k, n in pairs(c.p or {}) do
        local s = score[k] or { maps = {} }
        s.maps[map] = (s.maps[map] or 0) + n * ctx.V.pick(k)
        score[k] = s
      end
    end
  end
  local ranked = {}
  for k, s in pairs(score) do
    local bm, bv = nil, 0
    for map, v in pairs(s.maps) do if v > bv then bm, bv = map, v end end
    if bm then ranked[#ranked + 1] = { key = k, map = bm, value = bv } end
  end
  table.sort(ranked, function(a, b) return a.value > b.value end)
  local out, bestSpots = {}, 0
  for _, t in ipairs(ranked) do
    if #out >= 2 then break end
    local stops = self:Stops(t.map, ctx, t.key, 40)
    bestSpots = math.max(bestSpots, #stops)
    if #stops >= 2 then
      local resp, samples = self:RespawnOf(t.key)
      local r = resp or self.DEFAULT_RESPAWN
      local tour, value, work = self:Grow(stops, 1, ctx, math.min(r * 1.6, 1200), r)
      if #tour >= 2 then
        local pts = {}
        for i, s in ipairs(tour) do pts[i] = { map = t.map, x = s.x, y = s.y, stop = true } end
        pts = ns.Routes:OrderLoop(pts, M:Player())
        local walked, routed = self:Walkable(pts, t.map, true)
        local walk = M:PathLength(walked, true)
        local loopSec = walk / ctx.speed + work
        local name = targetName(t.key)
        local picks = ctx.V.pick(t.key) > 0
        local why = {
          resp and ("%s respawns in about %s (from %d kill gaps)."):format(name, U.duration(resp), samples)
            or ("Respawn assumed 5 min: kill %s at one spot a few times to measure it (%d of 5 gaps)."):format(name, samples),
          ("%d spots in %s; one loop takes about %s."):format(#tour, zoneOf(t.map), U.duration(loopSec)),
        }
        if loopSec < r then
          why[#why + 1] = ("Shorter than the respawn: expect about %s waiting each loop, or add more spots."):format(U.duration(r - loopSec))
        end
        if picks then why[#why + 1] = "Includes pickpocketing: pick before you kill." end
        if routed > 0 then why[#why + 1] = ("%d long legs follow paths you have walked."):format(routed) end
        local conf, live = confidence(tour)
        if not resp then conf = "low" elseif conf == "high" and samples < 10 then conf = "medium" end
        out[#out + 1] = self:Finish({
          strategy = "respawn", map = t.map, points = walked, stops = #tour,
          name = ("%s · %s%s"):format(zoneOf(t.map), name, picks and " (pickpocket)" or ""),
          gph = value / math.max(loopSec, r) * 3600, loopSec = math.max(loopSec, r), respawn = r,
          confidence = conf, why = why, spots = self:SpotMarks(stops), targets = { mobs = { t.key } },
        }, ctx)
      end
    end
  end
  local need
  if #out == 0 then need = ("Needs kills of one mob at 2+ spots in a zone (best so far %d)."):format(bestSpots) end
  return out, need
end

-- ------------------------------------------------------------ results ----
function G:Context()
  local speed, measured = ns.Spots:Speed()
  return { V = self:Values(ns.db.settings.suggestGoal), speed = speed, speedMeasured = measured, spk = self:SecPerKill() }
end

-- Up to five routes: the best of each strategy first, then the best of the
-- rest, sorted by estimated gold/hour.
function G:Combine(lists)
  local all, chosen, used = {}, {}, {}
  for _, list in ipairs(lists) do
    table.sort(list, function(a, b) return a.gph > b.gph end)
    if list[1] then chosen[#chosen + 1] = list[1]; used[list[1]] = true end
    for _, c in ipairs(list) do all[#all + 1] = c end
  end
  table.sort(all, function(a, b) return a.gph > b.gph end)
  for _, c in ipairs(all) do
    if #chosen >= self.MAX then break end
    if not used[c] then chosen[#chosen + 1] = c; used[c] = true end
  end
  table.sort(chosen, function(a, b) return a.gph > b.gph end)
  return chosen
end

-- Work out suggestions, one strategy per frame. `done(list, needs)`.
function G:Refresh(force, done)
  local goal = ns.db.settings.suggestGoal
  local cache = self.cache
  if not force and cache and cache.goal == goal and U.now() - cache.at < CACHE_SEC then
    if done then done(cache.list, cache.needs) end
    return
  end
  if self.busy then return end
  self.busy = true
  self.graphs = {}
  local ctx = self:Context()
  local res, needs = {}, {}
  local steps = {
    function() res.heatmap, needs.heatmap = G:Heatmap(ctx) end,
    function() res.replay, needs.replay = G:Replay(ctx) end,
    function() res.respawn, needs.respawn = G:Respawn(ctx) end,
  }
  local i = 0
  local function step()
    i = i + 1
    if steps[i] then
      local ok, err = pcall(steps[i])
      if not ok then ns:Debug("suggest step %d: %s", i, tostring(err)) end
      if not C.Timer(0, step) then step() end
      return
    end
    local list = G:Combine({ res.heatmap or {}, res.replay or {}, res.respawn or {} })
    G.cache = { goal = goal, at = U.now(), list = list, needs = needs, all = res }
    G.busy = false
    ns.Events:Emit("SUGGESTIONS")
    if done then done(list, needs) end
  end
  step()
end

function G:List()
  local c = self.cache
  if not c then return {}, {} end
  return c.list, c.needs
end

-- Goals for the Farms page dropdown: kinds, then your most valuable loot.
function G:Goals()
  local items = {
    { "all", "Any value" }, { "mobs", "Mob loot" }, { "pickpocket", "Pickpocketing" }, { "gather", "Gathering" },
  }
  local rows = {}
  for id, r in pairs(ns.db.items) do
    local farmed = (r.src and ((r.src.mob or 0) + (r.src.pickpocket or 0) + (r.src.gather or 0) + (r.src.skin or 0))) or 0
    if farmed > 0 then rows[#rows + 1] = { id = id, v = ns.Prices:Unit(id) * farmed } end
  end
  table.sort(rows, function(a, b) return a.v > b.v end)
  for i = 1, math.min(#rows, 8) do
    items[#items + 1] = { "item:" .. rows[i].id, "Item: " .. (ns.Items:Name(rows[i].id) or ("#" .. rows[i].id)) }
  end
  return items
end

-- Save a suggestion as a farm (and return it).
function G:Save(c)
  local points = {}
  for i, p in ipairs(c.points) do
    points[i] = { x = U.round(p.x, 4), y = U.round(p.y, 4), map = p.map ~= c.map and p.map or nil }
  end
  local f = ns.Routes:Create({
    name = c.name, kind = "suggested", map = c.map, zone = c.zone, points = points, loop = true,
    targets = c.targets and U.copy(c.targets) or nil,
    strategy = { kind = c.strategy, version = c.version, gph = c.gph, loopSec = c.loopSec, at = U.now() },
    notes = c.label .. ": " .. (c.why[1] or ""),
  })
  return f
end
