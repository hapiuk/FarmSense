-- FarmSense: Observations tab - confirm what the addon is recording.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local O = { cards = {}, trackButtons = {}, areaRows = {}, journalRows = {} }
ns.UI.Observations = O

local TRACK = {
  { key = "trackKills", label = "Kills" },
  { key = "trackLoot", label = "Loot" },
  { key = "trackGathering", label = "Nodes" },
  { key = "trackSkinning", label = "Skinning" },
  { key = "trackFishing", label = "Fishing" },
}

function O:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.title = W.CreateLabel(f, "Observations", 14, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.hint = W.CreateLabel(f, "This is your confirmation screen: kill, loot, gather, skin and fish normally; rows appear here.", 9, W.COLORS.dim)
  self.hint:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -2)
  self.hint:SetWidth(880)
  self.hint:SetJustifyH("LEFT")
  self.clearBtn = W.CreateButton(f, "Clear event log", 100, 20)
  self.clearBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  self.clearBtn:SetScript("OnClick", function()
    ns.UI:Confirm("Clear only the event journal? Kills, loot, nodes, skinning/fishing records, route suggestions and farms are kept.", function()
      ns.Journal:Clear()
      O:Refresh()
    end)
  end)

  for i = 1, 6 do
    local c = W.CreateStatCard(f, 136, 54)
    c:SetPoint("TOPLEFT", f, "TOPLEFT", 0 + (i - 1) * 146, -28)
    self.cards[i] = c
  end

  local trackLabel = W.CreateLabel(f, "Tracking", 9, W.COLORS.dim)
  trackLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -92)
  local last = trackLabel
  for _, t in ipairs(TRACK) do
    local b = W.CreateButton(f, t.label, 82, 20)
    b:SetPoint("LEFT", last, "RIGHT", last == trackLabel and 8 or 4, 0)
    b.baseLabel = t.label
    b:SetScript("OnClick", function()
      ns.db.settings[t.key] = not (ns.db.settings[t.key] ~= false)
      ns:Emit("SETTINGS_CHANGED", t.key, ns.db.settings[t.key])
      O:Refresh()
    end)
    self.trackButtons[t.key] = b
    last = b
  end

  self.journalTitle = W.CreateLabel(f, "Recent activity", 11, W.COLORS.accent)
  self.journalTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -124)
  local jscroll, jcontent = W.CreateScroll(f, 535, 280)
  jscroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -142)
  jscroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", 535, 0)
  self.jscroll, self.jcontent = jscroll, jcontent

  self.areaTitle = W.CreateLabel(f, "Areas with data", 11, W.COLORS.accent)
  self.areaTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 550, -124)
  local ascroll, acontent = W.CreateScroll(f, 330, 280)
  ascroll:SetPoint("TOPLEFT", f, "TOPLEFT", 550, -142)
  ascroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.ascroll, self.acontent = ascroll, acontent

  self.areaPanel = W.CreatePanel(f, nil)
  self.areaPanel:SetAllPoints(f)
  self.areaPanel:SetFrameLevel((f:GetFrameLevel() or 0) + 30)
  self.areaPanel:EnableMouse(true)
  self.areaTitle2 = W.CreateLabel(self.areaPanel, "Area resources", 14, W.COLORS.accent)
  self.areaTitle2:SetPoint("TOPLEFT", self.areaPanel, "TOPLEFT", 12, -10)
  self.areaSub = W.CreateLabel(self.areaPanel, "", 9, W.COLORS.dim)
  self.areaSub:SetPoint("TOPLEFT", self.areaTitle2, "BOTTOMLEFT", 0, -2)
  self.areaSub:SetWidth(720); self.areaSub:SetJustifyH("LEFT")
  self.areaClose = W.CreateButton(self.areaPanel, "Close", 60, 20)
  self.areaClose:SetPoint("TOPRIGHT", self.areaPanel, "TOPRIGHT", -10, -8)
  self.areaClose:SetScript("OnClick", function() O:HideArea() end)
  self.areaCards = {}
  for i = 1, 4 do
    local c = W.CreateStatCard(self.areaPanel, 200, 52)
    c:SetPoint("TOPLEFT", self.areaPanel, "TOPLEFT", 10 + (i - 1) * 210, -40)
    self.areaCards[i] = c
  end
  self.areaChartTitle = W.CreateLabel(self.areaPanel, "Resource mix", 10, W.COLORS.accent)
  self.areaChartTitle:SetPoint("TOPLEFT", self.areaPanel, "TOPLEFT", 12, -102)
  self.areaChartRows = {}
  for i = 1, 5 do
    local row = CreateFrame("Frame", nil, self.areaPanel)
    row:SetSize(860, 15)
    row:SetPoint("TOPLEFT", self.areaPanel, "TOPLEFT", 12, -120 - (i - 1) * 16)
    row.name = W.CreateLabel(row, "", 8, W.COLORS.dim)
    row.name:SetPoint("LEFT", row, "LEFT", 0, 0); row.name:SetWidth(96); row.name:SetJustifyH("LEFT")
    row.bar = W.CreateBar(row, 610, 5)
    row.bar:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.value = W.CreateLabel(row, "", 8, W.COLORS.text)
    row.value:SetPoint("RIGHT", row, "RIGHT", -6, 0); row.value:SetJustifyH("RIGHT")
    self.areaChartRows[i] = row
  end
  local rscroll, rcontent = W.CreateScroll(self.areaPanel, 870, 260)
  rscroll:SetPoint("TOPLEFT", self.areaPanel, "TOPLEFT", 8, -208)
  rscroll:SetPoint("BOTTOMRIGHT", self.areaPanel, "BOTTOMRIGHT", -8, 8)
  self.resourceScroll, self.resourceContent = rscroll, rcontent
  self.resourceRows = {}
  self.areaPanel:Hide()

  self:Refresh()
end

function O:TrackingCounts()
  local kills, loots = 0, 0
  for _, mob in ipairs(ns.Observed:GetMobs()) do
    kills = kills + (mob.kills or 0); loots = loots + (mob.loots or 0)
  end
  local g = ns.Gathering:GetSummary()
  local areas = {}
  for _, m in ipairs(ns.Observed:GetMobs()) do areas[m.map] = true end
  for _, n in ipairs(ns.Gathering:GetNodes()) do areas[n.map] = true end
  for _, f in ipairs(ns.Gathering:GetFish()) do areas[f.map] = true end
  for _, sk in ipairs(ns.Gathering:GetSkins()) do areas[sk.map] = true end
  return kills, loots, g.nodes, g.fish, g.skins, U.count(areas)
end

function O:Refresh()
  if not self.frame then return end
  local kills, loots, nodes, fish, skins, areas = self:TrackingCounts()
  local data = {
    { U.fmtNumber(kills), "Kills", "observed", W.COLORS.good },
    { U.fmtNumber(loots), "Loot windows", "observed", W.COLORS.accent },
    { U.fmtNumber(nodes), "Nodes", "ore/herb", W.COLORS.teal },
    { U.fmtNumber(fish), "Fishing", "records", W.COLORS.teal },
    { U.fmtNumber(skins), "Skinning", "records", W.COLORS.accent2 or W.COLORS.accent },
    { U.fmtNumber(areas), "Areas", "with collected data", W.COLORS.dim },
  }
  for i, c in ipairs(self.cards) do c:SetCard(data[i][1], data[i][2], data[i][3], data[i][4]) end
  for key, b in pairs(self.trackButtons) do
    local on = ns.db.settings[key] ~= false
    b:SetText((on and "[x] " or "[ ] ") .. (b.baseLabel or "Track"))
    if b.SetBackdropColor then
      local c = on and W.COLORS.accent or W.COLORS.panelAlt
      b:SetBackdropColor(c[1] * (on and 0.32 or 1), c[2] * (on and 0.32 or 1), c[3] * (on and 0.32 or 1), 1)
    end
  end
  self:RefreshJournal()
  self:RefreshAreas()
  if self.areaPanel and self.areaPanel:IsShown() and self.areaMap then self:ShowArea(self.areaMap) end
end

function O:SetEventIcon(iconFrame, ev)
  if not iconFrame then return end
  local tex = iconFrame.icon or iconFrame
  if ev.kind == "kill" then
    W.SetMobIcon(tex, ev.npcID, ev.name)
  elseif ev.kind == "skin" then
    W.SetMobIcon(tex, ev.npcID, ev.name)
  elseif ev.kind == "loot" and ev.itemID then
    W.SetItemIcon(tex, ev.itemID)
    if tex.Show then tex:Show() end
  elseif ev.kind == "node" then
    tex:SetTexture(ev.nodeKind == "herb" and W.ICONS.herb or W.ICONS.ore)
  elseif ev.kind == "fish" then
    tex:SetTexture(W.ICONS.fish)
  elseif ev.kind == "session" then
    tex:SetTexture(W.ICONS.session)
  else
    tex:SetTexture(W.ICONS.item)
  end
  if tex.Show then tex:Show() end
end

function O:RefreshJournal()
  local events = ns.Journal:Get(40)
  self.jcontent:SetHeight(math.max(1, #events * 34))
  for i, ev in ipairs(events) do
    local row = self.journalRows[i]
    if not row then
      row = CreateFrame("Frame", nil, self.jcontent)
      row:SetHeight(30)
      row:SetPoint("TOPLEFT", self.jcontent, "TOPLEFT", 0, -((i - 1) * 34))
      row:SetPoint("TOPRIGHT", self.jcontent, "TOPRIGHT", -18, -((i - 1) * 34))
      row.icon = W.CreateIcon(row, 26)
      row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
      row.text = W.CreateLabel(row, "", 9, W.COLORS.text)
      row.text:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
      row.text:SetWidth(440)
      row.text:SetJustifyH("LEFT")
      row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim)
      row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -1)
      row.sub:SetWidth(440)
      row.sub:SetJustifyH("LEFT")
      self.journalRows[i] = row
    end
    -- Show the icon frame first; a recycled row may have been hidden when a
    -- previous item icon was not cached yet.
    row.icon:Show()
    self:SetEventIcon(row.icon, ev)
    row.text:SetText(ev.text or ev.kind)
    row.sub:SetText(("%s · %s · %s"):format(U.fmtAgo(ev.at), ev.zone or "?", ev.seed and "SEED" or "LIVE"))
    row:Show()
  end
  for i = #events + 1, #self.journalRows do self.journalRows[i]:Hide() end
end

function O:AddAreaResourceRow(kind, name, count, sub, icon)
  local idx = (self.areaCursor or 0) + 1
  local row = self.areaResourceCache[idx]
  if not row then
    row = CreateFrame("Frame", nil, self.resourceContent)
    row:SetHeight(20)
    row.icon = W.CreateIcon(row, 18); row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.name = W.CreateLabel(row, "", 9, W.COLORS.text); row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0); row.name:SetWidth(310); row.name:SetJustifyH("LEFT")
    row.value = W.CreateLabel(row, "", 9, W.COLORS.accent); row.value:SetPoint("RIGHT", row, "RIGHT", -6, 0); row.value:SetJustifyH("RIGHT")
    row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim); row.sub:SetPoint("LEFT", row.name, "RIGHT", 4, 0); row.sub:SetWidth(300); row.sub:SetJustifyH("LEFT")
    self.areaResourceCache[idx] = row
  end
  self.areaCursor = idx
  self.areaAllRows[#self.areaAllRows + 1] = row
  row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.resourceContent, "TOPLEFT", 0, -((idx - 1) * 22))
  row.name:SetText(tostring(name or kind))
  row.value:SetText(tostring(count or 0))
  row.sub:SetText(sub or "")
  if icon then row.icon:SetIcon(icon); row.icon:Show() else row.icon:Hide() end
  row:Show()
  return row
end

function O:AddAreaHeading(text, count)
  local idx = (self.areaCursor or 0) + 1
  local row = self.areaHeadingCache[idx]
  if not row then
    row = CreateFrame("Frame", nil, self.resourceContent); row:SetHeight(20)
    row.name = W.CreateLabel(row, "", 10, W.COLORS.accent); row.name:SetPoint("LEFT", row, "LEFT", 2, 0)
    self.areaHeadingCache[idx] = row
  end
  self.areaCursor = idx
  self.areaAllRows[#self.areaAllRows + 1] = row
  row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.resourceContent, "TOPLEFT", 0, -((idx - 1) * 22))
  row.name:SetText(("%s%s"):format(text, count and ("  (%d)"):format(count) or "")); row:Show()
end

function O:AddAreaEventRow(ev)
  local idx = (self.areaCursor or 0) + 1
  local row = self.areaEventCache[idx]
  if not row then
    row = CreateFrame("Frame", nil, self.resourceContent)
    row:SetHeight(22)
    row.icon = W.CreateIcon(row, 18); row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.text = W.CreateLabel(row, "", 9, W.COLORS.text)
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetWidth(620); row.text:SetJustifyH("LEFT")
    row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.sub:SetJustifyH("RIGHT")
    row.isAreaEvent = true
    self.areaEventCache[idx] = row
  end
  self.areaCursor = idx
  self.areaAllRows[#self.areaAllRows + 1] = row
  row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.resourceContent, "TOPLEFT", 0, -((idx - 1) * 22))
  row.icon:Show()
  self:SetEventIcon(row.icon, ev)
  row.text:SetText(ev.text or ev.kind)
  row.sub:SetText(("%s · %s"):format(U.fmtAgo(ev.at), ev.kind or "event"))
  row:Show()
end

function O:AddAreaTextRow(text)
  local idx = (self.areaCursor or 0) + 1
  local row = self.areaTextCache[idx]
  if not row then
    row = CreateFrame("Frame", nil, self.resourceContent); row:SetHeight(20)
    row.name = W.CreateLabel(row, "", 9, W.COLORS.muted); row.name:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.name:SetWidth(760); row.name:SetJustifyH("LEFT")
    self.areaTextCache[idx] = row
  end
  self.areaCursor = idx
  self.areaAllRows[#self.areaAllRows + 1] = row
  row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.resourceContent, "TOPLEFT", 0, -((idx - 1) * 22))
  row.name:SetText(text or ""); row:Show()
end

function O:HideArea()
  if self.areaPanel then self.areaPanel:Hide() end
  self.areaMap = nil
end

function O:ShowArea(map)
  if not map then return end
  self.areaMap = map
  self.areaTitle2:SetText(ns.Compat.GetMapName(map) .. " - collected resources")
  self.areaSub:SetText("Statistics, collected resources and recent events for this area. This pane is data-only; use Routes to generate a route.")
  for _, row in ipairs(self.areaAllRows or {}) do row:Hide() end
  self.areaResourceCache = self.areaResourceCache or {}
  self.areaHeadingCache = self.areaHeadingCache or {}
  self.areaEventCache = self.areaEventCache or {}
  self.areaTextCache = self.areaTextCache or {}
  self.areaAllRows = {}
  self.areaEventRows = {}
  self.areaCursor = 0
  local mobs = {}
  local areaKills, areaLoots = 0, 0
  for _, m in ipairs(ns.Observed:GetMobs(map)) do
    areaKills = areaKills + (m.kills or 0); areaLoots = areaLoots + (m.loots or 0)
    local key = tostring(m.id or m.name)
    local g = mobs[key]
    if not g then g = { id = m.id, name = m.name or key, kills = 0, loots = 0, items = {} }; mobs[key] = g end
    g.kills = g.kills + (m.kills or 0); g.loots = g.loots + (m.loots or 0)
    for id, n in pairs(m.items or {}) do g.items[id] = (g.items[id] or 0) + n end
  end
  local items = {}
  self:AddAreaHeading("Mobs")
  for _, m in pairs(mobs) do
    self:AddAreaResourceRow("mob", m.name, m.kills, ("kills · %d loots"):format(m.loots or 0), W.GetCreatureIcon(m.name))
    for id, n in pairs(m.items or {}) do items[id] = (items[id] or 0) + n end
  end
  self:AddAreaHeading("Materials")
  local itemSorted = {}
  for id, n in pairs(items) do itemSorted[#itemSorted + 1] = { id = id, n = n } end
  table.sort(itemSorted, function(a, b) return a.n > b.n end)
  for i = 1, math.min(20, #itemSorted) do
    local it = itemSorted[i]
    self:AddAreaResourceRow("item", ns.Compat.GetItemName(it.id), it.n, "", ns.Compat.GetItemIcon(it.id) or W.ICONS.item)
  end
  self:AddAreaHeading("Nodes")
  local nodeGroups = {}
  for _, n in ipairs(ns.Gathering:GetNodes()) do
    if n.map == map then
      local key = tostring(n.kind) .. ":" .. tostring(n.name)
      local g = nodeGroups[key] or { name = n.name or n.kind, kind = n.kind, count = 0 }
      g.count = g.count + (n.count or 1); nodeGroups[key] = g
    end
  end
  for _, n in pairs(nodeGroups) do self:AddAreaResourceRow("node", n.name, n.count, n.kind or "", n.kind == "herb" and W.ICONS.herb or W.ICONS.ore) end
  self:AddAreaHeading("Fishing / Skinning")
  for _, f in ipairs(ns.Gathering:GetFish()) do if f.map == map then self:AddAreaResourceRow("fish", "Fishing", f.catches or 0, "", W.ICONS.fish) end end
  for _, sk in ipairs(ns.Gathering:GetSkins()) do if sk.map == map then self:AddAreaResourceRow("skin", sk.name or "Skinning", sk.count or 0, "", W.GetCreatureIcon(sk.name)) end end
  local areaNodes, areaFish, areaSkins, itemTotal = 0, 0, 0, 0
  for _, n in pairs(nodeGroups) do areaNodes = areaNodes + (n.count or 0) end
  for _, f in ipairs(ns.Gathering:GetFish()) do if f.map == map then areaFish = areaFish + (f.catches or 0) end end
  for _, sk in ipairs(ns.Gathering:GetSkins()) do if sk.map == map then areaSkins = areaSkins + (sk.count or 0) end end
  for _, it in pairs(itemSorted) do itemTotal = itemTotal + (it.n or 0) end
  if self.areaCards then
    self.areaCards[1]:SetCard(U.fmtNumber(areaKills), "Kills", "in this area", W.COLORS.good)
    self.areaCards[2]:SetCard(U.fmtNumber(itemTotal), "Items", "collected", W.COLORS.accent)
    self.areaCards[3]:SetCard(U.fmtNumber(areaNodes), "Nodes", "gathered", W.COLORS.teal)
    self.areaCards[4]:SetCard(U.fmtNumber(areaFish + areaSkins), "Fish + skin", "records", W.COLORS.teal)
  end
  -- A small chart makes the shape of the area immediately legible: are there
  -- many kills, mostly nodes, or only fishing/skinning records?
  local chart = {
    { "Kills", areaKills, W.COLORS.good },
    { "Materials", itemTotal, W.COLORS.accent },
    { "Nodes", areaNodes, W.COLORS.teal },
    { "Fishing", areaFish, W.COLORS.teal },
    { "Skinning", areaSkins, W.COLORS.accent2 or W.COLORS.accent },
  }
  local chartMax = 1
  for _, c in ipairs(chart) do if (c[2] or 0) > chartMax then chartMax = c[2] end end
  if self.areaChartTitle then self.areaChartTitle:Show() end
  for i, c in ipairs(chart) do
    local row = self.areaChartRows and self.areaChartRows[i]
    if row then
      row.name:SetText(c[1])
      row.bar:SetValue((c[2] or 0) / chartMax)
      row.value:SetText(U.fmtNumber(c[2] or 0))
      row:Show()
    end
  end
  -- Recent events are part of the same area record, filtered by map and shown
  -- newest first. The journal is already newest-first, so no extra sort is
  -- needed; this keeps the panel consistent with the global Recent Activity.
  local areaEvents = {}
  for _, ev in ipairs(ns.Journal:Get(100)) do
    if ev.map == map then
      areaEvents[#areaEvents + 1] = ev
      if #areaEvents >= 20 then break end
    end
  end
  self:AddAreaHeading("Recent Events", #areaEvents)
  if #areaEvents == 0 then
    self:AddAreaTextRow("No recent events recorded in this area yet.")
  else
    for _, ev in ipairs(areaEvents) do self:AddAreaEventRow(ev) end
  end
  self.resourceRows = self.areaAllRows or {}
  for _, row in ipairs(self.areaAllRows or {}) do
    if row.isAreaEvent then self.areaEventRows[#self.areaEventRows + 1] = row end
  end
  self.resourceContent:SetHeight(math.max(1, (self.areaCursor or 1) * 22))
  self.areaPanel:Show()
  self.areaPanel:Raise()
end

function O:RefreshAreas()
  local maps = {}
  local function add(map, field, n, zone)
    if not map then return end
    local r = maps[map]
    if not r then r = { map = map, zone = zone or ns.Compat.GetMapName(map), kills = 0, loots = 0, nodes = 0, fish = 0, skins = 0 }; maps[map] = r end
    r[field] = (r[field] or 0) + (n or 0)
    if zone then r.zone = zone end
  end
  for _, mob in ipairs(ns.Observed:GetMobs()) do
    add(mob.map, "kills", mob.kills or 0, mob.zone)
    add(mob.map, "loots", mob.loots or 0, mob.zone)
  end
  for _, n in ipairs(ns.Gathering:GetNodes()) do add(n.map, "nodes", 1) end
  for _, f in ipairs(ns.Gathering:GetFish()) do add(f.map, "fish", 1) end
  for _, s in ipairs(ns.Gathering:GetSkins()) do add(s.map, "skins", 1) end
  local list = {}
  for _, r in pairs(maps) do list[#list + 1] = r end
  table.sort(list, function(a, b)
    local as = (a.kills or 0) + (a.loots or 0) + (a.nodes or 0) + (a.fish or 0) + (a.skins or 0)
    local bs = (b.kills or 0) + (b.loots or 0) + (b.nodes or 0) + (b.fish or 0) + (b.skins or 0)
    if as ~= bs then return as > bs end
    return (a.zone or "") < (b.zone or "")
  end)
  self.acontent:SetHeight(math.max(1, #list * 56))
  for i, r in ipairs(list) do
    local row = self.areaRows[i]
    if not row then
      local ok, btn = pcall(CreateFrame, "Button", nil, self.acontent, "BackdropTemplate")
      row = ok and btn or CreateFrame("Button", nil, self.acontent)
      row:SetHeight(50)
      row:SetPoint("TOPLEFT", self.acontent, "TOPLEFT", 0, -((i - 1) * 56))
      row:SetPoint("TOPRIGHT", self.acontent, "TOPRIGHT", -18, -((i - 1) * 56))
      if row.SetBackdrop then
        row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
          insets = { left = 0, right = 0, top = 0, bottom = 0 } })
        row:SetBackdropColor(0, 0, 0, 0)
        row:SetBackdropBorderColor(0, 0, 0, 0)
      end
      row.name = W.CreateLabel(row, "", 10, W.COLORS.text)
      row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -3)
      row.name:SetWidth(250)
      row.name:SetJustifyH("LEFT")
      row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim)
      row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
      row.sub:SetWidth(250)
      row.sub:SetJustifyH("LEFT")
      row.route = W.CreateButton(row, "View", 50, 18)
      row.route:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      row:SetScript("OnClick", function(self) if self.map then O:ShowArea(self.map) end end)
      row:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then
          local c = W.COLORS.accent
          self:SetBackdropColor(c[1] * 0.12, c[2] * 0.12, c[3] * 0.12, 1)
          self:SetBackdropBorderColor(c[1], c[2], c[3], 0.45)
        end
      end)
      row:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then
          self:SetBackdropColor(0, 0, 0, 0)
          self:SetBackdropBorderColor(0, 0, 0, 0)
        end
      end)
      self.areaRows[i] = row
    end
    -- Areas are sorted by activity, so a reused row must move to its new slot.
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", self.acontent, "TOPLEFT", 0, -((i - 1) * 56))
    row:SetPoint("TOPRIGHT", self.acontent, "TOPRIGHT", -18, -((i - 1) * 56))
    row.map = r.map
    row.route.map = r.map
    row.name:SetText(r.zone or ("Map " .. tostring(r.map)))
    row.sub:SetText(("%d kills · %d loots · %d nodes · %d fish · %d skins"):format(r.kills or 0, r.loots or 0, r.nodes or 0, r.fish or 0, r.skins or 0))
    row.route:SetScript("OnClick", function(self) O:ShowArea(self.map) end)
    row:Show()
  end
  for i = #list + 1, #self.areaRows do self.areaRows[i]:Hide() end
  if #list == 0 then
    if not self.emptyArea then
      self.emptyArea = W.CreateLabel(self.acontent, "No observations yet.", 9, W.COLORS.muted)
      self.emptyArea:SetPoint("TOPLEFT", self.acontent, "TOPLEFT", 4, -4)
    end
    self.emptyArea:Show()
  elseif self.emptyArea then self.emptyArea:Hide() end
end
