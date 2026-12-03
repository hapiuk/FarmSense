-- FarmSense: Farms tab. Only saved/generated/recorded farms; visual overview,
-- favourites, difficulty and profit/duration ordering.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local F = { listRows = {}, cards = {}, matRows = {}, runRows = {}, selectedID = nil, sort = "default", diffFilter = "all" }
ns.UI.Farms = F

local SORT_LABEL = { default = "Recent", profit = "Profit", current = "Current", duration = "Duration", difficulty = "Difficulty" }
local DIFF_LABEL = { all = "All", easy = "Easy", normal = "Normal", hard = "Hard", unknown = "Unknown" }

local function rowFrame(parent, h)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
      insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    b:SetBackdropColor(0, 0, 0, 0); b:SetBackdropBorderColor(0, 0, 0, 0)
  end
  b:SetHeight(h or 52)
  -- A dedicated selected background and left accent bar are much easier to
  -- see than a faint backdrop tint (and they survive the WoW theme, where the
  -- backdrop textures are different).
  b.selectedBg = b:CreateTexture(nil, "ARTWORK", nil, -7)
  b.selectedBg:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
  b.selectedBg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
  b.selectedBg:Hide()
  b.selectedBar = b:CreateTexture(nil, "ARTWORK", nil, -6)
  b.selectedBar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
  b.selectedBar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
  b.selectedBar:SetWidth(3)
  b.selectedBar:Hide()
  local c = W.COLORS.accent
  b.selectedBg:SetColorTexture(c[1], c[2], c[3], 0.18)
  b.selectedBar:SetColorTexture(c[1], c[2], c[3], 0.95)
  b:SetScript("OnEnter", function(self)
    if not self.isSelected and self.SetBackdropColor then
      local p = W.COLORS.panelAlt
      self:SetBackdropColor(p[1], p[2], p[3], 0.55)
    end
  end)
  b:SetScript("OnLeave", function(self)
    if not self.isSelected and self.SetBackdropColor then
      self:SetBackdropColor(0, 0, 0, 0)
    end
  end)
  return b
end

function F:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.header = W.CreateLabel(f, "My Farms", 14, W.COLORS.accent)
  self.header:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.hint = W.CreateLabel(f, "Saved, recorded and generated farms. Choose a farm for full-loop averages, top materials and recent runs.", 9, W.COLORS.dim)
  self.hint:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -2)
  self.hint:SetWidth(420); self.hint:SetJustifyH("LEFT")
  self.exportBtn = W.CreateButton(f, "Export", 64, 20)
  self.exportBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  self.exportBtn:SetScript("OnClick", function()
    if ns.UI.SharedRoutes then ns.UI.SharedRoutes:ShowShare() end
  end)
  self.importBtn = W.CreateButton(f, "Import", 64, 20)
  self.importBtn:SetPoint("RIGHT", self.exportBtn, "LEFT", -4, 0)
  self.importBtn:SetScript("OnClick", function()
    if ns.UI.SharedRoutes then ns.UI.SharedRoutes:ShowImport() end
  end)
  self.sortBtn = W.CreateButton(f, "Sort: Recent", 104, 20)
  self.sortBtn:SetPoint("RIGHT", self.importBtn, "LEFT", -4, 0)
  self.sortBtn:SetScript("OnClick", function() F:CycleSort() end)
  self.diffBtn = W.CreateButton(f, "Diff: All", 90, 20)
  self.diffBtn:SetPoint("RIGHT", self.sortBtn, "LEFT", -4, 0)
  self.diffBtn:SetScript("OnClick", function() F:CycleDiff() end)

  local scroll, content = W.CreateScroll(f, 300, 400)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -42)
  -- Leave room for the always-visible suggestion strip at the bottom-left.
  scroll:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 300, 118)
  self.scroll, self.content = scroll, content

  local suggest = W.CreatePanel(f, nil)
  suggest:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  suggest:SetSize(300, 110)
  self.suggestPanel = suggest
  self.suggestTitle = W.CreateLabel(suggest, "Suggested routes", 10, W.COLORS.accent)
  self.suggestTitle:SetPoint("TOPLEFT", suggest, "TOPLEFT", 8, -6)
  self.suggestHint = W.CreateLabel(suggest, "Keep playing and gathering. Suggestions appear after 25 kills or 12 gathers across at least two visits and at least three distinct points in one area.", 8, W.COLORS.dim)
  self.suggestHint:SetPoint("TOPLEFT", suggest, "TOPLEFT", 8, -24)
  self.suggestHint:SetWidth(282); self.suggestHint:SetJustifyH("LEFT"); self.suggestHint:SetWordWrap(true)

  local detail = W.CreatePanel(f, nil)
  detail:SetPoint("TOPLEFT", f, "TOPLEFT", 312, -42)
  detail:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.detail = detail
  local dscroll, dcontent = W.CreateScroll(detail, 552, 420)
  -- Leave a header row for the Favourite button and keep the scrollbar clear.
  dscroll:SetPoint("TOPLEFT", detail, "TOPLEFT", 6, -38)
  dscroll:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -18, 48)
  self.dscroll, self.dcontent = dscroll, dcontent

  self.dTitle = W.CreateLabel(dcontent, "No farm selected", 15, W.COLORS.accent)
  self.dTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -6)
  self.dTitle:SetWidth(395); self.dTitle:SetJustifyH("LEFT")
  self.dSub = W.CreateLabel(dcontent, "", 9, W.COLORS.dim)
  self.dSub:SetPoint("TOPLEFT", self.dTitle, "BOTTOMLEFT", 0, -2)
  self.dSub:SetWidth(395); self.dSub:SetJustifyH("LEFT")
  self.dOverview = W.CreateLabel(dcontent, "", 9, W.COLORS.teal)
  self.dOverview:SetPoint("TOPLEFT", self.dSub, "BOTTOMLEFT", 0, -2)
  self.dOverview:SetWidth(395); self.dOverview:SetJustifyH("LEFT"); self.dOverview:SetWordWrap(true)
  if self.dOverview.SetMaxLines then self.dOverview:SetMaxLines(1) end
  if self.dTitle.SetMaxLines then self.dTitle:SetMaxLines(1) end
  if self.dSub.SetMaxLines then self.dSub:SetMaxLines(1) end

  self.favBtn = W.CreateButton(detail, "Favourite", 112, 24)
  self.favBtn:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -18, -6)
  self.favBtn:SetFrameLevel((detail:GetFrameLevel() or 0) + 15)
  W.AddButtonIcon(self.favBtn, W.ICONS.favourite, 14, 8)
  self.favBtn:SetScript("OnClick", function() F:ToggleFavorite() end)

  for i = 1, 4 do
    local c = W.CreateStatCard(dcontent, 128, 52)
    c:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2 + (i - 1) * 134, -58)
    self.cards[i] = c
  end

  self.currentEstimate = W.CreateLabel(dcontent, "", 9, W.COLORS.muted)
  self.currentEstimate:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -116)
  self.currentEstimate:SetWidth(530)
  self.currentEstimate:SetJustifyH("LEFT")

  self.matTitle = W.CreateLabel(dcontent, "Top materials", 11, W.COLORS.accent)
  self.matTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -136)

  self.runTitle = W.CreateLabel(dcontent, "Most recent runs", 11, W.COLORS.accent)
  self.runTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -260)
  self.runHeader = {}
  local headers = {
    { key = "date", text = "Date", x = 2, width = 92 },
    { key = "duration", text = "Duration", x = 98, width = 72 },
    { key = "kills", text = "Kills", x = 174, width = 54 },
    { key = "route", text = "Route", x = 232, width = 145 },
    { key = "gold", text = "Gold", x = 380, width = 90 },
    { key = "loop", text = "Loop", x = 474, width = 54 },
  }
  for _, h in ipairs(headers) do
    local label = W.CreateLabel(dcontent, h.text, 8, W.COLORS.muted)
    label:SetPoint("TOPLEFT", dcontent, "TOPLEFT", h.x, -268)
    label:SetWidth(h.width)
    label:SetJustifyH(h.key == "gold" and "RIGHT" or "LEFT")
    self.runHeader[h.key] = label
  end
  self.runEmpty = W.CreateLabel(dcontent, "", 9, W.COLORS.muted)
  self.runEmpty:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -288)
  self.runEmpty:SetWidth(520); self.runEmpty:SetJustifyH("LEFT")

  self.startBtn = W.CreateButton(detail, "Start Session", 104, 22)
  self.startBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 8, 10)
  self.startBtn:SetScript("OnClick", function() F:Start() end)
  self.mapBtn = W.CreateButton(detail, "Map", 50, 22)
  self.mapBtn:SetPoint("LEFT", self.startBtn, "RIGHT", 4, 0)
  self.mapBtn:SetScript("OnClick", function() F:Map() end)
  self.recordBtn = W.CreateButton(detail, "Record", 64, 22)
  self.recordBtn:SetPoint("LEFT", self.mapBtn, "RIGHT", 4, 0)
  self.recordBtn:SetScript("OnClick", function() F:Record() end)
  self.removeBtn = W.CreateButton(detail, "Remove", 70, 22)
  self.removeBtn:SetPoint("LEFT", self.recordBtn, "RIGHT", 4, 0)
  self.removeBtn:SetScript("OnClick", function() F:Remove() end)

  self:Refresh()
end

function F:CycleSort()
  local order = { "default", "profit", "current", "duration", "difficulty" }
  local idx = 1
  for i, v in ipairs(order) do if v == self.sort then idx = i; break end end
  self.sort = order[(idx % #order) + 1]
  self.sortBtn:SetText("Sort: " .. (SORT_LABEL[self.sort] or self.sort))
  self:Refresh()
end

function F:CycleDiff()
  local order = { "all", "easy", "normal", "hard", "unknown" }
  local idx = 1
  for i, v in ipairs(order) do if v == self.diffFilter then idx = i; break end end
  self.diffFilter = order[(idx % #order) + 1]
  self.diffBtn:SetText("Diff: " .. (DIFF_LABEL[self.diffFilter] or self.diffFilter))
  self:Refresh()
end

function F:ToggleFavorite(id)
  id = id or self.selectedID
  if not id then return end
  ns.Farms:ToggleFavorite(id)
  self:Refresh()
end

function F:RefreshSuggestions()
  if not self.suggestPanel then return end
  local list = ns.Suggestions and ns.Suggestions:Get(3) or {}
  self.suggestions = list
  self.suggestRows = self.suggestRows or {}
  for i = 1, 3 do
    local row = self.suggestRows[i]
    if not row then
      row = rowFrame(self.suggestPanel, 24)
      row:SetSize(284, 24)
      row.name = W.CreateLabel(row, "", 9, W.COLORS.text)
      row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -3)
      row.name:SetWidth(270); row.name:SetJustifyH("LEFT")
      row.evidence = W.CreateLabel(row, "", 8, W.COLORS.dim)
      row.evidence:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, 0)
      row.evidence:SetWidth(270); row.evidence:SetJustifyH("LEFT")
      row:SetScript("OnClick", function(self) if self.candidate then F:UseSuggestion(self.candidate) end end)
      self.suggestRows[i] = row
    end
    local c = list[i]
    if c then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", self.suggestPanel, "TOPLEFT", 8, -26 - (i - 1) * 27)
      row:SetPoint("TOPRIGHT", self.suggestPanel, "TOPRIGHT", -8, -26 - (i - 1) * 27)
      row.candidate = c
      row.name:SetText(c.name)
      local ev = c.evidence
      if (c.estimatedGPH or 0) > 0 then ev = ev .. " · ~" .. U.fmtMoneyRate(c.estimatedGPH) end
      row.evidence:SetText(ev)
      row:Show()
    else
      row:Hide()
    end
  end
  self.suggestHint:SetShown(#list == 0)
end

function F:UseSuggestion(c)
  if not c then return end
  local ok, result = ns.Suggestions:Generate(c)
  if not ok then
    ns:Print("Could not generate suggestion: " .. tostring(result))
    return
  end
  ns:Print(("Generated suggested route: %s"):format(c.name))
  self:Refresh()
  if result and result.farm then self:Select(result.farm.id) end
end

function F:Refresh()
  if not self.frame then return end
  self.sortBtn:SetText("Sort: " .. (SORT_LABEL[self.sort] or self.sort))
  self.diffBtn:SetText("Diff: " .. (DIFF_LABEL[self.diffFilter] or self.diffFilter))
  local saved = ns.Farms:GetSaved()
  self.saved = saved
  local needCurrent = self.sort == "current"
  local items = {}
  for _, farm in ipairs(saved) do
    local stats = ns.Farms:GetFarmStats(farm.id)
    local diff, rank = ns.Farms:GetFarmDifficulty(farm, ns:GetPlayer().level)
    local key = (diff or "unknown"):lower()
    if self.diffFilter == "all" or self.diffFilter == key then
      local current = needCurrent and ns.Finance and ns.Finance:GetFarmCurrentValue(farm) or nil
      items[#items + 1] = { farm = farm, stats = stats, diff = diff, rank = rank,
        fav = ns.Farms:IsFavorite(farm.id), current = current }
    end
  end
  table.sort(items, function(a, b)
    if a.fav ~= b.fav then return a.fav end
    if self.sort == "current" then
      local av = a.current and a.current.goldPerHour or 0
      local bv = b.current and b.current.goldPerHour or 0
      if (av > 0) ~= (bv > 0) then return av > 0 end
      if av ~= bv then return av > bv end
    elseif self.sort == "profit" then
      local av, bv = a.stats.fullGoldPerHour or a.stats.goldPerHour or 0, b.stats.fullGoldPerHour or b.stats.goldPerHour or 0
      if av ~= bv then return av > bv end
    elseif self.sort == "duration" then
      local av, bv = a.stats.fullAvgSeconds or a.stats.avgSeconds or 0, b.stats.fullAvgSeconds or b.stats.avgSeconds or 0
      if av ~= bv then return av < bv end
    elseif self.sort == "difficulty" then
      if (a.rank or 0) ~= (b.rank or 0) then return (a.rank or 0) < (b.rank or 0) end
    end
    return (a.farm.savedAt or 0) > (b.farm.savedAt or 0)
  end)
  self.items = items
  local favCount = 0
  for _, it in ipairs(items) do if it.fav then favCount = favCount + 1 end end
  self.hint:SetText(("%d saved farm%s · %d favourite%s"):format(#saved, #saved == 1 and "" or "s", favCount, favCount == 1 and "" or "s"))
  self.content:SetHeight(math.max(1, #items * 62))
  for i, it in ipairs(items) do
    local farm = it.farm
    local b = self.listRows[i]
    if not b then
      b = rowFrame(self.content, 56)
      b.star = W.CreateButton(b, "", 22, 22)
      b.star:SetPoint("LEFT", b, "LEFT", 3, 0)
      W.AddButtonIcon(b.star, W.ICONS.favourite, 14, 4)
      b.icon = W.CreateIcon(b, 24)
      b.icon:SetPoint("LEFT", b, "LEFT", 30, 0)
      b.name = W.CreateLabel(b, "", 10, W.COLORS.text)
      b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 60, -6)
      b.name:SetWidth(205); b.name:SetJustifyH("LEFT")
      b.sub = W.CreateLabel(b, "", 8, W.COLORS.dim)
      b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -1)
      b.sub:SetWidth(210); b.sub:SetJustifyH("LEFT")
      b:SetScript("OnClick", function(self) F:Select(self.farmID) end)
      b.star:SetScript("OnClick", function(self) F:ToggleFavorite(self.farmID) end)
      self.listRows[i] = b
    end
    -- Rows are reused when the sort/filter changes, so re-anchor every pass;
    -- otherwise a row can keep its old Y position while showing new data.
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -((i - 1) * 62))
    -- Inset past the scrollbar column so selected row backgrounds never sit
    -- underneath the scroll thumb.
    b:SetPoint("TOPRIGHT", self.content, "TOPRIGHT", -18, -((i - 1) * 62))
    b.farmID = farm.id
    b.star.farmID = farm.id
    W.SetFavouriteVisual(b.star, it.fav)
    b.name:SetText(farm.name or farm.id)
    local firstDrop = farm.drops and farm.drops[1]
    local icon = firstDrop and firstDrop.id and ns.Compat.GetItemIcon(firstDrop.id) or nil
    if not icon and farm.nodes and farm.nodes[1] then
      icon = farm.nodes[1].kind == "herb" and W.ICONS.herb or W.ICONS.ore
    end
    b.icon:SetIcon(icon or W.ICONS.map)
    local rateText
    if self.sort == "current" then
      local cur = it.current and it.current.goldPerHour or 0
      local hist = it.stats.fullGoldPerHour or it.stats.goldPerHour or 0
      rateText = (cur > 0 and ("~" .. U.fmtMoneyRate(cur)) or "no current")
        .. " · " .. (hist > 0 and U.fmtMoneyRate(hist) or "no history")
    else
      local rate = it.stats.fullGoldPerHour or it.stats.goldPerHour
      rateText = rate and rate > 0 and U.fmtMoneyRate(rate) or "no full-loop rate"
    end
    b.sub:SetText(("%s · %s · %s"):format(farm.zone or "?", it.diff or "?", rateText))
    b:Show()
  end
  for i = #items + 1, #self.listRows do self.listRows[i]:Hide() end
  local keep = false
  for _, it in ipairs(items) do if it.farm.id == self.selectedID then keep = true; break end end
  if not keep then self.selectedID = items[1] and items[1].farm.id or nil end
  self:Select(self.selectedID)
  self:RefreshSuggestions()
end

function F:Highlight()
  for _, b in ipairs(self.listRows) do
    local on = b.farmID == self.selectedID and b:IsShown()
    b.isSelected = on and true or false
    if b.selectedBg then if on then b.selectedBg:Show() else b.selectedBg:Hide() end end
    if b.selectedBar then if on then b.selectedBar:Show() else b.selectedBar:Hide() end end
    if b.SetBackdropColor then
      if on then
        local c = W.COLORS.accent
        b:SetBackdropColor(c[1] * 0.10, c[2] * 0.10, c[3] * 0.10, 1)
        b:SetBackdropBorderColor(c[1], c[2], c[3], 0.55)
      elseif b:IsShown() then
        b:SetBackdropColor(0, 0, 0, 0); b:SetBackdropBorderColor(0, 0, 0, 0)
      end
    end
    if b.name then
      if on then b.name:SetTextColor(W.COLORS.accent[1], W.COLORS.accent[2], W.COLORS.accent[3])
      else b.name:SetTextColor(W.COLORS.text[1], W.COLORS.text[2], W.COLORS.text[3]) end
    end
  end
end

function F:HideDetail()
  self.dTitle:SetText("No saved farm")
  self.dSub:SetText("Record a route or save one from the active tabs.")
  self.dOverview:SetText("")
  for _, c in ipairs(self.cards) do c:SetCard("-", "", "") end
  for _, r in ipairs(self.matRows) do r:Hide() end
  for _, row in ipairs(self.runRows) do row:Hide() end
  self.runEmpty:SetText("")
  self.runTitle:Hide()
  for _, label in pairs(self.runHeader) do label:Hide() end
  for _, b in ipairs({ self.favBtn, self.startBtn, self.mapBtn, self.recordBtn, self.removeBtn }) do b:Hide() end
  self.matTitle:Hide()
end

function F:Select(id)
  self.selectedID = id
  local farm = id and ns.Farms:Get(id)
  self.selectedFarm = farm
  if not farm then
    if self.currentEstimate then self.currentEstimate:SetText("") end
    self:HideDetail()
    self:Highlight()
    return
  end
  ns.UI.selectedFarmID = farm.id
  if ns.MapOverlay then ns.MapOverlay:SetFarm(farm) end
  self.matTitle:Show()
  self.runTitle:Show()
  for _, label in pairs(self.runHeader) do label:Show() end
  for _, b in ipairs({ self.favBtn, self.startBtn, self.mapBtn, self.recordBtn, self.removeBtn }) do b:Show() end
  local fav = ns.Farms:IsFavorite(farm.id)
  self.favBtn:SetText(fav and "Favourited" or "Favourite")
  W.SetFavouriteVisual(self.favBtn, fav)
  self.dTitle:SetText(farm.name or "Farm")
  local stats = ns.Farms:GetFarmStats(farm.id)
  local diff = ns.Farms:GetFarmDifficulty(farm, ns:GetPlayer().level)
  self.dSub:SetText(("%s · %s · %s"):format(farm.zone or "?", diff or "?",
    farm.recorded and "RECORDED" or (farm.generated and "GENERATED" or "SAVED")))
  local o = farm.overview
  self.dOverview:SetText(o and ("Overview: %d kills · %d loot entries · %d items · %d nodes · %s"):format(
    o.kills or 0, o.lootWindows or 0, o.items or 0, o.nodes or 0, U.fmtDuration(o.seconds or 0)) or "")
  local full = (stats.fullSessions or 0) > 0
  local avgKills = full and (stats.fullAvgKills or 0) or 0
  local avgSeconds = full and (stats.fullAvgSeconds or 0) or 0
  local gph = full and (stats.fullGoldPerHour or 0) or 0
  local cards = {
    { full and U.fmtNumber(avgKills) or "-", "Avg kills / full loop", full and "completed loops only" or "no full loop yet", W.COLORS.good },
    { full and U.fmtMoneyRate(gph) or "-", "Gold / hour", full and "cash + loot value" or "no full loop yet", W.COLORS.accent },
    { diff or "Unknown", "Difficulty", "player vs mob level", diff == "Easy" and W.COLORS.good or diff == "Hard" and W.COLORS.bad or W.COLORS.warn },
    { full and U.fmtDuration(avgSeconds) or "-", "Avg duration", full and ("%d full loop%s"):format(stats.fullSessions, stats.fullSessions == 1 and "" or "s") or "no full loop yet", W.COLORS.teal },
  }
  for i, c in ipairs(self.cards) do local d = cards[i]; c:SetCard(d[1], d[2], d[3], d[4]) end
  local cur = ns.Finance and ns.Finance:GetFarmCurrentValue(farm) or nil
  if cur and (cur.value or 0) > 0 then
    self.currentEstimate:SetText(("Current estimate: %s / loop · ~%s · %.0f%% priced · %s")
      :format(U.fmtMoney(cur.value), U.fmtMoneyRate(cur.goldPerHour),
        (cur.coverage or 0) * 100, cur.source or "recorded loot"))
    self.currentEstimate:SetTextColor(W.COLORS.teal[1], W.COLORS.teal[2], W.COLORS.teal[3])
  else
    self.currentEstimate:SetText("Current estimate: no recorded loop yet — run the farm once to enable live repricing.")
    self.currentEstimate:SetTextColor(W.COLORS.muted[1], W.COLORS.muted[2], W.COLORS.muted[3])
  end
  local mats = ns.Farms:GetFarmMaterials(farm, 5)
  for i = 1, 5 do
    local row = self.matRows[i]
    if not row then
      row = CreateFrame("Frame", nil, self.dcontent); row:SetSize(530, 20)
      row.icon = W.CreateIcon(row, 18); row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
      row.name = W.CreateLabel(row, "", 9, W.COLORS.text); row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0); row.name:SetWidth(330)
      row.value = W.CreateLabel(row, "", 9, W.COLORS.accent); row.value:SetPoint("RIGHT", row, "RIGHT", 0, 0)
      self.matRows[i] = row
    end
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.dcontent, "TOPLEFT", 2, -156 - (i - 1) * 20)
    local m = mats[i]
    if m then
      W.SetItemIcon(row.icon.icon, m.id); row.icon:Show(); row.name:SetText(m.name or ("Item " .. tostring(m.id)))
      row.value:SetText("x" .. tostring(m.count or 0)); row:Show()
    else row:Hide() end
  end
  self:RefreshRuns(farm)
  self:Highlight()
end

function F:RefreshRuns(farm)
  local sessions = ns.Farms:GetRecentSessions(farm.id, 8)
  self.runRows = self.runRows or {}
  for i = 1, 8 do
    local row = self.runRows[i]
    if not row then
      row = CreateFrame("Frame", nil, self.dcontent)
      row:SetSize(530, 20)
      row.date = W.CreateLabel(row, "", 8, W.COLORS.muted); row.date:SetPoint("LEFT", row, "LEFT", 2, 0); row.date:SetWidth(92)
      row.dur = W.CreateLabel(row, "", 8, W.COLORS.dim); row.dur:SetPoint("LEFT", row, "LEFT", 98, 0); row.dur:SetWidth(72)
      row.kills = W.CreateLabel(row, "", 8, W.COLORS.dim); row.kills:SetPoint("LEFT", row, "LEFT", 174, 0); row.kills:SetWidth(54)
      row.route = W.CreateLabel(row, "", 8, W.COLORS.dim); row.route:SetPoint("LEFT", row, "LEFT", 232, 0); row.route:SetWidth(145)
      row.gold = W.CreateLabel(row, "", 8, W.COLORS.accent); row.gold:SetPoint("LEFT", row, "LEFT", 380, 0); row.gold:SetWidth(90); row.gold:SetJustifyH("RIGHT")
      row.loop = W.CreateLabel(row, "", 8, W.COLORS.dim); row.loop:SetPoint("LEFT", row, "LEFT", 474, 0); row.loop:SetWidth(54)
      self.runRows[i] = row
    end
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.dcontent, "TOPLEFT", 2, -300 - (i - 1) * 20)
    local s = sessions[i]
    if s then
      row.date:SetText(U.fmtDate(s.endedAt))
      row.dur:SetText(U.fmtDuration(s.seconds or 0))
      row.kills:SetText(("%d kills"):format(s.kills or 0))
      row.route:SetText(s.routeName or s.farmName or "farm loop")
      if #(row.route:GetText() or "") > 26 then row.route:SetText((row.route:GetText()):sub(1, 23) .. "...") end
      row.gold:SetText(U.fmtMoney((s.cash or 0) + (s.best or s.vendor or 0)))
      row.loop:SetText(s.fullLoop and "FULL" or "partial")
      row.loop:SetTextColor(s.fullLoop and W.COLORS.good[1] or W.COLORS.muted[1],
        s.fullLoop and W.COLORS.good[2] or W.COLORS.muted[2],
        s.fullLoop and W.COLORS.good[3] or W.COLORS.muted[3])
      row:Show()
    else
      row:Hide()
    end
  end
  self.runEmpty:SetText(#sessions == 0 and "No runs recorded for this farm yet." or "")
  self.dcontent:SetHeight(470)
end

function F:Start()
  local farm = self.selectedFarm
  if not farm then return end
  ns.UI.selectedFarmID = farm.id
  ns.Session:Start(farm.id)
  if ns.db.settings.autoNavigateOnStart ~= false then
    local ok, err = ns.Navigation:StartFarm(farm)
    if not ok then ns:Print("Session started; navigation unavailable: " .. tostring(err)) end
  end
  ns.UI:RefreshStatus()
end

function F:Map()
  if self.selectedFarm and self.selectedFarm.map then ns.UI:ShowMap(self.selectedFarm.map) end
end

function F:Record()
  local farm = self.selectedFarm
  if not farm then return end
  ns.Navigation:StartRecording("Route for " .. (farm.name or "farm"), farm.id)
  ns.UI:SelectTab("routes")
  ns.UI.Routes:Refresh()
end

function F:Remove()
  local farm = self.selectedFarm
  if not farm then return end
  ns.UI:Confirm(("Remove '%s' from My Farms? The route data is not deleted."):format(farm.name or "farm"), function()
    ns.Farms:RemoveSaved(farm.id)
    F.selectedID = nil
    F:Refresh()
  end)
end
