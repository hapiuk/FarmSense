-- FarmSense: draws routes on the minimap and the world map.
--
-- Shown only while it matters: the loop you are farming, the path you are
-- recording (drawn live on the minimap as you walk), or a farm you chose to
-- preview. Everything clears when you stop.
local ADDON, ns = ...
local C, U, W, M = ns.Compat, ns.Util, ns.Widgets, ns.Mapping
local D = ns:Module("MapDraw")

local GOLD, RED, TEAL = { 1, 0.78, 0.25 }, { 1, 0.32, 0.30 }, { 0.36, 0.86, 0.80 }

function D:OnLogin()
  self:CreateMinimapLayer()
  local E = ns.Events
  for _, m in ipairs({ "NAV", "TRACK_STATE", "RECORD_POINT", "FARMS", "SETTING" }) do
    E:Listen(m, function() D:Changed() end)
  end
  if WorldMapFrame then
    WorldMapFrame:HookScript("OnShow", function() D:DrawWorld() end)
    -- A preview is a one-off look: it clears when the map closes.
    WorldMapFrame:HookScript("OnHide", function() if D.preview then D:ClearPreview() end end)
    pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", function() D:DrawWorld() end)
  end
  self:Changed()
end

-- What should be drawn: { points, loop, color, kind }.
function D:Layers()
  local out = {}
  local s = ns.db.settings
  if ns.Recorder:Active() then
    local pts = ns.Recorder:LivePoints()
    if #pts > 0 then out[#out + 1] = { points = pts, loop = false, color = RED, kind = "record", toPlayer = true } end
  end
  if ns.Navigation:Active() then
    out[#out + 1] = { points = ns.Navigation:Points(), loop = ns.Navigation:Farm().loop ~= false, color = GOLD,
                      kind = "nav", next = ns.Navigation:Index() }
  end
  if self.previewPts then
    out[#out + 1] = { points = self.previewPts, loop = true, color = TEAL, kind = "preview" }
  elseif self.preview then
    local f = ns.Routes:Get(self.preview)
    if f then out[#out + 1] = { points = ns.Routes:Points(f), loop = f.loop ~= false, color = TEAL, kind = "preview" }
    else self.preview = nil end
  end
  return out
end

function D:Preview(farmID)
  self.preview, self.previewPts = farmID, nil
  self:Changed()
  local f = ns.Routes:Get(farmID)
  if f then self:OpenMap(f.map) end
end
-- Unsaved points (a suggested route).
function D:PreviewRoute(points, map)
  self.preview, self.previewPts = "points", points
  self:Changed()
  self:OpenMap(map)
end
function D:OpenMap(map)
  if C.InCombat() then ns:Print("The world map can't be opened from FarmSense in combat."); return end
  if WorldMapFrame and WorldMapFrame:IsShown() then
    if WorldMapFrame.SetMapID then pcall(WorldMapFrame.SetMapID, WorldMapFrame, map) end
  elseif _G.OpenWorldMap then pcall(_G.OpenWorldMap, map)
  else C.OpenWorldMap(map) end
  self:DrawWorld()
end
function D:ClearPreview() self.preview, self.previewPts = nil, nil; self:Changed() end
function D:Previewing() return self.preview end

function D:Changed()
  self.layers = self:Layers()
  local any = #self.layers > 0
  if self.mini then self.mini:SetShown(any and ns.db.settings.minimapRoute ~= false) end
  if not any then self:ClearMinimap() end
  self:DrawWorld()
end

-- -------------------------------------------------------------- minimap --
function D:CreateMinimapLayer()
  if not Minimap or self.mini then return end
  local f = CreateFrame("Frame", "FarmSenseMinimapRoute", Minimap)
  f:SetAllPoints(Minimap)
  f:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 4)
  f.lines, f.dots = {}, {}
  f:Hide()
  f:SetScript("OnUpdate", function() D:DrawMinimap() end)
  self.mini = f
end

local function line(pool, parent, i)
  local l = pool[i]
  if not l then
    if parent.CreateLine then l = parent:CreateLine(nil, "OVERLAY") else l = parent:CreateTexture(nil, "OVERLAY") end
    pool[i] = l
  end
  return l
end

local function dot(pool, parent, i)
  local d = pool[i]
  if not d then
    d = parent:CreateTexture(nil, "OVERLAY", nil, 7)
    d:SetTexture("Interface\\Buttons\\WHITE8x8")
    pool[i] = d
  end
  return d
end

function D:ClearMinimap()
  if not self.mini then return end
  for _, l in ipairs(self.mini.lines) do l:Hide() end
  for _, d in ipairs(self.mini.dots) do d:Hide() end
end

function D:DrawMinimap()
  local f = self.mini
  if not f or not self.layers then return end
  local ctx = M:MinimapContext()
  if not ctx then self:ClearMinimap(); return end
  local li, di = 0, 0
  local useLines = f.CreateLine ~= nil
  local far = ctx.half * 3
  for _, layer in ipairs(self.layers) do
    local pts = layer.points
    local n = #pts
    local proj = {}
    for i = 1, n do
      local x, y = M:ToMinimap(pts[i], ctx)
      proj[i] = x and { x, y } or false
    end
    if layer.toPlayer then proj[n + 1] = { 0, 0 } end
    local count = #proj
    local segs = layer.loop and count or count - 1
    local c = layer.color
    for i = 1, segs do
      local a, b = proj[i], proj[(i % count) + 1]
      if a and b and not (math.abs(a[1]) > far and math.abs(b[1]) > far) then
        local x1, y1, x2, y2 = M:ClipToMinimap(a[1], a[2], b[1], b[2], ctx, 3)
        if x1 and useLines then
          li = li + 1
          local l = line(f.lines, f, li)
          l:SetThickness(layer.kind == "record" and 2.5 or 2)
          l:SetStartPoint("CENTER", f, x1, y1)
          l:SetEndPoint("CENTER", f, x2, y2)
          local alpha = (layer.kind == "nav" and layer.next and ((i % count) + 1) ~= layer.next) and 0.55 or 0.9
          l:SetColorTexture(c[1], c[2], c[3], alpha)
          l:Show()
        end
      end
    end
    -- Waypoint dots; the next one is larger.
    if layer.kind ~= "record" then
      for i = 1, n do
        local p = proj[i]
        if p and M:InsideMinimap(p[1], p[2], ctx, 4) then
          di = di + 1
          local d = dot(f.dots, f, di)
          local big = layer.next == i
          d:SetSize(big and 7 or 4, big and 7 or 4)
          d:ClearAllPoints()
          d:SetPoint("CENTER", f, "CENTER", p[1], p[2])
          d:SetVertexColor(big and 1 or c[1], big and 1 or c[2], big and 1 or c[3], 1)
          d:Show()
        end
      end
    end
  end
  for i = li + 1, #f.lines do f.lines[i]:Hide() end
  for i = di + 1, #f.dots do f.dots[i]:Hide() end
end

-- ------------------------------------------------------------- world map --
function D:Canvas()
  if not WorldMapFrame then return nil end
  if WorldMapFrame.GetCanvas then
    local ok, c = pcall(WorldMapFrame.GetCanvas, WorldMapFrame)
    if ok and c then return c end
  end
  local sc = WorldMapFrame.ScrollContainer
  return sc and (sc.Child or sc)
end

local function openMapCanvas(pt, hostMap, w, h)
  local api = _G.OpenMapAPI
  if type(api) ~= "table" or type(api.IsStitched) ~= "function" then return nil end
  local ok, st = pcall(api.IsStitched)
  if not (ok and st) or type(api.WorldFromMap) ~= "function" or type(api.MapFromWorld) ~= "function" then return nil end
  local ok1, u, v = pcall(api.WorldFromMap, pt.map, pt.x, pt.y)
  if not (ok1 and u) then return nil end
  local ok2, hx, hy = pcall(api.MapFromWorld, hostMap, u, v)
  if not (ok2 and hx) then return nil end
  return hx * w, -hy * h
end

function D:DrawWorld()
  local canvas = self:Canvas()
  if not canvas then return end
  if not self.world or self.world:GetParent() ~= canvas then
    if self.world then self.world:Hide() end
    local f = CreateFrame("Frame", nil, canvas)
    f:SetAllPoints(canvas)
    f.lines, f.dots = {}, {}
    self.world = f
  end
  local f = self.world
  f:SetFrameLevel((canvas:GetFrameLevel() or 1) + 20)
  local li, di = 0, 0
  local show = WorldMapFrame:IsShown() and ns.db.settings.worldMapRoute ~= false
  if show then
    local host = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
    local thick = math.max(2, w / 500)
    for _, layer in ipairs(self.layers or {}) do
      local proj = {}
      for i, p in ipairs(layer.points) do
        local x, y = openMapCanvas(p, host, w, h)
        if not x then
          local tx, ty = M:Translate(p, host)
          if tx then x, y = tx * w, -ty * h end
        end
        proj[i] = x and { x, y } or false
      end
      local n = #proj
      local segs = layer.loop and n or n - 1
      local c = layer.color
      for i = 1, segs do
        local a, b = proj[i], proj[(i % n) + 1]
        if a and b and f.CreateLine then
          li = li + 1
          local l = line(f.lines, f, li)
          l:SetThickness(thick)
          l:SetStartPoint("TOPLEFT", f, a[1], a[2])
          l:SetEndPoint("TOPLEFT", f, b[1], b[2])
          l:SetColorTexture(c[1], c[2], c[3], 0.9)
          l:Show()
        end
      end
      if layer.kind ~= "record" then
        for i, p in ipairs(proj) do
          if p then
            di = di + 1
            local d = dot(f.dots, f, di)
            local size = (i == 1 or layer.next == i) and thick * 4 or thick * 2.2
            d:SetSize(size, size)
            d:ClearAllPoints()
            d:SetPoint("CENTER", f, "TOPLEFT", p[1], p[2])
            if layer.next == i then d:SetVertexColor(1, 1, 1, 1)
            elseif i == 1 then d:SetVertexColor(0.4, 1, 0.5, 1)
            else d:SetVertexColor(c[1], c[2], c[3], 1) end
            d:Show()
          end
        end
      end
    end
  end
  for i = li + 1, #f.lines do f.lines[i]:Hide() end
  for i = di + 1, #f.dots do f.dots[i]:Hide() end
  -- Keep a live recording up to date while the map is open.
  if show and ns.Recorder:Active() and not self.worldTimer then
    self.worldTimer = true
    C.Timer(1, function() D.worldTimer = nil; D:DrawWorld() end)
  end
end
