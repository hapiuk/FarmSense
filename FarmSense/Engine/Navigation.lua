-- FarmSense: follows a farm loop while you farm it.
-- The next waypoint advances when you get within `arrivalYards`, or jumps
-- ahead when you are already nearer a later point (you cut a corner).
-- Passing the end of a loop counts a completed loop on the session.
local ADDON, ns = ...
local C, U, M = ns.Compat, ns.Util, ns.Mapping
local N = ns:Module("Navigation")

function N:Init()
  ns.Events:Listen("SESSION_STARTED", function(seg) if seg.farm then N:Start(seg.farm) end end)
  ns.Events:Listen("SESSION_STOPPED", function() N:Stop() end)
  ns.Events:Listen("CHAR_SWITCH", function() N:Stop() end)
end

function N:OnLogin()
  local seg = ns.Tracker:Seg()
  if seg and seg.farm and seg.kind == "farm" then self:Start(seg.farm, seg.navIndex) end
end

function N:Active() return self.farm ~= nil end
function N:FarmID() return self.farm and self.farm.id end
function N:Farm() return self.farm end

function N:Start(farmID, index)
  local f = ns.Routes:Get(farmID)
  if not f or #(f.points or {}) < 2 then self:Stop(); return end
  self.farm = f
  self.points = ns.Routes:Points(f)
  self.index = index or self:Nearest()
  if not self.ticker then self.ticker = C.Ticker(0.5, function() N:Update() end) end
  self:Update()
  ns.Events:Emit("NAV")
end

function N:Stop()
  if self.ticker then self.ticker:Cancel(); self.ticker = nil end
  self.farm, self.points, self.index, self.dist, self.bearing = nil, nil, nil, nil, nil
  ns.Events:Emit("NAV")
end

function N:Nearest()
  local p = M:Player()
  if not p then return 1 end
  local best, bi = nil, 1
  for i, q in ipairs(self.points) do
    local d = M:Yards(p, q)
    if d and (not best or d < best) then best, bi = d, i end
  end
  return bi
end

function N:Update()
  if not self.farm then return end
  local p = M:Player()
  if not p then return end
  local pts, n = self.points, #self.points
  local arrive = tonumber(ns.db.settings.arrivalYards) or 45
  local loop = self.farm.loop ~= false
  -- Look a few points ahead for a corner cut.
  local cur = M:Yards(p, pts[self.index]) or 1e9
  for step = 1, 4 do
    local j = self.index + step
    if j > n then if loop then j = j - n else break end end
    local d = M:Yards(p, pts[j])
    if d and d < arrive and d < cur then self:Advance(step); cur = d; break end
  end
  if cur < arrive then self:Advance(1) end
  local target = pts[self.index]
  self.dist = M:Yards(p, target)
  self.bearing = M:Bearing(p, target)
  local seg = ns.Tracker:Seg()
  if seg then seg.navIndex = self.index end
  ns.Events:EmitSoon("NAV")
end

function N:Advance(steps)
  local n = #self.points
  local nxt = self.index + steps
  if nxt > n then
    if self.farm.loop ~= false then
      nxt = nxt - n
      ns.Tracker:AddLoop()
    else
      nxt = n
    end
  end
  self.index = nxt
end

-- Status for the HUD.
function N:Status()
  if not self.farm then return nil end
  return {
    name = self.farm.name, index = self.index, total = #self.points, dist = self.dist,
    bearing = self.bearing, loops = ns.Tracker:Seg() and ns.Tracker:Seg().loops or 0,
  }
end

function N:Points() return self.points end
function N:Index() return self.index end
