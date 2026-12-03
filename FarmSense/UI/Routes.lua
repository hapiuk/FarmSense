-- FarmSense: route creation from collected data, plus route editing/recording.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local R = {
  areaRows = {}, categoryButtons = {}, targetRows = {}, routeRows = {}, pointRows = {},
  selectedMap = nil, selectedCategory = nil, selectedTargets = {}, selectedID = nil, targetSearch = "",
}
local TYPES = { { key = "mobs", label = "Mobs" }, { key = "reagents", label = "Reagents" }, { key = "nodes", label = "Nodes" } }
local TYPE_MAP = { mob = "mobs", material = "reagents", skin = "reagents", ore = "nodes", herb = "nodes", fish = "nodes", mixed = "nodes" }
ns.UI.Routes = R

local function makeRow(parent, height)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
      insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    b:SetBackdropColor(0, 0, 0, 0)
    b:SetBackdropBorderColor(0, 0, 0, 0)
  end
  b:SetHeight(height or 40)
  return b
end

local function highlight(row, on)
  if not row.SetBackdropColor then return end
  if on then
    local c = W.COLORS.accent
    row:SetBackdropColor(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 1)
    row:SetBackdropBorderColor(c[1], c[2], c[3], 0.8)
  else
    row:SetBackdropColor(0, 0, 0, 0)
    row:SetBackdropBorderColor(0, 0, 0, 0)
  end
end

function R:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.title = W.CreateLabel(f, "Routes", 14, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.hint = W.CreateLabel(f, "Build a route from your collected area data: area → type → target. Generated routes are added to Farms.", 9, W.COLORS.dim)
  self.hint:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -2)
  self.hint:SetWidth(610)
  self.hint:SetJustifyH("LEFT")

  self.nameBox = W.CreateEditBox(f, 170, "Route name")
  self.nameBox:SetPoint("TOPRIGHT", f, "TOPRIGHT", -116, 0)
  self.nameBox:SetText("Recorded route")
  self.recordBtn = W.CreateButton(f, "Record", 104, 20)
  self.recordBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  self.recordBtn:SetScript("OnClick", function() R:ToggleRecording() end)

  -- Left: wizard.
  local left = W.CreatePanel(f, nil)
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -32)
  left:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", 300, 0)
  self.left = left
  self.stepArea = W.CreateLabel(left, "1 · Choose area", 11, W.COLORS.accent)
  self.stepArea:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -8)
  local ascroll, acontent = W.CreateScroll(left, 284, 120)
  ascroll:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -28)
  ascroll:SetPoint("BOTTOMRIGHT", left, "TOPRIGHT", -6, -152)
  self.ascroll, self.acontent = ascroll, acontent

  self.stepType = W.CreateLabel(left, "2 · Choose type", 11, W.COLORS.accent)
  self.stepType:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -160)
  self.typeHint = W.CreateLabel(left, "Select an area first.", 8, W.COLORS.muted)
  self.typeHint:SetPoint("TOPLEFT", self.stepType, "BOTTOMLEFT", 0, -2)

  self.stepTarget = W.CreateLabel(left, "3 · Choose target", 11, W.COLORS.accent)
  self.stepTarget:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -224)
  self.targetBox = W.CreateEditBox(left, 284, "Search targets")
  self.targetBox:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -244)
  self.targetBox:SetScript("OnTextChanged", function(box)
    R.targetSearch = box:GetText() or ""
    R:RefreshTargets()
  end)
  local tscroll, tcontent = W.CreateScroll(left, 284, 128)
  tscroll:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -270)
  tscroll:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -6, 42)
  self.tscroll, self.tcontent = tscroll, tcontent

  self.generateBtn = W.CreateButton(left, "Generate route (0)", 142, 24)
  self.generateBtn:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 8, 8)
  self.generateBtn:SetScript("OnClick", function() R:Generate() end)
  self.selLabel = W.CreateLabel(left, "Select one or more targets", 8, W.COLORS.muted)
  self.selLabel:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 8, 36)
  self.selLabel:SetWidth(280)
  self.selLabel:SetJustifyH("LEFT")
  self.result = W.CreateLabel(left, "", 8, W.COLORS.dim)
  self.result:SetPoint("LEFT", self.generateBtn, "RIGHT", 6, 0)
  self.result:SetWidth(132)
  self.result:SetJustifyH("LEFT")
  self.result:SetWordWrap(true)

  -- Right: routes list + editor.
  local right = W.CreatePanel(f, nil)
  right:SetPoint("TOPLEFT", f, "TOPLEFT", 312, -32)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.right = right
  self.routesTitle = W.CreateLabel(right, "Saved & generated routes", 11, W.COLORS.accent)
  self.routesTitle:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -7)
  local rscroll, rcontent = W.CreateScroll(right, 566, 132)
  rscroll:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -26)
  rscroll:SetPoint("BOTTOMRIGHT", right, "TOPRIGHT", -8, -162)
  self.rscroll, self.rcontent = rscroll, rcontent

  self.dTitle = W.CreateLabel(right, "Select or generate a route", 12, W.COLORS.accent)
  self.dTitle:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -172)
  self.dTitle:SetWidth(550)
  self.dTitle:SetJustifyH("LEFT")
  self.dSub = W.CreateLabel(right, "", 8, W.COLORS.dim)
  self.dSub:SetPoint("TOPLEFT", self.dTitle, "BOTTOMLEFT", 0, -2)
  self.dSub:SetWidth(550)
  self.dSub:SetJustifyH("LEFT")

  self.addFarmBtn = W.CreateButton(right, "Add Farm", 78, 20)
  self.addFarmBtn:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -198)
  self.addFarmBtn:SetScript("OnClick", function() R:AddFarm() end)
  self.previewBtn = W.CreateButton(right, "Preview map", 82, 20)
  self.previewBtn:SetPoint("LEFT", self.addFarmBtn, "RIGHT", 4, 0)
  self.previewBtn:SetScript("OnClick", function() R:Preview() end)
  self.loopBtn = W.CreateButton(right, "Loop: off", 78, 20)
  self.loopBtn:SetPoint("LEFT", self.previewBtn, "RIGHT", 4, 0)
  self.loopBtn:SetScript("OnClick", function() R:ToggleLoop() end)
  self.renameBtn = W.CreateButton(right, "Rename", 60, 20)
  self.renameBtn:SetPoint("LEFT", self.loopBtn, "RIGHT", 4, 0)
  self.renameBtn:SetScript("OnClick", function() R:Rename() end)
  self.addBtn = W.CreateButton(right, "Add current", 84, 20)
  self.addBtn:SetPoint("LEFT", self.renameBtn, "RIGHT", 4, 0)
  self.addBtn:SetScript("OnClick", function() R:AddCurrent() end)
  self.delBtn = W.CreateButton(right, "Delete", 58, 20)
  self.delBtn:SetPoint("LEFT", self.addBtn, "RIGHT", 4, 0)
  self.delBtn:SetScript("OnClick", function() R:Delete() end)

  self.renameBox = W.CreateEditBox(right, 150, "New name")
  self.renameBox:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -224)
  self.pointsTitle = W.CreateLabel(right, "Points", 10, W.COLORS.accent)
  self.pointsTitle:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -254)
  local pscroll, pcontent = W.CreateScroll(right, 566, 165)
  pscroll:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -272)
  pscroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -8, 8)
  self.pscroll, self.pcontent = pscroll, pcontent

  self.recordPanel = W.CreatePanel(right, nil)
  self.recordPanel:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -10)
  self.recordPanel:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -10, 10)
  self.recordPanel:SetFrameLevel((right:GetFrameLevel() or 0) + 20)
  self.recordTitle = W.CreateLabel(self.recordPanel, "Route recorded", 15, W.COLORS.accent)
  self.recordTitle:SetPoint("TOPLEFT", self.recordPanel, "TOPLEFT", 12, -12)
  self.recordText = W.CreateLabel(self.recordPanel, "", 9, W.COLORS.text)
  self.recordText:SetPoint("TOPLEFT", self.recordTitle, "BOTTOMLEFT", 0, -8)
  self.recordText:SetWidth(540); self.recordText:SetJustifyH("LEFT"); self.recordText:SetWordWrap(true)
  self.recordSave = W.CreateButton(self.recordPanel, "Save to Farms", 120, 24)
  self.recordSave:SetPoint("BOTTOMLEFT", self.recordPanel, "BOTTOMLEFT", 12, 12)
  self.recordSave:SetScript("OnClick", function() R:SaveRecordingDraft() end)
  self.recordDiscard = W.CreateButton(self.recordPanel, "Discard", 80, 24)
  self.recordDiscard:SetPoint("LEFT", self.recordSave, "RIGHT", 6, 0)
  self.recordDiscard:SetScript("OnClick", function() R.recordPanel:Hide(); R.draft = nil; R:Refresh() end)
  self.recordPanel:Hide()

  self:Refresh()
end

function R:Refresh()
  if not self.frame then return end
  self.recordBtn:SetText(ns.Navigation:IsRecording() and "Stop & review" or "Record")
  self:RefreshAreas()
  self:RefreshCategories()
  self:RefreshTargets()
  self:RefreshRoutes()
  self:UpdateSelection()
end

function R:RefreshAreas()
  local areas = ns.RouteBuilder:GetAreas()
  self.areas = areas
  self.acontent:SetHeight(math.max(1, #areas * 38))
  for i, a in ipairs(areas) do
    local row = self.areaRows[i]
    if not row then
      row = makeRow(self.acontent, 34)
      row:SetPoint("TOPLEFT", self.acontent, "TOPLEFT", 0, -((i - 1) * 38))
      row:SetPoint("TOPRIGHT", self.acontent, "TOPRIGHT", -18, -((i - 1) * 38))
      row.icon = W.CreateIcon(row, 22, "Interface\\Icons\\INV_Misc_Map_01")
      row.icon:SetPoint("LEFT", row, "LEFT", 3, 0)
      row.name = W.CreateLabel(row, "", 9, W.COLORS.text)
      row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -2)
      row.name:SetWidth(190)
      row.name:SetJustifyH("LEFT")
      row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim)
      row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, 0)
      row.sub:SetWidth(230)
      row.sub:SetJustifyH("LEFT")
      row:SetScript("OnClick", function(self) R:SelectArea(self.map) end)
      self.areaRows[i] = row
    end
    row.map = a.map
    row.name:SetText(a.zone or ("Map " .. tostring(a.map)))
    row.sub:SetText(("%d points · %d mobs · %d nodes · %d fish · %d skin"):format(a.points or 0, a.mobs or 0, a.nodes or 0, a.fish or 0, a.skins or 0))
    highlight(row, self.selectedMap == a.map)
    row:Show()
  end
  for i = #areas + 1, #self.areaRows do self.areaRows[i]:Hide() end
  if #areas == 0 then
    if not self.emptyArea then
      self.emptyArea = W.CreateLabel(self.acontent, "No collected data yet. Play, loot and gather to populate areas.", 8, W.COLORS.muted)
      self.emptyArea:SetPoint("TOPLEFT", self.acontent, "TOPLEFT", 3, -3)
      self.emptyArea:SetWidth(260)
      self.emptyArea:SetJustifyH("LEFT")
    end
    self.emptyArea:Show()
  elseif self.emptyArea then self.emptyArea:Hide() end
end

function R:SelectArea(map)
  self.selectedMap = map
  self.selectedCategory = nil
  self.selectedTargets = {}
  self:RefreshCategories()
  self:RefreshTargets()
  for _, row in ipairs(self.areaRows) do highlight(row, row.map == map) end
end

function R:RefreshCategories()
  self.categoryButtons = self.categoryButtons or {}
  if not self.selectedMap then
    for _, b in pairs(self.categoryButtons) do b:Hide() end
    self.typeHint:SetText("Select an area first.")
    self.typeHint:Show()
    return
  end
  self.typeHint:Hide()
  for i, t in ipairs(TYPES) do
    local b = self.categoryButtons[i]
    if not b then
      b = W.CreateButton(self.left, t.label, 88, 18)
      self.categoryButtons[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.stepType, "BOTTOMLEFT", (i - 1) * 92, -18)
    b:SetText(t.label)
    b:Show()
    b:SetScript("OnClick", function() R:SelectCategory(t.key) end)
    if self.selectedCategory == t.key and b.SetBackdropColor then
      local a = W.COLORS.accent
      b:SetBackdropColor(a[1] * 0.3, a[2] * 0.3, a[3] * 0.3, 1)
    elseif b.SetBackdropColor then
      local p = W.COLORS.panelAlt
      b:SetBackdropColor(p[1], p[2], p[3], 1)
    end
  end
  for i = #TYPES + 1, #self.categoryButtons do self.categoryButtons[i]:Hide() end
end

function R:SelectCategory(key)
  key = TYPE_MAP[key] or key
  if key ~= "mobs" and key ~= "reagents" and key ~= "nodes" then key = "mobs" end
  self.selectedCategory = key
  self:RefreshCategories()
  self:RefreshTargets()
end

function R:RefreshTargets()
  local targets = {}
  if self.selectedMap and self.selectedCategory then
    local function addList(cat, sourceCat)
      for _, t in ipairs(ns.RouteBuilder:GetTargets(self.selectedMap, cat)) do
        t.category = sourceCat or cat
        targets[#targets + 1] = t
      end
    end
    if self.selectedCategory == "mobs" then
      addList("mob")
    elseif self.selectedCategory == "reagents" then
      addList("material")
      addList("skin")
    else
      addList("ore"); addList("herb"); addList("fish")
    end
  end
  local q = (self.targetSearch or ""):lower()
  if q ~= "" then
    local filtered = {}
    for _, t in ipairs(targets) do
      local hay = ((t.label or "") .. " " .. (t.sub or "") .. " " .. tostring(t.key or "")):lower()
      if hay:find(q, 1, true) then filtered[#filtered + 1] = t end
    end
    targets = filtered
  end
  table.sort(targets, function(a, b) return (a.count or 0) > (b.count or 0) end)
  self.targets = targets
  self.tcontent:SetHeight(math.max(1, #targets * 42))
  for i, t in ipairs(targets) do
    local row = self.targetRows[i]
    if not row then
      row = makeRow(self.tcontent, 38)
      row:SetPoint("TOPLEFT", self.tcontent, "TOPLEFT", 0, -((i - 1) * 42))
      row:SetPoint("TOPRIGHT", self.tcontent, "TOPRIGHT", -18, -((i - 1) * 42))
      row.icon = W.CreateIcon(row, 24)
      row.icon:SetPoint("LEFT", row, "LEFT", 3, 0)
      row.name = W.CreateLabel(row, "", 9, W.COLORS.text)
      row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 5, -2)
      row.name:SetWidth(190)
      row.name:SetJustifyH("LEFT")
      row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim)
      row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, 0)
      row.sub:SetWidth(220)
      row.sub:SetJustifyH("LEFT")
      row:SetScript("OnClick", function(self) R:ToggleTarget(self.category, self.targetKey) end)
      self.targetRows[i] = row
    end
    row.targetKey = t.key
    row.category = t.category
    local selectedKey = t.category .. ":" .. tostring(t.key)
    local selected = self.selectedTargets[selectedKey] ~= nil
    row.name:SetText((selected and "[x] " or "") .. (t.label or "target"))
    row.sub:SetText(t.sub or "")
    if type(t.icon) == "number" then
      row.icon:SetIcon(ns.Compat.GetItemIcon(t.icon) or W.ICONS.item)
    elseif t.icon == "ore" or t.icon == "nodes" then row.icon:SetIcon(W.ICONS.ore)
    elseif t.icon == "herb" then row.icon:SetIcon(W.ICONS.herb)
    elseif t.icon == "fish" then row.icon:SetIcon(W.ICONS.fish)
    elseif t.icon == "skin" then row.icon:SetIcon(W.ICONS.skin)
    elseif t.icon == "mob" then row.icon:SetIcon(W.GetCreatureIcon(t.label))
    else row.icon:SetIcon(W.ICONS.item) end
    highlight(row, selected)
    row:Show()
  end
  for i = #targets + 1, #self.targetRows do self.targetRows[i]:Hide() end
  self:UpdateSelection()
end

function R:ToggleTarget(category, key)
  category = category or self.selectedCategory
  if not category or not key then return end
  local actual = category
  local label = key
  for _, t in ipairs(self.targets or {}) do if t.key == key then actual = t.category or category; label = t.label; break end end
  local k = actual .. ":" .. tostring(key)
  if self.selectedTargets[k] then
    self.selectedTargets[k] = nil
  else
    self.selectedTargets[k] = { category = actual, key = key, label = label }
  end
  self:RefreshTargets()
end

function R:SelectTarget(key)
  self:ToggleTarget(self.selectedCategory, key)
end

function R:UpdateSelection()
  local count, labels = 0, {}
  for _, sel in pairs(self.selectedTargets) do count = count + 1; labels[#labels + 1] = sel.label end
  table.sort(labels)
  self.generateBtn:SetText(("Generate route (%d)"):format(count))
  if count == 0 then
    self.selLabel:SetText("Select one or more targets (mix types freely)")
  else
    self.selLabel:SetText(("%d selected: %s"):format(count, table.concat(labels, ", ")))
  end
end

function R:Generate()
  local selections = {}
  for _, sel in pairs(self.selectedTargets) do selections[#selections + 1] = sel end
  if not (self.selectedMap and #selections > 0) then
    ns:Print("Choose an area and at least one target first.")
    return
  end
  local px, py = ns.Compat.GetPlayerMapPosition(self.selectedMap)
  local start = (px and py) and { x = px, y = py } or nil
  local ok, res = ns.RouteBuilder:BuildMulti(self.selectedMap, selections, start)
  if not ok then ns:Print("Route not generated: " .. tostring(res)); self.result:SetText(tostring(res)); return end
  ns.UI.selectedFarmID = res.farm.id
  self.selectedID = res.route.id
  self.result:SetText(("Added to Farms: %s (%d points)"):format(res.farm.name, res.points or 0))
  ns:Print(("Added generated farm to Farms: %s (%d points, %d target(s))."):format(res.farm.name, res.points or 0, #selections))
  self:RefreshRoutes()
end

function R:RefreshRoutes()
  local routes = ns.Farms:GetRoutes()
  self.routes = routes
  self.rcontent:SetHeight(math.max(1, #routes * 36))
  for i, route in ipairs(routes) do
    local row = self.routeRows[i]
    if not row then
      row = makeRow(self.rcontent, 32)
      row:SetPoint("TOPLEFT", self.rcontent, "TOPLEFT", 0, -((i - 1) * 36))
      row:SetPoint("TOPRIGHT", self.rcontent, "TOPRIGHT", -6, -((i - 1) * 36))
      row.name = W.CreateLabel(row, "", 9, W.COLORS.text)
      row.name:SetPoint("LEFT", row, "LEFT", 5, 0)
      row.name:SetWidth(360)
      row.name:SetJustifyH("LEFT")
      row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim)
      row.sub:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row.sub:SetJustifyH("RIGHT")
      row:SetScript("OnClick", function(self) R:Select(self.routeID) end)
      self.routeRows[i] = row
    end
    row.routeID = route.id
    row.name:SetText((route.generated and "Generated: " or "") .. (route.name or "Route"))
    row.sub:SetText(("%d pts%s · %s"):format(#(route.points or {}), route.loop and " · loop" or "", ns.Compat.GetMapName(route.map)))
    highlight(row, self.selectedID == route.id)
    row:Show()
  end
  for i = #routes + 1, #self.routeRows do self.routeRows[i]:Hide() end
  if not self.selectedID or not ns.Farms:GetRoute(self.selectedID) then
    self.selectedID = routes[1] and routes[1].id or nil
  end
  self:Select(self.selectedID)
end

function R:Select(id)
  self.selectedID = id
  local route = id and ns.Farms:GetRoute(id)
  self.selectedRoute = route
  if not route then
    self.dTitle:SetText("Select or generate a route")
    self.dSub:SetText("Use the area → type → target builder, or record a walk.")
    self.renameBox:SetText("")
    for _, row in ipairs(self.pointRows) do row:Hide() end
    for _, b in ipairs({ self.addFarmBtn, self.previewBtn, self.loopBtn, self.renameBtn, self.addBtn, self.delBtn, self.renameBox }) do b:Hide() end
    return
  end
  for _, b in ipairs({ self.addFarmBtn, self.previewBtn, self.loopBtn, self.renameBtn, self.addBtn, self.delBtn, self.renameBox }) do b:Show() end
  self.dTitle:SetText(route.name or "Route")
  local overview = route.overview
  local ov = overview and (" · %d kills / %d items / %d nodes"):format(overview.kills or 0, overview.items or 0, overview.nodes or 0) or ""
  self.dSub:SetText(("%s · %d points%s%s"):format(ns.Compat.GetMapName(route.map), #(route.points or {}), route.loop and " · loop" or "", ov))
  self.loopBtn:SetText(route.loop and "Loop: on" or "Loop: off")
  local inFarms = self:RouteFarmID(route) and ns.Farms:IsSaved(self:RouteFarmID(route))
  self.addFarmBtn:SetText(inFarms and "In Farms" or "Add Farm")
  self.addFarmBtn:SetEnabled(not inFarms)
  -- Add current only makes sense for an unsaved working draft. Saved,
  -- generated and recorded routes are already complete, and appending the
  -- player's current position would silently corrupt their geometry.
  local showAdd = not (route.generated or route.recorded or inFarms)
  self.addBtn:SetShown(showAdd)
  self.delBtn:ClearAllPoints()
  if showAdd then
    self.delBtn:SetPoint("LEFT", self.addBtn, "RIGHT", 4, 0)
  else
    self.delBtn:SetPoint("LEFT", self.renameBtn, "RIGHT", 4, 0)
  end
  self.renameBox:SetText(route.name or "")
  for _, row in ipairs(self.routeRows) do highlight(row, row.routeID == id) end
  if ns.MapOverlay then ns.MapOverlay:SetRoute(route) end
  if ns.NavDisplay then ns.NavDisplay:PreviewRoute(route) end
  self:RefreshPoints(route)
end

function R:RefreshPoints(route)
  local points = route.points or {}
  for i, p in ipairs(points) do
    local row = self.pointRows[i]
    if not row then
      row = CreateFrame("Frame", nil, self.pcontent)
      row:SetHeight(20)
      row:SetWidth(540)
      row.label = W.CreateLabel(row, "", 9, W.COLORS.text)
      row.label:SetPoint("LEFT", row, "LEFT", 0, 0)
      row.label:SetWidth(380)
      row.label:SetJustifyH("LEFT")
      row.up = W.CreateButton(row, "Up", 38, 16)
      row.up:SetPoint("RIGHT", row, "RIGHT", -86, 0)
      row.down = W.CreateButton(row, "Dn", 38, 16)
      row.down:SetPoint("RIGHT", row, "RIGHT", -44, 0)
      row.del = W.CreateButton(row, "X", 34, 16)
      row.del:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      self.pointRows[i] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", self.pcontent, "TOPLEFT", 0, -(i - 1) * 22)
    row.label:SetText(("%d. %s  %.1f, %.1f"):format(i, p.title or p.kind or "point", p.x or 0, p.y or 0))
    row.up:SetScript("OnClick", function() if route.id then ns.Farms:MoveRoutePoint(route.id, i, -1); R:Refresh() end end)
    row.down:SetScript("OnClick", function() if route.id then ns.Farms:MoveRoutePoint(route.id, i, 1); R:Refresh() end end)
    row.del:SetScript("OnClick", function()
      if route.id then
        local ok, err = ns.Farms:RemoveRoutePoint(route.id, i)
        if not ok then ns:Print("Cannot remove point: " .. tostring(err)) end
        R:Refresh()
      end
    end)
    row:Show()
  end
  self.pcontent:SetHeight(math.max(1, #points * 22))
  for i = #points + 1, #self.pointRows do self.pointRows[i]:Hide() end
end

function R:ToggleRecording()
  if ns.Navigation:IsRecording() then
    local draft, err = ns.Navigation:StopRecording(self.nameBox:GetText() or "Recorded route", { defer = true, loop = true })
    if not draft then ns:Print("Recording not saved: " .. tostring(err)); return end
    self:ShowRecordingOverview(draft)
    self.recordBtn:SetText("Record")
    return
  else
    ns.Navigation:StartRecording(self.nameBox:GetText() or "Recorded route", nil)
    self.recordBtn:SetText("Stop & review")
  end
end

function R:ShowRecordingOverview(draft)
  self.draft = draft
  local o = draft.overview or {}
  local lines = {
    ("%s · %s"):format(draft.name or "Recorded route", ns.Compat.GetMapName(draft.map) or "?"),
    ("%d points · %s recorded"):format(o.points or #(draft.points or {}), ns.Util.fmtDuration(o.seconds or 0)),
    ("%d kills · %d loot windows · %d items"):format(o.kills or 0, o.lootWindows or 0, o.items or 0),
    ("%d nodes · %d fishing · %d skinning"):format(o.nodes or 0, o.fish or 0, o.skins or 0),
    "Review the route, then save it to Farms to keep it as a real farm overview.",
  }
  self.recordText:SetText(table.concat(lines, "\n"))
  self.recordPanel:Show()
  if ns.NavDisplay then ns.NavDisplay:PreviewRoute(draft) end
  if ns.MapOverlay then ns.MapOverlay:SetRoute(draft) end
end

function R:SaveRecordingDraft()
  local draft = self.draft
  if not draft then return end
  local pts = draft.points or {}
  local hub = pts[1]
  if not (draft.map and hub) then ns:Print("Recording has no usable map/point."); return end
  -- Persist the level evidence for the mobs actually killed while recording.
  -- Without this, a recorded farm has no NPC data and difficulty used to fall
  -- back to the whole-zone maximum. New recordings now carry their own camp.
  local npcs, npcSeen = {}, {}
  local levelMin, levelMax
  for _, row in pairs(draft.overview and draft.overview.killRows or {}) do
    local npcID = type(row) == "table" and tonumber(row.npcID)
    if npcID and not npcSeen[npcID] then
      local lo, hi, rank = ns:GetMobLevels(npcID)
      lo = tonumber(row.levelMin) or lo
      hi = tonumber(row.levelMax) or hi
      if lo and not hi then hi = lo end
      if hi and not lo then lo = hi end
      if lo then
        npcSeen[npcID] = true
        npcs[#npcs + 1] = { id = npcID, name = row.name, min = lo, max = hi, rank = row.rank or rank }
        levelMin = math.min(levelMin or lo, lo)
        levelMax = math.max(levelMax or hi, hi)
      end
    end
  end
  local farm = {
    id = "recorded:" .. tostring(ns.Util.hash(draft.name or "route")),
    name = draft.name or "Recorded route", zone = ns.Compat.GetMapName(draft.map), map = draft.map,
    side = "any", faction = "Any", hub = { x = hub.x, y = hub.y }, route = pts, spots = {},
    spawnCount = #pts, density = 3, confidence = "OBSERVED", generated = true, recorded = true,
    overview = draft.overview, source = { observations = "Route recording" },
    notes = "Recorded from your own walk. Overview includes your live loot, kills and gathering.",
    npcs = npcs, nodes = {}, drops = {}, questDrops = {},
    levelMin = levelMin, levelMax = levelMax, avgLevel = (levelMin and levelMax) and ((levelMin + levelMax) / 2) or nil,
    recordedAtLevel = ns.Compat.GetLevel(),
  }
  ns.Farms:SaveFarm(farm)
  local route = ns.Farms:SaveRoute(draft)
  if route then route.farmID = farm.id; ns.Farms:SaveRoute(route) end
  self.selectedID = route and route.id or nil
  self.draft = nil
  self.recordPanel:Hide()
  ns.UI.selectedFarmID = farm.id
  ns:Print(("Saved recorded route '%s' to Farms with %d point(s)."):format(farm.name, #pts))
  self:Refresh()
  ns.UI:SelectTab("farms")
  ns.UI.Farms:Select(farm.id)
end

function R:NewAtCurrent()
  local map = ns.Compat.GetMapID()
  local x, y = ns.Compat.GetPlayerMapPosition(map)
  if not (map and x and y) then ns:Print("Player position unavailable."); return end
  local route = ns.Farms:SaveRoute({
    name = self.nameBox:GetText() or "New route", map = map,
    points = { { map = map, x = x, y = y, title = "Start", kind = "waypoint" } }, loop = false,
    farmID = ns.UI.selectedFarmID,
  })
  if route then self.selectedID = route.id; self:Refresh() end
end

function R:AddCurrent()
  local route = self.selectedRoute
  if not route then return end
  local ok, err = ns.Navigation:AddCurrentPoint(route.id)
  if not ok then ns:Print("Could not add point: " .. tostring(err)) end
  self:Refresh()
end

function R:Preview()
  local route = self.selectedRoute
  if not route then return end
  if ns.MapOverlay then ns.MapOverlay:SetRoute(route); ns.MapOverlay:Refresh() end
  if ns.NavDisplay then ns.NavDisplay:PreviewRoute(route) end
  ns.UI:ShowMap(route.map)
end

function R:RouteFarmID(route)
  if not route then return nil end
  if route.farmID then return route.farmID end
  return "routefarm:" .. tostring(ns.Util.hash(tostring(route.id or route.name or "route") .. ":" .. tostring(route.map or 0)))
end

function R:AddFarm()
  local route = self.selectedRoute
  if not route then return end
  local farmID = self:RouteFarmID(route)
  if not farmID then return end
  if ns.Farms:IsSaved(farmID) then
    self:Refresh()
    return
  end
  local pts = ns.Util.copy(route.points or {})
  local hub = pts[1] or route.hub
  if not (route.map and hub and hub.x and hub.y) then
    ns:Print("This route has no usable map or start point.")
    return
  end
  -- Persist levels for any recorded kills so the farm difficulty is correct
  -- when it is re-added, even if the original observation cache was pruned.
  local npcs, seen = {}, {}
  local levelMin, levelMax
  for _, row in pairs((route.overview and route.overview.killRows) or {}) do
    local npcID = type(row) == "table" and tonumber(row.npcID)
    if npcID and not seen[npcID] then
      local lo, hi, rank = ns:GetMobLevels(npcID)
      lo = tonumber(row.levelMin) or lo
      hi = tonumber(row.levelMax) or hi
      if lo then
        seen[npcID] = true
        npcs[#npcs + 1] = { id = npcID, name = row.name, min = lo, max = hi, rank = row.rank or rank }
        levelMin = math.min(levelMin or lo, lo)
        levelMax = math.max(levelMax or hi, hi)
      end
    end
  end
  local farm = {
    id = farmID, name = route.name or "Recorded route",
    zone = ns.Compat.GetMapName(route.map), map = route.map,
    side = "any", faction = "Any", hub = { x = hub.x, y = hub.y }, route = pts, spots = {},
    spawnCount = #pts, density = 3, confidence = "OBSERVED",
    generated = route.generated == true, recorded = route.recorded == true,
    overview = route.overview, source = { observations = "Route editor" },
    notes = route.notes or "Added from the Routes tab.",
    npcs = npcs, nodes = {}, drops = {}, questDrops = {},
    levelMin = levelMin, levelMax = levelMax,
    avgLevel = (levelMin and levelMax) and ((levelMin + levelMax) / 2) or nil,
  }
  local ok, err = ns.Farms:SaveFarm(farm)
  if not ok then ns:Print("Could not add farm: " .. tostring(err)); return end
  ns.UI.selectedFarmID = farmID
  ns:Print(("Added '%s' to My Farms."):format(farm.name))
  self:Refresh()
  ns.UI:SelectTab("farms")
  ns.UI.Farms:Select(farmID)
end

function R:Rename()
  local route = self.selectedRoute
  if not route then return end
  local ok, err = ns.Farms:RenameRoute(route.id, self.renameBox:GetText() or "")
  if not ok then ns:Print("Rename failed: " .. tostring(err)) end
  self:Refresh()
end

function R:ToggleLoop()
  local route = self.selectedRoute
  if not route then return end
  ns.Farms:SetRouteLoop(route.id, not route.loop)
  self:Refresh()
end

function R:Delete()
  local route = self.selectedRoute
  if not route then return end
  ns.UI:Confirm(("Delete route '%s'?"):format(route.name or "route"), function()
    ns.Farms:DeleteRoute(route.id)
    R.selectedID = nil
    R:Refresh()
  end)
end
