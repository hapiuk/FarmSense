-- FarmSense: account-wide character snapshots with per-character history.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local C = { rows = {}, selectedKey = nil, farmRows = {}, historyRows = {} }
ns.UI.Characters = C

local function profText(snap)
  local parts = {}
  for _, p in ipairs(snap.professions or {}) do
    parts[#parts + 1] = ("%s %d"):format(p.name or "?", p.rank or p.skill or 0)
  end
  return #parts > 0 and table.concat(parts, "  ·  ") or "No professions recorded"
end

function C:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.rows, self.farmRows, self.historyRows = {}, {}, {}
  self.emptyFarms = nil
  self.title = W.CreateLabel(f, "Characters", 14, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.hint = W.CreateLabel(f, "Account snapshots; sessions, cash and farm statistics stay per character.", 9, W.COLORS.dim)
  self.hint:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -2)
  self.refreshBtn = W.CreateButton(f, "Refresh", 70, 20)
  self.refreshBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  self.refreshBtn:SetScript("OnClick", function()
    ns.Characters:UpdateCurrent()
    C:Refresh()
  end)

  local scroll, content = W.CreateScroll(f, 330, 400)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -40)
  scroll:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 330, 0)
  self.scroll, self.content = scroll, content

  local detail = W.CreatePanel(f, nil)
  detail:SetPoint("TOPLEFT", f, "TOPLEFT", 342, -40)
  detail:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.detail = detail

  local dscroll, dcontent = W.CreateScroll(detail, 530, 400)
  dscroll:SetPoint("TOPLEFT", detail, "TOPLEFT", 6, -6)
  dscroll:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -6, 6)
  self.dscroll, self.dcontent = dscroll, dcontent

  self.dTitle = W.CreateLabel(dcontent, "Select a character", 16, W.COLORS.accent)
  self.dTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -2)
  self.dTitle:SetWidth(400)
  self.dTitle:SetJustifyH("LEFT")
  self.dSub = W.CreateLabel(dcontent, "", 9, W.COLORS.dim)
  self.dSub:SetPoint("TOPLEFT", self.dTitle, "BOTTOMLEFT", 0, -2)
  self.dSub:SetWidth(400)
  self.dSub:SetJustifyH("LEFT")

  -- Offline characters can be removed from the account-wide snapshot list.
  -- The logged-in character never shows this button (the engine also refuses).
  self.removeBtn = W.CreateButton(dcontent, "Remove", 78, 20)
  self.removeBtn:SetPoint("TOPRIGHT", dcontent, "TOPRIGHT", -2, 0)
  self.removeBtn:SetScript("OnClick", function() C:RemoveSelected() end)
  self.removeBtn:Hide()

  self.cards = {}
  for i = 1, 6 do
    local c = W.CreateStatCard(dcontent, 160, 56)
    local col = (i - 1) % 3
    local row = math.floor((i - 1) / 3)
    c:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4 + col * 170, -44 - row * 64)
    self.cards[i] = c
  end

  self.dProf = W.CreateLabel(dcontent, "", 9, W.COLORS.dim)
  self.dProf:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -182)
  self.dProf:SetWidth(500)
  self.dProf:SetJustifyH("LEFT")
  self.dProf:SetWordWrap(true)

  self.farmsTitle = W.CreateLabel(dcontent, "Top farms", 11, W.COLORS.accent)
  self.farmsTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -206)
  self.historyTitle = W.CreateLabel(dcontent, "Recent sessions", 11, W.COLORS.accent)
  self.historyTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -306)

  self:Refresh()
end

function C:Refresh()
  if not self.frame then return end
  -- Pick up the live purse even if the tab was opened between money events.
  ns:RefreshPlayer()
  ns.Characters:UpdateCurrent()
  local all = ns.Characters:GetAll()
  if #all == 0 then
    ns.Characters:UpdateCurrent()
    all = ns.Characters:GetAll()
  end
  self.all = all
  -- Follow the logged-in character when the player switches characters; keep a
  -- manually selected offline row otherwise.
  local currentKey = ns.Characters:GetCurrentKey()
  if currentKey ~= self.lastCurrentKey then
    self.lastCurrentKey = currentKey
    self.selectedKey = currentKey
  end
  self.content:SetHeight(math.max(1, #all * 66))
  for i, ch in ipairs(all) do
    local b = self.rows[i]
    if not b then
      b = CreateFrame("Button", nil, self.content, "BackdropTemplate")
      if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
        b:SetBackdropColor(0, 0, 0, 0)
        b:SetBackdropBorderColor(0, 0, 0, 0)
      end
      b:SetHeight(62)
      b:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -((i - 1) * 66))
      b:SetPoint("TOPRIGHT", self.content, "TOPRIGHT", -18, -((i - 1) * 66))
      b.icon = W.CreateIcon(b, 38)
      b.icon:SetPoint("LEFT", b, "LEFT", 6, 0)
      b.name = W.CreateLabel(b, "", 12, W.COLORS.text)
      b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -2)
      b.name:SetWidth(240)
      b.name:SetJustifyH("LEFT")
      b.sub = W.CreateLabel(b, "", 9, W.COLORS.dim)
      b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
      b.sub:SetWidth(250)
      b.sub:SetJustifyH("LEFT")
      b.stats = W.CreateLabel(b, "", 9, W.COLORS.dim)
      b.stats:SetPoint("TOPLEFT", b.sub, "BOTTOMLEFT", 0, -2)
      b.stats:SetWidth(250)
      b.stats:SetJustifyH("LEFT")
      b.gold = W.CreateLabel(b, "", 11, W.COLORS.accent)
      b.gold:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -8)
      b.gold:SetJustifyH("RIGHT")
      b:SetScript("OnClick", function(self) C:Select(self.key) end)
      self.rows[i] = b
    end
    b.key = ch.key
    b.name:SetText((ch.current and "* " or "") .. (ch.name or "?") .. "  Lv " .. tostring(ch.level or 0))
    b.sub:SetText(("%s · %s"):format(ch.className or "?", ch.faction or "?"))
    b.stats:SetText(("%d sessions · %s · %s"):format(ch.sessions or 0, U.fmtDuration(ch.seconds or 0), U.fmtAgo(ch.lastSeen)))
    b.gold:SetText(U.fmtMoney(ch.gold or 0))
    W.SetClassIcon(b.icon.icon, ch.classToken, ch.className)
    b.icon:Show()
    b:Show()
  end
  for i = #all + 1, #self.rows do self.rows[i]:Hide() end
  local keep = false
  for _, ch in ipairs(all) do if ch.key == self.selectedKey then keep = true; break end end
  if not keep then self.selectedKey = ns.Characters:GetCurrentKey() or (all[1] and all[1].key) end
  self:Select(self.selectedKey)
end

function C:Highlight()
  for _, b in ipairs(self.rows) do
    if b.SetBackdropColor then
      if b.key == self.selectedKey then
        local c = W.COLORS.accent
        b:SetBackdropColor(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 1)
        b:SetBackdropBorderColor(c[1], c[2], c[3], 0.7)
      else
        b:SetBackdropColor(0, 0, 0, 0)
        b:SetBackdropBorderColor(0, 0, 0, 0)
      end
    end
  end
end

function C:Select(key)
  self.selectedKey = key
  self:Highlight()
  local ch
  for _, row in ipairs(self.all or {}) do
    if row.key == key then ch = row; break end
  end
  ch = ch or (key and ns.Characters:Get(key))
  if not ch then
    self.dTitle:SetText("No character data")
    self.dSub:SetText("Log in another character to create a snapshot.")
    self.removeBtn:Hide()
    for _, c in ipairs(self.cards) do c:SetCard("-", "", "") end
    self.dProf:SetText("")
    for _, r in ipairs(self.farmRows) do r:Hide() end
    for _, r in ipairs(self.historyRows) do r:Hide() end
    return
  end
  if ch.current then self.removeBtn:Hide() else self.removeBtn:Show() end
  self.dTitle:SetText((ch.name or "?") .. (ch.current and " (current)" or ""))
  self.dSub:SetText(("%s · %s · %s"):format(ch.className or "?", ch.faction or "?", ch.realm or ""))
  local cards = {
    { U.fmtMoney(ch.gold or 0), "Gold carried", ch.current and "live purse" or "last saved", W.COLORS.accent },
    { tostring(ch.level or 0), "Level", ch.className or "", W.COLORS.teal },
    { tostring(ch.sessions or 0), "Sessions", "recorded", W.COLORS.text },
    { U.fmtDuration(ch.seconds or 0), "Time farmed", "all sessions", W.COLORS.text },
    { U.fmtNumber(ch.xp or 0), "XP gained", "recorded", W.COLORS.teal },
    { U.fmtMoney(ch.cash or 0), "Cash change", "recorded", W.COLORS.good },
  }
  for i, c in ipairs(self.cards) do
    local d = cards[i]
    c:SetCard(d[1], d[2], d[3], d[4])
  end
  self.dProf:SetText(profText(ch))
  local top = ns.Characters:GetTopFarms(key, 3)
  if #top == 0 then top = ch.topFarms or {} end
  for i = 1, 3 do
    local r = self.farmRows[i]
    if not r then
      r = CreateFrame("Frame", nil, self.dcontent)
      r:SetSize(490, 22)
      r:SetPoint("TOPLEFT", self.dcontent, "TOPLEFT", 4, -224 - (i - 1) * 24)
      r.name = W.CreateLabel(r, "", 9, W.COLORS.text)
      r.name:SetPoint("LEFT", r, "LEFT", 0, 0)
      r.name:SetWidth(200)
      r.name:SetJustifyH("LEFT")
      r.value = W.CreateLabel(r, "", 9, W.COLORS.dim)
      r.value:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      r.value:SetWidth(180)
      r.value:SetJustifyH("RIGHT")
      r.bar = W.CreateBar(r, 90, 4)
      r.bar:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
      self.farmRows[i] = r
    end
    local f = top[i]
    if f then
      local name = f.name or f.id or "farm"
      local cash = f.cash or 0
      r.name:SetText(name)
      r.value:SetText(("%s · %s XP · %s"):format(U.fmtMoney(cash), U.fmtNumber(f.xp or 0), U.fmtDuration(f.seconds or 0)))
      local max = (top[1] and top[1].cash) or 1
      r.bar:SetValue(max > 0 and cash / max or 0)
      r:Show()
    else
      r:Hide()
    end
  end
  if not top[1] then
    -- Show a compact empty state instead of leaving an unexplained blank.
    if not self.emptyFarms then
      self.emptyFarms = W.CreateLabel(self.dcontent, "No farm history for this character yet.", 9, W.COLORS.muted)
      self.emptyFarms:SetPoint("TOPLEFT", self.dcontent, "TOPLEFT", 4, -224)
    end
    self.emptyFarms:Show()
  elseif self.emptyFarms then
    self.emptyFarms:Hide()
  end
  local sessions = ns.Characters:GetHistory(key)
  if #sessions == 0 and key == ns.Characters:GetCurrentKey() then
    for _, s in ipairs(ns.char.sessions or {}) do sessions[#sessions + 1] = s end
  end
  for i = 1, 3 do
    local r = self.historyRows[i]
    if not r then
      r = CreateFrame("Frame", nil, self.dcontent)
      r:SetSize(490, 18)
      r:SetPoint("TOPLEFT", self.dcontent, "TOPLEFT", 4, -322 - (i - 1) * 20)
      r.text = W.CreateLabel(r, "", 9, W.COLORS.dim)
      r.text:SetPoint("LEFT", r, "LEFT", 0, 0)
      r.text:SetWidth(490)
      r.text:SetJustifyH("LEFT")
      self.historyRows[i] = r
    end
    local s = sessions[#sessions - i + 1]
    if s then
      r.text:SetText(("%s  ·  %s  ·  %s XP  ·  %s"):format(U.fmtDate(s.endedAt or s.startedAt), s.farmName or "farm", U.fmtNumber(s.xp or 0), U.fmtMoney(s.cash or 0)))
      r:Show()
    else
      r:Hide()
    end
  end
  self.dcontent:SetHeight(390)
end

function C:RemoveSelected()
  local key = self.selectedKey
  local ch = key and ns.Characters:Get(key)
  if not ch then return end
  if key == ns.Characters:GetCurrentKey() then
    ns:Print("You cannot remove the character you are logged in as.")
    return
  end
  ns.UI:Confirm(("Remove the saved snapshot for '%s'? Their sessions are removed from the account-wide list too. This does not delete the game character."):format(ch.name or "?"), function()
    local removed, err = ns.Characters:Remove(key)
    if removed then
      self.lastCurrentKey = nil
      self.selectedKey = ns.Characters:GetCurrentKey()
      self:Refresh()
    else
      ns:Print(err or "That character could not be removed.")
    end
  end)
end
