-- FarmSense: native widget helpers with safe fallbacks.
local ADDON, ns = ...
local U = ns.Util

local W = {}
ns.Widgets = W

W.COLORS = {
  bg = { 0.028, 0.032, 0.042, 0.97 }, panel = { 0.062, 0.070, 0.086, 0.98 },
  panelAlt = { 0.095, 0.108, 0.132, 0.98 }, border = { 0.22, 0.25, 0.31, 1 },
  accent = { 0.94, 0.74, 0.35, 1 }, teal = { 0.32, 0.82, 0.76, 1 },
  text = { 0.94, 0.95, 0.97, 1 }, dim = { 0.64, 0.68, 0.75, 1 },
  good = { 0.38, 0.85, 0.55, 1 }, warn = { 0.98, 0.65, 0.28, 1 }, bad = { 0.90, 0.34, 0.30, 1 },
  muted = { 0.46, 0.50, 0.57, 1 },
  editBg = { 0.030, 0.035, 0.045, 1 }, editBorder = { 0.30, 0.34, 0.42, 1 },
  scrollTrack = { 0.035, 0.040, 0.052, 1 }, scrollThumb = { 0.43, 0.47, 0.56, 1 },
  card = { 0.080, 0.092, 0.112, 1 }, cardBorder = { 0.17, 0.20, 0.26, 1 },
}

-- Single source of truth for icon textures. Lua 5.1 silently drops the
-- backslash in a path written with one separator, which the client then
-- renders as an empty square. Keep every path double-escaped and use these
-- constants instead of writing inline texture strings in tab code.
W.ICONS = {
  item = "Interface\\Icons\\INV_Misc_QuestionMark",
  mob = "Interface\\Icons\\Ability_Hunter_BeastSenses",
  ore = "Interface\\Icons\\Trade_Mining",
  herb = "Interface\\Icons\\INV_Misc_Herb_07",
  fish = "Interface\\Icons\\Trade_Fishing",
  skin = "Interface\\Icons\\INV_Misc_Pelt_Bear_01",
  map = "Interface\\Icons\\INV_Misc_Map_01",
  session = "Interface\\Icons\\INV_Misc_Map_01",
  favourite = "Interface\\Icons\\Spell_Arcane_StarFire",
  classDefault = "Interface\\Icons\\INV_Misc_QuestionMark",
  classSheet = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES",
  blank = "Interface\\Buttons\\WHITE8x8",
}

-- The client exposes no arbitrary-NPC portrait API and QuestieDB stores no
-- per-NPC icons. These are the hunter-pet family icons (present on every
-- Forever/Classic client) selected from the creature name, which is the most
-- specific stable icon available for a recorded mob. Unknown creatures use
-- W.ICONS.mob as the documented fallback rather than an empty square.
W.CREATURE_ICONS = {
  { "boar", "Interface\\Icons\\Ability_Hunter_Pet_Boar" },
  { "scythemaw", "Interface\\Icons\\Ability_Hunter_Pet_Raptor" },
  { "raptor", "Interface\\Icons\\Ability_Hunter_Pet_Raptor" },
  { "wolf", "Interface\\Icons\\Ability_Hunter_Pet_Wolf" },
  { "bear", "Interface\\Icons\\Ability_Hunter_Pet_Bear" },
  { "spider", "Interface\\Icons\\Ability_Hunter_Pet_Spider" },
  { "scorpid", "Interface\\Icons\\Ability_Hunter_Pet_Scorpid" },
  { "scorpion", "Interface\\Icons\\Ability_Hunter_Pet_Scorpid" },
  { "crocolisk", "Interface\\Icons\\Ability_Hunter_Pet_Crocolisk" },
  { "basilisk", "Interface\\Icons\\Ability_Hunter_Pet_Crocolisk" },
  { "tallstrider", "Interface\\Icons\\Ability_Hunter_Pet_Tallstrider" },
  { "plainstrider", "Interface\\Icons\\Ability_Hunter_Pet_Tallstrider" },
  { "strider", "Interface\\Icons\\Ability_Hunter_Pet_Tallstrider" },
  { "tiger", "Interface\\Icons\\Ability_Hunter_Pet_Cat" },
  { "lion", "Interface\\Icons\\Ability_Hunter_Pet_Cat" },
  { "panther", "Interface\\Icons\\Ability_Hunter_Pet_Cat" },
  { "cat", "Interface\\Icons\\Ability_Hunter_Pet_Cat" },
  { "hyena", "Interface\\Icons\\Ability_Hunter_Pet_Hyena" },
  { "gorilla", "Interface\\Icons\\Ability_Hunter_Pet_Gorilla" },
  { "turtle", "Interface\\Icons\\Ability_Hunter_Pet_Turtle" },
  { "serpent", "Interface\\Icons\\Ability_Hunter_Pet_Serpent" },
  { "wind serpent", "Interface\\Icons\\Ability_Hunter_Pet_WindSerpent" },
  { "bat", "Interface\\Icons\\Ability_Hunter_Pet_Bat" },
  { "carrion bird", "Interface\\Icons\\Ability_Hunter_Pet_Bird" },
  { "vulture", "Interface\\Icons\\Ability_Hunter_Pet_Bird" },
  { "harpy", "Interface\\Icons\\Ability_Hunter_Pet_Bird" },
  { "owl", "Interface\\Icons\\Ability_Hunter_Pet_Bird" },
  { "whelp", "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
  { "dragon", "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
  { "murloc", "Interface\\Icons\\INV_Misc_Head_Murloc_01" },
  { "kobold", "Interface\\Icons\\INV_Misc_Head_Kobold_01" },
  { "gnoll", "Interface\\Icons\\INV_Misc_Head_Gnoll_01" },
  { "ogre", "Interface\\Icons\\INV_Misc_Head_Ogre_01" },
  { "orc", "Interface\\Icons\\INV_Misc_Head_Orc_01" },
  { "troll", "Interface\\Icons\\INV_Misc_Head_Troll_01" },
  { "tauren", "Interface\\Icons\\INV_Misc_Head_Tauren_01" },
  { "undead", "Interface\\Icons\\INV_Misc_Head_Undead_01" },
  { "skeleton", "Interface\\Icons\\INV_Misc_Head_Undead_01" },
  { "ghoul", "Interface\\Icons\\INV_Misc_Head_Undead_01" },
  { "human", "Interface\\Icons\\INV_Misc_Head_Human_01" },
  { "bandit", "Interface\\Icons\\INV_Misc_Head_Human_01" },
  { "defias", "Interface\\Icons\\INV_Misc_Head_Human_01" },
  { "pirate", "Interface\\Icons\\INV_Misc_Head_Human_01" },
  { "centaur", "Interface\\Icons\\INV_Misc_Head_Human_01" },
}

W.CLASS_TOKENS = {
  warrior = "WARRIOR", paladin = "PALADIN", hunter = "HUNTER", rogue = "ROGUE",
  priest = "PRIEST", shaman = "SHAMAN", mage = "MAGE", warlock = "WARLOCK", druid = "DRUID",
}

function W.NormaliseClassToken(classToken, className)
  local token = type(classToken) == "string" and classToken:upper() or nil
  if token and W.CLASS_TOKENS[token:lower()] then return W.CLASS_TOKENS[token:lower()] end
  local name = type(className) == "string" and className:lower() or nil
  if name then
    for k, v in pairs(W.CLASS_TOKENS) do if name:find(k, 1, true) then return v end end
  end
  return nil
end

local function creatureNameMatches(key, word)
  local start = 1
  while true do
    local first, last = key:find(word, start, true)
    if not first then return false end
    local before = first == 1 or not key:sub(first - 1, first - 1):match("%a")
    local after = last == #key or not key:sub(last + 1, last + 1):match("%a")
    if before and after then return true end
    start = last + 1
  end
end

function W.GetCreatureIcon(name)
  local key = U.lower(name or "")
  if key == "" then return W.ICONS.mob end
  W._creatureIconCache = W._creatureIconCache or {}
  local cached = W._creatureIconCache[key]
  if cached then return cached end
  local found
  for _, row in ipairs(W.CREATURE_ICONS) do
    if creatureNameMatches(key, row[1]) then found = row[2]; break end
  end
  found = found or W.ICONS.mob
  W._creatureIconCache[key] = found
  return found
end

function W.SyncTheme()
  if ns.Theme then
    for k, v in pairs(ns.Theme.colors or {}) do W.COLORS[k] = v end
    W.theme = ns.Theme.mode
  end
end

function W.CreatePanel(parent, name)
  local frame
  local ok, f = pcall(CreateFrame, "Frame", name, parent, "BackdropTemplate")
  frame = (ok and f) or CreateFrame("Frame", name, parent)
  if frame.SetBackdrop then
    if W.theme == "wow" then
      frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
      })
    else
      frame:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 8, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
      })
    end
    local c, b = W.COLORS.panel, W.COLORS.border
    frame:SetBackdropColor(c[1], c[2], c[3], 1)
    frame:SetBackdropBorderColor(b[1], b[2], b[3], b[4] or 1)
  end
  -- An explicit opaque fill guarantees the WoW theme (and the dark theme)
  -- never shows the game world through a panel, even when a dialog texture has
  -- transparent margins.
  local fill = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
  fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
  fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)
  local c = W.COLORS.panel
  fill:SetColorTexture(c[1], c[2], c[3], 1)
  frame.solid = fill
  frame.bg = fill
  return frame
end

function W.CreateLabel(parent, text, size, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  if size then
    local font, _, flags = fs:GetFont()
    if font then fs:SetFont(font, size, flags or "") end
  end
  fs:SetText(text or "")
  if color then fs:SetTextColor(color[1], color[2], color[3], color[4] or 1) end
  return fs
end

function W.CreateButton(parent, text, width, height)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  if not b.SetBackdrop then b = CreateFrame("Button", nil, parent) end
  b:SetSize(width or 90, height or 22)
  if b.SetBackdrop then
    b:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
      edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 },
    })
    local c, e = W.COLORS.panelAlt, W.COLORS.border
    b:SetBackdropColor(c[1], c[2], c[3], 1)
    b:SetBackdropBorderColor(e[1], e[2], e[3], e[4] or 1)
  end
  b.label = W.CreateLabel(b, text or "", 11, W.COLORS.text)
  b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.label:SetWidth((width or 90) - 8)
  b.label:SetJustifyH("CENTER")
  b.SetText = function(self, txt) self.label:SetText(txt or "") end
  b.GetText = function(self) return self.label:GetText() end
  b:SetScript("OnEnter", function(self)
    if self.SetBackdropBorderColor then
      local a = W.COLORS.accent
      self:SetBackdropBorderColor(a[1], a[2], a[3], 1)
      if self.label then self.label:SetTextColor(a[1], a[2], a[3]) end
    end
  end)
  b:SetScript("OnLeave", function(self)
    if self.SetBackdropBorderColor then
      local e = W.COLORS.border
      self:SetBackdropBorderColor(e[1], e[2], e[3], e[4] or 1)
      if self.label then self.label:SetTextColor(W.COLORS.text[1], W.COLORS.text[2], W.COLORS.text[3]) end
    end
  end)
  return b
end

-- Put a small texture on a standard button and move its label beside it.
-- Used for the favourite toggle and other icon+text controls so the icon and
-- text stay aligned on the same baseline.
function W.AddButtonIcon(button, texture, size, leftPad)
  if not button then return nil end
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(size or 14, size or 14)
  icon:SetPoint("LEFT", button, "LEFT", leftPad or 6, 0)
  if texture then icon:SetTexture(texture) end
  button.icon = icon
  if button.label then
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    button.label:SetWidth(math.max(8, (button:GetWidth() or 90) - (leftPad or 6) - (size or 14) - 10))
    button.label:SetJustifyH("LEFT")
  end
  return icon
end

-- Favourite state is shown by the star icon's colour rather than a glyph, so
-- it never depends on font coverage (the old "F"/"-" text was easy to misread
-- and did not match the rest of the interface).
function W.SetFavouriteVisual(button, on)
  if not button then return end
  if not button.icon and button.CreateTexture then
    W.AddButtonIcon(button, W.ICONS.favourite, 13, 5)
  end
  button.checked = on == true
  if button.icon then
    button.icon:SetTexture(W.ICONS.favourite)
    local c = on and W.COLORS.accent or W.COLORS.muted
    button.icon:SetVertexColor(c[1], c[2], c[3], on and 1 or 0.55)
  end
end

function W.CreateCheckbox(parent, label, checked, onClick)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  if not cb then
    cb = CreateFrame("Button", nil, parent)
    cb:SetSize(20, 20)
    local t = cb:CreateTexture(nil, "ARTWORK")
    t:SetAllPoints(cb)
    t:SetColorTexture(0.2, 0.22, 0.26, 1)
    cb.tex = t
  end
  cb:SetSize(20, 20)
  cb.checked = checked == true
  if cb.SetChecked then cb:SetChecked(cb.checked) end
  local fs = W.CreateLabel(parent, label or "", 11, W.COLORS.text)
  fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  cb.label = fs
  cb:SetScript("OnClick", function(self)
    local v = self.GetChecked and self:GetChecked() or not self.checked
    self.checked = v == true
    if onClick then onClick(self.checked) end
  end)
  return cb
end

function W.CreateToggle(parent, label, value, onChange)
  local row = CreateFrame("Button", nil, parent)
  row:SetSize(420, 28)
  local fs = W.CreateLabel(row, label or "", 11, W.COLORS.text)
  fs:SetPoint("LEFT", row, "LEFT", 4, 0)
  fs:SetWidth(350)
  fs:SetJustifyH("LEFT")
  row.label = fs
  local track = CreateFrame("Frame", nil, row)
  track:SetSize(38, 18)
  track:SetPoint("RIGHT", row, "RIGHT", -4, 0)
  local tbg = track:CreateTexture(nil, "BACKGROUND")
  tbg:SetAllPoints(track)
  local knob = track:CreateTexture(nil, "ARTWORK")
  knob:SetSize(12, 12)
  row.track, row.knob, row.trackBg = track, knob, tbg
  function row:SetValue(v)
    self.value = v == true
    local c = self.value and W.COLORS.accent or W.COLORS.panelAlt
    self.trackBg:SetColorTexture(c[1], c[2], c[3], 1)
    self.knob:ClearAllPoints()
    self.knob:SetPoint(self.value and "RIGHT" or "LEFT", self.track, self.value and "RIGHT" or "LEFT", self.value and -3 or 3, 0)
  end
  function row:GetValue() return self.value == true end
  row:SetScript("OnClick", function(self)
    self:SetValue(not self:GetValue())
    if onChange then onChange(self.value) end
  end)
  row:SetValue(value)
  return row
end

function W.CreateEditBox(parent, width, placeholder)
  local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  if not box.SetBackdrop then box = CreateFrame("EditBox", nil, parent) end
  box:SetSize(width or 220, 24)
  if box.SetBackdrop then
    box:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
      edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 },
    })
    local bg, br = W.COLORS.editBg, W.COLORS.editBorder
    box:SetBackdropColor(bg[1], bg[2], bg[3], 1)
    box:SetBackdropBorderColor(br[1], br[2], br[3], 1)
  else
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(box)
    local c = W.COLORS.editBg
    bg:SetColorTexture(c[1], c[2], c[3], 1)
  end
  local isSearch = placeholder and tostring(placeholder):lower():find("search", 1, true) ~= nil
  local left = isSearch and 27 or 8
  if isSearch then
    box.icon = box:CreateTexture(nil, "ARTWORK")
    box.icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    box.icon:SetSize(14, 14)
    box.icon:SetPoint("LEFT", box, "LEFT", 8, 0)
    box.icon:SetVertexColor(W.COLORS.dim[1], W.COLORS.dim[2], W.COLORS.dim[3], 0.9)
  end
  if box.SetTextInsets then box:SetTextInsets(left, 8, 0, 0) end
  if box.SetAutoFocus then box:SetAutoFocus(false) end
  if box.SetMaxLetters then box:SetMaxLetters(80) end
  if box.SetJustifyH then box:SetJustifyH("LEFT") end
  if GameFontHighlight and box.SetFontObject then pcall(box.SetFontObject, box, GameFontHighlight) end
  if box.SetTextColor then
    local c = W.COLORS.text
    box:SetTextColor(c[1], c[2], c[3], 1)
  end
  if placeholder then
    box.placeholder = W.CreateLabel(box, placeholder, 10, W.COLORS.muted)
    box.placeholder:SetPoint("LEFT", box, "LEFT", left, 0)
    box.placeholder:SetWidth((width or 220) - left - 8)
    box.placeholder:SetJustifyH("LEFT")
    box.placeholder:SetScript("OnShow", function() end)
    local function updatePlaceholder(self)
      if self.placeholder then self.placeholder:SetShown((self:GetText() or "") == "") end
    end
    if box.HookScript then
      box:HookScript("OnTextChanged", updatePlaceholder)
    else
      box:SetScript("OnTextChanged", updatePlaceholder)
    end
    box.placeholder:SetShown((box:GetText() or "") == "")
    local rawSetText = box.SetText
    if rawSetText then
      box.SetText = function(self, text)
        rawSetText(self, text)
        if self.placeholder then self.placeholder:SetShown((text or "") == "") end
      end
    end
  end
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEditFocusGained", function(self)
    if self.SetBackdropBorderColor then
      local a = W.COLORS.accent
      self:SetBackdropBorderColor(a[1], a[2], a[3], 1)
    end
  end)
  box:SetScript("OnEditFocusLost", function(self)
    if self.SetBackdropBorderColor then
      local br = W.COLORS.editBorder
      self:SetBackdropBorderColor(br[1], br[2], br[3], 1)
    end
  end)
  return box
end

function W.CreateDivider(parent, width)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetSize(width or 100, 1)
  local c = W.COLORS.border
  t:SetColorTexture(c[1], c[2], c[3], 0.7)
  return t
end

function W.CreateBar(parent, width, height)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width or 100, height or 6)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  local c = W.COLORS.panelAlt
  bg:SetColorTexture(c[1], c[2], c[3], 1)
  local fill = f:CreateTexture(nil, "ARTWORK")
  fill:SetPoint("LEFT", f, "LEFT")
  fill:SetHeight(height or 6)
  fill:SetWidth(0)
  local a = W.COLORS.accent
  fill:SetColorTexture(a[1], a[2], a[3], 1)
  f.fill = fill
  function f:SetValue(v)
    v = U.clamp(tonumber(v) or 0, 0, 1)
    self.fill:SetWidth((self:GetWidth() or 100) * v)
  end
  return f
end

function W.StyleScrollBar(scroll)
  if not scroll then return end
  local sb = scroll.ScrollBar or (scroll.GetName and _G[tostring(scroll:GetName()) .. "ScrollBar"]) or _G[scroll.scrollBarName or ""]
  if not sb then return end
  scroll.fsScrollBar = sb
  if sb.SetWidth then sb:SetWidth(8) end
  if sb.SetPoint then
    sb:ClearAllPoints()
    sb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -3, -20)
    sb:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -3, 20)
  end
  for _, key in ipairs({ "ScrollUpButton", "ScrollDownButton", "scrollUpButton", "scrollDownButton" }) do
    local b = sb[key]
    if b and b.Hide then b:Hide() end
  end
  for _, key in ipairs({ "Track", "track", "Background" }) do
    local t = sb[key]
    if t and t.Hide then t:Hide() end
  end
  local thumb
  if sb.GetThumbTexture then local ok, t = pcall(sb.GetThumbTexture, sb); if ok then thumb = t end end
  if not thumb and sb.SetThumbTexture then
    pcall(sb.SetThumbTexture, sb, "Interface\\Buttons\\WHITE8x8")
    if sb.GetThumbTexture then local ok, t = pcall(sb.GetThumbTexture, sb); if ok then thumb = t end end
  end
  if thumb then
    thumb:SetTexture("Interface\\Buttons\\WHITE8x8")
    local c = W.COLORS.scrollThumb
    thumb:SetVertexColor(c[1], c[2], c[3], 1)
  end
  if not scroll.fsTrack then
    scroll.fsTrack = scroll:CreateTexture(nil, "BACKGROUND")
  end
  local tr = scroll.fsTrack
  tr:ClearAllPoints()
  tr:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -5, -20)
  tr:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -5, 20)
  tr:SetWidth(4)
  local tc = W.COLORS.scrollTrack
  tr:SetColorTexture(tc[1], tc[2], tc[3], 1)
end

-- Hide a scrollbar when the content fits. The track/thumb are addon-owned
-- styles, so this only affects FarmSense scroll frames. Mouse-wheel scrolling
-- still works while the bar is hidden.
function W.UpdateScrollBar(scroll)
  if not scroll or not scroll.fsScrollBar then return end
  local range = 0
  if scroll.GetVerticalScrollRange then
    local ok, value = pcall(scroll.GetVerticalScrollRange, scroll)
    if ok then range = tonumber(value) or 0 end
  end
  local needed = range > 1
  local sb = scroll.fsScrollBar
  if sb.SetShown then sb:SetShown(needed)
  elseif needed then sb:Show() else sb:Hide() end
  if scroll.fsTrack then
    if needed then scroll.fsTrack:Show() else scroll.fsTrack:Hide() end
  end
end

function W.CreateScroll(parent, width, height)
  local scroll
  local name = "FarmSenseScroll" .. tostring(math.random(100000, 999999))
  local ok, s = pcall(CreateFrame, "ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
  scroll = (ok and s) or CreateFrame("ScrollFrame", nil, parent)
  scroll.scrollBarName = name .. "ScrollBar"
  scroll:SetSize(width or 300, height or 300)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local cur = self:GetVerticalScroll() or 0
    local maxS = self:GetVerticalScrollRange() or 0
    self:SetVerticalScroll(math.max(0, math.min(maxS, cur - delta * 32)))
  end)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(width or 300, height or 300)
  scroll:SetScrollChild(content)
  W.StyleScrollBar(scroll)
  scroll.fsContent = content
  scroll.fsUpdateBar = function() W.UpdateScrollBar(scroll) end
  W._scrolls = W._scrolls or {}
  W._scrolls[scroll] = true
  if not W._scrollTicker and C_Timer and C_Timer.NewTicker then
    -- Safety net for clients where changing a scroll child's height does not
    -- emit OnScrollRangeChanged promptly.
    W._scrollTicker = C_Timer.NewTicker(1, function()
      for s in pairs(W._scrolls) do
        if s.IsShown and s:IsShown() then W.UpdateScrollBar(s) end
      end
    end)
  end
  if scroll.HookScript then
    pcall(scroll.HookScript, scroll, "OnScrollRangeChanged", scroll.fsUpdateBar)
    pcall(scroll.HookScript, scroll, "OnShow", scroll.fsUpdateBar)
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(0, function() W.StyleScrollBar(scroll); W.UpdateScrollBar(scroll) end)
    C_Timer.After(0.5, function() W.UpdateScrollBar(scroll) end)
  end
  return scroll, content
end

function W.CreateStatCard(parent, width, height)
  local f = W.CreatePanel(parent, nil)
  f:SetSize(width or 128, height or 64)
  local accent = f:CreateTexture(nil, "ARTWORK")
  accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
  accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
  accent:SetHeight(2)
  local c = W.COLORS.accent
  accent:SetColorTexture(c[1], c[2], c[3], 0.9)
  f.value = W.CreateLabel(f, "-", 18, W.COLORS.text)
  f.value:SetPoint("TOPLEFT", f, "TOPLEFT", 9, -10)
  f.value:SetWidth((width or 128) - 18)
  f.value:SetJustifyH("LEFT")
  if f.value.SetWordWrap then f.value:SetWordWrap(false) end
  local font, _, flags = f.value:GetFont()
  f.valueFont = font
  f.valueFontFlags = flags or ""
  f.name = W.CreateLabel(f, "", 9, W.COLORS.dim)
  f.name:SetPoint("TOPLEFT", f.value, "BOTTOMLEFT", 0, 1)
  f.name:SetWidth((width or 128) - 18)
  f.name:SetJustifyH("LEFT")
  f.sub = W.CreateLabel(f, "", 8, W.COLORS.muted)
  f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, 0)
  f.sub:SetWidth((width or 128) - 18)
  f.sub:SetJustifyH("LEFT")
  function f:SetCard(value, name, sub, color)
    local text = tostring(value or "-")
    self.value:SetText(text)
    -- Long rates (for example "1234.5g/h") used to spill over the card edge.
    -- Step the value font down for long strings instead of clipping them.
    if self.valueFont then
      local size = 18
      if #text > 13 then size = 12
      elseif #text > 10 then size = 14
      elseif #text > 8 then size = 16 end
      self.value:SetFont(self.valueFont, size, self.valueFontFlags or "")
    end
    self.name:SetText(name or "")
    self.sub:SetText(sub or "")
    if color then
      self.value:SetTextColor(color[1], color[2], color[3])
      accent:SetColorTexture(color[1], color[2], color[3], 0.9)
    else
      local t = W.COLORS.text
      self.value:SetTextColor(t[1], t[2], t[3])
    end
  end
  return f
end

-- A compact bar chart used by the Statistics dashboard. It deliberately uses
-- the same flat textures/colours as the rest of the UI instead of pulling in a
-- charting library, and it creates/reuses its textures so repeated refreshes
-- do not leak frames.
function W.CreateChart(parent, width, height)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width or 260, height or 84)
  f.bars, f.bgBars, f.labels = {}, {}, {}
  f.axis = f:CreateTexture(nil, "ARTWORK")
  f.axis:SetColorTexture(W.COLORS.border[1], W.COLORS.border[2], W.COLORS.border[3], 0.7)
  f.axis:ClearAllPoints()
  f.axis:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 13)
  f.axis:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 13)
  f.axis:SetHeight(1)
  f.empty = W.CreateLabel(f, "", 9, W.COLORS.muted)
  f.empty:SetPoint("CENTER", f, "CENTER", 0, 6)
  f.empty:SetJustifyH("CENTER")
  f.empty:Hide()
  f.maxLabel = W.CreateLabel(f, "", 7, W.COLORS.muted)
  f.maxLabel:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -1)
  f.maxLabel:SetJustifyH("RIGHT")

  function f:SetData(values, labels, color, opts)
    opts = opts or {}
    values, labels = values or {}, labels or {}
    local n = #values
    local w = self:GetWidth() or 260
    local h = self:GetHeight() or 84
    local base, plotH = 14, math.max(10, h - 24)
    local gap = n > 20 and 1 or (n > 10 and 2 or 3)
    local bw = math.max(1, (w - 4 - gap * math.max(0, n - 1)) / math.max(1, n))
    local maxV = 0
    for i = 1, n do
      local v = tonumber(values[i]) or 0
      if v > maxV then maxV = v end
    end
    local step = n > 0 and math.max(1, math.ceil(n / 6)) or 1
    for i = 1, n do
      local bg = self.bgBars[i]
      if not bg then
        bg = self:CreateTexture(nil, "BACKGROUND")
        bg:SetColorTexture(0.045, 0.052, 0.066, 0.95)
        self.bgBars[i] = bg
      end
      local fill = self.bars[i]
      if not fill then
        fill = self:CreateTexture(nil, "ARTWORK")
        self.bars[i] = fill
      end
      local x = 2 + (i - 1) * (bw + gap)
      bg:ClearAllPoints(); bg:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, base); bg:SetSize(bw, plotH); bg:Show()
      local v = tonumber(values[i]) or 0
      local bh = maxV > 0 and math.max(v > 0 and 1 or 0, plotH * v / maxV) or 0
      fill:ClearAllPoints(); fill:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, base)
      fill:SetSize(bw, bh)
      local c = color or W.COLORS.accent
      fill:SetColorTexture(c[1], c[2], c[3], 0.88)
      fill:SetShown(v > 0)
      local showLabel = n <= 10 or i == 1 or i == n or ((i - 1) % step == 0)
      local lbl = self.labels[i]
      if showLabel then
        if not lbl then lbl = W.CreateLabel(self, "", 7, W.COLORS.muted); self.labels[i] = lbl end
        lbl:ClearAllPoints()
        lbl:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, 0)
        lbl:SetWidth(math.max(24, bw + gap))
        lbl:SetJustifyH("CENTER")
        lbl:SetText(labels[i] or "")
        lbl:Show()
      elseif lbl then
        lbl:Hide()
      end
    end
    for i = n + 1, #self.bars do
      if self.bars[i] then self.bars[i]:Hide() end
      if self.bgBars[i] then self.bgBars[i]:Hide() end
      if self.labels[i] then self.labels[i]:Hide() end
    end
    local empty = maxV <= 0
    self.empty:SetWidth(math.max(40, w - 8))
    self.empty:SetText(opts.emptyText or "No recorded data in this period")
    self.empty:SetShown(empty)
    self.maxLabel:SetText(maxV > 0 and U.fmtNumber(maxV) or "")
    self.valueMax = maxV
    return not empty
  end
  return f
end

function W.CreateIcon(parent, size, texture)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  if not f.SetBackdrop then f = CreateFrame("Frame", nil, parent) end
  f:SetSize(size or 26, size or 26)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
      insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    local c = W.COLORS.cardBorder
    f:SetBackdropColor(0, 0, 0, 0.55)
    f:SetBackdropBorderColor(c[1], c[2], c[3], 1)
  end
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
  f.icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
  if texture then f.icon:SetTexture(texture) end
  function f:SetIcon(t)
    if t then self.icon:SetTexture(t); self:Show() else self:Hide() end
  end
  return f
end

function W.SetItemIcon(texture, itemID)
  if not texture then return false end
  local icon = itemID and ns.Compat.GetItemIcon(itemID)
  if icon then texture:SetTexture(icon); return true end
  -- Never leave a blank/empty-square texture behind when the client has not
  -- cached the item icon yet. A neutral question-mark icon is the documented
  -- fallback and is replaced on the next ITEM_DATA_LOAD_RESULT refresh.
  texture:SetTexture(W.ICONS.item)
  return false
end

function W.SetClassIcon(texture, classToken, className)
  if not texture then return false end
  local token = W.NormaliseClassToken(classToken, className)
  if not token then
    texture:SetTexture(W.ICONS.classDefault)
    if texture.SetTexCoord then texture:SetTexCoord(0, 1, 0, 1) end
    if texture.Show then texture:Show() end
    return false
  end
  -- Vanilla/Forever clients ship the class icons as one glue-screen sheet and
  -- expose CLASS_ICON_TCOORDS. The individual ClassIcon_<TOKEN> files only
  -- exist on later clients. Prefer the sheet when the client provides it;
  -- otherwise fall back to the individual texture. This is why the same
  -- assignment used to render an empty square for every character.
  local coords = _G.CLASS_ICON_TCOORDS and (_G.CLASS_ICON_TCOORDS[token]
    or (type(className) == "string" and _G.CLASS_ICON_TCOORDS[className]))
  local validCoords = type(coords) == "table" and type(coords[1]) == "number"
    and type(coords[2]) == "number" and type(coords[3]) == "number" and type(coords[4]) == "number"
  if validCoords and texture.SetTexCoord then
    texture:SetTexture(W.ICONS.classSheet)
    texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
  else
    if texture.SetTexCoord then texture:SetTexCoord(0, 1, 0, 1) end
    texture:SetTexture("Interface\\Icons\\ClassIcon_" .. token)
  end
  if texture.Show then texture:Show() end
  return true
end

function W.SetMobIcon(texture, npcID, name)
  if not texture then return end
  if not name and npcID and ns.Observed and ns.Observed.ResolveNPC then
    local ok, info = pcall(ns.Observed.ResolveNPC, ns.Observed, npcID)
    if ok and info then name = info.name end
  end
  local icon = W.GetCreatureIcon(name)
  texture:SetTexture(icon)
  -- A texture can stay hidden after a previous row used a missing item icon.
  -- Always show the mob icon explicitly so recycled journal rows cannot keep
  -- an invisible icon.
  if texture.Show then texture:Show() end
  return icon
end

function W.CreateCloseButton(parent)
  local b = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
  if not b then b = W.CreateButton(parent, "X", 22, 22) end
  return b
end

function W.RowTooltip(row, title, lines)
  row:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title or "", 1, 0.82, 0.4, true)
    for _, line in ipairs(lines or {}) do GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true) end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

-- Reset a panel's dynamic rows: update existing rows, hide extras.
function W.UpdateRows(rows, count, factory)
  for i = 1, count do
    local row = rows[i]
    if not row then row = factory(i); rows[i] = row end
    row:Show()
  end
  for i = count + 1, #rows do rows[i]:Hide() end
end
