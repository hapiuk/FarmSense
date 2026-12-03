-- FarmSense: own arrow, minimap rim marker and projected minimap route.
-- No Blizzard waypoint tracking, no protected tracking calls, no protected map calls.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local D = { minidots = {}, minilines = {} }
ns.NavDisplay = D

function D:Init() end

function D:Create()
  if self.frame then return self.frame end
  local f = CreateFrame("Frame", "FarmSenseArrow", UIParent)
  self.frame = f
  f:SetSize(190, 150)
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetFrameLevel((f:GetFrameLevel() or 0) + 20)
  -- StartMoving is more reliable than relying solely on RegisterForDrag on
  -- older/forever clients, especially after the HUD frame gained a larger
  -- mouse area. Keep the drag state local so a locked arrow never moves.
  local function saveArrowPosition(frame)
    local point, _, _, x, y = frame:GetPoint()
    if point then ns.db.settings.arrowPos = { point = point, x = x, y = y } end
  end
  f:SetScript("OnMouseDown", function(self, button)
    if button == "LeftButton" and not ns.db.settings.lockArrow then
      self.fsDragging = true
      self:StartMoving()
    end
  end)
  f:SetScript("OnMouseUp", function(self, button)
    if button == "LeftButton" and self.fsDragging then
      self.fsDragging = nil
      self:StopMovingOrSizing()
      saveArrowPosition(self)
    end
  end)
  f:SetScript("OnDragStart", function(self)
    if ns.db.settings.lockArrow then return end
    self.fsDragging = true
    self:StartMoving()
  end)
  f:SetScript("OnDragStop", function(self)
    self.fsDragging = nil
    self:StopMovingOrSizing()
    saveArrowPosition(self)
  end)
  -- Rotation and distance are interpolated every frame. The navigation state
  -- machine only ticks twice a second; without this the arrow visibly jumps
  -- between headings (and a recycled row can look like a teleport).
  f:SetScript("OnUpdate", function(_, elapsed) D:Pulse(elapsed) end)
  local pos = ns.db.settings.arrowPos
  if pos and pos.point then f:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, -180) end

  self.title = W.CreateLabel(f, "", 11, W.COLORS.accent)
  self.title:SetPoint("TOP", f, "TOP", 0, 0)
  self.title:SetWidth(180)
  self.title:SetJustifyH("CENTER")

  self.tex = f:CreateTexture(nil, "ARTWORK")
  self.tex:SetTexture("Interface\\AddOns\\FarmSense\\Media\\arrow")
  self.tex:SetSize(54, 54)
  self.tex:SetPoint("CENTER", f, "CENTER", 0, 10)

  self.distance = W.CreateLabel(f, "", 12, W.COLORS.text)
  self.distance:SetPoint("TOP", self.tex, "BOTTOM", 0, -4)
  self.distance:SetWidth(180)
  self.distance:SetJustifyH("CENTER")

  self.plan = W.CreateLabel(f, "", 9, W.COLORS.dim)
  self.plan:SetPoint("TOP", self.distance, "BOTTOM", 0, -2)
  self.plan:SetWidth(180)
  self.plan:SetJustifyH("CENTER")
  self.plan:SetWordWrap(true)

  self.marker = Minimap and Minimap:CreateTexture(nil, "OVERLAY")
  if self.marker then
    self.marker:SetTexture("Interface\\AddOns\\FarmSense\\Media\\minimap-dot")
    self.marker:SetSize(10, 10)
    self.marker:SetDrawLayer("OVERLAY", 7)
    self.marker:Hide()
  end
  f:Hide()
  return f
end

function D:SetScale(scale)
  if self.frame then self.frame:SetScale(U.clamp(scale or 1, 0.7, 1.6)) end
end

function D:ClearMinimapRoute()
  for _, t in ipairs(self.minidots) do t:Hide() end
  for _, t in ipairs(self.minilines) do t:Hide() end
end

local function minidot(i)
  if not Minimap then return nil end
  local t = D.minidots[i]
  if not t then
    t = Minimap:CreateTexture(nil, "OVERLAY")
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetSize(3, 3)
    t:SetDrawLayer("OVERLAY", 6)
    D.minidots[i] = t
  end
  return t
end

local function miniline(i)
  if not Minimap then return nil end
  local t = D.minilines[i]
  if not t then
    t = Minimap:CreateTexture(nil, "OVERLAY")
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetDrawLayer("OVERLAY", 5)
    D.minilines[i] = t
  end
  return t
end

function D:DrawMinimapRoute(status, overridePoints)
  self:ClearMinimapRoute()
  if not Minimap or not Minimap:IsShown() then return end
  if ns.db.settings.drawMinimapRoute == false then return end
  local points = overridePoints or ns.Navigation:GetRoutePoints()
  if not points or #points == 0 then return end
  local projected, count = {}, 0
  for _, p in ipairs(points) do
    if count < 24 then
      local proj = ns.Mapping:ProjectToMinimap(p)
      if proj and not proj.onEdge then
        count = count + 1
        projected[count] = proj
        local t = minidot(count)
        t:ClearAllPoints()
        t:SetPoint("CENTER", Minimap, "CENTER", proj.x, proj.y)
        local c = W.COLORS.accent
        t:SetVertexColor(c[1], c[2], c[3], 1)
        t:Show()
      end
    end
  end
  local li = 0
  for i = 1, count - 1 do
    local a, b = projected[i], projected[i + 1]
    local dx, dy = b.x - a.x, b.y - a.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 2 then
      li = li + 1
      local t = miniline(li)
      t:ClearAllPoints()
      t:SetPoint("CENTER", Minimap, "CENTER", (a.x + b.x) / 2, (a.y + b.y) / 2)
      t:SetSize(math.max(1.2, len), 1.2)
      t:SetRotation(math.atan2(dy, dx))
      local c = W.COLORS.accent
      t:SetVertexColor(c[1], c[2], c[3], 0.65)
      t:Show()
    end
  end
  for i = li + 1, #self.minilines do self.minilines[i]:Hide() end
end

function D:ClearPreview()
  self.previewRoute = nil
  self:ClearMinimapRoute()
end

function D:PreviewRoute(route)
  self.previewRoute = route
  if route and route.points and #route.points > 0 then
    local points = route.points
    if route.loop and #points > 1 then
      local first, last = points[1], points[#points]
      if first and last and (first.map ~= last.map or U.distance(first.x, first.y, last.x, last.y) > 0.05) then
        local copy = {}
        for i = 1, #points do copy[i] = points[i] end
        copy[#copy + 1] = U.copy(first)
        points = copy
      end
    end
    self:DrawMinimapRoute(nil, points)
  else
    self:ClearMinimapRoute()
  end
end

function D:UpdateDistanceText()
  if not self.targetDistance then
    self.distance:SetText("")
    return
  end
  local d = self.displayDistance or self.targetDistance
  if self.distanceUnit == "percent" then
    self.distance:SetText(("%.1f%% of map"):format(d))
  else
    self.distance:SetText(("%d yd"):format(math.floor(d + 0.5)))
  end
end

-- Recompute the live bearing/distance from the current player position and
-- facing at ~10 Hz. The navigation state machine only ticks twice a second;
-- without this the arrow would point at a half-second-old bearing while the
-- player turns, which feels like lag even though the rotation is interpolated.
function D:RefreshTarget()
  local status = self.lastStatus
  if not status or status.crossMap or status.positionUnavailable or not status.point then return end
  local info = ns.Mapping:PointInfo(status.point)
  if not info or not info.distance then return end
  if self.distanceUnit ~= info.unit then self.displayDistance = info.distance end
  self.distanceUnit = info.unit
  self.targetAngle = info.angle or self.targetAngle
  self.targetDistance = info.distance
end

-- Smoothly approach the latest heading. The time constant is short enough
-- that a new waypoint is picked up in a few frames, while the angular-speed
-- cap prevents a long unwrap from spinning the arrow wildly.
function D:Pulse(elapsed)
  if not self.frame or not self.frame:IsShown() then return end
  if not self.targetAngle or not self.tex then return end
  local dt = math.max(0, math.min(0.1, elapsed or 0))
  if dt <= 0 then return end
  local current = self.displayAngle or self.targetAngle
  local diff = self.targetAngle - current
  diff = (diff + math.pi) % (math.pi * 2) - math.pi
  local step = diff * (1 - math.exp(-dt / 0.09))
  local maxStep = 18 * dt
  if step > maxStep then step = maxStep elseif step < -maxStep then step = -maxStep end
  if math.abs(diff) < 0.0015 then step = diff end
  self.displayAngle = current + step
  self.tex:SetRotation(self.displayAngle)

  if self.targetDistance then
    local dd = self.targetDistance - (self.displayDistance or self.targetDistance)
    if math.abs(dd) < 0.5 then
      self.displayDistance = self.targetDistance
    else
      self.displayDistance = (self.displayDistance or self.targetDistance) + dd * (1 - math.exp(-dt / 0.12))
    end
  end

  self.pulseElapsed = (self.pulseElapsed or 0) + dt
  if self.pulseElapsed >= 0.1 then
    self.pulseElapsed = 0
    self:RefreshTarget()
    self:UpdateDistanceText()
    if self.lastStatus then self:RefreshMarker(self.lastStatus) end
  end
end

function D:RefreshMarker(status)
  if not status or status.crossMap or status.positionUnavailable or not status.point then
    if self.marker then self.marker:Hide() end
    if status and (status.crossMap or status.positionUnavailable) then self:ClearMinimapRoute() end
    return
  end
  if self.marker then
    local proj = ns.Mapping:ProjectToMinimap(status.point)
    if proj and status.point then
      self.marker:ClearAllPoints()
      self.marker:SetPoint("CENTER", Minimap, "CENTER", proj.x, proj.y)
      self.marker:Show()
    else
      self.marker:Hide()
    end
  end
  if status.active then self:DrawMinimapRoute(status) end
end

function D:Update(status)
  if not status or not status.active then
    self.lastStatus = nil
    self.targetAngle, self.targetDistance = nil, nil
    self.displayDistance = nil
    if self.previewRoute and self.previewRoute.points then self:DrawMinimapRoute(nil, self.previewRoute.points) else self:Hide() end
    return
  end
  self.previewRoute = nil
  self.lastStatus = status
  local showFrame = ns.db.settings.showArrow ~= false
  local f = self:Create()
  f:SetScale(U.clamp(ns.db.settings.arrowScale or 1, 0.7, 1.6))
  if showFrame then f:Show() else f:Hide() end
  self.title:SetText(status.label or (status.farm and status.farm.name) or "Farm")
  self.plan:SetText("")

  if status.crossMap then
    self.targetAngle, self.targetDistance = nil, nil
    self.displayDistance = nil
    self.distance:SetText(status.text or "Travel to zone")
    self.tex:Hide()
    self.plan:SetText("Cross-zone travel is guidance only; use your own travel method.")
    self:RefreshMarker(status)
    return
  end
  if status.positionUnavailable then
    self.targetAngle, self.targetDistance = nil, nil
    self.displayDistance = nil
    self.distance:SetText("Position unavailable")
    self.tex:Hide()
    self.plan:SetText("The client is not exposing your map position right now.")
    self:RefreshMarker(status)
    return
  end
  if status.distance then
    self.tex:Show()
    if self.distanceUnit ~= status.unit then self.displayDistance = status.distance end
    self.distanceUnit = status.unit
    self.targetAngle = status.angle or 0
    self.targetDistance = status.distance
    if self.displayAngle == nil then self.displayAngle = self.targetAngle end
    if self.displayDistance == nil then self.displayDistance = self.targetDistance end
    self.tex:SetRotation(self.displayAngle)
    self:UpdateDistanceText()
    local bits = {}
    if status.state == "LOOP" then bits[#bits + 1] = "Farm loop"
    elseif status.state == "PAUSED" then bits[#bits + 1] = "Return to farm"
    else bits[#bits + 1] = "Approach" end
    if status.point and status.point.kind == "explore" then bits[#bits + 1] = "explore segment"
    elseif status.state ~= "PAUSED" then bits[#bits + 1] = "recorded path" end
    if status.index and status.count and status.count > 0 then bits[#bits + 1] = ("%d/%d"):format(status.index, status.count) end
    self.plan:SetText(table.concat(bits, " · "))
  else
    self.targetAngle, self.targetDistance = nil, nil
    self.displayDistance = nil
    self.distance:SetText("No position")
    self.tex:Hide()
  end
  self:RefreshMarker(status)
end

function D:Hide()
  if self.frame then self.frame:Hide() end
  if self.marker then self.marker:Hide() end
  self.previewRoute = nil
  self.lastStatus = nil
  self.targetAngle, self.targetDistance = nil, nil
  self.displayAngle, self.displayDistance = nil, nil
  self:ClearMinimapRoute()
end

function D:GetStatus()
  return {
    shown = self.frame and self.frame:IsShown() or false,
    locked = ns.db and ns.db.settings.lockArrow or false,
    scale = ns.db and ns.db.settings.arrowScale or 1,
  }
end
