-- FarmSense: UI kit. Flat dark theme, 1px borders, no Blizzard templates
-- (so it looks the same under any UI pack and never taints).
local ADDON, ns = ...
local U = ns.Util
local W = ns:Module("Widgets")

-- HapiTech palette (hapitech.dev): charcoal panels, soft blue accent,
-- violet secondary, green for "live". Gold stays for money.
local function hex(h, a)
  return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a or 1 }
end
W.hex = hex
W.C = {
  bg = hex("0c0e12", 0.97), panel = hex("11141a"), raised = hex("161a21"), hover = hex("1c212a"),
  border = { 1, 1, 1, 0.08 }, borderHi = { 1, 1, 1, 0.16 },
  text = hex("eceef2"), dim = hex("a8aeb9"), muted = hex("767d8a"),
  accent = hex("6b97ff"), accentInk = hex("8eb0ff"), violet = hex("a78bfa"),
  gold = hex("f2c45a"), teal = hex("6b97ff"), green = hex("22c55e"), red = hex("f87171"),
  purple = hex("a78bfa"), blue = hex("6b97ff"), orange = hex("f59e5b"),
}
local MEDIA = "Interface\\AddOns\\FarmSense\\Media\\"
W.FONT = {
  title = MEDIA .. "Geist-SemiBold.ttf", body = MEDIA .. "Geist-Medium.ttf", light = MEDIA .. "Geist-Regular.ttf",
  num = MEDIA .. "GeistMono-Medium.ttf", numBold = MEDIA .. "GeistMono-SemiBold.ttf",
}
W.WHITE = "Interface\\Buttons\\WHITE8x8"

function W.Solid(tex, c, a)
  if tex.SetColorTexture then tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
  else tex:SetTexture(W.WHITE); tex:SetVertexColor(c[1], c[2], c[3], a or c[4] or 1) end
end

function W.Font(fs, size, kind, flags)
  pcall(fs.SetFont, fs, W.FONT[kind or "body"] or W.FONT.body, size or 12, flags or "")
  if not fs:GetFont() and fs.SetFontObject then fs:SetFontObject(_G.GameFontHighlightSmall) end
  if fs.SetShadowOffset then fs:SetShadowOffset(1, -1); fs:SetShadowColor(0, 0, 0, 0.8) end
end

-- Shrink a font string until it fits maxWidth (never below minSize).
function W.Fit(fs, maxWidth, size, minSize, kind)
  if not maxWidth or maxWidth <= 0 then return end
  local sz = size
  W.Font(fs, sz, kind)
  while sz > (minSize or 8) and (fs:GetStringWidth() or 0) > maxWidth do
    sz = sz - 1
    W.Font(fs, sz, kind)
  end
end

function W.Label(parent, text, size, color, kind, layer)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY")
  W.Font(fs, size or 12, kind)
  local c = color or W.C.text
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  fs:SetJustifyH("LEFT")
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  fs:SetText(text or "")
  return fs
end

-- Background + 1px border on any frame. Returns the frame.
function W.Box(f, bg, border)
  if not f.fsBg then
    f.fsBg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    f.fsBg:SetAllPoints(f)
    f.fsEdge = {}
    for i = 1, 4 do f.fsEdge[i] = f:CreateTexture(nil, "BORDER", nil, -7) end
    local e = f.fsEdge
    e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT"); e[1]:SetHeight(1)
    e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetHeight(1)
    e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT"); e[3]:SetWidth(1)
    e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetWidth(1)
  end
  if bg then W.Solid(f.fsBg, bg); f.fsBg:Show() else f.fsBg:Hide() end
  for i = 1, 4 do
    if border then W.Solid(f.fsEdge[i], border); f.fsEdge[i]:Show() else f.fsEdge[i]:Hide() end
  end
  return f
end

function W.Panel(parent, w, h, bg, border)
  local f = CreateFrame("Frame", nil, parent)
  if w then f:SetSize(w, h) end
  W.Box(f, bg or W.C.panel, border or W.C.border)
  return f
end

function W.Divider(parent, w, color)
  local t = parent:CreateTexture(nil, "ARTWORK")
  W.Solid(t, color or W.C.border)
  t:SetSize(w or 100, 1)
  return t
end

-- ----------------------------------------------------------------- tips --
function W.Tip(owner, title, lines, anchor)
  if not GameTooltip then return end
  GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
  GameTooltip:AddLine(title, 1, 0.82, 0.3)
  for _, l in ipairs(lines or {}) do
    if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 0.8, 0.82, 0.86, 1, 1, 1)
    else GameTooltip:AddLine(l, 0.85, 0.87, 0.9, true) end
  end
  GameTooltip:Show()
end

function W.ItemTip(owner, id)
  if not (GameTooltip and id) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  local ok = pcall(GameTooltip.SetItemByID, GameTooltip, id)
  if not ok then
    local link = ns.Items:Link(id)
    if link then pcall(GameTooltip.SetHyperlink, GameTooltip, link) else GameTooltip:AddLine(ns.Items:Name(id)) end
  end
  GameTooltip:Show()
end

function W.HideTip() if GameTooltip then GameTooltip:Hide() end end

-- Attach a simple tooltip to a frame: fn(frame) returns title, lines.
function W.OnTip(f, fn)
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(self) local title, lines = fn(self); if title then W.Tip(self, title, lines) end end)
  f:SetScript("OnLeave", W.HideTip)
end

-- -------------------------------------------------------------- buttons --
local STYLES = {
  normal = { bg = W.C.raised, hover = W.C.hover, border = W.C.borderHi, text = W.C.text },
  primary = { bg = W.hex("4f7ef0"), hover = W.hex("6b97ff"), border = W.hex("8eb0ff", 0.6), text = { 1, 1, 1, 1 } },
  danger = { bg = W.hex("3a1517"), hover = W.hex("552023"), border = W.hex("f87171", 0.45), text = W.hex("fecaca") },
  ghost = { bg = nil, hover = W.C.hover, border = nil, text = W.C.dim },
  record = { bg = W.hex("2a1416"), hover = W.hex("43191c"), border = W.hex("f87171", 0.5), text = W.hex("fecaca") },
}
W.STYLES = STYLES

function W.Button(parent, text, w, h, onClick, style)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 90, h or 22)
  b.fontSize = (h and h < 20) and 10 or 11
  b.label = W.Label(b, text, b.fontSize, nil, "body")
  b.label:SetPoint("CENTER", 0, 0)
  b.label:SetJustifyH("CENTER")
  -- Labels shrink to fit the button instead of spilling over its edges.
  function b:Fit()
    local bw = self:GetWidth() or 0
    if bw >= 24 then W.Fit(self.label, bw - 10, self.fontSize, 8, "body") end
  end
  function b:SetStyle(st)
    self.style = STYLES[st] or STYLES.normal
    W.Box(self, self.style.bg, self.style.border)
    local c = self.style.text
    self.label:SetTextColor(c[1], c[2], c[3], 1)
  end
  function b:SetText(t) self.label:SetText(t); self:Fit() end
  function b:GetText() return self.label:GetText() end
  function b:SetActive(on)
    self.active = on
    if on then W.Box(self, W.C.hover, W.C.accent) else self:SetStyle(self.styleName) end
  end
  b.styleName = style or "normal"
  b:SetStyle(b.styleName)
  b:SetScript("OnEnter", function(self)
    if self.disabled then return end
    if not self.active then W.Box(self, self.style.hover or W.C.hover, self.style.border or W.C.borderHi) end
    if self.tip then W.Tip(self, self.tip[1], self.tip[2], "ANCHOR_TOP") end
  end)
  b:SetScript("OnLeave", function(self)
    if not self.active then self:SetStyle(self.styleName) end
    W.HideTip()
  end)
  b:SetScript("OnClick", function(self, button)
    if self.disabled then return end
    if onClick then onClick(self, button) end
  end)
  function b:SetEnabled(on)
    self.disabled = not on
    self:SetAlpha(on and 1 or 0.45)
  end
  function b:SetTip(title, lines) self.tip = { title, lines } end
  b:Fit()
  return b
end

-- Small square icon button using a texture.
function W.IconButton(parent, texture, size, onClick, tipTitle, tipLines)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size or 18, size or 18)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints(b)
  b.icon:SetTexture(texture)
  b.icon:SetVertexColor(0.8, 0.82, 0.86)
  b:SetScript("OnEnter", function(self)
    self.icon:SetVertexColor(1, 1, 1)
    if tipTitle then W.Tip(self, tipTitle, tipLines, "ANCHOR_TOP") end
  end)
  b:SetScript("OnLeave", function(self) self.icon:SetVertexColor(0.8, 0.82, 0.86); W.HideTip() end)
  b:SetScript("OnClick", function(self, btn) if onClick then onClick(self, btn) end end)
  return b
end

-- Segmented control: items = { {key, label}, ... }
function W.Segments(parent, items, onSelect, h, minW)
  local f = CreateFrame("Frame", nil, parent)
  f.buttons = {}
  local x = 0
  for _, it in ipairs(items) do
    local b = W.Button(f, it.label or it[2], 10, h or 20, function() f:Select(it.key or it[1], true) end, "ghost")
    local w = math.max(minW or 0, (b.label:GetStringWidth() or 40) + 18)
    b:SetWidth(w)
    b:Fit()
    b:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + w + 2
    b.key = it.key or it[1]
    f.buttons[#f.buttons + 1] = b
  end
  f:SetSize(math.max(x - 2, 1), h or 20)
  function f:Select(key, fire)
    self.value = key
    for _, b in ipairs(self.buttons) do b:SetActive(b.key == key) end
    if fire and onSelect then onSelect(key) end
  end
  return f
end

-- --------------------------------------------------------------- toggles --
function W.Toggle(parent, label, get, set, tip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(260, 20)
  b.box = CreateFrame("Frame", nil, b)
  b.box:SetSize(14, 14)
  b.box:SetPoint("LEFT", 0, 0)
  W.Box(b.box, W.C.bg, W.C.borderHi)
  b.check = b.box:CreateTexture(nil, "ARTWORK")
  b.check:SetPoint("TOPLEFT", 3, -3); b.check:SetPoint("BOTTOMRIGHT", -3, 3)
  W.Solid(b.check, W.C.accent)
  b.label = W.Label(b, label, 12, W.C.text)
  b.label:SetPoint("LEFT", b.box, "RIGHT", 8, 0)
  function b:Refresh() self.check:SetShown(get() and true or false) end
  b:SetScript("OnClick", function(self) set(not get()); self:Refresh() end)
  if tip then
    b:SetScript("OnEnter", function(self) W.Tip(self, label, { tip }) end)
    b:SetScript("OnLeave", W.HideTip)
  end
  b:Refresh()
  return b
end

-- Horizontal slider with value label.
function W.Slider(parent, label, minV, maxV, step, get, set, fmt, width)
  local f = CreateFrame("Frame", nil, parent)
  width = width or 260
  f:SetSize(width, 36)
  f.label = W.Label(f, label, 12, W.C.text)
  f.label:SetPoint("TOPLEFT", 0, 0)
  f.value = W.Label(f, "", 12, W.C.accentInk, "num")
  f.value:SetPoint("TOPRIGHT", 0, 0)
  f.value:SetJustifyH("RIGHT")
  local track = CreateFrame("Button", nil, f)
  track:SetSize(width, 10)
  track:SetPoint("BOTTOMLEFT", 0, 4)
  W.Box(track, W.C.bg, W.C.border)
  local fill = track:CreateTexture(nil, "ARTWORK")
  fill:SetPoint("LEFT", 1, 0)
  fill:SetHeight(8)
  W.Solid(fill, W.C.accent, 0.8)
  local function show(v)
    local pct = (v - minV) / (maxV - minV)
    fill:SetWidth(math.max(1, (width - 2) * U.clamp(pct, 0, 1)))
    f.value:SetText(fmt and fmt(v) or tostring(v))
  end
  local function fromCursor()
    local x = GetCursorPosition() / (track:GetEffectiveScale() or 1)
    local left = track:GetLeft() or 0
    local pct = U.clamp((x - left) / width, 0, 1)
    local v = minV + pct * (maxV - minV)
    v = math.floor(v / step + 0.5) * step
    if step < 1 then v = U.round(v, 2) end
    return v
  end
  track:SetScript("OnMouseDown", function(self)
    self.dragging = true
    local v = fromCursor(); set(v); show(v)
  end)
  track:SetScript("OnMouseUp", function(self) self.dragging = false end)
  track:SetScript("OnUpdate", function(self)
    if self.dragging then local v = fromCursor(); if v ~= get() then set(v); show(v) end end
  end)
  function f:Refresh() show(get()) end
  f:Refresh()
  return f
end

-- ----------------------------------------------------------------- input --
function W.Input(parent, w, h, placeholder, onChange, multiline)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(w, h or 22)
  W.Box(holder, W.C.bg, W.C.border)
  local e
  if multiline then
    local sf = CreateFrame("ScrollFrame", nil, holder)
    sf:SetPoint("TOPLEFT", 6, -6); sf:SetPoint("BOTTOMRIGHT", -6, 6)
    e = CreateFrame("EditBox", nil, sf)
    e:SetMultiLine(true)
    e:SetWidth(w - 12)
    sf:SetScrollChild(e)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, d)
      local cur, max = self:GetVerticalScroll(), self:GetVerticalScrollRange()
      self:SetVerticalScroll(U.clamp(cur - d * 30, 0, max))
    end)
    holder:SetScript("OnMouseDown", function() e:SetFocus() end)
    holder:EnableMouse(true)
  else
    e = CreateFrame("EditBox", nil, holder)
    e:SetPoint("TOPLEFT", 6, 0); e:SetPoint("BOTTOMRIGHT", -6, 0)
  end
  e:SetAutoFocus(false)
  e:SetFontObject(_G.ChatFontNormal or _G.GameFontHighlight)
  if e.SetFont then pcall(e.SetFont, e, W.FONT.body, 12, "") end
  e:SetTextColor(0.92, 0.93, 0.95)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  if not multiline then e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end) end
  holder.placeholder = W.Label(holder, placeholder or "", 12, W.C.muted)
  holder.placeholder:SetPoint("LEFT", 7, 0)
  if multiline then holder.placeholder:ClearAllPoints(); holder.placeholder:SetPoint("TOPLEFT", 7, -7) end
  e:SetScript("OnTextChanged", function(self, user)
    local t = self:GetText() or ""
    holder.placeholder:SetShown(t == "")
    if user and onChange then onChange(t) end
  end)
  e:SetScript("OnEditFocusGained", function() W.Box(holder, W.C.bg, W.C.accent) end)
  e:SetScript("OnEditFocusLost", function() W.Box(holder, W.C.bg, W.C.border) end)
  holder.edit = e
  function holder:SetText(t) e:SetText(t or ""); self.placeholder:SetShown((t or "") == "") end
  function holder:GetText() return e:GetText() or "" end
  return holder
end

-- -------------------------------------------------------------- dropdown --
local menu
local function getMenu()
  if menu then return menu end
  menu = CreateFrame("Frame", "FarmSenseDropdownMenu", UIParent)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetClampedToScreen(true)
  W.Box(menu, W.C.raised, W.C.borderHi)
  menu.rows = {}
  menu:Hide()
  menu:EnableMouse(true)
  local catcher = CreateFrame("Button", nil, UIParent)
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameStrata("FULLSCREEN")
  catcher:SetScript("OnClick", function() menu:Hide() end)
  catcher:Hide()
  menu:SetScript("OnShow", function() catcher:Show() end)
  menu:SetScript("OnHide", function() catcher:Hide() end)
  return menu
end

-- Show a popup menu under `owner`: items = { {value, label}, ... }.
function W.ShowMenu(owner, items, onPick, current)
  local m = getMenu()
  local width = math.max(owner:GetWidth() or 120, 120)
  for i, it in ipairs(items) do
    local r = m.rows[i]
    if not r then
      r = CreateFrame("Button", nil, m)
      r:SetHeight(20)
      r.label = W.Label(r, "", 12)
      r.label:SetPoint("LEFT", 8, 0)
      r.hl = r:CreateTexture(nil, "BACKGROUND")
      r.hl:SetAllPoints(r)
      W.Solid(r.hl, W.C.hover)
      r.hl:Hide()
      r:SetScript("OnEnter", function(self) self.hl:Show() end)
      r:SetScript("OnLeave", function(self) self.hl:Hide() end)
      m.rows[i] = r
    end
    r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 20)
    r:SetPoint("RIGHT", m, "RIGHT", -1, 0)
    r.label:SetText(it[2])
    local c = (it[1] == current) and W.C.accentInk or W.C.text
    r.label:SetTextColor(c[1], c[2], c[3])
    width = math.max(width, (r.label:GetStringWidth() or 0) + 24)
    r:SetScript("OnClick", function() m:Hide(); onPick(it[1]) end)
    r:Show()
  end
  for i = #items + 1, #m.rows do m.rows[i]:Hide() end
  m:SetSize(width, #items * 20 + 2)
  m:ClearAllPoints()
  m:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  m:Show()
end

-- Dropdown button. items may be a function returning the list.
function W.Dropdown(parent, w, items, get, set, prefix)
  local b = W.Button(parent, "", w, 22, nil, "normal")
  b.label:ClearAllPoints()
  b.label:SetPoint("LEFT", 8, 0)
  b.label:SetPoint("RIGHT", -18, 0)
  b.label:SetJustifyH("LEFT")
  b.arrow = W.Label(b, "v", 10, W.C.dim)
  b.arrow:SetPoint("RIGHT", -7, 0)
  local function list() return type(items) == "function" and items() or items end
  function b:Refresh()
    local v = get()
    for _, it in ipairs(list()) do if it[1] == v then self:SetText((prefix or "") .. it[2]); return end end
    self:SetText((prefix or "") .. tostring(v or "-"))
  end
  b:SetScript("OnClick", function(self)
    W.ShowMenu(self, list(), function(v) set(v); self:Refresh() end, get())
  end)
  b:Refresh()
  return b
end

-- ------------------------------------------------------------------ bars --
function W.Bar(parent, w, h, color, bg)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints(f)
  W.Solid(f.bg, bg or { 1, 1, 1, 0.06 })
  f.fill = f:CreateTexture(nil, "ARTWORK")
  f.fill:SetPoint("TOPLEFT"); f.fill:SetPoint("BOTTOMLEFT")
  W.Solid(f.fill, color or W.C.accent)
  f.extra = f:CreateTexture(nil, "ARTWORK", nil, -1)
  f.extra:SetPoint("TOPLEFT", f.fill, "TOPRIGHT"); f.extra:SetPoint("BOTTOMLEFT", f.fill, "BOTTOMRIGHT")
  W.Solid(f.extra, W.C.blue, 0.35)
  f.extra:Hide()
  function f:SetValue(v, extra)
    local width = self:GetWidth() or w
    v = U.clamp(v or 0, 0, 1)
    self.fill:SetWidth(math.max(0.01, width * v))
    self.fill:SetShown(v > 0)
    if extra and extra > 0 then
      self.extra:SetWidth(math.max(0.01, width * U.clamp(extra, 0, 1 - v)))
      self.extra:Show()
    else self.extra:Hide() end
  end
  function f:SetColor(c) W.Solid(self.fill, c) end
  f:SetValue(0)
  return f
end

-- Item icon with quality border and tooltip.
function W.ItemIcon(parent, size)
  local f = CreateFrame("Button", nil, parent)
  f:SetSize(size or 18, size or 18)
  W.Box(f, W.C.bg, W.C.border)
  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetPoint("TOPLEFT", 1, -1); f.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  function f:SetItem(id)
    self.id = id
    if not id then self.tex:SetTexture(nil); return end
    local it = ns.Items:Get(id)
    self.tex:SetTexture(it and it.icon or ns.Items.QUESTION)
    local q = it and it.quality or 1
    local hex = U.qualityHex(q)
    local r, g, b = tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
    W.Box(self, W.C.bg, (q and q >= 2) and { r, g, b, 0.9 } or W.C.border)
  end
  function f:SetIcon(tex) self.id = nil; self.tex:SetTexture(tex); W.Box(self, W.C.bg, W.C.border) end
  f:SetScript("OnEnter", function(self) if self.id then W.ItemTip(self, self.id) end end)
  f:SetScript("OnLeave", W.HideTip)
  return f
end

-- --------------------------------------------------------------- cards ---
-- KPI card: title, big value, sub line (e.g. change vs previous period).
function W.Card(parent, w, h, title, color)
  local f = W.Panel(parent, w, h or 64, W.C.raised, W.C.border)
  f.accent = f:CreateTexture(nil, "ARTWORK")
  f.accent:SetPoint("TOPLEFT", 1, -1); f.accent:SetPoint("BOTTOMLEFT", 1, 1)
  f.accent:SetWidth(2)
  W.Solid(f.accent, color or W.C.accent)
  f.title = W.Label(f, (title or ""):upper(), 9, W.C.muted, "title")
  f.title:SetPoint("TOPLEFT", 10, -8)
  f.value = W.Label(f, "-", 19, color or W.C.text, "num")
  f.value:SetPoint("TOPLEFT", 10, -22)
  f.sub = W.Label(f, "", 11, W.C.dim)
  f.sub:SetPoint("BOTTOMLEFT", 10, 8)
  f.sub:SetPoint("RIGHT", -8, 0)
  function f:Set(value, sub)
    self.value:SetText(value or "-")
    W.Fit(self.value, (self:GetWidth() or w) - 18, 19, 11, "num")
    self.sub:SetText(sub or "")
  end
  return f
end

-- Section heading with an optional right-side note.
function W.Heading(parent, text, note)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(100, 18)
  f.text = W.Label(f, text, 12, W.C.text, "title")
  f.text:SetPoint("LEFT", 0, 0)
  f.note = W.Label(f, note or "", 11, W.C.muted)
  f.note:SetPoint("RIGHT", 0, 0)
  f.note:SetJustifyH("RIGHT")
  return f
end

-- --------------------------------------------------------- scroll area ---
-- Vertically scrolling content frame for long forms (Settings/Help).
function W.Scroll(parent, w, h)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  sf:SetSize(w, h)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(w - 12, 10)
  sf:SetScrollChild(content)
  sf:EnableMouseWheel(true)
  local bar = CreateFrame("Frame", nil, sf)
  bar:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 0, 0)
  bar:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 0, 0)
  bar:SetWidth(4)
  W.Box(bar, { 1, 1, 1, 0.04 })
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetWidth(4)
  W.Solid(thumb, W.C.borderHi)
  local function update()
    local range = sf:GetVerticalScrollRange() or 0
    local hgt = sf:GetHeight() or h
    if range <= 0 then bar:Hide(); return end
    bar:Show()
    local th = math.max(20, hgt * hgt / (hgt + range))
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOP", bar, "TOP", 0, -((hgt - th) * (sf:GetVerticalScroll() / range)))
  end
  sf:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(U.clamp(self:GetVerticalScroll() - d * 40, 0, self:GetVerticalScrollRange() or 0))
    update()
  end)
  sf:SetScript("OnScrollRangeChanged", update)
  sf.content = content
  function sf:SetContentHeight(hh) content:SetHeight(hh); update() end
  return sf
end

-- ---------------------------------------------------------------- table --
-- Virtualised, sortable table.
-- columns: { key, title, width, align = "LEFT"|"RIGHT"|"CENTER",
--            text = fn(row) -> string, icon = fn(row) -> itemID|texture,
--            sort = fn(row) -> comparable (defaults to row[key]) }
-- opts: rowHeight, onClick(row, button), onEnter(row, frame), sortKey, sortDesc, empty
function W.Table(parent, w, h, columns, opts)
  opts = opts or {}
  local rh = opts.rowHeight or 22
  local f = W.Panel(parent, w, h, W.C.panel, W.C.border)
  f.rows, f.offset, f.lines = {}, 0, {}
  f.sortKey, f.sortDesc = opts.sortKey, opts.sortDesc ~= false
  -- Header.
  local header = CreateFrame("Frame", nil, f)
  header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
  header:SetHeight(22)
  W.Box(header, W.C.raised)
  f.header = header
  -- Columns are copied so two tables can share one definition list.
  local cols = {}
  for i, c in ipairs(columns) do local cc = {}; for k, v in pairs(c) do cc[k] = v end; cols[i] = cc end
  columns = cols
  f.columns = cols
  -- Fit everything inside the left padding and the scrollbar gutter; shrink
  -- fixed columns proportionally when a page asked for more than fits.
  local GAP, x = 6, 8
  local avail = w - 8 - 16 - GAP * (#columns - 1)
  local fixed, flexCount = 0, 0
  for _, c in ipairs(columns) do if c.width then fixed = fixed + c.width else flexCount = flexCount + 1 end end
  local minFlex = 90 * flexCount
  local scale = (fixed > 0 and fixed > avail - minFlex) and math.max(0.4, (avail - minFlex) / fixed) or 1
  local flexW = flexCount > 0 and math.max(40, (avail - fixed * scale) / flexCount) or 0
  for _, c in ipairs(columns) do
    c._w = c.width and math.floor(c.width * scale) or flexW
    c._x = x
    local hb = CreateFrame("Button", nil, header)
    hb:SetPoint("LEFT", header, "LEFT", x - 4, 0)
    hb:SetSize(c._w, 22)
    hb.label = W.Label(hb, (c.title or ""):upper(), 9, W.C.muted, "title")
    hb.label:SetPoint(c.align == "RIGHT" and "RIGHT" or (c.align == "CENTER" and "CENTER" or "LEFT"), c.align == "RIGHT" and -4 or 4, 0)
    hb:SetScript("OnClick", function()
      if c.nosort then return end
      if f.sortKey == c.key then f.sortDesc = not f.sortDesc else f.sortKey, f.sortDesc = c.key, true end
      f:Sort(); f:Render()
    end)
    c._hb = hb
    x = x + c._w + GAP
  end
  -- Body.
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", 1, -23); body:SetPoint("BOTTOMRIGHT", -6, 1)
  body:EnableMouseWheel(true)
  f.body = body
  f.visible = math.max(1, math.floor((h - 24) / rh))
  for i = 1, f.visible do
    local line = CreateFrame("Button", nil, body)
    line:SetHeight(rh)
    line:SetPoint("TOPLEFT", 0, -(i - 1) * rh)
    line:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    line.bg = line:CreateTexture(nil, "BACKGROUND")
    line.bg:SetAllPoints(line)
    line.cells, line.icons = {}, {}
    for ci, c in ipairs(columns) do
      local tx = c._x
      if c.icon then
        local ic = W.ItemIcon(line, rh - 6)
        ic:SetPoint("LEFT", line, "LEFT", tx - 1, 0)
        ic:SetScript("OnEnter", function(self)
          if self.id then W.ItemTip(self, self.id) elseif opts.onEnter and line.row then opts.onEnter(line.row, line) end
        end)
        ic:SetScript("OnMouseUp", function(_, btn) if line.row and opts.onClick then opts.onClick(line.row, btn) end end)
        line.icons[ci] = ic
        tx = tx + rh - 2
      end
      local fs = W.Label(line, "", 11, W.C.text, c.num and "num" or "body")
      fs:SetPoint("LEFT", line, "LEFT", tx, 0)
      fs:SetWidth(c._w - (tx - c._x))
      fs:SetJustifyH(c.align or "LEFT")
      line.cells[ci] = fs
    end
    line:SetScript("OnEnter", function(self)
      if not self.row then return end
      W.Solid(self.bg, W.C.hover)
      if opts.onEnter then opts.onEnter(self.row, self) end
    end)
    line:SetScript("OnLeave", function(self) f:Paint(self); W.HideTip() end)
    line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    line:SetScript("OnClick", function(self, btn)
      if not self.row then return end
      f.selected = opts.keyOf and opts.keyOf(self.row) or self.row
      f:Render()
      if opts.onClick then opts.onClick(self.row, btn) end
    end)
    f.lines[i] = line
  end
  -- Scrollbar.
  local track = CreateFrame("Frame", nil, f)
  track:SetPoint("TOPRIGHT", -1, -23); track:SetPoint("BOTTOMRIGHT", -1, 1)
  track:SetWidth(4)
  W.Box(track, { 1, 1, 1, 0.04 })
  f.thumb = track:CreateTexture(nil, "ARTWORK")
  f.thumb:SetWidth(4)
  W.Solid(f.thumb, W.C.borderHi)
  f.track = track
  f.emptyText = W.Label(f, opts.empty or "Nothing here yet.", 12, W.C.muted)
  f.emptyText:SetPoint("CENTER", body, "CENTER", 0, 0)
  f.emptyText:SetJustifyH("CENTER")
  body:SetScript("OnMouseWheel", function(_, d)
    f.offset = U.clamp(f.offset - d * 3, 0, math.max(0, #f.rows - f.visible))
    f:Render()
  end)

  function f:Paint(line)
    local key = line.row and (opts.keyOf and opts.keyOf(line.row) or line.row)
    if key ~= nil and key == self.selected then W.Solid(line.bg, { 0.42, 0.59, 1, 0.13 })
    elseif line.index and line.index % 2 == 0 then W.Solid(line.bg, { 1, 1, 1, 0.025 })
    else W.Solid(line.bg, { 0, 0, 0, 0 }) end
  end

  function f:Sort()
    local k, desc = self.sortKey, self.sortDesc
    if not k then return end
    local col
    for _, c in ipairs(self.columns) do if c.key == k then col = c end end
    local getter = (col and col.sort) or function(r) return r[k] end
    table.sort(self.rows, function(a, b)
      local va, vb = getter(a), getter(b)
      if va == vb then return false end
      if va == nil then return false end
      if vb == nil then return true end
      if type(va) ~= type(vb) then va, vb = tostring(va), tostring(vb) end
      if desc then return va > vb end
      return va < vb
    end)
  end

  function f:SetRows(rows, keepScroll)
    self.rows = rows or {}
    if not keepScroll then self.offset = 0 end
    self.offset = U.clamp(self.offset, 0, math.max(0, #self.rows - self.visible))
    self:Sort()
    self:Render()
  end

  function f:Render()
    for _, c in ipairs(self.columns) do
      local active = c.key == self.sortKey
      local col = active and W.C.accentInk or W.C.muted
      c._hb.label:SetTextColor(col[1], col[2], col[3])
    end
    for i, line in ipairs(self.lines) do
      local idx = i + self.offset
      local row = self.rows[idx]
      line.row, line.index = row, idx
      if row then
        for ci, c in ipairs(self.columns) do
          local text = c.text and c.text(row) or tostring(row[c.key] or "")
          line.cells[ci]:SetText(text)
          if line.icons[ci] then
            local v = c.icon(row)
            if type(v) == "string" and tonumber(v) then v = tonumber(v) end
            if type(v) == "number" then line.icons[ci]:SetItem(v) elseif v then line.icons[ci]:SetIcon(v) else line.icons[ci]:SetItem(nil) end
            line.icons[ci]:Show()
          end
        end
        line:Show()
        self:Paint(line)
      else
        line:Hide()
      end
    end
    self.emptyText:SetShown(#self.rows == 0)
    local total = #self.rows
    if total > self.visible then
      self.track:Show()
      local th = self.track:GetHeight() or (h - 24)
      local size = math.max(16, th * self.visible / total)
      self.thumb:SetHeight(size)
      self.thumb:ClearAllPoints()
      self.thumb:SetPoint("TOP", self.track, "TOP", 0, -((th - size) * self.offset / (total - self.visible)))
    else
      self.track:Hide()
    end
  end
  return f
end

-- ---------------------------------------------------------------- dialog --
-- Centered dialog with a title and close button; content goes in f.body.
function W.Dialog(name, title, w, h)
  local f = CreateFrame("Frame", name, UIParent)
  f:SetSize(w, h)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
  W.Box(f, W.C.bg, W.C.borderHi)
  f.title = W.Label(f, title, 13, W.C.text, "title")
  f.title:SetPoint("TOPLEFT", 12, -10)
  f.close = W.Button(f, "x", 20, 20, function() f:Hide() end, "ghost")
  f.close:SetPoint("TOPRIGHT", -6, -6)
  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("TOPLEFT", 12, -34)
  f.body:SetPoint("BOTTOMRIGHT", -12, 12)
  if name and _G.UISpecialFrames then table.insert(_G.UISpecialFrames, name) end
  f:Hide()
  return f
end

local confirm
function W.Confirm(text, onYes, yesText)
  if not confirm then
    confirm = W.Dialog("FarmSenseConfirm", "FarmSense", 340, 140)
    confirm.text = W.Label(confirm.body, "", 12, W.C.text)
    confirm.text:SetPoint("TOPLEFT", 0, 0); confirm.text:SetPoint("RIGHT", 0, 0)
    confirm.text:SetWordWrap(true)
    confirm.yes = W.Button(confirm.body, "Yes", 100, 22, function() confirm:Hide(); if confirm.onYes then confirm.onYes() end end, "danger")
    confirm.yes:SetPoint("BOTTOMRIGHT", 0, 0)
    confirm.no = W.Button(confirm.body, "Cancel", 100, 22, function() confirm:Hide() end)
    confirm.no:SetPoint("RIGHT", confirm.yes, "LEFT", -6, 0)
  end
  confirm.text:SetText(text)
  confirm.yes:SetText(yesText or "Yes")
  confirm.onYes = onYes
  confirm:Show()
end

-- Copy/paste text dialog. mode "export" shows text selected; "import" calls
-- onSubmit(text).
local textDlg
function W.TextDialog(title, text, onSubmit, submitText, hint)
  if not textDlg then
    textDlg = W.Dialog("FarmSenseTextDialog", "", 520, 360)
    textDlg.hint = W.Label(textDlg.body, "", 11, W.C.dim)
    textDlg.hint:SetPoint("TOPLEFT", 0, 0); textDlg.hint:SetPoint("RIGHT", 0, 0)
    textDlg.hint:SetWordWrap(true)
    textDlg.input = W.Input(textDlg.body, 496, 250, "", nil, true)
    textDlg.input:SetPoint("TOPLEFT", 0, -30)
    textDlg.submit = W.Button(textDlg.body, "Import", 120, 22, function()
      if textDlg.onSubmit then textDlg.onSubmit(textDlg.input:GetText()) end
    end, "primary")
    textDlg.submit:SetPoint("BOTTOMRIGHT", 0, 0)
    textDlg.status = W.Label(textDlg.body, "", 11, W.C.dim)
    textDlg.status:SetPoint("BOTTOMLEFT", 0, 4)
    textDlg.status:SetPoint("RIGHT", textDlg.submit, "LEFT", -8, 0)
  end
  textDlg.title:SetText(title)
  textDlg.hint:SetText(hint or "")
  textDlg.input:SetText(text or "")
  textDlg.status:SetText("")
  textDlg.onSubmit = onSubmit
  textDlg.submit:SetShown(onSubmit ~= nil)
  textDlg.submit:SetText(submitText or "Import")
  textDlg:Show()
  if text and text ~= "" then textDlg.input.edit:HighlightText(); textDlg.input.edit:SetFocus() end
  return textDlg
end
