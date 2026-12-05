-- FarmSense: route sharing by copy and paste.
--
-- Export produces a text block; Import parses one. Shared text is data, never
-- Lua (nothing is passed to loadstring). The parser is strict and bounded:
-- unknown keys, bad numbers or out-of-range coordinates reject the import.
-- It also reads the 3.x "FARMSENSE-ROUTE 1" format.
--
--   FARMSENSE-ROUTE 2
--   id=fs_1a2b3c4d
--   version=3
--   name=Durotar Boar Loop
--   map=1411
--   zone=Durotar
--   author=Anonymous
--   levels=10-14
--   loop=1
--   stats=runs=4;hours=2.5;gph=12345;xph=15000;kph=110;loop=420
--   note=Start at the hut
--   points=5218,1528;5438,1554;5548,1728
--   END
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local Sh = ns:Module("Sharing")

local MAX_TEXT, MAX_POINTS = 64 * 1024, 400

local function clean(s, n)
  s = tostring(s or ""):gsub("[%c=]", " "):gsub("|", "/")
  return U.trim(s):sub(1, n or 80)
end

function Sh:Export(farmID)
  local f = ns.Routes:Get(farmID)
  if not f then return nil, "unknown farm" end
  local pts = {}
  for _, p in ipairs(ns.Routes:Points(f)) do
    local s = ("%d,%d"):format(math.floor(p.x * 10000 + 0.5), math.floor(p.y * 10000 + 0.5))
    if p.map ~= f.map then s = s .. "," .. p.map end
    pts[#pts + 1] = s
  end
  if #pts > MAX_POINTS then return nil, "route has too many points to share" end
  f.share = f.share or {}
  if not f.share.id or f.share.imported then
    -- A re-shared import becomes your own route with a new id.
    f.share = { id = ("fs_%08x"):format(math.random(0, 0x7fffffff)), version = 0 }
  end
  f.share.version = (f.share.version or 0) + 1
  local st = ns.Stats:Farm(f.id)
  local alias = clean(ns.db.settings.shareAlias, 32)
  local lines = {
    "FARMSENSE-ROUTE 2",
    "id=" .. f.share.id,
    "version=" .. f.share.version,
    "name=" .. clean(f.name, 60),
    "map=" .. f.map,
    "zone=" .. clean(f.zone or C.MapName(f.map), 40),
    "author=" .. (alias ~= "" and alias or "Anonymous"),
    "loop=" .. (f.loop == false and "0" or "1"),
  }
  if f.levelMin then lines[#lines + 1] = ("levels=%d-%d"):format(f.levelMin, f.levelMax or f.levelMin) end
  if st.runs > 0 and st.sec > 0 then
    lines[#lines + 1] = ("stats=runs=%d;hours=%.2f;gph=%d;xph=%d;kph=%d%s"):format(
      st.runs, st.sec / 3600, st.gph, st.xph, st.kph, st.loopSec and (";loop=" .. math.floor(st.loopSec)) or "")
  end
  if f.notes and f.notes ~= "" then lines[#lines + 1] = "note=" .. clean(f.notes, 200) end
  lines[#lines + 1] = "points=" .. table.concat(pts, ";")
  lines[#lines + 1] = "END"
  return table.concat(lines, "\n")
end

local KEYS2 = { id = true, version = true, name = true, map = true, zone = true, author = true, levels = true,
                loop = true, stats = true, note = true, points = true }
local STATS = { runs = true, hours = true, gph = true, xph = true, kph = true, loop = true }

local function num(v, lo, hi)
  v = tonumber(v)
  if not v or v ~= v or v < lo or v > hi then return nil end
  return v
end

-- Parse a pasted block. Returns a farm table (not yet saved) or nil, error.
function Sh:Parse(text)
  if type(text) ~= "string" then return nil, "nothing pasted" end
  if #text > MAX_TEXT then return nil, "text is too long" end
  text = text:gsub("\r", "")
  local lines = {}
  for line in text:gmatch("[^\n]+") do
    line = U.trim(line)
    if line ~= "" then lines[#lines + 1] = line end
  end
  local header = lines[1]
  if header == "FARMSENSE-ROUTE 1" then return self:ParseV1(lines) end
  if header ~= "FARMSENSE-ROUTE 2" then return nil, "not a FarmSense route (missing FARMSENSE-ROUTE header)" end
  if lines[#lines] ~= "END" then return nil, "route text is incomplete (missing END)" end
  local f = { stats = {} }
  local seen = {}
  for i = 2, #lines - 1 do
    local k, v = lines[i]:match("^(%w+)=(.*)$")
    if not k or not KEYS2[k] then return nil, "unknown line: " .. lines[i]:sub(1, 40) end
    if seen[k] then return nil, "duplicate field: " .. k end
    seen[k] = true
    if #v > (k == "points" and 8000 or 300) then return nil, "field too long: " .. k end
    f[k] = v
  end
  if not (f.id and f.id:match("^[%w_%-]+$") and #f.id <= 40) then return nil, "bad id" end
  local version = num(f.version, 1, 1e6)
  local map = num(f.map, 1, 1e6)
  if not version or not map then return nil, "bad version or map" end
  local farm = {
    name = clean(f.name ~= "" and f.name or "Shared route", 60), map = map, zone = clean(f.zone or "", 40),
    loop = f.loop ~= "0", kind = "imported", notes = f.note and clean(f.note, 200) or nil,
    share = { id = f.id, version = version, author = clean(f.author or "Anonymous", 32), imported = true },
  }
  if f.levels then
    local a, b = f.levels:match("^(%d+)%-(%d+)$")
    farm.levelMin, farm.levelMax = num(a, 1, 100), num(b, 1, 100)
  end
  if f.stats then
    farm.shared = {}
    for k, v in f.stats:gmatch("(%w+)=([%d%.]+)") do
      if STATS[k] then farm.shared[k] = num(v, 0, 1e12) end
    end
  end
  if not f.points then return nil, "no points" end
  local pts = {}
  for chunk in f.points:gmatch("[^;]+") do
    local x, y, m = chunk:match("^(%d+),(%d+),?(%d*)$")
    x, y = num(x, 0, 10000), num(y, 0, 10000)
    if not (x and y) then return nil, "bad point: " .. chunk:sub(1, 20) end
    local p = { x = x / 10000, y = y / 10000 }
    if m and m ~= "" then p.map = num(m, 1, 1e6) end
    pts[#pts + 1] = p
    if #pts > MAX_POINTS then return nil, "too many points" end
  end
  if #pts < 2 then return nil, "a route needs at least 2 points" end
  farm.points = pts
  return farm
end

-- 3.x format: waypoint=x,y|kind|title in 0-100 percent.
function Sh:ParseV1(lines)
  if lines[#lines] ~= "END" then return nil, "route text is incomplete (missing END)" end
  local farm = { kind = "imported", loop = true, points = {}, share = { imported = true } }
  for i = 2, #lines - 1 do
    local k, v = lines[i]:match("^(%w+)=(.*)$")
    if k == "id" and v:match("^[%w_:%.%-]+$") then farm.share.id = v:sub(1, 64)
    elseif k == "version" then farm.share.version = num(v, 1, 1e6)
    elseif k == "name" then farm.name = clean(v, 60)
    elseif k == "map" then farm.map = num(v, 1, 1e6)
    elseif k == "zone" then farm.zone = clean(v, 40)
    elseif k == "author" then farm.share.author = clean(v, 32)
    elseif k == "description" then farm.notes = clean(v, 200)
    elseif k == "waypoint" then
      local x, y = v:match("^([%d%.]+),([%d%.]+)")
      x, y = num(x, 0, 100), num(y, 0, 100)
      if not (x and y) then return nil, "bad waypoint" end
      farm.points[#farm.points + 1] = { x = x / 100, y = y / 100 }
      if #farm.points > MAX_POINTS then return nil, "too many points" end
    end
  end
  if not (farm.map and farm.share.id and #farm.points >= 2) then return nil, "incomplete 3.x route" end
  farm.share.version = farm.share.version or 1
  farm.name = farm.name or "Shared route"
  return farm
end

-- The local farm that is a copy of a shared route id, if any.
function Sh:FindCopy(shareID)
  for _, f in pairs(ns.db.farms) do
    if f.share and f.share.id == shareID then return f end
  end
end

-- Save a parsed farm. With an existing copy, `update` must be true to
-- replace its points (the local name is kept).
function Sh:Import(farm, update)
  local existing = self:FindCopy(farm.share.id)
  if existing then
    if not update then return nil, "exists", existing end
    if (farm.share.version or 0) <= (existing.share.version or 0) then return nil, "not newer", existing end
    existing.points, existing.loop, existing.map = farm.points, farm.loop, farm.map
    existing.share.version, existing.shared = farm.share.version, farm.shared
    existing.updated = U.now()
    existing.length = ns.Mapping:PathLength(ns.Routes:Points(existing), existing.loop)
    ns.Events:Emit("FARMS")
    return existing, "updated"
  end
  return ns.Routes:Create(farm), "added"
end
