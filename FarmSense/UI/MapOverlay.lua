-- FarmSense: route polyline and point pins on the Blizzard world map canvas.
-- Read-only with respect to Blizzard frames: the overlay is a child frame and
-- this file never mutates Blizzard map frames, calls secure map methods or protected waypoint tracking.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local R = { dots = {}, lines = {}, nodeDots = {}, labels = {}, farm = nil, route = nil, lastMap = nil, ticker = nil, layer = nil, textureParent = nil, showNumbers = false }
ns.MapOverlay = R

-- World-map overlay sizes. The old 4px squares read as large pins when many
-- points were drawn; these stay visible without dominating the map.
local DOT_SIZE = 2.5
local NODE_DOT_SIZE = 2
local LINE_WIDTH = 1.2

function R:Canvas()
  if not WorldMapFrame then return nil end
  if WorldMapFrame.GetCanvas then
    local ok, c = pcall(WorldMapFrame.GetCanvas, WorldMapFrame)
    if ok and c and (not c.GetWidth or (c:GetWidth() or 0) > 0) then return c end
  end
  local sc = WorldMapFrame.ScrollContainer
  if sc then return sc.Child or sc end
  -- Last-resort overlay: some Forever UI packs expose no usable canvas child.
  -- Drawing on an addon-owned child of the map frame is still preferable to
  -- silently showing no route at all.
  if not self.fallback and CreateFrame then
    local f = CreateFrame("Frame", nil, WorldMapFrame)
    f:SetAllPoints(WorldMapFrame)
    f:SetFrameLevel((WorldMapFrame:GetFrameLevel() or 1) + 5)
    f:EnableMouse(false)
    self.fallback = f
  end
  return self.fallback
end

function R:EnsureLayer(canvas)
  if not canvas then return end
  local level = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 5
  if ns.OpenMap and ns.OpenMap:IsStitched() then
    local top = ns.OpenMap:ArtTopLevel()
    if top then level = math.max(level, top + 2) end
  end
  if not self.layer or self.layer:GetParent() ~= canvas then
    if self.layer then self.layer:Hide(); self.layer:SetParent(nil) end
    local f = CreateFrame("Frame", nil, canvas)
    f:SetAllPoints(canvas)
    f:EnableMouse(false)
    self.layer = f
    self.dots, self.lines, self.nodeDots, self.labels = {}, {}, {}, {}
  end
  self.layer:SetFrameLevel(level)
  self.textureParent = self.layer
end

function R:ProjectPoint(p, hostMap, width, height, map, stitched)
  if not (p and p.x and p.y) then return nil end
  if stitched and ns.OpenMap then
    local x, y = ns.OpenMap:ToCanvas(p, hostMap, width, height)
    if x then return x, y end
  end
  if p.map == map then return ns.Mapping:CanvasPosition(p, width, height) end
  return nil
end

function R:MapID()
  if WorldMapFrame and WorldMapFrame.GetMapID then
    local ok, id = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
    if ok and id and id ~= 0 then return id end
  end
  if self.route and self.route.map then return self.route.map end
  if self.farm and self.farm.map then return self.farm.map end
  return C.GetMapID()
end

function R:GetRoutePoints()
  if ns.Navigation and ns.Navigation:IsActive() then
    local pts = ns.Navigation:GetDisplayPoints()
    if pts and #pts > 0 then return pts end
  end
  if self.route then
    local pts = self.route.points or {}
    if self.route.loop and #pts > 1 then
      local first, last = pts[1], pts[#pts]
      if first and last and (first.map ~= last.map or U.distance(first.x, first.y, last.x, last.y) > 0.05) then
        local copy = {}
        for i = 1, #pts do copy[i] = pts[i] end
        copy[#copy + 1] = U.copy(first)
        return copy
      end
    end
    return pts
  end
  if self.farm then
    local route = ns.Farms:BuildFarmRoute(self.farm)
    if route then return route.points end
    if self.farm.hub then return { { x = self.farm.hub.x, y = self.farm.hub.y } } end
  end
  return {}
end

local function acquireDot(i)
  if not R.canvas then return nil end
  local t = R.dots[i]
  if not t then
    t = (R.textureParent or R.canvas):CreateTexture(nil, "OVERLAY", nil, 6)
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetSize(DOT_SIZE, DOT_SIZE)
    R.dots[i] = t
  end
  return t
end

local function acquireLine(i)
  if not R.canvas then return nil end
  local t = R.lines[i]
  if not t then
    t = (R.textureParent or R.canvas):CreateTexture(nil, "OVERLAY", nil, 5)
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    R.lines[i] = t
  end
  return t
end

local function acquireNodeDot(i)
  if not R.canvas then return nil end
  local t = R.nodeDots[i]
  if not t then
    t = (R.textureParent or R.canvas):CreateTexture(nil, "OVERLAY", nil, 7)
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetSize(NODE_DOT_SIZE, NODE_DOT_SIZE)
    R.nodeDots[i] = t
  end
  return t
end

function R:Clear()
  for _, t in ipairs(self.dots) do t:Hide() end
  for _, t in ipairs(self.lines) do t:Hide() end
  for _, t in ipairs(self.nodeDots) do t:Hide() end
  for _, t in ipairs(self.labels or {}) do t:Hide() end
end

function R:Refresh()
  local canvas = self:Canvas()
  if canvas ~= self.canvas then
    self:Clear()
    self.dots, self.lines, self.nodeDots, self.labels = {}, {}, {}, {}
  end
  self.canvas = canvas
  if not (canvas and WorldMapFrame and WorldMapFrame:IsShown()) then self:Clear(); return end
  local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
  if w <= 0 or h <= 0 then self:Clear(); return end
  local map = self:MapID()
  self.lastMap = map
  if ns.OpenMap then ns.OpenMap:Refresh() end
  local stitched = ns.OpenMap and ns.OpenMap:IsStitched()
  self:EnsureLayer(canvas)
  local parent = self.textureParent
  local projected = {}
  for _, p in ipairs(self:GetRoutePoints()) do
    local x, y = self:ProjectPoint(p, map, w, h, map, stitched)
    if x then projected[#projected + 1] = { x = x, y = y, p = p } end
  end
  local colors = ns.Widgets.COLORS
  local accent = colors.accent

  local di = 0
  for _, e in ipairs(projected) do
    di = di + 1
    local t = acquireDot(di)
    t:ClearAllPoints()
    t:SetPoint("CENTER", parent, "TOPLEFT", e.x, e.y)
    t:SetVertexColor(accent[1], accent[2], accent[3], 1)
    t:Show()
  end
  for i = di + 1, #self.dots do self.dots[i]:Hide() end

  -- Numbered pins for a previewed route, matching the 1..N order in
  -- Routes → Points. Do not draw the generated loop-return duplicate as an
  -- extra number.
  local labelCount = 0
  if self.showNumbers and self.route and self.route.points then
    labelCount = math.min(#self.route.points, #projected)
  end
  for i = 1, labelCount do
    local e = projected[i]
    local t = self.labels[i]
    if not t then
      t = parent:CreateFontString(nil, "OVERLAY")
      t:SetFont(STANDARD_TEXT_FONT or "Fonts\FRIZQT__.TTF", 10, "OUTLINE")
      t:SetTextColor(1, 0.92, 0.55, 1)
      self.labels[i] = t
    end
    t:SetText(tostring(i))
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", e.x + 4, e.y - 2)
    t:Show()
  end
  for i = labelCount + 1, #self.labels do self.labels[i]:Hide() end

  local li = 0
  if ns.db.settings.drawWorldMap ~= false then
    for i = 2, #projected do
      local a, b = projected[i - 1], projected[i]
      local dx, dy = b.x - a.x, b.y - a.y
      local len = math.sqrt(dx * dx + dy * dy)
      if len > 1 then
        li = li + 1
        local t = acquireLine(li)
        t:ClearAllPoints()
        t:SetPoint("CENTER", parent, "TOPLEFT", (a.x + b.x) / 2, (a.y + b.y) / 2)
        t:SetSize(math.max(1.5, len), LINE_WIDTH)
        -- Canvas positions are offsets from TOPLEFT, so a northward point has
        -- a more negative dy. That is already WoW's y-up direction, and
        -- SetRotation uses a counter-clockwise positive angle. Negating dy
        -- here mirrored each segment around its midpoint, which is what made
        -- the route look like disconnected dashes instead of a polyline.
        t:SetRotation(math.atan2(dy, dx))
        t:SetVertexColor(accent[1], accent[2], accent[3], 0.8)
        t:Show()
      end
    end
  end
  for i = li + 1, #self.lines do self.lines[i]:Hide() end

  -- Reference/observed node dots for the selected farm.
  local nd = 0
  if self.farm then
    for _, n in ipairs(ns.Farms:GetFarmNodes(self.farm)) do
      local x, y = self:ProjectPoint(n, map, w, h, map, stitched)
      if x and nd < 80 then
        nd = nd + 1
        local t = acquireNodeDot(nd)
        t:ClearAllPoints()
        t:SetPoint("CENTER", parent, "TOPLEFT", x, y)
        if n.observed then
          t:SetVertexColor(colors.teal[1], colors.teal[2], colors.teal[3], 0.95)
        else
          t:SetVertexColor(colors.good[1], colors.good[2], colors.good[3], 0.75)
        end
        t:Show()
      end
    end
  end
  for i = nd + 1, #self.nodeDots do self.nodeDots[i]:Hide() end
end

function R:StartTicker()
  self:StopTicker()
  if not (C_Timer and C_Timer.NewTicker) then return end
  self.ticker = C_Timer.NewTicker(0.5, function()
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then R:StopTicker(); R:Clear(); return end
    local id = R:MapID()
    if id ~= R.lastMap then R:Refresh() end
  end)
end

function R:StopTicker()
  if self.ticker then pcall(function() self.ticker:Cancel() end); self.ticker = nil end
end

function R:SetFarm(farm)
  self.farm = farm
  self.route = nil
  self.showNumbers = false
  self:Refresh()
end

function R:SetRoute(route)
  self.route = route
  self.showNumbers = route ~= nil
  if route and route.farmID then self.farm = ns.Farms:Get(route.farmID) end
  self:Refresh()
  if WorldMapFrame and WorldMapFrame:IsShown() and C_Timer and C_Timer.After then
    C_Timer.After(0.1, function() R:Refresh() end)
  end
end

function R:ClearRoute()
  self.route = nil
  self.farm = nil
  self.showNumbers = false
  self:Clear()
  self:Refresh()
end

function R:Init()
  if self.inited then return end
  if not WorldMapFrame then return end
  self.inited = true
  if ns.OpenMap then ns.OpenMap:Refresh() end
  WorldMapFrame:HookScript("OnShow", function()
    if ns.OpenMap then ns.OpenMap:Refresh() end
    R:StartTicker()
    R:Refresh()
    if C_Timer and C_Timer.After then C_Timer.After(0.1, function() R:Refresh() end) end
  end)
  WorldMapFrame:HookScript("OnHide", function()
    R:StopTicker()
    R.route, R.farm = nil, nil
    R.showNumbers = false
    R:Clear()
    if ns.NavDisplay and ns.NavDisplay.ClearPreview then ns.NavDisplay:ClearPreview() end
  end)
  ns:On("NAV_UPDATED", function() R:Refresh() end)
  ns:On("NAV_STARTED", function() R:Refresh() end)
  ns:On("NAV_ADVANCED", function() R:Refresh() end)
  ns:On("NAV_STOPPED", function()
    -- Never leave a stopped farm's pins/polyline on the world map.
    R.route, R.farm = nil, nil
    R.showNumbers = false
    R:Clear()
    R:Refresh()
  end)
  ns:On("GATHERING_UPDATED", function() R:Refresh() end)
  ns:On("FARMS_UPDATED", function() R:Refresh() end)
  ns:On("ROUTES_UPDATED", function() R:Refresh() end)
  ns:On("RECORDING_STOPPED", function() R:Refresh() end)
  ns:On("PLAYER_ENTERING_WORLD", function() if not R.inited then R:Init() end end)
end
