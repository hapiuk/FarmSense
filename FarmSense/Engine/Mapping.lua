-- FarmSense: map maths. Points are { map = uiMapID, x = 0..1, y = 0..1 }.
local ADDON, ns = ...
local C = ns.Compat
local M = ns:Module("Mapping")

local sqrt, sin, cos, atan2, abs = math.sqrt, math.sin, math.cos, math.atan2, math.abs

function M:Player()
  local x, y, map = C.PlayerPos()
  if not x then return nil end
  return { map = map, x = x, y = y }
end

-- East/south offset in yards from a to b. Works across maps that share a
-- continent by going through world coordinates.
function M:Delta(a, b)
  if not (a and b) then return nil end
  if a.map == b.map then
    local w, h = C.MapSize(a.map)
    if not w then return nil end
    return (b.x - a.x) * w, (b.y - a.y) * h
  end
  local ca, ax, ay = C.WorldPos(a.map, a.x, a.y)
  local cb, bx, by = C.WorldPos(b.map, b.x, b.y)
  if not (ca and cb) or ca ~= cb then return nil end
  -- World X grows north, world Y grows west.
  return -(by - ay), -(bx - ax)
end

function M:Yards(a, b)
  local e, s = self:Delta(a, b)
  if not e then return nil end
  return sqrt(e * e + s * s)
end

-- Bearing from a to b in radians, counter-clockwise from north (matches
-- GetPlayerFacing).
function M:Bearing(a, b)
  local e, s = self:Delta(a, b)
  if not e then return nil end
  return atan2(-e, -s)
end

-- Snapshot of everything the minimap projection needs this frame.
function M:MinimapContext()
  if not Minimap then return nil end
  local p = self:Player()
  local radius = C.MinimapRadius()
  local half = Minimap.GetWidth and (Minimap:GetWidth() or 0) / 2 or 0
  if not (p and radius and half > 0) then return nil end
  return {
    player = p, radius = radius, half = half, scale = half / radius,
    rotate = C.MinimapRotates(), facing = C.PlayerFacing(),
    square = C.MinimapShape() == "SQUARE",
  }
end

-- Pixel offset from the minimap centre for a point.
function M:ToMinimap(pt, ctx)
  local e, s = self:Delta(ctx.player, pt)
  if not e then return nil end
  local x, y = e * ctx.scale, -s * ctx.scale
  if ctx.rotate then
    local f = ctx.facing
    x, y = x * cos(f) + y * sin(f), -x * sin(f) + y * cos(f)
  end
  return x, y
end

-- Clip segment (x1,y1)-(x2,y2) to the minimap shape. Returns the clipped
-- segment or nil when it lies entirely outside.
function M:ClipToMinimap(x1, y1, x2, y2, ctx, margin)
  local r = ctx.half - (margin or 2)
  local dx, dy = x2 - x1, y2 - y1
  if ctx.square then
    local t0, t1 = 0, 1
    local p = { -dx, dx, -dy, dy }
    local q = { x1 + r, r - x1, y1 + r, r - y1 }
    for i = 1, 4 do
      if p[i] == 0 then
        if q[i] < 0 then return nil end
      else
        local t = q[i] / p[i]
        if p[i] < 0 then if t > t1 then return nil elseif t > t0 then t0 = t end
        else if t < t0 then return nil elseif t < t1 then t1 = t end end
      end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
  end
  -- Circle: solve |p1 + t d| = r.
  local a = dx * dx + dy * dy
  local b = 2 * (x1 * dx + y1 * dy)
  local c = x1 * x1 + y1 * y1 - r * r
  if a == 0 then if c <= 0 then return x1, y1, x2, y2 end return nil end
  local disc = b * b - 4 * a * c
  if disc < 0 then return nil end
  local sq = sqrt(disc)
  local t0, t1 = (-b - sq) / (2 * a), (-b + sq) / (2 * a)
  if t1 < 0 or t0 > 1 then return nil end
  t0, t1 = math.max(0, t0), math.min(1, t1)
  return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

function M:InsideMinimap(x, y, ctx, margin)
  local r = ctx.half - (margin or 2)
  if ctx.square then return abs(x) <= r and abs(y) <= r end
  return x * x + y * y <= r * r
end

-- A point translated onto another map's 0..1 space (zone -> continent etc.).
function M:Translate(pt, toMap)
  if pt.map == toMap then return pt.x, pt.y end
  if not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
  local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, pt.map, CreateVector2D(pt.x, pt.y))
  if not (ok and cont and world) then return nil end
  local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, world, toMap)
  if not (ok2 and pos and pos.GetXY) then return nil end
  local x, y = pos:GetXY()
  x, y = C.Num(x), C.Num(y)
  if not (x and y) or x < -0.1 or x > 1.1 or y < -0.1 or y > 1.1 then return nil end
  return x, y
end

-- Length of a polyline in yards.
function M:PathLength(points, loop)
  local total = 0
  for i = 2, #points do total = total + (self:Yards(points[i - 1], points[i]) or 0) end
  if loop and #points > 2 then total = total + (self:Yards(points[#points], points[1]) or 0) end
  return total
end

-- Douglas-Peucker simplification in yard space (same-map runs only).
function M:Simplify(points, tolerance)
  if #points <= 2 then return points end
  local keep = { [1] = true, [#points] = true }
  local function dist(p, a, b)
    local ax, ay = 0, 0
    local bx, by = self:Delta(a, b)
    local px, py = self:Delta(a, p)
    if not (bx and px) then return math.huge end
    local len2 = bx * bx + by * by
    if len2 == 0 then return sqrt(px * px + py * py) end
    local t = math.max(0, math.min(1, (px * bx + py * by) / len2))
    local cx, cy = ax + t * bx, ay + t * by
    return sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
  end
  local stack = { { 1, #points } }
  while #stack > 0 do
    local seg = table.remove(stack)
    local i0, i1 = seg[1], seg[2]
    local best, bi = 0, nil
    for i = i0 + 1, i1 - 1 do
      local d = dist(points[i], points[i0], points[i1])
      if d > best then best, bi = d, i end
    end
    if bi and best > tolerance then
      keep[bi] = true
      stack[#stack + 1] = { i0, bi }
      stack[#stack + 1] = { bi, i1 }
    end
  end
  local out = {}
  for i = 1, #points do if keep[i] then out[#out + 1] = points[i] end end
  return out
end
