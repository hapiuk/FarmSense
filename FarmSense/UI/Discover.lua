-- FarmSense: Discover tab.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local D = { rows = {}, selectedID = nil, rowFrames = {}, scope = nil, resource = nil, search = "" }
ns.UI.Discover = D

local SCOPES = { "level", "all", "nearby", "saved" }
local SCOPE_LABEL = { level = "My level", all = "All", nearby = "Nearby", saved = "Saved" }
local RESOURCES = { "all", "ore", "herb", "cloth", "leather", "fish" }
local RES_LABEL = { all = "All resources", ore = "Ore", herb = "Herbs", cloth = "Cloth", leather = "Leather", fish = "Fish" }

function D:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f

  self.searchBox = W.CreateEditBox(f, 230, "Search farms, mobs, drops")
  self.searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.searchBox:SetText(ns.db.settings.discoverSearch or "")
  self.searchBox:SetScript("OnTextChanged", function(box)
    D.search = box:GetText() or ""
    ns.db.settings.discoverSearch = D.search
    if D.searchTimer and D.searchTimer.Cancel then D.searchTimer:Cancel() end
    if C_Timer and C_Timer.After then
      D.searchTimer = C_Timer.After(0.3, function() D:RefreshList() end)
    end
  end)
  self.searchBox:SetScript("OnEnterPressed", function(box) box:ClearFocus(); D:RefreshList() end)

  local profileLabel = W.CreateLabel(f, "Profile", 10, W.COLORS.dim)
  profileLabel:SetPoint("LEFT", self.searchBox, "RIGHT", 12, 0)
  self.profileButtons = {}
  local last = profileLabel
  for _, p in ipairs({ "balanced", "xp", "gold" }) do
    local b = W.CreateButton(f, p == "balanced" and "Balanced" or p == "xp" and "XP" or "Gold", 68, 20)
    b:SetPoint("LEFT", last, "RIGHT", last == profileLabel and 8 or 4, 0)
    b:SetScript("OnClick", function()
      ns.db.settings.profile = p
      ns.Discovery:Invalidate()
      D:Refresh()
    end)
    self.profileButtons[p] = b
    last = b
  end

  local scopeLabel = W.CreateLabel(f, "Scope", 10, W.COLORS.dim)
  scopeLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -30)
  self.scopeButtons = {}
  last = scopeLabel
  for _, s in ipairs(SCOPES) do
    local b = W.CreateButton(f, SCOPE_LABEL[s], 76, 20)
    b:SetPoint("LEFT", last, "RIGHT", last == scopeLabel and 8 or 4, 0)
    b:SetScript("OnClick", function() ns.db.settings.discoverScope = s; D:Refresh() end)
    self.scopeButtons[s] = b
    last = b
  end
  self.resourceBtn = W.CreateButton(f, "All resources", 116, 20)
  self.resourceBtn:SetPoint("LEFT", last, "RIGHT", 12, 0)
  self.resourceBtn:SetScript("OnClick", function()
    local idx = 1
    for i, r in ipairs(RESOURCES) do if r == (ns.db.settings.discoverResource or "all") then idx = i; break end end
    idx = (idx % #RESOURCES) + 1
    ns.db.settings.discoverResource = RESOURCES[idx]
    D:Refresh()
  end)
  self.regionBtn = W.CreateButton(f, "Region: All", 124, 20)
  self.regionBtn:SetPoint("LEFT", self.resourceBtn, "RIGHT", 6, 0)
  self.regionBtn:SetScript("OnClick", function() D:CycleRegion() end)

  self.countLabel = W.CreateLabel(f, "", 10, W.COLORS.dim)
  self.countLabel:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -30)
  self.countLabel:SetJustifyH("RIGHT")

  local scroll, content = W.CreateScroll(f, 590, 400)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -58)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", 590, 0)
  self.scroll, self.content = scroll, content
  self.noData = W.CreateLabel(content, "", 9, W.COLORS.muted)
  self.noData:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -4)
  self.noData:SetWidth(540)
  self.noData:SetJustifyH("LEFT")
  self.noData:SetWordWrap(true)
  self.noData:Hide()

  local detail = W.CreatePanel(f, nil)
  detail:SetPoint("TOPLEFT", f, "TOPLEFT", 602, -58)
  detail:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.detail = detail

  self.dTitle = W.CreateLabel(detail, "Select a farm", 14, W.COLORS.accent)
  self.dTitle:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -8)
  self.dTitle:SetWidth(270)
  self.dTitle:SetJustifyH("LEFT")
  self.dZone = W.CreateLabel(detail, "", 10, W.COLORS.dim)
  self.dZone:SetPoint("TOPLEFT", self.dTitle, "BOTTOMLEFT", 0, -2)
  self.dZone:SetWidth(270)
  self.dQuality = W.CreateLabel(detail, "", 9, W.COLORS.teal)
  self.dQuality:SetPoint("TOPLEFT", self.dZone, "BOTTOMLEFT", 0, -2)
  self.dScore = W.CreateLabel(detail, "", 11, W.COLORS.text)
  self.dScore:SetPoint("TOPLEFT", self.dQuality, "BOTTOMLEFT", 0, -4)

  self.bars = {}
  for i, key in ipairs({ "level", "xp", "gold", "activity", "density", "travel" }) do
    local label = W.CreateLabel(detail, key:upper(), 8, W.COLORS.dim)
    label:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -78 - (i - 1) * 16)
    label:SetWidth(58)
    local bar = W.CreateBar(detail, 180, 5)
    bar:SetPoint("LEFT", label, "RIGHT", 4, 0)
    self.bars[key] = bar
  end

  self.dWhy = W.CreateLabel(detail, "", 9, W.COLORS.text)
  self.dWhy:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -182)
  self.dWhy:SetWidth(270)
  self.dWhy:SetJustifyH("LEFT")
  self.dWhy:SetWordWrap(true)
  if self.dWhy.SetMaxLines then self.dWhy:SetMaxLines(5) end

  self.dEst = W.CreateLabel(detail, "", 9, W.COLORS.dim)
  self.dEst:SetPoint("TOPLEFT", self.dWhy, "BOTTOMLEFT", 0, -4)
  self.dEst:SetWidth(270)
  self.dEst:SetJustifyH("LEFT")
  self.dEst:SetWordWrap(true)
  if self.dEst.SetMaxLines then self.dEst:SetMaxLines(5) end

  self.dList = W.CreateLabel(detail, "", 9, W.COLORS.dim)
  self.dList:SetPoint("TOPLEFT", self.dEst, "BOTTOMLEFT", 0, -4)
  self.dList:SetWidth(270)
  self.dList:SetJustifyH("LEFT")
  self.dList:SetWordWrap(true)
  if self.dList.SetMaxLines then self.dList:SetMaxLines(10) end

  self.saveBtn = W.CreateButton(detail, "Save farm", 84, 22)
  self.saveBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 36)
  self.saveBtn:SetScript("OnClick", function() D:ToggleSave() end)
  self.routeBtn = W.CreateButton(detail, "Route", 70, 22)
  self.routeBtn:SetPoint("LEFT", self.saveBtn, "RIGHT", 4, 0)
  self.routeBtn:SetScript("OnClick", function() D:Route() end)
  self.startBtn = W.CreateButton(detail, "Start", 64, 22)
  self.startBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 8)
  self.startBtn:SetScript("OnClick", function() D:Start() end)
  self.mapBtn = W.CreateButton(detail, "Map", 70, 22)
  self.mapBtn:SetPoint("LEFT", self.startBtn, "RIGHT", 4, 0)
  self.mapBtn:SetScript("OnClick", function() D:Map() end)

  self:Refresh()
end

function D:Refresh()
  if not self.frame then return end
  local scope = ns.db.settings.discoverScope or "level"
  local resource = ns.db.settings.discoverResource or "all"
  for k, b in pairs(self.scopeButtons) do
    if b.SetBackdropColor then
      local c = (k == scope) and W.COLORS.accent or W.COLORS.panelAlt
      b:SetBackdropColor(c[1] * ((k == scope) and 0.38 or 1), c[2] * ((k == scope) and 0.38 or 1), c[3] * ((k == scope) and 0.38 or 1), 1)
    end
  end
  for k, b in pairs(self.profileButtons) do
    if b.SetBackdropColor then
      local on = (k == (ns.db.settings.profile or "balanced"))
      local c = on and W.COLORS.accent or W.COLORS.panelAlt
      b:SetBackdropColor(c[1] * (on and 0.38 or 1), c[2] * (on and 0.38 or 1), c[3] * (on and 0.38 or 1), 1)
    end
  end
  self.resourceBtn:SetText(RES_LABEL[resource] or "All resources")
  local region = ns.db.settings.discoverRegion or "all"
  local regionLabel = region == "all" and "All regions" or region == "current" and "Current zone" or ns.Compat.GetMapName(tonumber(region) or 0)
  self.regionBtn:SetText("Region: " .. regionLabel)
  self:RefreshList()
end

function D:CycleRegion()
  local regions = ns.Discovery:Regions()
  local current = ns.db.settings.discoverRegion or "all"
  local idx = 1
  for i, r in ipairs(regions) do if r.key == current then idx = i; break end end
  idx = (idx % #regions) + 1
  ns.db.settings.discoverRegion = regions[idx].key
  D:Refresh()
end

function D:RefreshList()
  if not self.frame then return end
  local rows, ctx = ns.Discovery:Build({
    scope = ns.db.settings.discoverScope or "level",
    resource = ns.db.settings.discoverResource or "all",
    search = ns.db.settings.discoverSearch or "",
    profile = ns.db.settings.profile or "balanced",
    region = ns.db.settings.discoverRegion or "all",
    limit = 80,
  })
  self.rows = rows
  local region = ns.db.settings.discoverRegion or "all"
  local regionLabel = region == "all" and "All regions" or region == "current" and "Current zone" or ns.Compat.GetMapName(tonumber(region) or 0)
  if #rows > 0 then self.noData:Hide() end
  self.countLabel:SetText(("%d match%s · showing %d"):format(ctx.total, ctx.total == 1 and "" or "es", ctx.showing))
  local content = self.content
  local h = math.max(90, #rows * 52)
  content:SetHeight(h)
  for i, row in ipairs(rows) do
    local b = self.rowFrames[i]
    if not b then
      b = CreateFrame("Button", nil, content)
      b:SetHeight(48)
      b:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -((i - 1) * 52))
      b:SetPoint("TOPRIGHT", content, "TOPRIGHT", -8, -((i - 1) * 52))
      b.icon = W.CreateIcon(b, 26)
      b.icon:SetPoint("LEFT", b, "LEFT", 3, 0)
      b.name = W.CreateLabel(b, "", 11, W.COLORS.text)
      b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 36, -5)
      b.name:SetWidth(360)
      b.name:SetJustifyH("LEFT")
      b.sub = W.CreateLabel(b, "", 9, W.COLORS.dim)
      b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
      b.sub:SetWidth(470)
      b.sub:SetJustifyH("LEFT")
      b.score = W.CreateLabel(b, "", 16, W.COLORS.accent)
      b.score:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -6)
      b.score:SetJustifyH("RIGHT")
      b.quality = W.CreateLabel(b, "", 8, W.COLORS.teal)
      b.quality:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -26)
      b:SetScript("OnClick", function(self) D:Select(self.farmID) end)
      b:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then
          local c = W.COLORS.panelAlt
          self:SetBackdropColor(c[1], c[2], c[3], 1)
        end
      end)
      b:SetScript("OnLeave", function(self) if self.farmID ~= D.selectedID and self.SetBackdropColor then self:SetBackdropColor(0, 0, 0, 0) end end)
      self.rowFrames[i] = b
    end
    b.farmID = row.farm.id
    b.name:SetText(row.farm.name or "Farm")
    local firstDrop = row.farm.drops and row.farm.drops[1]
    local icon
    if firstDrop and firstDrop.id then icon = ns.Compat.GetItemIcon(firstDrop.id) end
    if not icon then
      local n = row.farm.nodes and row.farm.nodes[1]
      if n and n.kind == "herb" then icon = "Interface\\Icons\\INV_Misc_Herb_07"
      elseif n then icon = "Interface\\Icons\\Trade_Mining" end
    end
    if icon then b.icon:SetIcon(icon) else b.icon:Hide() end
    local lv = row.levelMin and row.levelMax and ("%d-%d"):format(row.levelMin, row.levelMax) or "level unknown"
    b.sub:SetText(("%s · %s · %s%s"):format(row.farm.zone or "?", lv, tostring(row.quality), row.farm.auto and " · AUTO" or ""))
    b.score:SetText(tostring(row.score))
    local qc = row.quality:find("OBSERVED", 1, true) and W.COLORS.good or W.COLORS.teal
    b.quality:SetText(row.quality)
    b.quality:SetTextColor(qc[1], qc[2], qc[3])
    b:Show()
  end
  for i = #rows + 1, #self.rowFrames do self.rowFrames[i]:Hide() end
  if #rows == 0 then
    self.noData:SetText(("No route data for %s. Play, gather and loot there to collect observations, or import your player data in Settings → Import player data."):format(regionLabel))
    self.noData:Show()
    self.dTitle:SetText("No matching farms")
    self.dZone:SetText("Try All regions, a different resource, or clear the search.")
    self.dQuality:SetText("")
    self.dScore:SetText("")
    self.dWhy:SetText("")
    self.dEst:SetText("")
    self.dList:SetText("")
    self.saveBtn:Hide(); self.routeBtn:Hide(); self.startBtn:Hide(); self.mapBtn:Hide()
    return
  end
  local keep = false
  for _, row in ipairs(rows) do if row.farm.id == self.selectedID then keep = true; break end end
  if not keep then self.selectedID = rows[1].farm.id end
  self:Select(self.selectedID)
end

function D:Select(id)
  self.selectedID = id
  local selected
  for _, row in ipairs(self.rows) do if row.farm.id == id then selected = row; break end end
  if not selected then return end
  ns.UI.selectedFarmID = id
  ns.MapOverlay:SetFarm(selected.farm)
  local farm = selected.farm
  self.dTitle:SetText(farm.name or "Farm")
  local lv = selected.levelMin and selected.levelMax and ("Level %d-%d"):format(selected.levelMin, selected.levelMax) or "Level range unknown"
  self.dZone:SetText(("%s · %s"):format(farm.zone or "?", lv))
  if farm.auto then
    self.dQuality:SetText("AUTO — generated from your observations")
  elseif selected.quality == "OBSERVED" then
    self.dQuality:SetText("OBSERVED — your own data")
  elseif selected.quality == "OBSERVED+REFERENCE" then
    self.dQuality:SetText("OBSERVED + REFERENCE — your data on imported spawn data")
  else
    self.dQuality:SetText("REFERENCE — imported spawn data")
  end
  self.dScore:SetText(("Fit score %d/100 · %s profile"):format(selected.score, ns.db.settings.profile or "balanced"))
  for key, bar in pairs(self.bars) do bar:SetValue(selected.components[key] or 0) end
  self.dWhy:SetText(#selected.why > 0 and ("Why: " .. table.concat(selected.why, " · ")) or "Reference data only; no measured yield yet.")
  local est = selected.estimates or {}
  local estLines = {}
  if selected.gather then
    estLines[#estLines + 1] = ("Node locations: %d reference spawn point(s)."):format(farm.spawnCount or 0)
    estLines[#estLines + 1] = "Yield and respawn are unmeasured; gather it yourself to build data."
  else
    if est.xpPerHour and est.xpPerHour > 0 then
      estLines[#estLines + 1] = ("XP/h: %s (%s)"):format(U.fmtNumber(est.xpPerHour), est.quality == "OBSERVED" and "observed" or "estimate")
    else
      estLines[#estLines + 1] = "XP/h: no measured or modelled value"
    end
    if est.vendorPerHour then
      estLines[#estLines + 1] = ("Vendor value/h: %s (%s)"):format(U.fmtMoney(est.vendorPerHour), est.quality == "OBSERVED" and "observed loot" or "calculated model")
    else
      estLines[#estLines + 1] = "Vendor value/h: item price data unavailable"
    end
    if est.marketPerHour then
      estLines[#estLines + 1] = ("Auctionator market/h: %s (estimate)"):format(U.fmtMoney(est.marketPerHour))
    end
    if est.killsPerHour then estLines[#estLines + 1] = ("Kill pace: %s/h (%s)"):format(U.fmtNumber(est.killsPerHour), est.quality == "OBSERVED" and "observed" or "model") end
  end
  self.dEst:SetText(table.concat(estLines, "\n"))
  local lines = {}
  local mobs = ns.Farms:GetFarmMobs(farm)
  if #mobs > 0 then
    local names = {}
    for i = 1, math.min(4, #mobs) do names[#names + 1] = mobs[i].name or "?" end
    lines[#lines + 1] = "Mobs: " .. table.concat(names, ", ")
  end
  local drops = ns.Farms:GetFarmDrops(farm)
  if #drops > 0 then
    local names = {}
    for i = 1, math.min(4, #drops) do names[#names + 1] = drops[i].name or "?" end
    lines[#lines + 1] = "Drops: " .. table.concat(names, ", ")
  end
  local nodes = ns.Farms:GetFarmNodes(farm)
  if #nodes > 0 then
    local names = {}
    for i = 1, math.min(3, #nodes) do names[#names + 1] = nodes[i].name or nodes[i].kind or "node" end
    lines[#lines + 1] = "Nodes: " .. table.concat(names, ", ")
  end
  if farm.solo == true then
    lines[#lines + 1] = "Solo evidence: reference data has no elite spawns."
  elseif farm.group then
    lines[#lines + 1] = "Group evidence: reference data contains elite spawns."
  else
    lines[#lines + 1] = "Solo/group: insufficient evidence."
  end
  if farm.spawnCount then lines[#lines + 1] = ("Reference: %d spawn points · density %d/5"):format(farm.spawnCount, farm.density or 0) end
  lines[#lines + 1] = "Data: " .. tostring(farm.confidence or "REFERENCE") .. " · " .. tostring(farm.derived or "reference")
  self.dList:SetText(table.concat(lines, "\n"))
  self.saveBtn:Show(); self.routeBtn:Show(); self.startBtn:Show(); self.mapBtn:Show()
  self.saveBtn:SetText(ns.Farms:IsSaved(farm.id) and "Remove" or "Save farm")
  self.routeBtn:SetEnabled(farm.hub ~= nil)
  self.startBtn:SetEnabled(true)
  self.mapBtn:SetEnabled(farm.map ~= nil)
  for i, b in ipairs(self.rowFrames) do
    if b.SetBackdropColor then
      if b.farmID == id then
        local c = W.COLORS.accent
        b:SetBackdropColor(c[1] * 0.28, c[2] * 0.28, c[3] * 0.28, 1)
      elseif b:IsShown() then
        b:SetBackdropColor(0, 0, 0, 0)
      end
    end
  end
end

function D:GetSelectedFarm()
  return self.selectedID and ns.Farms:Get(self.selectedID)
end

function D:ToggleSave()
  local farm = self:GetSelectedFarm()
  if not farm then return end
  if ns.Farms:IsSaved(farm.id) then
    ns.Farms:RemoveSaved(farm.id)
  else
    local ok, err = ns.Farms:SaveFarm(farm)
    if not ok then ns:Print("Could not save farm: " .. tostring(err)) end
  end
  self:RefreshList()
end

function D:Route()
  local farm = self:GetSelectedFarm()
  if not farm then return end
  local ok, err = ns.Navigation:StartFarm(farm)
  if not ok then ns:Print("Route unavailable: " .. tostring(err)) return end
  ns.UI.selectedFarmID = farm.id
  ns.MapOverlay:SetFarm(farm)
  ns:Print("Navigating: " .. (farm.name or "farm"))
end

function D:Start()
  local farm = self:GetSelectedFarm()
  if not farm then return end
  ns.UI.selectedFarmID = farm.id
  ns.Session:Start(farm.id)
  if ns.db.settings.autoNavigateOnStart ~= false then
    local ok, err = ns.Navigation:StartFarm(farm)
    if not ok then ns:Print("Session started; navigation unavailable: " .. tostring(err)) end
  end
  ns.UI:RefreshStatus()
end

function D:Map()
  local farm = self:GetSelectedFarm()
  if farm and farm.map then ns.UI:ShowMap(farm.map) end
end
