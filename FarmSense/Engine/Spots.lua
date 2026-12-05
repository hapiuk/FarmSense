-- FarmSense: where things happen. The data the suggested routes are built on.
--
-- Spot log: every zone is split into 40-yard squares ("cells"). Each cell
-- counts what happened in it: kills per mob, gathers per node, pickpocket
-- attempts per mob, with recent kill times (for respawn estimates), the
-- number of separate visits and when it was first and last seen. Values are
-- not stored: they are worked out at today's prices from each mob's and
-- node's measured drops, so suggestions follow the market.
--
-- Trail: a light breadcrumb of everywhere you walk (a point every 25 yards,
-- or every minute while you stand and earn), with the gold earned so far.
-- Kept 30 days, capped at 20,000 points. Taxi flights and death runs are
-- left out.
--
-- db.spots[map][key] = { x, y, n, vis, t0, t1, k = {[mob]=n}, g = {[node]=n},
--                        p = {[mob]=n}, kt = {[mob]={t,...}}, seed }
-- db.trail = { pts = { {t, map, x, y, v [, b]} ... }, earned = copper }
local ADDON, ns = ...
local C, U, M = ns.Compat, ns.Util, ns.Mapping
local S = ns:Module("Spots")

S.CELL = 40          -- yards
S.VISIT_GAP = 150    -- events in a cell further apart than this start a new visit
S.KILL_TIMES = 8     -- recent kill times kept per mob per cell
S.TRAIL_STEP = 25    -- yards between trail points
S.TRAIL_MAX = 20000
S.TRAIL_DAYS = 30
S.CELL_DAYS = 180
S.CELLS_PER_MAP = 4000

function S:Init()
  ns.Events:Listen("DATA_RESET", function() S:Ready() end)
end

function S:Ready()
  local db = ns.db
  if type(db.spots) ~= "table" then db.spots = {} end
  if type(db.trail) ~= "table" then db.trail = {} end
  if type(db.trail.pts) ~= "table" then db.trail.pts = {} end
  db.trail.earned = tonumber(db.trail.earned) or 0
end

function S:OnLogin()
  self:Ready()
  if not ns.db.meta.spotsSeeded then self:SeedFromPlaces(); ns.db.meta.spotsSeeded = true end
  self:Prune()
  if not self.ticker then self.ticker = C.Ticker(2, function() S:SampleTrail() end) end
end

-- ------------------------------------------------------------- cells ----
function S:KeyOf(map, x, y)
  local w, h = C.MapSize(map)
  if not (w and h) then w, h = 4000, 4000 end
  local cx, cy = math.floor(x * w / self.CELL), math.floor(y * h / self.CELL)
  return cx * 100000 + cy, cx, cy
end

function S:Cell(pos, create)
  if not (pos and pos.map and pos.x and pos.y) then return nil end
  local spots = ns.db.spots
  local m = spots[pos.map]
  if not m then
    if not create then return nil end
    m = {}; spots[pos.map] = m
  end
  local key = self:KeyOf(pos.map, pos.x, pos.y)
  local c = m[key]
  if not c and create then
    c = { x = pos.x, y = pos.y, n = 0, vis = 0, k = {}, g = {}, p = {} }
    m[key] = c
  end
  return c
end

local function touch(c, pos, t)
  if not c.t1 or t - c.t1 > S.VISIT_GAP then c.vis = (c.vis or 0) + 1 end
  local n = (c.n or 0) + 1
  -- Running mean so the stop sits where things actually happen.
  c.x = U.round(c.x + (pos.x - c.x) / n, 4)
  c.y = U.round(c.y + (pos.y - c.y) / n, 4)
  c.n, c.t1 = n, t
  c.t0 = c.t0 or t
end

function S:Kill(mob, pos)
  if not mob then return end
  local c = self:Cell(pos or M:Player(), true)
  if not c then return end
  local t = U.now()
  touch(c, pos or M:Player(), t)
  c.k[mob] = (c.k[mob] or 0) + 1
  c.kt = c.kt or {}
  local list = c.kt[mob] or {}
  list[#list + 1] = t
  if #list > self.KILL_TIMES then table.remove(list, 1) end
  c.kt[mob] = list
end

function S:Gather(node, pos)
  if not node then return end
  local c = self:Cell(pos or M:Player(), true)
  if not c then return end
  touch(c, pos or M:Player(), U.now())
  c.g[node] = (c.g[node] or 0) + 1
end

function S:Pick(mob, pos)
  if not mob then return end
  local c = self:Cell(pos or M:Player(), true)
  if not c then return end
  touch(c, pos or M:Player(), U.now())
  c.p[mob] = (c.p[mob] or 0) + 1
end

-- Gold earned from loot (items at the price when looted, and coin).
function S:Earn(copper)
  copper = tonumber(copper) or 0
  if copper <= 0 or not ns.db.trail then return end
  ns.db.trail.earned = ns.db.trail.earned + math.floor(copper)
end

-- One-time: kill and gathering spots recorded before 4.2 (no times, no
-- visits) become low-weight seed counts.
function S:SeedFromPlaces()
  local function seed(places, field, key)
    for map, p in pairs(places or {}) do
      local pts = p.pts or {}
      if #pts > 0 and tonumber(map) then
        local w = (p.n or #pts) / #pts
        for _, xy in ipairs(pts) do
          local pos = { map = tonumber(map), x = xy[1], y = xy[2] }
          local c = self:Cell(pos, true)
          if c then
            c[field][key] = (c[field][key] or 0) + w
            c.seed = (c.seed or 0) + w
            c.vis = math.max(c.vis or 0, 1)
          end
        end
      end
    end
  end
  for key, m in pairs(ns.db.mobs) do seed(m.places, "k", key) end
  for name, n in pairs(ns.db.nodes) do seed(n.places, "g", name) end
end

function S:Prune()
  local now = U.now()
  local cut = now - self.CELL_DAYS * 86400
  for map, cells in pairs(ns.db.spots) do
    local list = {}
    for key, c in pairs(cells) do
      if c.t1 and c.t1 < cut then cells[key] = nil else list[#list + 1] = key end
    end
    if #list > self.CELLS_PER_MAP then
      table.sort(list, function(a, b) return (cells[a].t1 or 0) < (cells[b].t1 or 0) end)
      for i = 1, #list - self.CELLS_PER_MAP do cells[list[i]] = nil end
    end
    if next(cells) == nil then ns.db.spots[map] = nil end
  end
  self:PruneTrail()
end

-- ------------------------------------------------------------- trail ----
function S:PruneTrail()
  local pts = ns.db.trail.pts
  local cut = U.now() - self.TRAIL_DAYS * 86400
  local drop = 0
  while pts[drop + 1] and pts[drop + 1][1] < cut do drop = drop + 1 end
  drop = math.max(drop, #pts - self.TRAIL_MAX)
  if drop > 0 then
    local keep = {}
    for i = drop + 1, #pts do keep[#keep + 1] = pts[i] end
    ns.db.trail.pts = keep
  end
end

function S:SampleTrail()
  local tr = ns.db and ns.db.trail
  if not tr then return end
  if C.Safe(UnitOnTaxi, "player") == true or C.Safe(UnitIsDeadOrGhost, "player") == true then
    self.trailBreak = true
    return
  end
  local p = M:Player()
  if not p then return end
  local t = U.now()
  local pts = tr.pts
  local last = pts[#pts]
  local push = false
  if not last or last[2] ~= p.map then
    push = true
  else
    local d = M:Yards({ map = last[2], x = last[3], y = last[4] }, p)
    if d and d >= self.TRAIL_STEP then push = true
    elseif t - last[1] >= 60 and tr.earned ~= last[5] then push = true end
  end
  if not push then return end
  local brk = self.trailBreak or not last or last[2] ~= p.map or (t - last[1]) > 180
  self.trailBreak = nil
  pts[#pts + 1] = { t, p.map, U.round(p.x, 4), U.round(p.y, 4), tr.earned, brk and 1 or nil }
  self.pushes = (self.pushes or 0) + 1
  if self.pushes % 500 == 0 then self:PruneTrail() end
end

-- Trail split into continuous runs: { {i0, i1}, ... } indexes into pts.
function S:Runs()
  local pts, out = ns.db.trail.pts, {}
  local start = 1
  for i = 2, #pts + 1 do
    local q = pts[i]
    if not q or q[6] == 1 or q[2] ~= pts[i - 1][2] or q[1] - pts[i - 1][1] > 180 then
      if i - 1 > start then out[#out + 1] = { start, i - 1 } end
      start = i
    end
  end
  return out
end

-- Your typical moving speed in yards/second, from the trail (default 7).
function S:Speed()
  local pts = ns.db.trail.pts
  local speeds = {}
  for i = math.max(2, #pts - 3000), #pts do
    local a, b = pts[i - 1], pts[i]
    local dt = b[1] - a[1]
    if b[6] ~= 1 and a[2] == b[2] and dt > 0 and dt <= 15 then
      local d = M:Yards({ map = a[2], x = a[3], y = a[4] }, { map = b[2], x = b[3], y = b[4] })
      if d and d >= 15 then speeds[#speeds + 1] = d / dt end
    end
  end
  if #speeds < 20 then return 7, false end
  return U.clamp(U.median(speeds), 4, 16), true
end
