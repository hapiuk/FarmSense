-- FarmSense: native navigation state machine.
--
--   STOPPED  no route
--   TRAVEL   approach to the farm/route start (recorded graph where possible)
--   LOOP     cycle the farm's local route until stopped or the player leaves
--   PAUSED   player left the farm area; arrow points back to the farm hub
--
-- The addon only changes the target and the guidance it draws. It never moves
-- the character, casts, interacts, or calls a protected/secure API.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat
local M = ns.Mapping

local R = {
  active = false, state = "STOPPED", points = {}, index = 1,
  loopPoints = {}, displayPoints = {}, label = "", farm = nil,
  ticker = nil, status = nil, arrivedAt = nil, lastAdvanceAt = 0,
  crossMap = false, recording = nil, pausedPoint = nil, resumeIndex = 1,
  completedLoops = 0,
}
ns.Navigation = R

local TICK = 0.5
local REGION_YARDS = 180

local function copyPoints(points)
  local out = {}
  for _, p in ipairs(points or {}) do out[#out + 1] = U.copy(p) end
  return out
end

local function pointKey(p)
  if not p then return "" end
  return ("%s:%d:%d"):format(tostring(p.map), math.floor((p.x or 0) * 10 + 0.5), math.floor((p.y or 0) * 10 + 0.5))
end

function R:Init()
  ns:On("OBSERVED_UPDATED", function() R:OnDataChanged() end)
  ns:On("GATHERING_UPDATED", function() R:OnDataChanged() end)
end

function R:StartTicker()
  self:StopTicker()
  if C_Timer and C_Timer.NewTicker then
    self.ticker = C_Timer.NewTicker(TICK, function() ns.Navigation:Tick() end)
  end
end

function R:StopTicker()
  if self.ticker then
    pcall(function() self.ticker:Cancel() end)
    self.ticker = nil
  end
end

function R:PrepareLoop(points)
  local out = copyPoints(points)
  -- Drop a duplicated final hub so the loop does not sit on the same target.
  local firstMap = out[1] and out[1].map
  for _, p in ipairs(out) do p.map = p.map or firstMap end
  if #out > 2 then
    local a, b = out[1], out[#out]
    if a.map == b.map and U.distance(a.x, a.y, b.x, b.y) < 0.5 then table.remove(out) end
  end
  return out
end

function R:SetDisplayPoints(approach, loop)
  self.displayPoints = {}
  for _, p in ipairs(approach or {}) do self.displayPoints[#self.displayPoints + 1] = U.copy(p) end
  for _, p in ipairs(loop or {}) do self.displayPoints[#self.displayPoints + 1] = U.copy(p) end
  -- PrepareLoop removes the duplicated final hub so navigation does not dwell
  -- on it, but the map/minimap line still needs the return leg. Close the
  -- displayed loop explicitly.
  if loop and #loop > 1 then
    local first, last = loop[1], loop[#loop]
    if first and last and (first.map ~= last.map or U.distance(first.x, first.y, last.x, last.y) > 0.05) then
      self.displayPoints[#self.displayPoints + 1] = U.copy(first)
    end
  end
end

function R:BeginApproach()
  local farm = self.farm
  if not farm or not farm.hub then return false, "farm has no hub" end
  local player = ns:GetPlayer()
  if player.mapID ~= farm.map then
    self.crossMap = true
    self.points = { { map = farm.map, x = farm.hub.x, y = farm.hub.y, title = farm.name, kind = "cross" } }
    self.index = 1
    self.state = "TRAVEL"
    self:SetDisplayPoints(self.points, self.loopPoints)
    return true
  end
  self.crossMap = false
  local px, py = C.GetPlayerMapPosition(farm.map)
  local approach = {}
  if px and py then
    local plan = ns.Path:Plan(farm.map, px, py, farm.hub.x, farm.hub.y)
    if plan then
      for i = 2, #plan.points do
        local p = plan.points[i]
        approach[#approach + 1] = {
          map = farm.map, x = p.x, y = p.y, title = farm.name,
          kind = p.explore and "explore" or "path",
        }
      end
    end
  end
  if #approach == 0 then
    -- Unknown position or already at the hub: go straight to the loop.
    self.points = {}
    self.state = #self.loopPoints > 0 and "LOOP" or "TRAVEL"
    self.points = self.state == "LOOP" and copyPoints(self.loopPoints) or { { map = farm.map, x = farm.hub.x, y = farm.hub.y, title = farm.name, kind = "direct" } }
    self.index = 1
  else
    self.points = approach
    self.state = "TRAVEL"
    self.index = 1
  end
  self:SetDisplayPoints(self.points, self.loopPoints)
  return true
end

function R:StartFarm(farm)
  if type(farm) ~= "table" then return false, "no farm selected" end
  if not (farm.map and farm.hub and farm.hub.x and farm.hub.y) then return false, "this farm has no usable location" end
  local loop = ns.Farms:BuildFarmRoute(farm)
  if not loop or #loop.points == 0 then return false, "this farm has no route or known points; record a route first" end
  self.farm = farm
  self.completedLoops = 0
  self.routeActive = false
  self.loopPoints = self:PrepareLoop(loop.points)
  self.regionRadius = farm.generated and math.max(600, self:GetRegionRadius()) or nil
  self.label = loop.name or farm.name or "Farm"
  self.resumeIndex = 1
  self.arrivedAt, self.lastAdvanceAt = nil, 0
  local ok, err = self:BeginApproach()
  if not ok then return false, err end
  if ns.CurrentRates then ns.CurrentRates:Stop() end
  self.active = true
  if ns.Session and ns.Session:GetActive() and ns.Session.data then
    ns.Session.data.routeID = "generated:" .. tostring(farm.id)
    ns.Session.data.routeName = (farm.name or "Farm") .. " loop"
  end
  self:StartTicker()
  self:Tick()
  ns:Emit("NAV_STARTED", self.label)
  return true
end

function R:StartRoute(route)
  if type(route) ~= "table" or type(route.points) ~= "table" or #route.points == 0 then
    return false, "route has no points"
  end
  if not route.map then return false, "route has no map" end
  self.farm = route.farmID and ns.Farms:Get(route.farmID) or nil
  self.completedLoops = 0
  self.routeActive = true
  local pts = copyPoints(route.points)
  for _, p in ipairs(pts) do p.map = p.map or route.map end
  self.loop = route.loop == true
  self.loopPoints = self.loop and pts or {}
  self.label = route.name or "Route"
  self.resumeIndex = 1
  self.arrivedAt, self.lastAdvanceAt = nil, 0
  local player = ns:GetPlayer()
  self.points = pts
  self.state = "TRAVEL"
  self.index = 1
  self.crossMap = (pts[1].map ~= player.mapID)
  self:SetDisplayPoints(self.points, self.loopPoints)
  if ns.CurrentRates then ns.CurrentRates:Stop() end
  self.active = true
  if ns.Session and ns.Session:GetActive() and ns.Session.data then
    ns.Session.data.routeID = route.id
    ns.Session.data.routeName = route.name
  end
  self:StartTicker()
  self:Tick()
  ns:Emit("NAV_STARTED", self.label)
  return true
end

function R:StartNodes(nodes, label)
  local ordered = ns.Path:NearestNeighbour(nodes or {})
  if #ordered == 0 then return false, "no nodes to route" end
  local pts = {}
  for _, n in ipairs(ordered) do
    pts[#pts + 1] = { map = n.map, x = n.x, y = n.y, title = n.name or "Node", kind = n.kind or "node" }
  end
  return self:StartRoute({ name = label or "Gathering route", map = pts[1].map, points = pts, loop = false })
end

function R:Stop(silent)
  self:StopTicker()
  self.active, self.state = false, "STOPPED"
  self.points, self.loopPoints, self.displayPoints = {}, {}, {}
  self.index, self.farm, self.status, self.pausedPoint = 1, nil, nil, nil
  self.routeActive = false
  self.crossMap, self.arrivedAt, self.lastAdvanceAt = false, nil, 0
  self.resumeIndex = 1
  if ns.NavDisplay then ns.NavDisplay:Hide() end
  if ns.MapOverlay then ns.MapOverlay:ClearRoute() end
  if ns.CurrentRates and not (ns.Session and ns.Session:GetActive()) and not self.recording then ns.CurrentRates:Start() end
  ns:Emit("NAV_STOPPED")
  ns:Emit("NAV_UPDATED")
  if not silent then ns:Print("Navigation stopped.") end
end

function R:Pause(reason)
  if not self.active or self.state == "PAUSED" then return false end
  self.prevState = self.state
  self.resumeIndex = self.index
  self.state = "PAUSED"
  self.pausedPoint = self.farm and {
    map = self.farm.map, x = self.farm.hub.x, y = self.farm.hub.y,
    title = "Return to " .. tostring(self.farm.name), kind = "return",
  } or nil
  self.arrivedAt = nil
  if reason then self.pauseReason = reason end
  ns:Emit("NAV_PAUSED", reason)
  self:Tick()
  return true
end

function R:Resume()
  if not self.active or self.state ~= "PAUSED" then return false end
  self.state = (self.prevState == "LOOP" and "LOOP") or "TRAVEL"
  if self.state == "LOOP" then
    self.points = copyPoints(self.loopPoints)
    self.index = math.max(1, math.min(self.resumeIndex or 1, #self.points))
  end
  self.pausedPoint = nil
  self.arrivedAt = nil
  ns:Emit("NAV_RESUMED")
  return true
end

function R:CurrentPoint()
  if self.state == "PAUSED" and self.pausedPoint then return self.pausedPoint end
  if self.state == "LOOP" then return self.loopPoints[self.index] end
  return self.points[self.index]
end

function R:TransitionToLoop()
  if #self.loopPoints == 0 then
    self:Stop(false)
    return false
  end
  self.state = "LOOP"
  self.points = copyPoints(self.loopPoints)
  -- The first loop point is usually the hub the player just reached; skip it
  -- so the first automatic advance moves to a real farm target.
  self.index = #self.points > 1 and 2 or 1
  self.arrivedAt = nil
  self.lastAdvanceAt = C.GetTime()
  return true
end

function R:Advance(force)
  local now = C.GetTime()
  local antiThrash = math.max(0, tonumber(ns.db.settings.antiThrashSeconds) or 3)
  if not force and now - (self.lastAdvanceAt or 0) < antiThrash then return false end
  if self.state == "TRAVEL" then
    if self.index < #self.points then
      self.index = self.index + 1
    elseif self.loopPoints and #self.loopPoints > 0 then
      self:TransitionToLoop()
    else
      self:Stop(false)
      return false
    end
  elseif self.state == "LOOP" then
    if #self.loopPoints == 0 then self:Stop(true); return false end
    local nextIndex = (self.index % #self.loopPoints) + 1
    if nextIndex == 1 then self.completedLoops = (self.completedLoops or 0) + 1 end
    self.index = nextIndex
  else
    return false
  end
  self.arrivedAt = nil
  self.lastAdvanceAt = now
  ns:Emit("NAV_ADVANCED", self.index)
  return true
end

function R:Next()
  if not self.active then return false end
  self.arrivedAt = nil
  return self:Advance(true)
end

function R:Skip()
  if not self.active then return false end
  self.arrivedAt = nil
  return self:Advance(true)
end

function R:OnDataChanged()
  if not self.active or not self.farm or self.routeActive then return end
  if self.state ~= "LOOP" and self.state ~= "TRAVEL" then return end
  local now = C.GetTime()
  if now - (self.lastLoopRebuild or 0) < 5 then return end
  self.lastLoopRebuild = now
  local loop = ns.Farms:BuildFarmRoute(self.farm)
  if loop and #loop.points > 0 then
    self.loopPoints = self:PrepareLoop(loop.points)
    if self.state == "LOOP" then
      self.points = copyPoints(self.loopPoints)
      self.index = math.max(1, math.min(self.index, #self.points))
    end
    self:SetDisplayPoints(self.state == "TRAVEL" and self.points or {}, self.loopPoints)
    ns:Emit("NAV_UPDATED")
  end
end

function R:Tick()
  if self.recording then self:TickRecording() end
  if not self.active then return end
  local point = self:CurrentPoint()
  if not point then self:Stop(true); return end
  local player = ns:GetPlayer()
  local status = {
    active = true, state = self.state, point = point, label = self.label, farm = self.farm,
    index = self.index, count = (self.state == "LOOP" and #self.loopPoints) or #self.points,
    crossMap = false, sameMap = false, arrived = false,
  }

  if point.map ~= player.mapID then
    status.crossMap = true
    status.zone = C.GetMapName(point.map)
    status.text = ("Travel to %s"):format(status.zone or "the farm zone")
    if self.state == "LOOP" and self.farm and not self.routeActive then
      self:Pause("left the farm zone")
      return
    end
    self.status = status
    if ns.NavDisplay then ns.NavDisplay:Update(status) end
    ns:Emit("NAV_UPDATED", status)
    return
  end

  -- If we crossed into the farm map, rebuild the approach from the player's
  -- actual position instead of continuing a stale cross-map point.
  if self.crossMap and self.farm then
    self:BeginApproach()
    point = self:CurrentPoint()
    if not point then self:Stop(true); return end
    status.point, status.index = point, self.index
  end

  local info = M:PointInfo(point)
  if not info or not info.distance then
    status.positionUnavailable = true
    status.text = "Position unavailable"
    self.status = status
    if ns.NavDisplay then ns.NavDisplay:Update(status) end
    ns:Emit("NAV_UPDATED", status)
    return
  end
  status.sameMap = info.sameMap
  status.distance = info.distance
  status.bearing = info.bearing
  status.angle = info.angle
  status.unit = info.unit
  status.roadShare = point.roadShare

  local radius = math.max(3, tonumber(ns.db.settings.arrivalRadius) or 12)
  local dwell = math.max(0, tonumber(ns.db.settings.dwellSeconds) or 1.5)
  local antiThrash = math.max(0, tonumber(ns.db.settings.antiThrashSeconds) or 3)
  local now = C.GetTime()
  local close = info.distance <= radius

  if self.state == "PAUSED" then
    local farm = self.farm
    if farm then
      local hubInfo = M:PointInfo({ map = farm.map, x = farm.hub.x, y = farm.hub.y })
      status.point = self.pausedPoint or point
      status.distance = hubInfo and hubInfo.distance or info.distance
      status.bearing = hubInfo and hubInfo.bearing or info.bearing
      status.angle = hubInfo and hubInfo.angle or info.angle
      status.text = ("Return to %s"):format(farm.name or "the farm")
      if hubInfo and hubInfo.distance and hubInfo.distance <= radius then
        self:Resume()
        status.state = self.state
      end
    else
      status.text = "Paused"
    end
  elseif self.state == "LOOP" then
    if self.farm and not self.routeActive then
      local hub = M:PointInfo({ map = self.farm.map, x = self.farm.hub.x, y = self.farm.hub.y })
      local radiusLimit = self.regionRadius or self:GetRegionRadius()
      if hub and hub.distance and hub.distance > radiusLimit then
        self:Pause("left the farm area")
        return
      end
    end
    status.text = ("Looping %s (%d/%d)"):format(self.label or "farm", self.index, #self.loopPoints)
    if close then
      status.arrived = true
      self.arrivedAt = self.arrivedAt or now
      if now - self.arrivedAt >= dwell and now - (self.lastAdvanceAt or 0) >= antiThrash then
        self:Advance()
        if not self.active then return end
        point = self:CurrentPoint()
        if point then
          status.point, status.index, status.arrived = point, self.index, false
          status.count = #self.loopPoints
          local ni = M:PointInfo(point)
          if ni then
            status.distance, status.bearing, status.angle, status.unit = ni.distance, ni.bearing, ni.angle, ni.unit
          end
          status.text = ("Looping %s (%d/%d)"):format(self.label or "farm", self.index, #self.loopPoints)
        end
      end
    elseif info.distance > radius * 1.8 then
      self.arrivedAt = nil
    end
  else -- TRAVEL
    status.text = ("Approach: %s (%s)"):format(self.label or "farm",
      info.unit == "percent" and ("%.1f%% of map"):format(info.distance) or ("%d yd"):format(math.floor(info.distance + 0.5)))
    if point.kind == "explore" then status.text = status.text .. " · explore segment" end
    if close then
      status.arrived = true
      self.arrivedAt = self.arrivedAt or now
      local canAdvance = ns.db.settings.autoAdvance ~= false
      if canAdvance and now - self.arrivedAt >= dwell and now - (self.lastAdvanceAt or 0) >= antiThrash then
        if self.index >= #self.points and #self.loopPoints > 0 then
          self:TransitionToLoop()
        else
          self:Advance()
        end
        if not self.active then return end
        point = self:CurrentPoint()
        if point then
          status.point, status.index, status.arrived, status.state = point, self.index, false, self.state
          status.count = (self.state == "LOOP" and #self.loopPoints) or #self.points
          local ni = M:PointInfo(point)
          if ni then
            status.distance, status.bearing, status.angle, status.unit = ni.distance, ni.bearing, ni.angle, ni.unit
          end
          if self.state == "LOOP" then
            status.text = ("Looping %s (%d/%d)"):format(self.label or "farm", self.index, #self.loopPoints)
          else
            status.text = ("Approach: %s (%s)"):format(self.label or "farm",
            (ni and ni.unit == "percent") and ("%.1f%% of map"):format(ni.distance or 0) or ("%d yd"):format(math.floor((ni and ni.distance or 0) + 0.5)))
          end
        end
      end
    elseif info.distance > radius * 1.8 then
      self.arrivedAt = nil
    end
  end

  if close and self.arrivedAt and (ns.db.settings.announceArrival ~= false) then
    local key = pointKey(point)
    if self.lastAnnounced ~= key then
      self.lastAnnounced = key
      if self.state == "LOOP" then ns:Print(("Reached %s."):format(point.title or "farm point")) end
    end
  end

  self.status = status
  if ns.NavDisplay then ns.NavDisplay:Update(status) end
  ns:Emit("NAV_UPDATED", status)
end

function R:OnEnteringWorld()
  if self.active then self.crossMap = true; self:Tick() end
end

function R:OnZoneChanged()
  if self.active then self:Tick() end
end

function R:OnPlayerDead()
  -- Never automate recovery; just stop the ticker and keep the target shown.
  if self.active then
    self.status = self.status or { active = true, state = self.state }
    self.status.dead = true
    if ns.NavDisplay then ns.NavDisplay:Update(self.status) end
  end
end

-- --- Recording and route helpers ------------------------------------------

function R:StartRecording(label, farmID)
  local player = ns:GetPlayer()
  self.recording = {
    label = label or "Recorded route", farmID = farmID,
    map = player.mapID, startedAt = U.now(), points = {}, lastAt = 0,
    kills = {}, loot = {}, nodes = {}, fish = 0, skins = 0,
    killCount = 0, lootCount = 0, itemCount = 0, nodeCount = 0,
    cashStart = C.GetMoney(), cashLast = C.GetMoney(),
    xpStart = C.GetXP(), xpLast = C.GetXP(), xpMaxLast = C.GetXPMax(),
    xpLevelLast = C.GetLevel(), xpGained = 0,
  }
  if ns.CurrentRates then ns.CurrentRates:Stop() end
  self:AddRecordedPoint()
  self:StartTicker()
  ns:Print("Recording route. Walk the loop; points are captured every " .. tostring(ns.db.settings.recordIntervalSeconds or 60) .. "s. Press Record again to review.")
  ns:Emit("RECORDING_STARTED")
  return true
end

function R:AddRecordedPoint()
  local rec = self.recording
  if not rec then return false end
  local map = C.GetMapID()
  local px, py = C.GetPlayerMapPosition(map)
  if not (map and px and py) then return false end
  rec.map = map
  local last = rec.points[#rec.points]
  if last and last.map == map and U.distance(last.x, last.y, px, py) < 2 then return false end
  rec.points[#rec.points + 1] = {
    map = map, x = U.round(px, 2), y = U.round(py, 2),
    title = ("Point %d"):format(#rec.points + 1), kind = "waypoint",
  }
  rec.lastAt = U.now()
  ns:Emit("RECORDING_UPDATED", #rec.points)
  return true
end

function R:TickRecording()
  local rec = self.recording
  if not rec then return end
  local now = U.now()
  local interval = math.max(5, tonumber(ns.db.settings.recordIntervalSeconds) or 60)
  if now - (rec.lastAt or 0) < interval then return end
  self:AddRecordedPoint()
end

function R:OnXPChanged()
  local rec = self.recording
  if not rec then return end
  local xp, maxXP, level = C.GetXP(), C.GetXPMax(), C.GetLevel()
  local delta = 0
  if level > (rec.xpLevelLast or level) then
    delta = math.max(0, (rec.xpMaxLast or 0) - (rec.xpLast or 0)) + xp
  elseif xp >= (rec.xpLast or 0) then
    delta = xp - (rec.xpLast or 0)
  end
  if delta > 0 then rec.xpGained = (rec.xpGained or 0) + delta end
  rec.xpLast, rec.xpMaxLast, rec.xpLevelLast = xp, maxXP, level
end

-- Live rates while recording: recorded loot value + positive cash change over
-- the recording time, and XP accumulated from PLAYER_XP_UPDATE. This is what
-- the HUD shows while the red record indicator is active.
function R:GetRecordingRates()
  local rec = self.recording
  if not rec then return nil end
  local seconds = math.max(0, U.now() - (rec.startedAt or U.now()))
  local value = ns.Valuation:ValueItems(rec.loot or {})
  local lootValue = value.best or value.vendor or 0
  local cashDelta = math.max(0, (C.GetMoney() or 0) - (rec.cashStart or 0))
  local earned = cashDelta + lootValue
  local hours = seconds / 3600
  return {
    seconds = seconds, kills = rec.killCount or 0, xp = rec.xpGained or 0,
    goldPerHour = hours > 0 and earned / hours or 0,
    xpPerHour = hours > 0 and (rec.xpGained or 0) / hours or 0,
    source = "recording",
  }
end

function R:RecordObservation(kind, data)
  local rec = self.recording
  if not rec then return false end
  data = data or {}
  if kind == "kill" then
    rec.killCount = (rec.killCount or 0) + 1
    local key = tostring(data.npcID or data.name or "mob")
    local row = rec.kills[key]
    if not row then row = { name = data.name or key, npcID = data.npcID, count = 0 }; rec.kills[key] = row end
    row.count = row.count + 1
  elseif kind == "loot" then
    if data.itemID then
      rec.lootCount = (rec.lootCount or 0) + 1
      rec.itemCount = (rec.itemCount or 0) + (data.count or 1)
      local key = tostring(data.itemID)
      local row = rec.loot[key]
      if not row then row = { id = data.itemID, name = data.name or tostring(data.itemID), count = 0 }; rec.loot[key] = row end
      row.count = row.count + (data.count or 1)
    end
  elseif kind == "node" then
    rec.nodeCount = (rec.nodeCount or 0) + 1
    local key = tostring(data.name or data.itemID or "node")
    local row = rec.nodes[key]
    if not row then row = { name = data.name or key, kind = data.kind, count = 0 }; rec.nodes[key] = row end
    row.count = row.count + (data.count or 1)
  elseif kind == "fish" then rec.fish = (rec.fish or 0) + 1
  elseif kind == "skin" then rec.skins = (rec.skins or 0) + 1 end
  return true
end

function R:RecordingOverview(rec)
  local points = rec and rec.points or {}
  local items = 0
  for _, row in pairs(rec and rec.loot or {}) do items = items + (row.count or 0) end
  local kills = 0
  for _, row in pairs(rec and rec.kills or {}) do kills = kills + (row.count or 0) end
  local nodes = 0
  for _, row in pairs(rec and rec.nodes or {}) do nodes = nodes + (row.count or 0) end
  local itemMap = {}
  for _, row in pairs(rec and rec.loot or {}) do if row.id then itemMap[row.id] = row.count or 0 end end
  local value = ns.Valuation:ValueItems(itemMap)
  local seconds = rec and math.max(0, U.now() - (rec.startedAt or U.now())) or 0
  local gold = (value.best or value.vendor or 0) * 3600 / math.max(1, seconds)
  -- Capture level evidence with the kills, not just their names. This lets a
  -- recorded farm be rated against the mobs actually killed, instead of the
  -- whole zone's level span.
  local killRows = {}
  for key, row in pairs(rec and rec.kills or {}) do
    if type(row) == "table" then
      local lo, hi, rank = ns:GetMobLevels(row.npcID)
      killRows[key] = {
        npcID = row.npcID, name = row.name, count = row.count,
        levelMin = tonumber(row.levelMin) or lo, levelMax = tonumber(row.levelMax) or hi,
        rank = row.rank or rank,
      }
    end
  end
  return {
    label = rec and rec.label or "Recorded route",
    map = points[1] and points[1].map or (rec and rec.map),
    points = #points, seconds = seconds,
    kills = kills, lootWindows = rec and rec.lootCount or 0, items = items,
    nodes = nodes, fish = rec and rec.fish or 0, skins = rec and rec.skins or 0,
    vendor = value.vendor or 0, market = value.market or 0, best = value.best or 0, goldPerHour = gold,
    xp = rec and rec.xpGained or 0,
    killRows = killRows, lootRows = rec and rec.loot or {}, nodeRows = rec and rec.nodes or {},
  }
end

function R:StopRecording(name, opts)
  local rec = self.recording
  if not rec then return false, "not recording" end
  self:AddRecordedPoint()
  self.recording = nil
  if not self.active then self:StopTicker() end
  if ns.CurrentRates and not (ns.Session and ns.Session:GetActive()) then ns.CurrentRates:Start() end
  if #rec.points == 0 then
    ns:Emit("RECORDING_STOPPED")
    return false, "no points were recorded"
  end
  opts = opts or {}
  local overview = self:RecordingOverview(rec)
  local draft = {
    id = "recordedroute:" .. tostring(U.hash((name or rec.label) .. ":" .. tostring(U.now()))),
    name = name or rec.label, farmID = opts.farmID or rec.farmID,
    map = (rec.points[1] and rec.points[1].map) or rec.map,
    points = U.copy(rec.points), loop = opts.loop == true, recorded = true, overview = overview,
  }
  if opts.defer then
    ns:Emit("RECORDING_STOPPED", draft)
    return draft
  end
  local route = ns.Farms:SaveRoute(draft)
  ns:Emit("RECORDING_STOPPED", route)
  if route then ns:Print(("Saved route '%s' with %d point(s)."):format(route.name, #route.points)) end
  return route
end

function R:GetCompletedLoops() return self.completedLoops or 0 end

function R:IsRecording() return self.recording ~= nil end
function R:GetRecordingCount() return self.recording and #self.recording.points or 0 end

function R:AddCurrentPoint(routeID)
  local map = C.GetMapID()
  local px, py = C.GetPlayerMapPosition(map)
  if not (map and px and py) then return false, "player position unavailable" end
  return ns.Farms:AddRoutePoint(routeID, px, py, "Added waypoint", "waypoint")
end

function R:GetRegionRadius()
  local farm = self.farm
  if not farm or not farm.hub then return REGION_YARDS end
  local maxD = 0
  for _, p in ipairs(self.loopPoints or {}) do
    local d = M:DistanceYards(farm.map, farm.hub.x, farm.hub.y, p.x, p.y)
    if d and d > maxD then maxD = d end
  end
  return math.max(REGION_YARDS, maxD * 1.6)
end

function R:GetRoutePoints()
  local out = {}
  local points = self.state == "LOOP" and self.loopPoints or self.points
  for i = self.index, #(points or {}) do out[#out + 1] = points[i] end
  if self.state == "LOOP" and #out > 1 and self.loopPoints and #self.loopPoints > 1 then
    local hub = self.loopPoints[1]
    local last = out[#out]
    if hub and last and (hub.x ~= last.x or hub.y ~= last.y) then out[#out + 1] = hub end
  end
  return out
end

function R:GetDisplayPoints()
  return self.displayPoints or {}
end

function R:GetStatus() return self.status or { active = false, state = self.state } end
function R:IsActive() return self.active end
function R:GetState() return self.state end

function R:GetStatusText()
  local s = self.status
  if not self.active or not s then return "No active route" end
  if s.text then return s.text end
  if s.state == "PAUSED" then return "Paused outside the farm area" end
  return "Navigating"
end

function R:GetTravelETA(farm)
  if not (farm and farm.hub) then return nil end
  local info = M:PointInfo({ map = farm.map, x = farm.hub.x, y = farm.hub.y })
  if not info or not info.distance then return nil end
  return info.distance / 7, "walking estimate"
end
