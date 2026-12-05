-- FarmSense: records the path you walk while a "record" session runs.
-- A breadcrumb is dropped every `recordSpacing` yards (not on a timer), kills
-- and gathers are marked, and on stop the path is simplified into a farm loop
-- whose performance is the session you just ran.
local ADDON, ns = ...
local C, U, M = ns.Compat, ns.Util, ns.Mapping
local Rec = ns:Module("Recorder")

Rec.points, Rec.marks = {}, {}

function Rec:Init()
  local E = ns.Events
  E:Listen("SESSION_STARTED", function(seg) if seg.kind == "record" then Rec:Begin() end end)
  E:Listen("SESSION_STOPPED", function(rec, seg) if seg.kind == "record" then Rec:Finish(rec, seg) end end)
  E:Listen("KILL", function() Rec:Mark("kill") end)
  E:Listen("NODE", function() Rec:Mark("node") end)
end

function Rec:OnLogin()
  -- Resume a recording after /reload.
  local seg = ns.Tracker:Seg()
  if seg and seg.kind == "record" then
    self.points = ns.char.recPoints or {}
    self.marks = ns.char.recMarks or {}
    self:StartTicker()
  end
end

function Rec:Active() return ns.Tracker:IsRecording() end

function Rec:Begin()
  self.points, self.marks = {}, {}
  ns.char.recPoints, ns.char.recMarks = self.points, self.marks
  self:Sample(true)
  self:StartTicker()
  ns:Print("Recording started. Walk your loop; press Stop when you are back at the start.")
end

function Rec:StartTicker()
  if self.ticker then return end
  self.ticker = C.Ticker(1, function() if Rec:Active() then Rec:Sample() end end)
end

function Rec:Sample(force)
  local p = M:Player()
  if not p then return end
  local last = self.points[#self.points]
  local spacing = tonumber(ns.db.settings.recordSpacing) or 25
  if force or not last or last.map ~= p.map or (M:Yards(last, p) or 0) >= spacing then
    self.points[#self.points + 1] = { map = p.map, x = U.round(p.x, 4), y = U.round(p.y, 4) }
    if #self.points > 2000 then table.remove(self.points, 1) end
    ns.Events:EmitSoon("RECORD_POINT")
  end
end

function Rec:Mark(kind)
  if not self:Active() then return end
  local p = M:Player()
  if p then self.marks[#self.marks + 1] = { map = p.map, x = U.round(p.x, 4), y = U.round(p.y, 4), k = kind } end
end

function Rec:Finish(rec, seg)
  local pts = self.points
  self.points, self.marks = {}, {}
  ns.char.recPoints, ns.char.recMarks = nil, nil
  if self.ticker then self.ticker:Cancel(); self.ticker = nil end
  -- Keep the map most of the walk was on.
  local counts = {}
  for _, p in ipairs(pts) do counts[p.map] = (counts[p.map] or 0) + 1 end
  local map, best = nil, 0
  for m, n in pairs(counts) do if n > best then map, best = m, n end end
  local same = {}
  for _, p in ipairs(pts) do if p.map == map then same[#same + 1] = p end end
  if #same < 3 then
    ns:Print("Recording too short to make a route (walk at least ~75 yards). The session was still saved.")
    return
  end
  local simple = M:Simplify(same, 8)
  local loop = (M:Yards(same[1], same[#same]) or 1e9) < 120
  local points = {}
  for i, p in ipairs(simple) do points[i] = { x = p.x, y = p.y } end
  local farm = ns.Routes:Create({
    name = (C.MapName(map) or "Farm") .. " " .. date("%d %b %H:%M"), kind = "recorded",
    map = map, zone = C.MapName(map), points = points, loop = loop,
    levelMin = seg.level, levelMax = seg.level,
  })
  if rec then rec.farm = farm.id end
  ns:Print("Route saved as \"%s\" (%d points). Rename it in FarmSense > Farms.", farm.name, #points)
  ns.Events:Emit("FARM_RECORDED", farm)
end

-- Points to draw live on the minimap while recording.
function Rec:LivePoints() return self.points end
