-- FarmSense: Demand tab. Research guide demand + route resolution.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local D = { rows = {}, rowFrames = {}, locationRows = {}, selected = nil, profession = "all", source = "all", routeOnly = false, search = "", metric = "demand" }
ns.UI.Demand = D

local SOURCE_ORDER = { "all", "gather", "mob", "skinning", "fishing", "rare", "cooldown", "none" }
local SOURCE_LABEL = {
  all = "All sources", gather = "Gathering", mob = "Mob drops", skinning = "Skinning",
  fishing = "Fishing", rare = "Rare", cooldown = "Cooldowns", none = "No direct route",
}

local function makeRow(parent)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
      edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    b:SetBackdropColor(0, 0, 0, 0)
    b:SetBackdropBorderColor(0, 0, 0, 0)
  end
  b:SetHeight(54)
  b.icon = W.CreateIcon(b, 26)
  b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
  b.name = W.CreateLabel(b, "", 11, W.COLORS.text)
  b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 36, -5)
  b.name:SetWidth(360)
  b.name:SetJustifyH("LEFT")
  b.sub = W.CreateLabel(b, "", 9, W.COLORS.dim)
  b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
  b.sub:SetWidth(430)
  b.sub:SetJustifyH("LEFT")
  b.qty = W.CreateLabel(b, "", 13, W.COLORS.accent)
  b.qty:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -6)
  b.qty:SetJustifyH("RIGHT")
  b.value = W.CreateLabel(b, "", 8, W.COLORS.dim)
  b.value:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -24)
  b.value:SetJustifyH("RIGHT")
  b.route = W.CreateLabel(b, "", 8, W.COLORS.teal)
  b.route:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -39)
  b.route:SetJustifyH("RIGHT")
  return b
end

function D:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.title = W.CreateLabel(f, "Demand", 14, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.hint = W.CreateLabel(f, "Guide-route demand from the supplied profession workbook — not live market demand. Route buttons use only known FarmSense node/farm data.", 9, W.COLORS.dim)
  self.hint:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -2)
  self.hint:SetWidth(890)
  self.hint:SetJustifyH("LEFT")

  self.searchBox = W.CreateEditBox(f, 210, "Search materials")
  self.searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -28)
  self.searchBox:SetText(ns.db.settings.demandSearch or "")
  self.searchBox:SetScript("OnTextChanged", function(box)
    D.search = box:GetText() or ""
    ns.db.settings.demandSearch = D.search
    if C_Timer and C_Timer.After then
      if D.searchTimer and D.searchTimer.Cancel then D.searchTimer:Cancel() end
      D.searchTimer = C_Timer.After(0.3, function() D:RefreshList() end)
    end
  end)

  self.professionBtn = W.CreateButton(f, "Profession: All", 142, 20)
  self.professionBtn:SetPoint("LEFT", self.searchBox, "RIGHT", 8, 0)
  self.professionBtn:SetScript("OnClick", function() D:CycleProfession() end)
  self.sourceBtn = W.CreateButton(f, "Source: All", 130, 20)
  self.sourceBtn:SetPoint("LEFT", self.professionBtn, "RIGHT", 6, 0)
  self.sourceBtn:SetScript("OnClick", function() D:CycleSource() end)
  self.routeOnlyBtn = W.CreateButton(f, "Routable: off", 104, 20)
  self.routeOnlyBtn:SetPoint("LEFT", self.sourceBtn, "RIGHT", 6, 0)
  self.routeOnlyBtn:SetScript("OnClick", function() D.routeOnly = not D.routeOnly; D:Refresh() end)
  self.rankBtn = W.CreateButton(f, "Rank: Demand", 110, 20)
  self.rankBtn:SetPoint("LEFT", self.routeOnlyBtn, "RIGHT", 6, 0)
  self.rankBtn:SetScript("OnClick", function() D:CycleRank() end)
  self.count = W.CreateLabel(f, "", 9, W.COLORS.dim)
  self.count:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -32)
  self.count:SetJustifyH("RIGHT")

  local scroll, content = W.CreateScroll(f, 585, 390)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -54)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", 585, 0)
  self.scroll, self.content = scroll, content

  local detail = W.CreatePanel(f, nil)
  detail:SetPoint("TOPLEFT", f, "TOPLEFT", 597, -54)
  detail:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.detail = detail

  self.dTitle = W.CreateLabel(detail, "Select a material", 14, W.COLORS.accent)
  self.dTitle:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -8)
  self.dTitle:SetWidth(280)
  self.dTitle:SetJustifyH("LEFT")
  self.dSub = W.CreateLabel(detail, "", 9, W.COLORS.dim)
  self.dSub:SetPoint("TOPLEFT", self.dTitle, "BOTTOMLEFT", 0, -2)
  self.dSub:SetWidth(280)
  self.dSub:SetJustifyH("LEFT")
  self.dQuality = W.CreateLabel(detail, "", 9, W.COLORS.teal)
  self.dQuality:SetPoint("TOPLEFT", self.dSub, "BOTTOMLEFT", 0, -2)
  self.dQuality:SetWidth(280)
  self.dQuality:SetJustifyH("LEFT")
  self.dStats = W.CreateLabel(detail, "", 10, W.COLORS.text)
  self.dStats:SetPoint("TOPLEFT", self.dQuality, "BOTTOMLEFT", 0, -8)
  self.dStats:SetWidth(280)
  self.dStats:SetJustifyH("LEFT")
  self.dStats:SetWordWrap(true)
  self.dPrice = W.CreateLabel(detail, "", 9, W.COLORS.dim)
  self.dPrice:SetPoint("TOPLEFT", self.dStats, "BOTTOMLEFT", 0, -6)
  self.dPrice:SetWidth(280)
  self.dPrice:SetJustifyH("LEFT")
  self.dPrice:SetWordWrap(true)
  self.dRoutes = W.CreateLabel(detail, "", 9, W.COLORS.text)
  self.dRoutes:SetPoint("TOPLEFT", self.dPrice, "BOTTOMLEFT", 0, -6)
  self.dRoutes:SetWidth(280)
  self.dRoutes:SetJustifyH("LEFT")
  self.dRoutes:SetWordWrap(true)
  self.dRare = W.CreateLabel(detail, "", 9, W.COLORS.dim)
  self.dRare:SetPoint("TOPLEFT", self.dRoutes, "BOTTOMLEFT", 0, -6)
  self.dRare:SetWidth(280)
  self.dRare:SetJustifyH("LEFT")
  self.dRare:SetWordWrap(true)
  if self.dRare.SetMaxLines then self.dRare:SetMaxLines(6) end
  self.dCaveat = W.CreateLabel(detail, "Research guide data — not live market demand. Guide quantities are route totals; no price is guaranteed.", 8, W.COLORS.muted)
  self.dCaveat:SetPoint("TOPLEFT", self.dRare, "BOTTOMLEFT", 0, -6)
  self.dCaveat:SetWidth(280)
  self.dCaveat:SetJustifyH("LEFT")
  self.dCaveat:SetWordWrap(true)

  self.locTitle = W.CreateLabel(detail, "Where to farm", 10, W.COLORS.accent)
  self.locTitle:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -210)
  self.routeBtn = W.CreateButton(detail, "Route", 76, 22)
  self.routeBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 10)
  self.routeBtn:SetScript("OnClick", function() D:Route() end)
  self.mapBtn = W.CreateButton(detail, "Map", 60, 22)
  self.mapBtn:SetPoint("LEFT", self.routeBtn, "RIGHT", 5, 0)
  self.mapBtn:SetScript("OnClick", function() D:Map() end)
  self.saveBtn = W.CreateButton(detail, "Save loop", 82, 22)
  self.saveBtn:SetPoint("LEFT", self.mapBtn, "RIGHT", 5, 0)
  self.saveBtn:SetScript("OnClick", function() D:SaveLoop() end)

  self:Refresh()
end

function D:CycleProfession()
  local list = { "all" }
  local seen = {}
  for _, m in ipairs(self.professions or {}) do
    if not seen[m] then seen[m] = true; list[#list + 1] = m end
  end
  local idx = 1
  for i, v in ipairs(list) do if U.lower(v) == U.lower(self.profession) then idx = i; break end end
  idx = (idx % #list) + 1
  self.profession = list[idx]
  self:Refresh()
end

function D:CycleSource()
  local idx = 1
  for i, v in ipairs(SOURCE_ORDER) do if v == self.source then idx = i; break end end
  idx = (idx % #SOURCE_ORDER) + 1
  self.source = SOURCE_ORDER[idx]
  self:Refresh()
end

function D:CycleRank()
  if self.metric == "demand" then self.metric = "value"
  elseif self.metric == "value" then self.metric = "unit"
  else self.metric = "demand" end
  self:Refresh()
end

function D:Refresh()
  if not self.frame then return end
  local profs, seen = {}, {}
  for _, m in ipairs(ns.Data.Demand.Materials or {}) do
    for _, p in ipairs(m.professions or {}) do
      if not seen[p] then seen[p] = true; profs[#profs + 1] = p end
    end
  end
  table.sort(profs)
  self.professions = profs
  self.professionBtn:SetText("Profession: " .. (self.profession == "all" and "All" or self.profession))
  self.sourceBtn:SetText("Source: " .. (SOURCE_LABEL[self.source] or self.source))
  self.routeOnlyBtn:SetText("Routable: " .. (self.routeOnly and "on" or "off"))
  self.rankBtn:SetText("Rank: " .. (self.metric == "unit" and "Unit value" or self.metric == "value" and "Farm value" or "Demand"))
  self:RefreshList()
end

function D:RefreshList()
  if not self.frame then return end
  local rows, ctx = ns.Demand:GetLeaderboard(self.metric, {
    profession = self.profession, source = self.source,
    search = ns.db.settings.demandSearch or "", routeOnly = self.routeOnly,
  })
  self.rows = rows
  self.count:SetText(("%d entr%s"):format(#rows, #rows == 1 and "y" or "ies"))
  self.content:SetHeight(math.max(1, #rows * 58))
  for i, row in ipairs(rows) do
    local b = self.rowFrames[i]
    if not b then b = makeRow(self.content); b:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -((i - 1) * 58)); b:SetPoint("TOPRIGHT", self.content, "TOPRIGHT", -10, -((i - 1) * 58)); self.rowFrames[i] = b end
    b.material = row.material
    b.name:SetText(row.material)
    if row.itemID then b.icon:SetIcon(ns.Compat.GetItemIcon(row.itemID)) else b.icon:Hide() end
    local profs = table.concat(row.professions or {}, ", ")
    local src = ns.Demand:GetSourceLabel(row.routeKind)
    b.sub:SetText(("%s · %s%s"):format(profs ~= "" and profs or "—", src, row.rare and " · rare/cooldown" or ""))
    b.qty:SetText(row.maxQty and tostring(row.maxQty) or "—")
    if self.metric == "unit" then
      b.value:SetText(("Unit: %s"):format(row.unitValue and U.fmtMoney(row.unitValue) or "—"))
    elseif self.metric == "value" then
      b.value:SetText(("Route value: %s"):format(row.farmValue and U.fmtMoney(row.farmValue) or "—"))
    else
      b.value:SetText(row.price and ("Value: %s"):format(U.fmtMoney(row.price.best or row.price.vendor or 0)) or "")
    end
    if row.resolve and row.resolve.available then
      local rtxt = "route available"
      if row.routeKind == "gather" then
        rtxt = ("%d node area%s"):format(#row.resolve.areas, #row.resolve.areas == 1 and "" or "s")
      elseif row.routeKind == "mob" or row.routeKind == "skinning" then
        rtxt = ("%d farm%s"):format(#row.resolve.farms, #row.resolve.farms == 1 and "" or "s")
      elseif row.routeKind == "fishing" then
        rtxt = ("%d fishing area%s"):format(#row.resolve.groups, #row.resolve.groups == 1 and "" or "s")
      end
      b.route:SetText(rtxt)
      b.route:SetTextColor(W.COLORS.teal[1], W.COLORS.teal[2], W.COLORS.teal[3])
    else
      b.route:SetText("no route")
      b.route:SetTextColor(W.COLORS.muted[1], W.COLORS.muted[2], W.COLORS.muted[3])
    end
    b:SetScript("OnClick", function() D:Select(row.material) end)
    b:SetScript("OnEnter", function(self)
      if self.SetBackdropColor then
        local c = W.COLORS.panelAlt
        self:SetBackdropColor(c[1], c[2], c[3], 0.8)
      end
    end)
    b:SetScript("OnLeave", function(self)
      if self.SetBackdropColor and self.material ~= D.selected then self:SetBackdropColor(0, 0, 0, 0) end
    end)
    b:Show()
  end
  for i = #rows + 1, #self.rowFrames do self.rowFrames[i]:Hide() end
  local keep = false
  for _, row in ipairs(rows) do if row.material == self.selected then keep = true; break end end
  if not keep then self.selected = rows[1] and rows[1].material or nil end
  self:Select(self.selected)
end

function D:Select(material)
  self.selected = material
  local row
  for _, r in ipairs(self.rows) do if r.material == material then row = r; break end end
  if not row then
    self.dTitle:SetText("Select a material")
    self.dSub:SetText(""); self.dQuality:SetText(""); self.dStats:SetText(""); self.dPrice:SetText("")
    self.dRoutes:SetText(""); self.dRare:SetText("")
    for _, row in ipairs(self.locationRows) do row:Hide() end
    if self.locTitle then self.locTitle:Hide() end
    self.routeBtn:SetEnabled(false); self.mapBtn:SetEnabled(false); self.saveBtn:SetEnabled(false)
    return
  end
  local m = row
  self.dTitle:SetText(m.material)
  self.dSub:SetText(("%s%s"):format(table.concat(m.professions or {}, ", "),
    m.skillText and m.skillText ~= "" and (" · " .. m.skillText) or ""))
  self.dQuality:SetText(m.rare and "RESEARCH — rare/cooldown note" or "RESEARCH — guide route total")
  self.dStats:SetText(("Guide max: %s · sum: %s · source rows: %d\n%s"):format(
    m.maxQty and tostring(m.maxQty) or "varies", m.sumQty and tostring(m.sumQty) or "0",
    m.rows or 1,
    m.requirementType and m.requirementType ~= "" and m.requirementType or ""))
  local price = ns.Demand:GetPrice(m.material)
  if price then
    local p = { ("Vendor: %s"):format(price.vendor and U.fmtMoney(price.vendor) or "unknown") }
    if price.market then
      p[#p + 1] = ("Auctionator: %s net %s (%s)"):format(U.fmtMoney(price.market), U.fmtMoney(price.netMarket or price.market), price.freshness or "unknown")
    else
      p[#p + 1] = "Auctionator: no price"
    end
    self.dPrice:SetText(table.concat(p, " · "))
  else
    self.dPrice:SetText("No item id in the bundled data; price unavailable.")
  end
  local res = m.resolve
  local locations = ns.Demand:GetLocations(m.material)
  local lines = {}
  if res and res.available then
    lines[#lines + 1] = ("%d region%s with route data"):format(#locations, #locations == 1 and "" or "s")
  else
    lines[#lines + 1] = res and res.reason or "No route data."
  end
  self.dRoutes:SetText(table.concat(lines, "\n"))
  self.locTitle:Show()
  self.locTitle:ClearAllPoints()
  self.locTitle:SetPoint("TOPLEFT", self.dRoutes, "BOTTOMLEFT", 0, -4)
  local locShown = 0
  for i = 1, math.min(5, #locations) do
    local loc = locations[i]
    local row = self.locationRows[i]
    if not row then
      row = CreateFrame("Button", nil, detail)
      row:SetHeight(18)
      row.name = W.CreateLabel(row, "", 8, W.COLORS.text)
      row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
      row.name:SetWidth(224)
      row.name:SetJustifyH("LEFT")
      row.route = W.CreateButton(row, "Route", 46, 16)
      row.route:SetPoint("RIGHT", row, "RIGHT", 0, 0)
      self.locationRows[i] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", self.locTitle, "BOTTOMLEFT", 0, -2 - (i - 1) * 19)
    row.name:SetText(("%s (%d)"):format(loc.zone or ("Map " .. tostring(loc.map)), loc.count or 0))
    row.route:SetScript("OnClick", function() D:RouteLocation(loc.map) end)
    row:Show(); locShown = i
  end
  for i = #locations + 1, #self.locationRows do self.locationRows[i]:Hide() end
  if #locations == 0 then
    if not self.emptyLoc then
      self.emptyLoc = W.CreateLabel(detail, "No known locations yet. Play, gather and loot to collect them.", 8, W.COLORS.muted)
      self.emptyLoc:SetWidth(280); self.emptyLoc:SetJustifyH("LEFT"); self.emptyLoc:SetWordWrap(true)
    end
    self.emptyLoc:ClearAllPoints(); self.emptyLoc:SetPoint("TOPLEFT", self.locTitle, "BOTTOMLEFT", 0, -2); self.emptyLoc:Show()
  elseif self.emptyLoc then self.emptyLoc:Hide() end
  self.dRare:ClearAllPoints()
  self.dRare:SetPoint("TOPLEFT", self.locTitle, "BOTTOMLEFT", 0, -2 - math.max(1, locShown) * 19)
  self.dCaveat:ClearAllPoints()
  self.dCaveat:SetPoint("TOPLEFT", self.dRare, "BOTTOMLEFT", 0, -4)
  local rare = m.rare
  if rare then
    local rl = {}
    if rare.demandDriver then rl[#rl + 1] = "Driver: " .. rare.demandDriver end
    if rare.cooldown then rl[#rl + 1] = "Cooldown/restriction: " .. rare.cooldown end
    if rare.marketNote then rl[#rl + 1] = "Market note: " .. rare.marketNote end
    if rare.sourceURL then rl[#rl + 1] = "Source: " .. rare.sourceURL end
    self.dRare:SetText(table.concat(rl, "\n"))
  else
    self.dRare:SetText("")
  end
  local targetMap
  if locations[1] then targetMap = locations[1].map
  elseif res and res.available then
    if res.kind == "gather" and res.areas[1] then targetMap = res.areas[1].map
    elseif (res.kind == "mob" or res.kind == "skinning") and res.farms[1] then targetMap = res.farms[1].map
    elseif res.kind == "fishing" and res.groups[1] then targetMap = res.groups[1].map end
  end
  self.targetMap = targetMap
  self.routeBtn:SetEnabled(res and res.available or false)
  self.mapBtn:SetEnabled(targetMap ~= nil)
  self.saveBtn:SetEnabled(res and res.available or false)
  for _, b in ipairs(self.rowFrames) do
    if b.SetBackdropColor then
      if b.material == material then
        local c = W.COLORS.accent
        b:SetBackdropColor(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 1)
      elseif b:IsShown() then b:SetBackdropColor(0, 0, 0, 0) end
    end
  end
end

function D:RouteLocation(map)
  if not self.selected then return end
  local ok, err = ns.Demand:StartRouteAt(self.selected, map)
  if not ok then ns:Print("Demand route unavailable: " .. tostring(err)); return end
  ns:Print(("Demand route started: %s (%s)"):format(self.selected, ns.Compat.GetMapName(map)))
  ns.UI:RefreshStatus()
end

function D:Route()
  if not self.selected then return end
  local ok, err = ns.Demand:StartRouteAt(self.selected, self.targetMap)
  if not ok then ns:Print("Demand route unavailable: " .. tostring(err)); return end
  ns:Print(("Demand route started: %s"):format(self.selected))
  ns.UI:RefreshStatus()
end

function D:Map()
  if self.targetMap then ns.UI:ShowMap(self.targetMap) end
end

function D:SaveLoop()
  if not self.selected then return end
  local ok, res = ns.Demand:CreateRouteAt(self.selected, self.targetMap)
  if not ok then ns:Print("Could not create demand route: " .. tostring(res)); return end
  local route = res.route
  ns:Print(("Created route '%s' with %d point(s). It is now in Farms and Routes."):format(route.name, #route.points))
end
