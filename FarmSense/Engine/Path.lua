-- FarmSense: A* over the recorded graph, Douglas-Peucker simplification and
-- honest straight-line fallback for unexplored legs.
local ADDON, ns = ...
local U = ns.Util
local M = ns.Mapping

local P = {}
ns.Path = P

local COST = { road = 1, path = 2.5, unknown = 6 }

local function edgeCost(kind) return COST[kind] or COST.unknown end

local function d(map, a, b)
  return M:DistanceYards(map, a.x, a.y, b.x, b.y) or (U.distance(a.x, a.y, b.x, b.y) * 100)
end

function P:AStar(mapID, fromNode, toNode)
  if not (mapID and fromNode and toNode) then return nil end
  if fromNode.id == toNode.id then return { fromNode.id } end
  local open, gScore, fScore, cameFrom, closed = {}, {}, {}, {}, {}
  open[fromNode.id] = fromNode
  gScore[fromNode.id] = 0
  fScore[fromNode.id] = d(mapID, fromNode, toNode)
  local guard = 0
  while next(open) do
    guard = guard + 1
    if guard > 20000 then return nil end
    local current, currentID, bestF
    for id, node in pairs(open) do
      local f = fScore[id] or math.huge
      if not bestF or f < bestF then bestF, current, currentID = f, node, id end
    end
    if currentID == toNode.id then
      local ids, cur = { currentID }, currentID
      local steps = 0
      while cur ~= fromNode.id and cameFrom[cur] and steps < 10000 do
        cur = cameFrom[cur]; ids[#ids + 1] = cur; steps = steps + 1
      end
      local out = {}
      for i = #ids, 1, -1 do out[#out + 1] = ids[i] end
      return out
    end
    open[currentID] = nil
    closed[currentID] = true
    for _, adj in ipairs(ns.Graph:EdgesFor(mapID, currentID)) do
      if not closed[adj.id] then
        local node = ns.Graph:NodeByID(mapID, adj.id)
        if node then
          local tentative = (gScore[currentID] or 0) + edgeCost(adj.edge.kind)
          if gScore[adj.id] == nil or tentative < gScore[adj.id] then
            cameFrom[adj.id] = currentID
            gScore[adj.id] = tentative
            fScore[adj.id] = tentative + d(mapID, node, toNode)
            open[adj.id] = node
          end
        end
      end
    end
  end
  return nil
end

local function perp(point, a, b)
  local px, py = point.x, point.y
  local dx, dy = b.x - a.x, b.y - a.y
  local len2 = dx * dx + dy * dy
  if len2 == 0 then return U.distance(px, py, a.x, a.y) end
  local t = ((px - a.x) * dx + (py - a.y) * dy) / len2
  t = math.max(0, math.min(1, t))
  return U.distance(px, py, a.x + t * dx, a.y + t * dy)
end

function P:Simplify(points, tolerance)
  tolerance = tolerance or 0.3
  if type(points) ~= "table" or #points <= 2 then return points or {} end
  local keep = { [1] = true, [#points] = true }
  local stack = { { 1, #points } }
  while #stack > 0 do
    local range = table.remove(stack)
    local first, last = range[1], range[2]
    local maxD, index = 0, nil
    if last > first + 1 then
      for i = first + 1, last - 1 do
        local dd = perp(points[i], points[first], points[last])
        if dd > maxD then maxD, index = dd, i end
      end
    end
    if index and maxD > tolerance then
      keep[index] = true
      stack[#stack + 1] = { first, index }
      stack[#stack + 1] = { index, last }
    end
  end
  local out = {}
  for i = 1, #points do if keep[i] then out[#out + 1] = points[i] end end
  return out
end

function P:RoadShare(mapID, ids)
  if not ids or #ids < 2 then return 0 end
  local road, total = 0, 0
  for i = 1, #ids - 1 do
    local a, b = ids[i], ids[i + 1]
    local key = a < b and (a .. ":" .. b) or (b .. ":" .. a)
    local e = ns.Graph:GetEdges(mapID)[key]
    total = total + 1
    if e and e.kind == "road" then road = road + 1 end
  end
  return total > 0 and road / total or 0
end

-- Returns { points = {{x,y,explore?}}, complete, roadShare, source, note }.
function P:Plan(mapID, fromX, fromY, toX, toY)
  if not (mapID and fromX and fromY and toX and toY) then return nil end
  local fromNode = ns.Graph:NearestNode(mapID, fromX, fromY, 120)
  local toNode = ns.Graph:NearestNode(mapID, toX, toY, 120)
  local points = { { x = fromX, y = fromY } }
  local complete = true
  local source = "graph"
  local note = nil
  local roadShare = 0
  if not fromNode or not toNode then
    points[#points + 1] = { x = toX, y = toY, explore = true }
    complete, source = false, "direct"
    note = "No recorded path nearby; using an honest straight-line leg."
  else
    if M:DistanceYards(mapID, fromX, fromY, fromNode.x, fromNode.y) > 2 then
      points[#points + 1] = { x = fromNode.x, y = fromNode.y, explore = true }
      complete = false
    end
    local ids = self:AStar(mapID, fromNode, toNode)
    if ids then
      roadShare = self:RoadShare(mapID, ids)
      for _, id in ipairs(ids) do
        local n = ns.Graph:NodeByID(mapID, id)
        if n then points[#points + 1] = { x = n.x, y = n.y } end
      end
    else
      points[#points + 1] = { x = toX, y = toY, explore = true }
      complete, source = false, "direct"
      note = "Recorded path does not connect these points; using a direct leg."
    end
    if M:DistanceYards(mapID, toX, toY, toNode.x, toNode.y) > 2 then
      points[#points + 1] = { x = toX, y = toY, explore = true }
      complete = false
    end
  end
  local simplified = self:Simplify(points, 0.3)
  return {
    points = simplified, complete = complete, source = source, note = note,
    roadShare = roadShare,
  }
end

function P:NearestNeighbour(points)
  local remaining = {}
  for _, p in ipairs(points or {}) do if p.x and p.y then remaining[#remaining + 1] = p end end
  if #remaining <= 1 then return remaining end
  local out = { table.remove(remaining, 1) }
  while #remaining > 0 do
    local cur = out[#out]
    local best, bestI, bestD
    for i, p in ipairs(remaining) do
      local dd = U.distance2(cur.x, cur.y, p.x, p.y)
      if not bestD or dd < bestD then bestD, best, bestI = dd, p, i end
    end
    out[#out + 1] = table.remove(remaining, bestI)
  end
  return out
end
