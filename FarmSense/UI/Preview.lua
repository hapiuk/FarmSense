-- FarmSense: route preview panel. Slides out beside the main window and
-- draws the zone map (the game's own map art) with the route on top, zoomed
-- to the route. Used for suggested routes and saved farms.
local ADDON, ns = ...
local C, U, W, M = ns.Compat, ns.Util, ns.Widgets, ns.Mapping
local P = ns:Module("Preview")

local PW, MAPW, MAPH = 440, 416, 278
local ROUTE, START, HEAT = W.C.accentInk, W.C.green, W.C.violet

function P:Init()
  ns.Events:Listen("FARMS", function() if P.frame and P.frame:IsShown() and P.data and P.data.farmID then P:ShowFarm(P.data.farmID) end end)
end

function P:Create()
  if self.frame then return self.frame end
  local main = ns.Main.frame
  local f = CreateFrame("Frame", "FarmSensePreview", UIParent)
  self.frame = f
  f:SetSize(PW, ns.Main.H)
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  W.Box(f, W.C.bg, W.C.borderHi)
  f:Hide()
  if main then main:HookScript("OnHide", function() f:Hide() end) end

  self.title = W.Label(f, "", 15, W.C.text, "title")
  self.title:SetPoint("TOPLEFT", 12, -12)
  self.title:SetWidth(PW - 60)
  self.sub = W.Label(f, "", 11, W.C.muted)
  self.sub:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -4)
  self.sub:SetWidth(PW - 24)
  local close = W.Button(f, "x", 22, 22, function() P:Hide() end, "ghost")
  close:SetPoint("TOPRIGHT", -8, -8)

  -- Map viewport: clips the tiles to the zoomed view.
  local mf = CreateFrame("Frame", nil, f)
  mf:SetSize(MAPW, MAPH)
  mf:SetPoint("TOPLEFT", 12, -54)
  if mf.SetClipsChildren then mf:SetClipsChildren(true) end
  W.Box(mf, W.C.panel, W.C.border)
  self.map = mf
  self.tiles = {}
  self.art = CreateFrame("Frame", nil, mf)
  self.art:SetAllPoints(mf)
  self.shade = mf:CreateTexture(nil, "ARTWORK", nil, 7)
  self.shade:SetAllPoints(mf)
  W.Solid(self.shade, { 0, 0, 0 }, 0.28)
  self.overlay = CreateFrame("Frame", nil, mf)
  self.overlay:SetAllPoints(mf)
  self.overlay:SetFrameLevel(mf:GetFrameLevel() + 5)
  self.lines, self.dots, self.heat = {}, {}, {}
  self.noArt = W.Label(mf, "", 11, W.C.muted)
  self.noArt:SetPoint("BOTTOM", 0, 8)

  self.zoomBtn = W.Button(f, "Whole zone", 86, 20, function()
    P.whole = not P.whole
    P:Draw()
  end, "ghost")
  self.zoomBtn:SetPoint("TOPRIGHT", mf, "BOTTOMRIGHT", 0, -4)
  self.legend = W.Label(f, "", 10, W.C.muted)
  self.legend:SetPoint("TOPLEFT", mf, "BOTTOMLEFT", 0, -8)
  self.legend:SetWidth(MAPW - 96)

  local cw = (MAPW - 3 * 6) / 4
  self.cards = {}
  for i = 1, 4 do
    local c = W.Card(f, cw, 54, "", W.C.accent)
    c:SetPoint("TOPLEFT", 12 + (i - 1) * (cw + 6), -54 - MAPH - 30)
    self.cards[i] = c
  end
  self.why = W.Label(f, "", 11, W.C.dim)
  self.why:SetPoint("TOPLEFT", 12, -54 - MAPH - 94)
  self.why:SetWidth(MAPW)
  self.why:SetWordWrap(true)
  self.why:SetJustifyH("LEFT")
  self.why:SetJustifyV("TOP")
  if self.why.SetSpacing then self.why:SetSpacing(3) end

  self.buttons = {}
  for i = 1, 3 do
    local b = W.Button(f, "", 100, 24, function(btn) if btn.fn then btn.fn() end end, i == 1 and "primary" or "normal")
    b:SetPoint("BOTTOMLEFT", 12 + (i - 1) * ((MAPW - 12) / 3 + 6), 12)
    b:SetWidth((MAPW - 12) / 3)
    self.buttons[i] = b
  end
  return f
end

function P:Anchor()
  local f, main = self.frame, ns.Main.frame
  f:ClearAllPoints()
  f:SetScale(main:GetScale() or 1)
  local right = (main:GetRight() or 0) * (main:GetEffectiveScale() or 1)
  local screen = (UIParent:GetRight() or 1920) * (UIParent:GetEffectiveScale() or 1)
  if right + PW * (main:GetEffectiveScale() or 1) + 8 <= screen then
    f:SetPoint("TOPLEFT", main, "TOPRIGHT", 4, 0)
  else
    f:SetPoint("TOPRIGHT", main, "TOPLEFT", -4, 0)
  end
end

function P:Hide()
  if self.frame then self.frame:Hide() end
  self.data = nil
  if ns.Main.current and ns.Main.current.key == "farms" then ns.Main:QueueRefresh() end
end

function P:Showing(id) return self.frame and self.frame:IsShown() and self.data and self.data.id == id end

-- data = { id, title, sub, map, points = {{map,x,y,stop}}, loop, spots, cards = {{title, value, sub, color}},
--          why = {lines}, buttons = {{text, fn, style}} }
function P:Show(data)
  if not ns.Main.frame then return end
  self:Create()
  self.data = data
  self.whole = false
  self:Anchor()
  self.title:SetText(data.title or "Route")
  self.sub:SetText(data.sub or "")
  for i, c in ipairs(self.cards) do
    local d = data.cards and data.cards[i]
    c:SetShown(d ~= nil)
    if d then
      c.title:SetText((d[1] or ""):upper())
      if d[4] then W.Solid(c.accent, d[4]); c.value:SetTextColor(d[4][1], d[4][2], d[4][3], 1) end
      c:Set(d[2] or "-", d[3] or "")
    end
  end
  self.why:SetText(table.concat(data.why or {}, "\n"))
  for i, b in ipairs(self.buttons) do
    local d = data.buttons and data.buttons[i]
    b:SetShown(d ~= nil)
    if d then b.fn = d[2]; b:SetText(d[1]) end
  end
  self.frame:Show()
  self:Draw()
end

-- --------------------------------------------------------------- map art --
function P:Art(map)
  if not (C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures) then return nil end
  local layers = C.Safe(C_Map.GetMapArtLayers, map)
  local L = type(layers) == "table" and layers[1]
  if type(L) ~= "table" then return nil end
  local lw, lh = C.Num(L.layerWidth), C.Num(L.layerHeight)
  local tw, th = C.Num(L.tileWidth), C.Num(L.tileHeight)
  if not (lw and lh and tw and th and lw > 0 and tw > 0) then return nil end
  local tex = C.Safe(C_Map.GetMapArtLayerTextures, map, 1)
  if type(tex) ~= "table" or #tex == 0 then return nil end
  return { lw = lw, lh = lh, tw = tw, th = th, tex = tex, cols = math.ceil(lw / tw), rows = math.ceil(lh / th) }
end

-- The view in map fractions: zoomed on the route with padding, matched to
-- the viewport's shape, or the whole zone.
function P:View(points, art)
  local aspect = art and (art.lw / art.lh) or 1.5
  local vpAspect = MAPW / MAPH
  if self.whole or #points == 0 then
    -- Whole zone, letterboxed to the viewport.
    if aspect > vpAspect then local h = aspect / vpAspect; return 0, (1 - h) / 2, 1, h end
    local w = vpAspect / aspect
    return (1 - w) / 2, 0, w, 1
  end
  local x0, y0, x1, y1 = 1, 1, 0, 0
  for _, p in ipairs(points) do
    x0, y0, x1, y1 = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y)
  end
  local w, h = (x1 - x0) * 1.5, (y1 - y0) * 1.5
  w, h = math.max(w, 0.12), math.max(h, 0.12 * aspect / vpAspect)
  -- Same shape as the viewport (in map pixels).
  if (w * aspect) / h > vpAspect then h = w * aspect / vpAspect else w = h * vpAspect / aspect end
  local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
  local vx, vy = cx - w / 2, cy - h / 2
  if w < 1 then vx = U.clamp(vx, 0, 1 - w) end
  if h < 1 then vy = U.clamp(vy, 0, 1 - h) end
  return vx, vy, w, h
end

local function pool(list, make, i)
  local o = list[i]
  if not o then o = make(); list[i] = o end
  return o
end

function P:Draw()
  local data = self.data
  if not data then return end
  local map = data.map
  local pts = {}
  for _, p in ipairs(data.points or {}) do
    local x, y = p.x, p.y
    if p.map and p.map ~= map then x, y = M:Translate(p, map) end
    if x then pts[#pts + 1] = { x = x, y = y, stop = p.stop } end
  end
  local art = self:Art(map)
  local vx, vy, vw, vh = self:View(pts, art)
  self.zoomBtn:SetText(self.whole and "Zoom to route" or "Whole zone")
  local function sx(x) return (x - vx) / vw * MAPW end
  local function sy(y) return -(y - vy) / vh * MAPH end

  -- Tiles.
  local ti = 0
  if art then
    for row = 0, art.rows - 1 do
      for col = 0, art.cols - 1 do
        local fx, fy = col * art.tw / art.lw, row * art.th / art.lh
        local fw, fh = art.tw / art.lw, art.th / art.lh
        if fx < vx + vw and fx + fw > vx and fy < vy + vh and fy + fh > vy then
          local id = art.tex[row * art.cols + col + 1]
          if id then
            ti = ti + 1
            local t = pool(self.tiles, function() return self.art:CreateTexture(nil, "BACKGROUND") end, ti)
            t:SetTexture(id)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", self.art, "TOPLEFT", sx(fx), sy(fy))
            t:SetSize(fw / vw * MAPW, fh / vh * MAPH)
            t:Show()
          end
        end
      end
    end
  end
  for i = ti + 1, #self.tiles do self.tiles[i]:Hide() end
  self.noArt:SetText(art and "" or "Map art isn't available for this zone; showing the route only.")

  local ov = self.overlay
  -- Valuable spots (heat) under the route.
  local hi = 0
  for _, s in ipairs(data.spots or {}) do
    local x, y = sx(s.x), sy(s.y)
    if x > -10 and x < MAPW + 10 and y < 10 and y > -MAPH - 10 then
      hi = hi + 1
      local t = pool(self.heat, function() local t = ov:CreateTexture(nil, "BORDER"); t:SetTexture(W.WHITE); return t end, hi)
      local size = 6 + 10 * (s.w or 0.5)
      t:SetSize(size, size)
      t:ClearAllPoints()
      t:SetPoint("CENTER", ov, "TOPLEFT", x, y)
      t:SetVertexColor(HEAT[1], HEAT[2], HEAT[3], 0.25 + 0.35 * (s.w or 0.5))
      t:Show()
    end
  end
  for i = hi + 1, #self.heat do self.heat[i]:Hide() end

  -- Route lines and stops.
  local li, di = 0, 0
  local n = #pts
  local segs = data.loop ~= false and n or n - 1
  for i = 1, segs do
    local a, b = pts[i], pts[(i % n) + 1]
    if ov.CreateLine and a and b then
      li = li + 1
      local l = pool(self.lines, function() return ov:CreateLine(nil, "ARTWORK") end, li)
      l:SetThickness(2.5)
      l:SetStartPoint("TOPLEFT", ov, sx(a.x), sy(a.y))
      l:SetEndPoint("TOPLEFT", ov, sx(b.x), sy(b.y))
      local closing = i == n
      l:SetColorTexture(ROUTE[1], ROUTE[2], ROUTE[3], closing and 0.45 or 0.95)
      l:Show()
    end
  end
  for i, p in ipairs(pts) do
    if p.stop or i == 1 then
      di = di + 1
      local d = pool(self.dots, function() local t = ov:CreateTexture(nil, "OVERLAY"); t:SetTexture(W.WHITE); return t end, di)
      local size = i == 1 and 9 or 6
      d:SetSize(size, size)
      d:ClearAllPoints()
      d:SetPoint("CENTER", ov, "TOPLEFT", sx(p.x), sy(p.y))
      local c = i == 1 and START or W.C.text
      d:SetVertexColor(c[1], c[2], c[3], 1)
      d:Show()
    end
  end
  -- You are here.
  local me = M:Player()
  if me then
    local x, y = me.x, me.y
    if me.map ~= map then x, y = M:Translate(me, map) end
    if x then
      di = di + 1
      local d = pool(self.dots, function() local t = ov:CreateTexture(nil, "OVERLAY"); t:SetTexture(W.WHITE); return t end, di)
      d:SetSize(7, 7)
      d:ClearAllPoints()
      d:SetPoint("CENTER", ov, "TOPLEFT", sx(x), sy(y))
      d:SetVertexColor(1, 0.82, 0.29, 1)
      d:SetShown(sx(x) >= 0 and sx(x) <= MAPW and sy(y) <= 0 and sy(y) >= -MAPH)
    end
  end
  for i = li + 1, #self.lines do self.lines[i]:Hide() end
  for i = di + 1, #self.dots do self.dots[i]:Hide() end
  self.legend:SetText(("|cff8eb0ffroute|r  ·  |cff22c55estart|r  ·  |cffffd24ayou|r%s"):format(
    (data.spots and #data.spots > 0) and "  ·  |cffa78bfavaluable spots|r" or ""))
end

-- ---------------------------------------------------------- entry points --
function P:ShowSuggestion(c)
  local G = ns.Suggest
  local color = { tonumber(G.COLORS[c.strategy]:sub(1, 2), 16) / 255, tonumber(G.COLORS[c.strategy]:sub(3, 4), 16) / 255,
                  tonumber(G.COLORS[c.strategy]:sub(5, 6), 16) / 255 }
  self:Show({
    id = c.id, title = c.name, map = c.map, points = c.points, loop = true, spots = c.spots,
    sub = ("|cff%s%s|r  ·  %s  ·  %d stops  ·  %d yd loop"):format(G.COLORS[c.strategy], c.label, c.zone, c.stops or 0, math.floor(c.length or 0)),
    cards = {
      { "Est. gold / hour", U.money(c.gph, true), "at today's prices", W.C.gold },
      { "Loop time", U.duration(c.loopSec), c.respawn and ("respawn " .. U.duration(c.respawn)) or "", W.C.orange },
      { "Stops", tostring(c.stops or 0), ("%d points"):format(#c.points), W.C.blue },
      { "Confidence", c.confidence, c.strategy == "replay" and "repeat runs" or "data behind it", color },
    },
    why = c.why,
    buttons = {
      { "Start farming", function()
          local f = G:Save(c)
          ns.db.settings.lastFarm = f.id
          ns.Tracker:Start("farm", { farm = f.id, name = f.name })
          P:Hide()
          if ns.Main.pages.farms then ns.Main.pages.farms.selected = f.id end
          ns.Main:QueueRefresh()
        end },
      { "Save as farm", function()
          local f = G:Save(c)
          ns:Print("Saved \"%s\" to your farms.", f.name)
          if ns.Main.pages.farms then ns.Main.pages.farms.selected = f.id end
          P:Hide()
          ns.Main:QueueRefresh()
        end },
      { "World map", function() ns.MapDraw:PreviewRoute(c.points, c.map) end },
    },
  })
end

function P:ShowFarm(id)
  local f = ns.Routes:Get(id)
  if not f then self:Hide(); return end
  local st = ns.Stats:Farm(f.id)
  local strat = f.strategy and ns.Suggest:Label(f.strategy.kind) or nil
  local why = {}
  if strat then why[#why + 1] = ("Suggested by %s on %s."):format(strat, date("%d %b", f.strategy.at or f.created or U.now())) end
  if f.notes then why[#why + 1] = f.notes end
  if st.runs == 0 then why[#why + 1] = "Not run yet: start farming it to measure it." end
  local active = ns.Tracker:IsFarming() and ns.Tracker:Seg().farm == f.id
  self:Show({
    id = f.id, farmID = f.id, title = f.name, map = f.map, points = ns.Routes:Points(f), loop = f.loop ~= false,
    sub = ("%s  ·  %d points  ·  %d yd loop"):format(f.zone or C.MapName(f.map), #(f.points or {}), math.floor(f.length or 0)),
    cards = {
      { "Gold / hour", st.runs > 0 and U.money(st.gph, true) or (f.strategy and ("~" .. U.money(f.strategy.gph or 0, true)) or "-"),
        st.runs > 0 and "measured" or (f.strategy and "estimate" or "no runs yet"), W.C.gold },
      { "Loop time", st.loopSec and U.duration(st.loopSec) or (f.strategy and f.strategy.loopSec and ("~" .. U.duration(f.strategy.loopSec)) or "-"), "", W.C.orange },
      { "Runs", tostring(st.runs), st.runs > 0 and U.duration(st.sec) or "", W.C.blue },
      { "XP / hour", st.runs > 0 and U.number(st.xph) or "-", "", W.C.teal },
    },
    why = why,
    buttons = {
      { active and "Stop farming" or "Start farming", function()
          if active then ns.Tracker:Stop() else ns.db.settings.lastFarm = f.id; ns.Tracker:Start("farm", { farm = f.id, name = f.name }) end
          P:ShowFarm(f.id)
          ns.Main:QueueRefresh()
        end },
      { "World map", function() ns.MapDraw:Preview(f.id) end },
      { "Close", function() P:Hide() end },
    },
  })
end
