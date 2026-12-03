-- FarmSense: local navigation graph recorded from the player's own movement.
--
-- There is no public road/nav-mesh API. FarmSense therefore records where the
-- player actually walks/rides and tags edges by observed speed. Unexplored
-- legs are explicit straight lines, never claimed as roads.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat
local M = ns.Mapping

local G = { lastMap = nil, lastNode = nil, lastAt = 0, lastX = nil, lastY = nil }
ns.Graph = G

local SAMPLE_MIN = 6
local EDGE_MAX = 80
local NEAR_EDGE = 45
local MAX_NODES = 2200
local MAX_EDGES = 7000
local ROAD_SPEED = 12

local function ensure(mapID)
  ns.db.graph = ns.db.graph or {}
  local m = ns.db.graph[mapID]
  if type(m) ~= "table" then m = { nodes = {}, edges = {}, nextID = 1 }; ns.db.graph[mapID] = m end
  m.mapID = mapID
  m.nodes = m.nodes or {}
  m.edges = m.edges or {}
  m.nextID = tonumber(m.nextID) or 1
  return m
end

local function edgeKey(a, b)
  return a < b and (tostring(a) .. ":" .. tostring(b)) or (tostring(b) .. ":" .. tostring(a))
end

local function nearest(map, x, y, maxYards, exclude)
  local best, bestD
  for _, n in ipairs(map.nodes) do
    if n.id ~= exclude then
      local d = M:DistanceYards(map.mapID, x, y, n.x, n.y)
      if d and (not maxYards or d <= maxYards) and (not bestD or d < bestD) then best, bestD = n, d end
    end
  end
  return best, bestD
end

function G:Init()
  if not (C_Timer and C_Timer.NewTicker) then return end
  self.ticker = C_Timer.NewTicker(1.0, function() if ns.Graph then ns.Graph:OnMove() end end)
end

function G:OnEnteringWorld()
  self.lastMap, self.lastNode, self.lastAt, self.lastX, self.lastY = nil, nil, 0, nil, nil
end

function G:AddNode(mapID, x, y, kind)
  local m = ensure(mapID)
  local existing = nearest(m, x, y, SAMPLE_MIN)
  if existing then
    if kind == "road" and existing.kind == "path" then existing.kind = "road" end
    existing.lastAt = U.now()
    return existing
  end
  if #m.nodes >= MAX_NODES then return nil end
  local n = { id = m.nextID, x = U.round(x, 2), y = U.round(y, 2), kind = kind or "path", at = U.now() }
  m.nextID = m.nextID + 1
  m.nodes[#m.nodes + 1] = n
  return n
end

function G:AddEdge(mapID, a, b, kind)
  if a == b then return end
  local m = ensure(mapID)
  local key = edgeKey(a, b)
  local e = m.edges[key]
  if e then
    e.trips = (e.trips or 0) + 1
    if kind == "road" and e.trips >= 2 then e.kind = "road" end
    e.lastAt = U.now()
    return e
  end
  if U.count(m.edges) >= MAX_EDGES then return end
  e = { a = a, b = b, kind = kind or "path", trips = 1, at = U.now() }
  m.edges[key] = e
  return e
end

function G:Sample(mapID, x, y)
  if not (mapID and x and y) then return end
  if ns.db.settings.useRoadGraph == false then return end
  local m = ensure(mapID)
  local now = C.GetTime()
  local node = self:AddNode(mapID, x, y, "path")
  if not node then return end
  if self.lastNode and self.lastMap == mapID then
    local d = M:DistanceYards(mapID, self.lastNode.x, self.lastNode.y, node.x, node.y)
    if d and d >= SAMPLE_MIN and d <= EDGE_MAX then
      local dt = math.max(0.2, now - (self.lastAt or now))
      local speed = d / dt
      local kind = speed >= ROAD_SPEED and "road" or "path"
      self:AddEdge(mapID, self.lastNode.id, node.id, kind)
    end
  end
  if self.lastNode and self.lastMap == mapID then
    local near = nearest(m, node.x, node.y, NEAR_EDGE, node.id)
    if near and near.id ~= self.lastNode.id then
      local d = M:DistanceYards(mapID, near.x, near.y, node.x, node.y)
      if d and d > 2 then self:AddEdge(mapID, node.id, near.id, "path") end
    end
  end
  self.lastMap, self.lastNode, self.lastAt = mapID, node, now
  self.lastX, self.lastY = x, y
end

function G:OnMove()
  local map = C.GetMapID()
  local px, py = C.GetPlayerMapPosition(map)
  if not (map and px and py) then return end
  local moving
  if type(IsPlayerMoving) == "function" then
    local ok, v = pcall(IsPlayerMoving)
    moving = ok and v == true
  else
    local d = self.lastMap == map and self.lastX and M:DistanceYards(map, self.lastX, self.lastY, px, py)
    moving = (not d) or d >= SAMPLE_MIN
  end
  if moving then self:Sample(map, px, py) end
end

function G:GetMap(mapID)
  return ensure(mapID)
end

function G:GetNodes(mapID) return ensure(mapID).nodes end
function G:GetEdges(mapID) return ensure(mapID).edges end

function G:NodeByID(mapID, id)
  for _, n in ipairs(ensure(mapID).nodes) do if n.id == id then return n end end
end

function G:EdgesFor(mapID, id)
  local out = {}
  for _, e in pairs(ensure(mapID).edges) do
    if e.a == id then out[#out + 1] = { id = e.b, edge = e }
    elseif e.b == id then out[#out + 1] = { id = e.a, edge = e } end
  end
  return out
end

function G:NearestNode(mapID, x, y, maxYards)
  local n, d = nearest(ensure(mapID), x, y, maxYards)
  return n, d
end

function G:Stats()
  local maps, nodes, edges = 0, 0, 0
  for _, m in pairs(ns.db.graph or {}) do
    maps = maps + 1
    nodes = nodes + #(m.nodes or {})
    edges = edges + U.count(m.edges or {})
  end
  return { maps = maps, nodes = nodes, edges = edges }
end

function G:Prune()
  for _, m in pairs(ns.db.graph or {}) do
    if type(m) == "table" and #(m.nodes or {}) > MAX_NODES then
      local drop = {}
      local cut = #m.nodes - MAX_NODES
      for i = 1, cut do drop[m.nodes[i].id] = true end
      local keep = {}
      for i = cut + 1, #m.nodes do keep[#keep + 1] = m.nodes[i] end
      m.nodes = keep
      for k, e in pairs(m.edges or {}) do
        if drop[e.a] or drop[e.b] then m.edges[k] = nil end
      end
    end
    if type(m) == "table" and U.count(m.edges or {}) > MAX_EDGES then
      local list = {}
      for k, e in pairs(m.edges) do list[#list + 1] = { k = k, e = e } end
      table.sort(list, function(a, b) return (a.e.trips or 0) > (b.e.trips or 0) end)
      for i = MAX_EDGES + 1, #list do m.edges[list[i].k] = nil end
    end
  end
end
