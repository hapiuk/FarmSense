-- FarmSense: coordinate conversion and minimap/world-map projection.
--
-- Route coordinates are uiMap percent (0-100). Same-map world distance is
-- derived from the client's map size; east/north deltas are computed directly
-- from percent deltas, so the minimap arrow does not depend on the client's
-- world-axis convention. Different maps are never treated as metres apart.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local M = {}
ns.Mapping = M

function M:Init() end

function M:MapSize(mapID)
  local w, h = C.GetMapWorldSize(mapID)
  if w and h and w > 0 and h > 0 then return w, h end
  return nil, nil
end

-- East/north delta in world yards between two points on the same map.
function M:DeltaYards(mapID, x1, y1, x2, y2)
  if not (mapID and x1 and y1 and x2 and y2) then return nil end
  local w, h = self:MapSize(mapID)
  if not (w and h) then return nil end
  local east = (x2 - x1) / 100 * w
  local north = -(y2 - y1) / 100 * h
  return east, north
end

function M:DistanceYards(mapID, x1, y1, x2, y2)
  local e, n = self:DeltaYards(mapID, x1, y1, x2, y2)
  if not e then return nil end
  return math.sqrt(e * e + n * n)
end

function M:MapPercentDistance(x1, y1, x2, y2)
  return math.sqrt(U.distance2(x1, y1, x2, y2))
end

-- Bearing: 0 = north, +pi/2 = west (WoW's GetPlayerFacing convention).
function M:Bearing(east, north)
  return math.atan2(-(east or 0), north or 0)
end

function M:WrapAngle(a)
  a = (a or 0) % (math.pi * 2)
  if a > math.pi then a = a - math.pi * 2 end
  return a
end

function M:PlayerPosition(mapID)
  return C.GetPlayerMapPosition(mapID or C.GetMapID())
end

function M:PlayerDelta(mapID, x, y)
  if not (mapID and x and y) then return nil end
  local px, py = self:PlayerPosition(mapID)
  if not (px and py) then return nil, "no player position" end
  local east, north = self:DeltaYards(mapID, px, py, x, y)
  if not east then
    -- No map size: use percent deltas but never call them yards.
    local dx, dy = x - px, y - py
    return dx, -dy, "percent"
  end
  return east, north, "yards"
end

function M:PointInfo(point)
  if type(point) ~= "table" or not point.map or not point.x or not point.y then return nil end
  local playerMap = C.GetMapID()
  local info = { sameMap = (point.map == playerMap), map = point.map, x = point.x, y = point.y }
  info.sameContinent = (C.GetContinentID(point.map) == C.GetContinentID(playerMap))
  if info.sameMap then
    local east, north, unit = self:PlayerDelta(point.map, point.x, point.y)
    if east then
      info.east, info.north, info.unit = east, north, unit
      info.distance = math.sqrt(east * east + north * north)
      info.bearing = self:Bearing(east, north)
      local facing = C.GetPlayerFacing() or 0
      info.angle = self:WrapAngle(info.bearing - facing)
    end
  end
  return info
end

-- Pure minimap projection. east/north are world-yard deltas. Returns x, y
-- offsets from the minimap centre (positive x right, positive y up), plus the
-- raw distance. Off-map points are returned with onEdge=true.
function M:ProjectMinimap(east, north, facing, radius, half, rotate)
  if not (radius and radius > 0 and half and half > 0) then return nil end
  local scale = half / radius
  local x, y = east * scale, north * scale
  if rotate then
    local f = facing or 0
    local c, s = math.cos(f), math.sin(f)
    x, y = east * c + north * s, north * c - east * s
    x, y = x * scale, y * scale
  end
  local d = math.sqrt(x * x + y * y)
  local onEdge = d > half
  if onEdge and d > 0 then x, y = x / d * half, y / d * half end
  return x, y, onEdge, d / scale
end

function M:GetMinimapView()
  local radius, radiusSource = C.GetMinimapRadius()
  return {
    radius = radius, radiusSource = radiusSource,
    half = C.GetMinimapHalf(),
    rotate = C.IsMinimapRotating(),
    facing = C.GetPlayerFacing() or 0,
  }
end

function M:ProjectToMinimap(point)
  if not point then return nil end
  local info = self:PointInfo(point)
  if not info or not info.east then return nil, info end
  local view = self:GetMinimapView()
  if not (view.radius and view.half) then return nil, info end
  local x, y, onEdge = self:ProjectMinimap(info.east, info.north, view.facing, view.radius, view.half, view.rotate)
  return { x = x, y = y, onEdge = onEdge, info = info, view = view }, info
end

-- World-map canvas coordinates. Canvas width/height are in UI pixels.
function M:CanvasPosition(point, width, height)
  if not (point and point.x and point.y and width and height) then return nil end
  return (point.x / 100) * width, -(point.y / 100) * height
end

function M:SegmentsCanvas(points, width, height)
  if type(points) ~= "table" or #points < 2 or not width or not height then return nil end
  local segs, prev = {}, nil
  for _, p in ipairs(points) do
    if p and p.x and p.y then
      local x, y = self:CanvasPosition(p, width, height)
      if prev then
        local dx, dy = x - prev.x, y - prev.y
        segs[#segs + 1] = { x1 = prev.x, y1 = prev.y, x2 = x, y2 = y, len = math.sqrt(dx * dx + dy * dy) }
      end
      prev = { x = x, y = y }
    end
  end
  return #segs > 0 and segs or nil
end

function M:GetStatus()
  local view = self:GetMinimapView()
  return {
    map = C.GetMapID(), mapName = C.GetMapName(C.GetMapID() or 0),
    minimapRadius = view.radius, minimapRadiusSource = view.radiusSource,
    minimapHalf = view.half, rotating = view.rotate,
    canProject = (view.radius ~= nil and view.half ~= nil),
  }
end
