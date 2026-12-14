-- FarmSense: the farm HUD.
-- A translucent overlay rather than a window: a coloured state edge, large
-- mono numbers, an always-on loot log and controls that appear on hover.
local ADDON, ns = ...
local C, U, W = ns.Compat, ns.Util, ns.Widgets
local H = ns:Module("HUD")

local PAD, MIN_W, MAX_W = 10, 210, 480
local GRAPH_POINTS, GRAPH_STEP = 60, 10 -- 10 minutes of gold/hour
local STATE = {
  idle = { "IDLE", W.C.muted }, live = { "LIVE", W.C.green }, farm = { "FARMING", W.C.accent },
  record = { "REC", W.C.red }, paused = { "PAUSED", W.C.orange },
}
local SRC = {
  pickpocket = { "PP", W.C.violet }, box = { "BOX", W.C.violet }, skin = { "SKIN", W.C.green },
  gather = { "NODE", W.C.green }, fish = { "FISH", W.C.blue }, other = { "QUEST", W.C.muted },
}
local COIN_ICON = "Interface\\Icons\\INV_Misc_Coin_01"

local function hexOf(c) return ("%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255) end

function H:Init()
  local E = ns.Events
  for _, m in ipairs({ "TRACK_UPDATE", "TRACK_STATE", "NAV", "XP", "RECORD_POINT", "PRICES_UPDATED", "ITEMS_LOADED" }) do
    E:Listen(m, function() H:Refresh() end)
  end
  E:Listen("FEED", function() H:RefreshFeed() end)
  E:Listen("SETTING", function(k) if type(k) == "string" and k:find("^hud") then H:ApplySettings() end end)
end

function H:OnLogin()
  self:Create()
  self:ApplySettings()
  C.Ticker(1, function()
    H:Sample()
    if H.frame and H.frame:IsShown() then H:Refresh(); H:RefreshFeed() end
  end)
end

-- ----------------------------------------------------------------- build --
local function pill(parent, text, w, onClick, style)
  local b = W.Button(parent, text, w, 16, onClick, style or "normal")
  W.Font(b.label, 10, "body")
  return b
end

function H:Create()
  if self.frame then return end
  local f = CreateFrame("Frame", "FarmSenseHUD", UIParent)
  self.frame = f
  f:SetSize(256, 150)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) if not ns.db.settings.hudLocked then self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    ns.db.settings.hudPos = { point = point, x = x, y = y }
  end)
  f:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then H:Menu() end end)

  -- Background: translucent charcoal, a hairline only on hover, and a 2px
  -- state-coloured edge on the left.
  f.bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  f.bg:SetAllPoints(f)
  f.top = f:CreateTexture(nil, "BACKGROUND", nil, -7)
  f.top:SetPoint("TOPLEFT"); f.top:SetPoint("TOPRIGHT"); f.top:SetHeight(22)
  W.Box(f, nil, nil)
  f.edge = f:CreateTexture(nil, "ARTWORK")
  f.edge:SetPoint("TOPLEFT"); f.edge:SetPoint("BOTTOMLEFT"); f.edge:SetWidth(2)

  -- Faint live gold/hour graph behind the text (drawn in the background layer).
  self.graph = { lines = {}, fills = {}, samples = {}, last = 0 }

  -- Resize grip: sideways = width, down/up = loot log lines.
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", -1, 3)
  grip.tex = grip:CreateTexture(nil, "OVERLAY")
  grip.tex:SetAllPoints(grip)
  grip.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip.tex:SetVertexColor(0.56, 0.69, 1, 0.9)
  grip:SetScript("OnMouseDown", function() H:StartResize() end)
  grip:SetScript("OnMouseUp", function() H:StopResize() end)
  grip:SetScript("OnEnter", function(g) W.Tip(g, "Resize", { "Drag sideways to change the width, down or up to show more or fewer loot lines." }, "ANCHOR_BOTTOM") end)
  grip:SetScript("OnLeave", W.HideTip)
  grip:Hide()
  self.grip = grip

  -- Header.
  self.dot = f:CreateTexture(nil, "ARTWORK")
  self.dot:SetSize(6, 6)
  self.state = W.Label(f, "IDLE", 9, W.C.muted, "numBold")
  self.where = W.Label(f, "", 10, W.C.muted, "light")
  self.timer = W.Label(f, "", 11, W.C.dim, "num")
  self.timer:SetJustifyH("RIGHT")

  -- Hover controls.
  self.controls = CreateFrame("Frame", nil, f)
  self.controls:SetSize(200, 16)
  local x = 0
  local function add(b, w)
    b:SetPoint("RIGHT", self.controls, "RIGHT", -x, 0)
    x = x + w + 3
    return b
  end
  self.btnClose = add(pill(self.controls, "x", 16, function() ns.DB:Set("hudShow", false) end, "ghost"), 16)
  self.btnClose:SetTip("Hide HUD", { "Bring it back with /fs hud or right-click the minimap icon." })
  self.btnCompact = add(pill(self.controls, "-", 16, function() ns.DB:Set("hudCompact", not ns.db.settings.hudCompact) end, "ghost"), 16)
  self.btnCompact:SetTip("Compact / full")
  self.btnOpen = add(pill(self.controls, "Open", 38, function() ns.Main:Toggle() end, "ghost"), 38)
  self.btnPause = add(pill(self.controls, "Pause", 44, function() H:TogglePause() end), 44)
  self.btnRecord = add(pill(self.controls, "Rec", 34, function() H:ToggleRecord() end, "record"), 34)
  self.btnStart = add(pill(self.controls, "Start", 40, function() H:ToggleFarm() end, "primary"), 40)
  self.btnStart:SetTip("Farming session", { "Tracks this run on its own and guides you round the selected farm's loop." })
  self.btnRecord:SetTip("Record a route", { "Walk your loop; the path is drawn on the minimap and saved as a farm when you stop." })
  self.controls:Hide()

  -- Rates.
  self.gph = W.Label(f, "0c", 22, W.C.text, "numBold")
  self.gphUnit = W.Label(f, "/h", 10, W.C.muted, "num")
  self.xph = W.Label(f, "0", 15, W.C.accentInk, "numBold")
  self.xph:SetJustifyH("RIGHT")
  self.xphUnit = W.Label(f, "XP/H", 8, W.C.muted, "num")
  self.xphUnit:SetJustifyH("RIGHT")
  local rateHit = CreateFrame("Frame", nil, f)
  W.OnTip(rateHit, function() return H:RateTip() end)
  rateHit:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then H:Menu() end end)
  self.rateHit = rateHit
  self:PassDrag(rateHit)

  self.breakdown = W.Label(f, "", 10, W.C.dim, "light")
  self.counts = W.Label(f, "", 10, W.C.dim, "light")
  self.nav = W.Label(f, "", 10, W.C.accentInk, "body")
  self.arrow = f:CreateTexture(nil, "OVERLAY")
  self.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
  self.arrow:SetSize(16, 16)

  -- Notice line (Auctionator scan reminder). Click to dismiss.
  local notice = CreateFrame("Button", nil, f)
  notice:SetHeight(14)
  notice.text = W.Label(notice, "", 10, W.C.orange, "body")
  notice.text:SetPoint("LEFT", 0, 0)
  notice.text:SetPoint("RIGHT", -12, 0)
  notice.x = W.Label(notice, "x", 10, W.C.muted, "body")
  notice.x:SetPoint("RIGHT", 0, 0)
  notice:SetScript("OnClick", function()
    local top, key = H:TopNotice()
    if not top then return end
    H.notices[key] = nil
    if top.dismiss then top.dismiss() end
    H:ShowNotice()
    W.HideTip()
  end)
  notice:SetScript("OnEnter", function(self)
    local top = H:TopNotice()
    if top and top.tip then W.Tip(self, top.tip[1], top.tip[2]) end
  end)
  notice:SetScript("OnLeave", W.HideTip)
  notice:Hide()
  self.notice = notice

  -- Loot log.
  self.feed = {}
  for i = 1, 6 do
    local line = CreateFrame("Frame", nil, f)
    line:SetSize(200, 15)
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(13, 13)
    line.icon:SetPoint("LEFT", 0, 0)
    line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    line.text = W.Label(line, "", 11, W.C.text, "body")
    line.text:SetPoint("LEFT", line.icon, "RIGHT", 5, 0)
    line.text:SetPoint("RIGHT", line, "RIGHT", -64, 0)
    line.value = W.Label(line, "", 10, W.C.dim, "num")
    line.value:SetPoint("RIGHT", 0, 0)
    line.value:SetJustifyH("RIGHT")
    line:EnableMouse(true)
    line:SetScript("OnEnter", function(self) if self.entry and self.entry.id then W.ItemTip(self, self.entry.id) end end)
    line:SetScript("OnLeave", W.HideTip)
    line:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then H:Menu() end end)
    self:PassDrag(line)
    self.feed[i] = line
  end

  -- XP: a hairline bar flush with the bottom edge.
  self.xpBar = W.Bar(f, 256, 2, W.C.violet, { 1, 1, 1, 0.06 })
  self.xpText = W.Label(f, "", 9, W.C.muted, "num")
  self.xpText:SetJustifyH("RIGHT")

  -- Hover: raise the background and swap the timer for controls. Also
  -- drives the resize drag and the scrolling graph.
  f:SetScript("OnUpdate", function(self, el)
    if H.resizing then H:UpdateResize() end
    self.graphT = (self.graphT or 0) + el
    if self.graphT >= 0.05 then self.graphT = 0; H:DrawGraph() end
    self.hoverT = (self.hoverT or 0) + el
    if self.hoverT < 0.08 then return end
    self.hoverT = 0
    local menuOpen = _G.FarmSenseDropdownMenu and _G.FarmSenseDropdownMenu:IsShown()
    local over = self:IsMouseOver(4, -4, -4, 4) or menuOpen or false
    if over ~= H.hover then H.hover = over; H:Paint() end
  end)
  f:Hide()
end

-- ------------------------------------------------------------- resizing --
function H:StartResize()
  if ns.db.settings.hudLocked then return end
  local f = self.frame
  -- Re-anchor to the top-left so the HUD grows to the right and down.
  local scale = f:GetEffectiveScale()
  local left, top = f:GetLeft(), f:GetTop()
  if left and top then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  end
  local cx, cy = GetCursorPosition()
  self.resizing = {
    x = cx / scale, y = cy / scale,
    width = tonumber(ns.db.settings.hudWidth) or 256, lines = tonumber(ns.db.settings.hudFeedLines) or 2,
  }
end

function H:UpdateResize()
  local r, f = self.resizing, self.frame
  local scale = f:GetEffectiveScale()
  local cx, cy = GetCursorPosition()
  cx, cy = cx / scale, cy / scale
  local s = ns.db.settings
  local w = U.clamp(math.floor(r.width + (cx - r.x) + 0.5), MIN_W, MAX_W)
  local lines = U.clamp(r.lines + math.floor((r.y - cy) / 15 + 0.5), 0, 6)
  if w ~= s.hudWidth or lines ~= s.hudFeedLines then
    s.hudWidth, s.hudFeedLines = w, lines
    self:Layout(); self:Refresh(); self:RefreshFeed()
  end
end

function H:StopResize()
  if not self.resizing then return end
  self.resizing = nil
  local f = self.frame
  local left, top = f:GetLeft(), f:GetTop()
  if left and top then
    -- UIParent's height expressed in the HUD's own (scaled) units.
    local ph = (UIParent:GetHeight() or 0) * (UIParent:GetEffectiveScale() or 1) / (f:GetEffectiveScale() or 1)
    ns.db.settings.hudPos = { point = "TOPLEFT", x = left, y = top - ph }
  end
  ns.DB:Set("hudWidth", ns.db.settings.hudWidth)
end

-- ---------------------------------------------------------------- graph --
-- One gold/hour sample every GRAPH_STEP seconds; idle reads as zero.
function H:Sample()
  local g = self.graph
  if not g then return end
  local now = GetTime()
  if now - g.last < GRAPH_STEP then return end
  g.last = now
  local v = ns.Tracker:State() == "idle" and 0 or ns.Tracker:Rates().gph
  table.insert(g.samples, v)
  while #g.samples > GRAPH_POINTS + 1 do table.remove(g.samples, 1) end
end

function H:DrawGraph()
  local g, f = self.graph, self.frame
  if not (g and f) then return end
  local n = #g.samples
  local show = ns.db.settings.hudGraph ~= false and n >= 2
  if not show then
    for _, l in ipairs(g.lines) do l:Hide() end
    for _, t in ipairs(g.fills) do t:Hide() end
    return
  end
  local compact = ns.db.settings.hudCompact
  local left, right = 3, (self.width or f:GetWidth() or 256) - 1
  local bottom = 3
  local top = (f:GetHeight() or 100) - (compact and 4 or 22)
  local h = math.max(8, top - bottom)
  local hi = 0
  for i = 1, n do hi = math.max(hi, g.samples[i]) end
  local cur = ns.Tracker:State() == "idle" and 0 or ns.Tracker:Rates().gph
  hi = math.max(hi, cur)
  if hi <= 0 then hi = 1 end
  hi = hi * 1.2
  -- Points scroll left smoothly between samples; the newest point is live.
  local stepW = (right - left) / GRAPH_POINTS
  local frac = U.clamp((GetTime() - g.last) / GRAPH_STEP, 0, 1)
  local pts = {}
  for i = 1, n do
    pts[#pts + 1] = { right - (n - i + frac) * stepW, g.samples[i] }
  end
  pts[#pts + 1] = { right, cur }
  local useLine = f.CreateLine ~= nil
  local li = 0
  for i = 2, #pts do
    local a, b = pts[i - 1], pts[i]
    if b[1] > left then
      local ax, ay = a[1], a[2]
      if ax < left then
        local t = (left - ax) / (b[1] - ax)
        ax, ay = left, ay + (b[2] - ay) * t
      end
      local y1, y2 = bottom + ay / hi * h, bottom + b[2] / hi * h
      li = li + 1
      if useLine then
        local l = g.lines[li]
        if not l then l = f:CreateLine(nil, "BACKGROUND", nil, -5); l:SetThickness(1.5); g.lines[li] = l end
        l:SetStartPoint("BOTTOMLEFT", f, ax, y1)
        l:SetEndPoint("BOTTOMLEFT", f, b[1], y2)
        l:SetColorTexture(0.42, 0.59, 1, 0.30)
        l:Show()
      end
      local fill = g.fills[li]
      if not fill then fill = f:CreateTexture(nil, "BACKGROUND", nil, -6); g.fills[li] = fill end
      fill:ClearAllPoints()
      fill:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", ax, bottom)
      fill:SetSize(math.max(0.5, b[1] - ax), math.max(0.5, (y1 + y2) / 2 - bottom))
      W.Solid(fill, W.C.accent, 0.06)
      fill:Show()
    end
  end
  for i = li + 1, #g.lines do g.lines[i]:Hide() end
  for i = li + 1, #g.fills do g.fills[i]:Hide() end
end

-- Tooltip children still drag the HUD.
function H:PassDrag(child)
  child:RegisterForDrag("LeftButton")
  child:SetScript("OnDragStart", function() local f = H.frame; f:GetScript("OnDragStart")(f) end)
  child:SetScript("OnDragStop", function() local f = H.frame; f:GetScript("OnDragStop")(f) end)
end

function H:Paint()
  local f = self.frame
  local s = ns.db.settings
  local base = U.clamp(tonumber(s.hudBg) or 0.55, 0, 1)
  local a = self.hover and math.max(base, 0.88) or base
  W.Solid(f.bg, W.C.bg, a)
  W.Solid(f.top, { 1, 1, 1, 1 }, self.hover and 0.035 or 0)
  W.Box(f, nil, self.hover and W.C.border or nil)
  self.controls:SetShown(self.hover == true)
  self.grip:SetShown((self.hover == true or self.resizing == true) and not s.hudLocked)
  self.timer:SetShown(not self.hover)
  self.where:SetShown(not self.hover and not s.hudCompact)
  if s.hudCompact then self.xph:SetShown(not self.hover) else self.xph:Show() end
end

function H:ApplySettings()
  if not self.frame then return end
  local s = ns.db.settings
  local f = self.frame
  f:SetScale(tonumber(s.hudScale) or 1)
  f:SetAlpha(tonumber(s.hudAlpha) or 1)
  f:ClearAllPoints()
  local pos = s.hudPos
  if type(pos) == "table" and pos.point then f:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
  else f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -260, -200) end
  f:SetShown(s.hudShow ~= false)
  self.btnCompact:SetText(s.hudCompact and "+" or "-")
  self:Layout()
  self:Paint()
  self:Refresh()
  self:RefreshFeed()
end

-- Notices share one line: scan reminder, price alerts. The newest shows,
-- with "+n" when more are waiting. Clicking dismisses the one shown.
H.notices = {}
function H:SetNotice(key, text, onDismiss, tip)
  local cur = self.notices[key]
  if text then
    if cur and cur.text == text then return end
    self.notices[key] = { text = text, dismiss = onDismiss, tip = tip, at = (cur and cur.at) or GetTime() }
  else
    if not cur then return end
    self.notices[key] = nil
  end
  self:ShowNotice()
end

function H:TopNotice()
  local best, bk, n = nil, nil, 0
  for k, v in pairs(self.notices) do
    n = n + 1
    if not best or v.at > best.at then best, bk = v, k end
  end
  return best, bk, n
end

function H:ShowNotice()
  local top, _, n = self:TopNotice()
  local text = top and (top.text .. (n > 1 and ("  |cff767d8a+%d|r"):format(n - 1) or "")) or nil
  if text == self.noticeText then return end
  self.noticeText = text
  if self.frame then self:Layout() end
end

function H:Layout()
  local f = self.frame
  local s = ns.db.settings
  local compact = s.hudCompact
  local full = U.clamp(tonumber(s.hudWidth) or 256, MIN_W, MAX_W)
  local width = compact and math.max(MIN_W, full - 36) or full
  local lines = U.clamp(tonumber(s.hudFeedLines) or 2, 0, 6)
  f:SetWidth(width)
  self.width = width
  for _, w in ipairs({ self.dot, self.state, self.where, self.timer, self.controls, self.gph, self.gphUnit, self.xph, self.xphUnit,
                       self.breakdown, self.counts, self.nav, self.arrow, self.xpBar, self.xpText, self.rateHit, self.notice }) do w:ClearAllPoints() end
  local y
  if compact then
    -- One line: dot  2g 41s/h  18.2k            12:34
    self.dot:SetPoint("TOPLEFT", PAD, -12)
    W.Font(self.gph, 15, "numBold")
    self.gph:SetPoint("LEFT", self.dot, "RIGHT", 7, 0)
    self.gphUnit:SetPoint("BOTTOMLEFT", self.gph, "BOTTOMRIGHT", 1, 1)
    W.Font(self.xph, 12, "numBold")
    self.xph:SetPoint("LEFT", self.gphUnit, "RIGHT", 10, 0)
    self.xph:SetJustifyH("LEFT")
    self.timer:SetPoint("TOPRIGHT", -PAD, -8)
    self.controls:SetPoint("TOPRIGHT", -6, -6)
    self.rateHit:SetPoint("TOPLEFT", 0, 0); self.rateHit:SetPoint("TOPRIGHT", -80, 0); self.rateHit:SetHeight(26)
    for _, w in ipairs({ self.state, self.where, self.xphUnit, self.breakdown, self.counts }) do w:Hide() end
    y = -28
    if self.navShown then
      self.arrow:SetPoint("TOPLEFT", PAD - 3, y + 1)
      self.nav:SetPoint("TOPLEFT", PAD + 16, y - 1)
      self.nav:SetWidth(width - 2 * PAD - 16)
      y = y - 16
    end
  else
    self.dot:SetPoint("TOPLEFT", PAD, -10)
    self.state:SetPoint("LEFT", self.dot, "RIGHT", 6, 0)
    self.where:SetPoint("LEFT", self.state, "RIGHT", 6, 0)
    self.where:SetWidth(width - 146)
    self.timer:SetPoint("TOPRIGHT", -PAD, -6)
    self.controls:SetPoint("TOPRIGHT", -6, -4)
    for _, w in ipairs({ self.state, self.xphUnit, self.breakdown, self.counts }) do w:Show() end
    W.Font(self.gph, 22, "numBold")
    self.gph:SetPoint("TOPLEFT", PAD, -24)
    self.gphUnit:SetPoint("BOTTOMLEFT", self.gph, "BOTTOMRIGHT", 2, 2)
    W.Font(self.xph, 15, "numBold")
    self.xph:SetJustifyH("RIGHT")
    self.xph:SetPoint("TOPRIGHT", -PAD, -26)
    self.xphUnit:SetPoint("TOPRIGHT", self.xph, "BOTTOMRIGHT", 0, -1)
    self.rateHit:SetPoint("TOPLEFT", 0, -22); self.rateHit:SetPoint("TOPRIGHT", 0, -22); self.rateHit:SetHeight(30)
    self.breakdown:SetPoint("TOPLEFT", PAD, -54)
    self.breakdown:SetWidth(width - 2 * PAD)
    self.counts:SetPoint("TOPLEFT", PAD, -68)
    self.counts:SetWidth(width - 2 * PAD)
    y = -84
    if self.navShown then
      self.arrow:SetPoint("TOPLEFT", PAD - 3, y + 1)
      self.nav:SetPoint("TOPLEFT", PAD + 16, y - 1)
      self.nav:SetWidth(width - 2 * PAD - 16)
      y = y - 17
    end
  end
  if self.noticeText then
    self.notice.text:SetText(self.noticeText)
    self.notice:SetPoint("TOPLEFT", PAD, y - 1)
    self.notice:SetWidth(width - 2 * PAD)
    self.notice:Show()
    y = y - 16
  else
    self.notice:Hide()
  end
  self.feedTop = y - (lines > 0 and 3 or 0)
  for i, line in ipairs(self.feed) do
    line:ClearAllPoints()
    line:SetWidth(width - 2 * PAD)
    line:SetPoint("TOPLEFT", PAD, self.feedTop - (i - 1) * 15)
    if i > lines then line:Hide() end
  end
  y = self.feedTop - lines * 15
  if compact then
    self.xpText:Hide()
    f:SetHeight(-y + 6)
  else
    self.xpText:Show()
    self.xpText:SetPoint("TOPRIGHT", -PAD, y - 3)
    f:SetHeight(-y + 17)
  end
  self.xpBar:SetWidth(width - 2)
  self.xpBar:SetPoint("BOTTOMLEFT", 2, 0)
end

-- --------------------------------------------------------------- refresh --
function H:Refresh()
  local f = self.frame
  if not f or not f:IsShown() then return end
  local T = ns.Tracker
  local seg = T:Seg()
  local state = T:State()
  local st = STATE[state] or STATE.idle
  local col = st[2]
  self.state:SetText(st[1])
  self.state:SetTextColor(col[1], col[2], col[3])
  local blink = state == "record" and (math.floor(GetTime() * 2) % 2 == 0)
  W.Solid(self.dot, col, blink and 0.3 or 1)
  W.Solid(f.edge, col, state == "idle" and 0.35 or 0.9)
  local farm = seg and seg.farm and ns.Routes:Get(seg.farm)
  self.where:SetText(farm and farm.name or (seg and seg.zone) or "")

  local r = T:Rates()
  local running = seg and seg.start
  self.timer:SetText(running and U.duration(r.sec, true) or "")
  self.gph:SetText(U.money(r.gph, true))
  local maxed = C.Level() >= C.MaxLevel()
  self.xph:SetText(U.number(maxed and r.kph or r.xph))
  self.xphUnit:SetText(maxed and "KILLS/H" or "XP/H")

  local dim = hexOf(W.C.muted)
  if state == "idle" then
    self.breakdown:SetText("Waiting for your first loot, coin or XP.")
    self.counts:SetText(("|cff%sRates reset after %d min without gains.|r"):format(dim, ns.db.settings.idleMinutes or 3))
  else
    if (r.gear or 0) > 0 and not ns.Prices:GearInRates() then
      self.breakdown:SetText(("|cff%scoin|r %s   |cff%sitems|r %s   |cff%sgear|r %s"):format(
        dim, U.money(r.coin, true), dim, U.money(r.items, true), hexOf(W.C.violet), U.money(r.gear, true)))
    else
      self.breakdown:SetText(("|cff%scoin|r %s   |cff%sitems|r %s   |cff%stotal|r %s"):format(
        dim, U.money(r.coin, true), dim, U.money(r.items, true), dim, U.money(r.earned, true)))
    end
    local itemCount, nodes = 0, 0
    for _, n in pairs(seg.items) do itemCount = itemCount + n end
    for _, n in pairs(seg.nodes) do nodes = nodes + n end
    local parts = { U.number(seg.kills) .. " |cff" .. dim .. "kills|r", U.number(itemCount) .. " |cff" .. dim .. "items|r" }
    if seg.ppA > 0 then parts[#parts + 1] = ("|cff%s%d/%d|r |cff%spicks|r"):format(hexOf(W.C.violet), seg.ppS, seg.ppA, dim) end
    if nodes > 0 then parts[#parts + 1] = nodes .. " |cff" .. dim .. "nodes|r" end
    if seg.loops > 0 then parts[#parts + 1] = seg.loops .. " |cff" .. dim .. (seg.loops == 1 and "loop|r" or "loops|r") end
    self.counts:SetText(table.concat(parts, "   "))
  end

  -- Navigation / recording line.
  local navText
  local nav = ns.Navigation:Status()
  if nav then
    navText = ("Point %d/%d  ·  %s"):format(nav.index, nav.total, nav.dist and (math.floor(nav.dist) .. " yd") or "?")
    local via = ns.NavBridge:Using()
    if via then navText = navText .. "  ·  " .. via end
    if nav.bearing then self.arrow:SetRotation(nav.bearing - C.PlayerFacing()); self.arrow:Show() else self.arrow:Hide() end
  elseif state == "record" then
    navText = ("|cff%sRecording|r  ·  %d points"):format(hexOf(W.C.red), #ns.Recorder:LivePoints())
    self.arrow:Hide()
  else
    self.arrow:Hide()
  end
  local show = navText ~= nil
  if show ~= self.navShown then self.navShown = show; self:Layout() end
  self.nav:SetText(navText or "")
  self.nav:SetShown(show)

  -- Controls.
  local farming = T:IsFarming()
  self.btnStart:SetText(farming and seg.kind == "farm" and "Stop" or "Start")
  self.btnStart:SetEnabled(not T:IsRecording())
  self.btnRecord:SetText(T:IsRecording() and "Stop" or "Rec")
  self.btnRecord:SetEnabled(not (farming and seg.kind == "farm"))
  self.btnPause:SetText(seg and seg.pausedAt and "Resume" or "Pause")
  self.btnPause:SetEnabled(farming)

  -- XP.
  local xp, max = C.XP(), C.XPMax()
  if maxed or max <= 0 then
    self.xpBar:SetValue(0)
    self.xpText:SetText("LEVEL " .. C.Level())
  else
    self.xpBar:SetValue(xp / max, C.RestedXP() / max)
    local eta = r.xph > 0 and ((max - xp) / r.xph * 3600) or nil
    self.xpText:SetText(("L%d  %s%s"):format(C.Level(), U.pct(xp / max), eta and ("  ·  " .. U.duration(eta) .. " to level") or ""))
  end
end

-- Loot log: newest pickups, fading out after hudFeedFade seconds.
function H:RefreshFeed()
  if not self.frame or not self.frame:IsShown() then return end
  local s = ns.db.settings
  local lines = U.clamp(tonumber(s.hudFeedLines) or 2, 0, 6)
  local fade = tonumber(s.hudFeedFade) or 25
  local minQ = tonumber(s.hudFeedMinQuality) or 0
  local now = U.now()
  local entries, feed = {}, ns.db.feed
  for i = #feed, 1, -1 do
    local e = feed[i]
    if fade > 0 and now - e.t > fade then break end
    local q = e.id and (ns.Items:Get(e.id).quality or 1) or 1
    if not e.id or q >= minQ then
      local last = entries[#entries]
      if last and e.id and last.id == e.id and last.src == e.src and math.abs(last.t - e.t) <= 5 then
        last.n, last.value = last.n + e.n, (last.value or 0) + (e.value or 0)
      elseif last and e.coin and last.coin and last.src == e.src and math.abs(last.t - e.t) <= 5 then
        last.coin = last.coin + e.coin
      else
        if #entries >= lines then break end
        entries[#entries + 1] = { id = e.id, n = e.n, coin = e.coin, src = e.src, value = e.value, t = e.t }
      end
    end
  end
  for i = 1, lines do
    local line, e = self.feed[i], entries[i]
    if e then
      line.entry = e
      local tag = SRC[e.src] and ("  |cff" .. hexOf(SRC[e.src][2]) .. SRC[e.src][1] .. "|r") or ""
      if e.coin then
        line.icon:SetTexture(COIN_ICON)
        line.text:SetText(U.money(e.coin) .. tag)
        line.value:SetText("")
      else
        line.icon:SetTexture(ns.Items:Icon(e.id))
        local count = e.n > 1 and (e.n .. "x ") or ""
        line.text:SetText(count .. ns.Items:Colored(e.id, true) .. tag)
        line.value:SetText((e.value or 0) > 0 and U.money(e.value, true) or "")
      end
      local age = now - e.t
      line:SetAlpha((fade > 0 and age > fade - 4) and math.max(0.15, (fade - age) / 4) or 1)
      line:Show()
    else
      line.entry = nil
      line:Hide()
    end
  end
end

-- ------------------------------------------------------------- actions ---
function H:ToggleFarm()
  local T = ns.Tracker
  if T:IsFarming() then T:Stop() else T:Start("farm", { farm = ns.db.settings.lastFarm or nil }) end
end

function H:ToggleRecord()
  local T = ns.Tracker
  if T:IsRecording() then T:Stop() else T:Start("record") end
end

function H:TogglePause()
  local T = ns.Tracker
  local seg = T:Seg()
  if seg and seg.pausedAt then T:Resume() else T:Pause() end
end

function H:RateTip()
  local r = ns.Tracker:Rates()
  local seg = ns.Tracker:Seg()
  local lines = {
    { "Coin per hour", U.money(r.coinph, true) },
    { "Items per hour", U.money(r.itemsph, true) },
    { "Kills per hour", U.number(r.kph) },
    { "Active time", U.duration(r.sec) },
  }
  if seg and seg.ppA > 0 then lines[#lines + 1] = { "Pickpocket", ("%d of %d (%s)"):format(seg.ppS, seg.ppA, U.pct(seg.ppS / seg.ppA)) } end
  lines[#lines + 1] = " "
  local mode = ns.db.settings.valueMode
  lines[#lines + 1] = mode == "vendor" and "Items valued at vendor price."
    or (mode == "auction" and "Items valued at Auctionator price (after cut)." or "Items valued at the better of vendor and Auctionator (after cut).")
  lines[#lines + 1] = ("Rates reset after %d min idle. Right-click for options."):format(ns.db.settings.idleMinutes or 3)
  return "Current rates", lines
end

function H:Menu()
  local s = ns.db.settings
  W.ShowMenu(self.controls:IsShown() and self.controls or self.frame, {
    { "lock", s.hudLocked and "Unlock position" or "Lock position" },
    { "compact", s.hudCompact and "Full size" or "Compact" },
    { "reset", "Reset live rates" },
    { "settings", "HUD settings..." },
    { "hide", "Hide HUD" },
  }, function(v)
    if v == "lock" then ns.DB:Set("hudLocked", not s.hudLocked)
    elseif v == "compact" then ns.DB:Set("hudCompact", not s.hudCompact)
    elseif v == "reset" then ns.Tracker:ResetLive()
    elseif v == "settings" then ns.Main:Open("settings")
    elseif v == "hide" then ns.DB:Set("hudShow", false) end
  end)
end

function H:Toggle() ns.DB:Set("hudShow", not (ns.db.settings.hudShow ~= false)) end
