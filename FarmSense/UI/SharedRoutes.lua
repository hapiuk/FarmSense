-- FarmSense: Shared Routes / Community tab.
--
-- This is a local community library. The addon has no network transport and no
-- server: players share routes by copying text out of one addon and pasting it
-- into another (or into the Import box). All performance figures are labelled
-- estimates; below the validation threshold a route is never presented as the
-- best farm.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util
local S = ns.Sharing

local V = {
  rows = {}, headerRows = {},
  selectedID = nil, selectedRoute = nil,
  search = "", profession = "all", resource = "all", faction = "all", routeType = "all",
  level = "all", zone = "all", sort = "popularity",
  detailWidgets = {}, materialRows = {}, historyRows = {},
}
ns.UI.SharedRoutes = V

local PROFESSIONS = {
  { key = "all", label = "All" }, { key = "mining", label = "Mining" },
  { key = "herbalism", label = "Herbalism" }, { key = "skinning", label = "Skinning" },
  { key = "mob", label = "Mob farming" }, { key = "fishing", label = "Fishing" },
}
local RESOURCES = {
  { key = "all", label = "All" }, { key = "ore", label = "Ore" }, { key = "herb", label = "Herbs" },
  { key = "skin", label = "Skins" }, { key = "fish", label = "Fish" }, { key = "item", label = "Items" },
  { key = "mob", label = "Mobs" },
}
local FACTIONS = { { key = "all", label = "All" }, { key = "Alliance", label = "Alliance" },
  { key = "Horde", label = "Horde" }, { key = "Any", label = "Any" } }
local TYPES = { { key = "all", label = "All" }, { key = "recorded", label = "Recorded" },
  { key = "generated", label = "Generated" } }
local LEVELS = {
  { key = "all", label = "All levels" }, { key = "1-10", label = "1–10", lo = 1, hi = 10 },
  { key = "11-20", label = "11–20", lo = 11, hi = 20 }, { key = "21-30", label = "21–30", lo = 21, hi = 30 },
  { key = "31-40", label = "31–40", lo = 31, hi = 40 }, { key = "41-60", label = "41–60", lo = 41, hi = 60 },
}
local SORTS = {
  { key = "popularity", label = "Popularity" }, { key = "recent", label = "Recent" },
  { key = "gph", label = "Gold/hour" }, { key = "xph", label = "XP/hour" },
  { key = "duration", label = "Duration" }, { key = "rating", label = "Rating" },
}

local function short(text, limit)
  text = tostring(text or "")
  if #text <= limit then return text end
  return text:sub(1, math.max(1, limit - 3)) .. "..."
end

local function labelFor(list, key)
  for _, item in ipairs(list) do if item.key == key then return item.label end end
  return tostring(key)
end

local function nextInList(list, key)
  local idx = 1
  for i, item in ipairs(list) do if item.key == key then idx = i; break end end
  return list[(idx % #list) + 1].key
end

local function levelRange(key)
  for _, item in ipairs(LEVELS) do if item.key == key then return item.lo, item.hi end end
end

local function validated(route)
  return S:IsValidated(route and route.stats)
end

local function typeLabel(route)
  return route and route.routeType == "generated" and "Generated" or "Recorded"
end

local function factionText(route)
  return route and route.faction or "Any"
end

local function levelText(route)
  if route and route.levelMin and route.levelMax then
    return ("%d–%d"):format(route.levelMin, route.levelMax)
  end
  return "Level ?"
end

local function resourceText(route)
  local names = {}
  for _, res in ipairs(route and route.resources or {}) do
    names[#names + 1] = res.name
    if #names >= 3 then break end
  end
  if #names == 0 then return "No materials listed" end
  return table.concat(names, ", ")
end

local function gphText(route)
  local st = route and route.stats
  if not (st and (st.gph or 0) > 0) then return "—" end
  return "~" .. U.fmtMoneyRate(st.gph)
end

local function xphText(route)
  local st = route and route.stats
  if not (st and (st.xph or 0) > 0) then return "—" end
  return "~" .. U.fmtNumber(st.xph) .. " XP/h"
end

local function sampleText(route)
  local st = route and route.stats
  if not st or (st.runs or 0) == 0 then return "No community runs yet" end
  return ("%d run%s · %d contributor%s"):format(st.runs, st.runs == 1 and "" or "s",
    st.contributors or 0, (st.contributors or 0) == 1 and "" or "s")
end

local function confidenceText(route)
  local st = route and route.stats
  if not st or (st.runs or 0) == 0 then return "No performance data", W.COLORS.muted end
  if validated(route) then return "Community-validated performance", W.COLORS.good end
  return "Low sample size — treat as indicative only", W.COLORS.warn
end

local function selectedStatus(routeID)
  if not routeID then return nil end
  return S:GetUpdateStatus(routeID)
end

-- --- construction ----------------------------------------------------------

function V:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.detailWidgets = {}
  self.rows, self.headerRows = {}, {}
  self.materialRows, self.historyRows = {}, {}

  self.title = W.CreateLabel(f, "Shared Routes", 14, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.hint = W.CreateLabel(f, "Routes pasted from other players. Nothing is uploaded.", 9, W.COLORS.dim)
  self.hint:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -2)
  self.hint:SetWidth(520)
  self.hint:SetJustifyH("LEFT")

  self.importBtn = W.CreateButton(f, "Import", 70, 20)
  self.importBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  self.importBtn:SetScript("OnClick", function() V:ShowImport() end)
  self.shareBtn = W.CreateButton(f, "Share route", 92, 20)
  self.shareBtn:SetPoint("TOPRIGHT", self.importBtn, "TOPLEFT", -4, 0)
  self.shareBtn:SetScript("OnClick", function() V:ShowShare() end)

  -- Left: filters and route cards.
  local left = W.CreatePanel(f, nil)
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -34)
  left:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", 418, 0)
  self.left = left

  self.searchBox = W.CreateEditBox(left, 392, "Search routes, zones, resources")
  self.searchBox:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -8)
  self.searchBox:SetScript("OnTextChanged", function(box)
    V.search = box:GetText() or ""
    V:RefreshList()
  end)

  self.sortBtn = W.CreateButton(left, "Sort: Popularity", 140, 20)
  self.sortBtn:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -38)
  self.sortBtn:SetScript("OnClick", function()
    V.sort = nextInList(SORTS, V.sort); V:Refresh()
  end)
  self.filtersBtn = W.CreateButton(left, "Filters", 120, 20)
  self.filtersBtn:SetPoint("LEFT", self.sortBtn, "RIGHT", 4, 0)
  self.filtersBtn:SetScript("OnClick", function() V:ShowFilters() end)
  self.resetBtn = W.CreateButton(left, "Clear", 70, 20)
  self.resetBtn:SetPoint("LEFT", self.filtersBtn, "RIGHT", 4, 0)
  self.resetBtn:SetScript("OnClick", function() V:ResetFilters() end)

  local scroll, content = W.CreateScroll(left, 400, 300)
  scroll:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -70)
  scroll:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -6, 6)
  self.scroll, self.content = scroll, content

  self.emptyList = W.CreateLabel(content, "No community routes loaded yet.", 10, W.COLORS.dim)
  self.emptyList:SetPoint("TOPLEFT", content, "TOPLEFT", 6, -10)
  self.emptyList:SetWidth(370); self.emptyList:SetJustifyH("LEFT")
  self.emptyList:SetWordWrap(true)

  -- Right: route detail.
  local detail = W.CreatePanel(f, nil)
  detail:SetPoint("TOPLEFT", f, "TOPLEFT", 430, -34)
  detail:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.detail = detail
  local dscroll, dcontent = W.CreateScroll(detail, 440, 360)
  dscroll:SetPoint("TOPLEFT", detail, "TOPLEFT", 6, -6)
  dscroll:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -6, 46)
  self.dscroll, self.dcontent = dscroll, dcontent

  self.emptyDetail = W.CreateLabel(dcontent, "Select a route to inspect its waypoints, materials and community performance.", 10, W.COLORS.dim)
  self.emptyDetail:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -8)
  self.emptyDetail:SetWidth(420); self.emptyDetail:SetJustifyH("LEFT"); self.emptyDetail:SetWordWrap(true)

  self.dTitle = self:Track(W.CreateLabel(dcontent, "", 15, W.COLORS.accent))
  self.dTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -4)
  self.dTitle:SetWidth(430); self.dTitle:SetJustifyH("LEFT")
  if self.dTitle.SetWordWrap then self.dTitle:SetWordWrap(false) end
  if self.dTitle.SetMaxLines then self.dTitle:SetMaxLines(1) end
  self.dSub = self:Track(W.CreateLabel(dcontent, "", 9, W.COLORS.dim))
  self.dSub:SetPoint("TOPLEFT", self.dTitle, "BOTTOMLEFT", 0, -1)
  self.dSub:SetWidth(430); self.dSub:SetJustifyH("LEFT")
  if self.dSub.SetWordWrap then self.dSub:SetWordWrap(false) end
  if self.dSub.SetMaxLines then self.dSub:SetMaxLines(1) end
  self.dAuthor = self:Track(W.CreateLabel(dcontent, "", 8, W.COLORS.teal))
  self.dAuthor:SetPoint("TOPLEFT", self.dSub, "BOTTOMLEFT", 0, -1)
  self.dAuthor:SetWidth(430); self.dAuthor:SetJustifyH("LEFT")
  if self.dAuthor.SetWordWrap then self.dAuthor:SetWordWrap(false) end
  if self.dAuthor.SetMaxLines then self.dAuthor:SetMaxLines(1) end

  self.preview = self:Track(CreateFrame("Frame", nil, dcontent, "BackdropTemplate"))
  self.preview:SetSize(430, 160)
  self.preview:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -52)
  if self.preview.SetBackdrop then
    self.preview:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
      edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    self.preview:SetBackdropColor(0.02, 0.025, 0.034, 1)
    local b = W.COLORS.border
    self.preview:SetBackdropBorderColor(b[1], b[2], b[3], 1)
  end
  self.preview.bg = self.preview:CreateTexture(nil, "BACKGROUND")
  self.preview.bg:SetPoint("TOPLEFT", self.preview, "TOPLEFT", 1, -1)
  self.preview.bg:SetPoint("BOTTOMRIGHT", self.preview, "BOTTOMRIGHT", -1, 1)
  self.preview.bg:SetColorTexture(0.02, 0.025, 0.034, 1)
  self.preview.grid = {}
  for i = 1, 4 do
    local t = self.preview:CreateTexture(nil, "BACKGROUND")
    t:SetColorTexture(0.2, 0.22, 0.27, 0.4)
    t:SetWidth(1); t:SetHeight(158)
    t:SetPoint("TOPLEFT", self.preview, "TOPLEFT", i * 86, -1)
    self.preview.grid[#self.preview.grid + 1] = t
  end
  for i = 1, 3 do
    local t = self.preview:CreateTexture(nil, "BACKGROUND")
    t:SetColorTexture(0.2, 0.22, 0.27, 0.4)
    t:SetHeight(1); t:SetWidth(428)
    t:SetPoint("TOPLEFT", self.preview, "TOPLEFT", 1, -i * 40)
    self.preview.grid[#self.preview.grid + 1] = t
  end
  self.preview.note = self.preview:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  self.preview.note:SetPoint("TOPLEFT", self.preview, "TOPLEFT", 6, -5)
  self.preview.note:SetTextColor(W.COLORS.dim[1], W.COLORS.dim[2], W.COLORS.dim[3])
  if self.preview.note.SetFont then
    local font = self.preview.note:GetFont()
    if font then self.preview.note:SetFont(font, 8, "") end
  end
  self.preview.dots, self.preview.lines, self.preview.pips = {}, {}, {}

  self.perfTitle = self:Track(W.CreateLabel(dcontent, "Performance", 11, W.COLORS.accent))
  self.perfTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -220)
  self.cards = {}
  for i = 1, 4 do
    local c = self:Track(W.CreateStatCard(dcontent, 104, 50))
    c:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2 + (i - 1) * 110, -238)
    self.cards[i] = c
  end
  self.sampleLine = self:Track(W.CreateLabel(dcontent, "", 8, W.COLORS.dim))
  self.sampleLine:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -294)
  self.sampleLine:SetWidth(430); self.sampleLine:SetJustifyH("LEFT"); self.sampleLine:SetWordWrap(true)
  self.estimateLine = self:Track(W.CreateLabel(dcontent, "Gold/hour is an estimate based on recorded cash and vendor/market loot value, not a guaranteed sale price. Community figures come from the local catalog entry and cannot be independently verified by the addon.", 8, W.COLORS.muted))
  self.estimateLine:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -320)
  self.estimateLine:SetWidth(430); self.estimateLine:SetJustifyH("LEFT"); self.estimateLine:SetWordWrap(true)
  self.localLine = self:Track(W.CreateLabel(dcontent, "", 8, W.COLORS.teal))
  self.localLine:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -338)
  self.localLine:SetWidth(430); self.localLine:SetJustifyH("LEFT")

  self.materialTitle = self:Track(W.CreateLabel(dcontent, "Materials & resources", 11, W.COLORS.accent))
  self.materialTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -356)
  self.noMaterials = self:Track(W.CreateLabel(dcontent, "No material list was supplied with this route.", 8, W.COLORS.muted))
  self.noMaterials:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -374)
  self.noMaterials:SetWidth(430); self.noMaterials:SetJustifyH("LEFT")

  self.communityTitle = self:Track(W.CreateLabel(dcontent, "Community", 11, W.COLORS.accent))
  self.communityTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -464)
  self.communityLines = {}
  for i = 1, 4 do
    local l = self:Track(W.CreateLabel(dcontent, "", 8, W.COLORS.dim))
    l:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -482 - (i - 1) * 14)
    l:SetWidth(430); l:SetJustifyH("LEFT"); l:SetWordWrap(true)
    self.communityLines[i] = l
  end

  self.communityNote = self:Track(W.CreateLabel(dcontent, "Report or block another player wherever the route was shared; the addon has no report transport.", 7, W.COLORS.muted))
  self.communityNote:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -540)
  self.communityNote:SetWidth(430); self.communityNote:SetJustifyH("LEFT")

  self.historyTitle = self:Track(W.CreateLabel(dcontent, "Route history", 11, W.COLORS.accent))
  self.historyTitle:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 2, -558)
  self.noHistory = self:Track(W.CreateLabel(dcontent, "No version history supplied.", 8, W.COLORS.muted))
  self.noHistory:SetPoint("TOPLEFT", dcontent, "TOPLEFT", 4, -576)
  self.noHistory:SetWidth(430); self.noHistory:SetJustifyH("LEFT")

  self.actionStatus = W.CreateLabel(detail, "", 8, W.COLORS.warn)
  self.actionStatus:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 34)
  self.actionStatus:SetWidth(450); self.actionStatus:SetJustifyH("LEFT")

  self.addBtn = W.CreateButton(detail, "Add to My Farms", 150, 22)
  self.addBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 8, 8)
  self.addBtn:SetScript("OnClick", function() V:Add() end)
  self.updateBtn = W.CreateButton(detail, "Update copy", 108, 22)
  self.updateBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 164, 8)
  self.updateBtn:SetScript("OnClick", function() V:UpdateCopy() end)
  self.renameBtn = W.CreateButton(detail, "Rename copy", 96, 22)
  self.renameBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 278, 8)
  self.renameBtn:SetScript("OnClick", function() V:ShowRename() end)
  self.mapBtn = W.CreateButton(detail, "Map", 62, 22)
  self.mapBtn:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 380, 8)
  self.mapBtn:SetScript("OnClick", function() V:MapRoute() end)

  self:ClearDetail()
  self:Refresh()
  self:_RegisterEvents()
end

function V:Track(widget)
  self.detailWidgets[#self.detailWidgets + 1] = widget
  return widget
end

function V:ClearDetail()
  self.emptyDetail:Show()
  for _, w in ipairs(self.detailWidgets) do w:Hide() end
  for _, row in ipairs(self.materialRows) do row:Hide() end
  for _, row in ipairs(self.historyRows) do row:Hide() end
  for _, b in ipairs({ self.addBtn, self.updateBtn, self.renameBtn, self.mapBtn }) do b:Hide() end
  self.actionStatus:SetText("")
end

function V:_RegisterEvents()
  if self._events then return end
  self._events = true
  ns:On("COMMUNITY_UPDATED", function()
    if ns.UI and V.frame and V.frame:IsShown() then V:Refresh() end
  end)
  ns:On("FARMS_UPDATED", function()
    if ns.UI and V.frame and V.frame:IsShown() then V:RefreshList() end
  end)
  ns:On("SETTINGS_CHANGED", function()
    if ns.UI and V.frame and V.frame:IsShown() then V:Refresh() end
  end)
end

-- --- filters and list ------------------------------------------------------

function V:AllRoutes()
  local all = S:GetCatalogList()
  local seen = {}
  for _, route in ipairs(all) do seen[route.id] = true end
  -- Imported copies survive source removal. Keep them browsable/manageable
  -- here (rename, map) even when the author's library entry is gone; their
  -- performance data is intentionally not invented.
  for _, farm in ipairs(ns.Farms:GetSaved()) do
    local c = farm.community
    if c and c.id and not seen[c.id] then
      seen[c.id] = true
      all[#all + 1] = {
        id = c.id, version = c.version, name = farm.name, zone = farm.zone, map = farm.map,
        faction = farm.faction or "Any", levelMin = farm.levelMin, levelMax = farm.levelMax,
        routeType = farm.generated and "generated" or "recorded",
        professions = U.copy(c.professions or {}), resources = U.copy(c.resources or {}),
        author = c.author or "Anonymous", attribution = c.attribution, authorCharacter = c.authorCharacter,
        updatedAt = c.publishedAt or c.importedAt, description = c.description or farm.notes or "",
        interface = c.interface, addonVersion = c.addonVersion,
        hub = farm.hub, waypoints = farm.route, stats = nil, history = {}, _localOnly = true,
      }
    end
  end
  return all
end

function V:FindRoute(id)
  if not id then return nil end
  for _, route in ipairs(self.allRoutes or {}) do if route.id == id then return route end end
  return S:GetCatalogRoute(id)
end

function V:ZoneList()
  local seen, out = {}, {}
  for _, route in ipairs(self:AllRoutes()) do
    local z = route.zone
    if z and z ~= "" and not seen[z] then seen[z] = true; out[#out + 1] = z end
  end
  table.sort(out)
  return out
end

function V:CycleZone()
  local zones = self:ZoneList()
  if self.zone ~= "all" then
    local found = false
    for _, z in ipairs(zones) do if z == self.zone then found = true; break end end
    if not found then self.zone = "all"; return self:Refresh() end
  end
  if #zones == 0 then self.zone = "all"; return self:Refresh() end
  if self.zone == "all" then self.zone = zones[1]
  else
    local idx = 1
    for i, z in ipairs(zones) do if z == self.zone then idx = i; break end end
    if idx >= #zones then self.zone = "all" else self.zone = zones[idx + 1] end
  end
  self:Refresh()
end

function V:ActiveFilterCount()
  local n = 0
  if self.profession ~= "all" then n = n + 1 end
  if self.resource ~= "all" then n = n + 1 end
  if self.faction ~= "all" then n = n + 1 end
  if self.routeType ~= "all" then n = n + 1 end
  if self.level ~= "all" then n = n + 1 end
  if self.zone ~= "all" then n = n + 1 end
  return n
end

function V:ResetFilters()
  self.search = ""
  self.profession, self.resource, self.faction = "all", "all", "all"
  self.routeType, self.level, self.zone = "all", "all", "all"
  if self.searchBox then self.searchBox:SetText("") end
  self:Refresh()
end

function V:FilterZones()
  local out = { { key = "all", label = "All" } }
  for _, z in ipairs(self:ZoneList()) do out[#out + 1] = { key = z, label = z } end
  return out
end

function V:FilterList(key)
  if key == "profession" then return PROFESSIONS end
  if key == "resource" then return RESOURCES end
  if key == "faction" then return FACTIONS end
  if key == "routeType" then return TYPES end
  if key == "level" then return LEVELS end
  return self:FilterZones()
end

function V:FilterValueText(key)
  local list = self:FilterList(key)
  if key == "zone" then return self.zone == "all" and "All" or self.zone end
  return labelFor(list, self[key])
end

function V:CycleFilter(key)
  if key == "zone" then
    self:CycleZone()
    self:RefreshFilterDialog()
    return
  end
  self[key] = nextInList(self:FilterList(key), self[key])
  self:Refresh()
end

function V:RefreshFilterDialog()
  if not self.filterDialog then return end
  for key, row in pairs(self.filterDialog.rows) do
    row.btn:SetText(self:FilterValueText(key))
  end
end

function V:ShowFilters()
  local f = self.filterDialog
  if not f then
    f = W.CreatePanel(UIParent, "FarmSenseRouteFilters")
    f:SetSize(430, 350)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f.title = W.CreateLabel(f, "Filter routes", 14, W.COLORS.accent)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
    f.hint = W.CreateLabel(f, "Active filters are combined. Clear resets all filters and the search.", 9, W.COLORS.dim)
    f.hint:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.hint:SetWidth(390); f.hint:SetJustifyH("LEFT")
    f.rows = {}
    local defs = {
      { "profession", "Profession" }, { "resource", "Resource" },
      { "faction", "Faction" }, { "routeType", "Type" },
      { "level", "Level" }, { "zone", "Zone" },
    }
    for i, def in ipairs(defs) do
      local filterKey, label = def[1], def[2]
      local row = CreateFrame("Frame", nil, f)
      row:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -56 - (i - 1) * 34)
      row:SetSize(398, 26)
      row.label = W.CreateLabel(row, label, 10, W.COLORS.text)
      row.label:SetPoint("LEFT", row, "LEFT", 0, 0)
      row.btn = W.CreateButton(row, "", 210, 22)
      row.btn:SetPoint("RIGHT", row, "RIGHT", 0, 0)
      row.btn:SetScript("OnClick", function() V:CycleFilter(filterKey) end)
      f.rows[filterKey] = row
    end
    f.clear = W.CreateButton(f, "Clear all", 90, 22)
    f.clear:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
    f.clear:SetScript("OnClick", function() V:ResetFilters() end)
    f.close = W.CreateButton(f, "Close", 84, 22)
    f.close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    f.close:SetScript("OnClick", function() f:Hide() end)
    self.filterDialog = f
  end
  self:RefreshFilterDialog()
  f:Show(); f:Raise()
end

function V:Matches(route)
  local q = U.lower(U.trim(self.search))
  if q ~= "" then
    local resNames = {}
    for _, res in ipairs(route.resources or {}) do resNames[#resNames + 1] = res.name or "" end
    local hay = table.concat({
      route.name or "", route.zone or "", route.description or "", route.author or "",
      table.concat(route.professions or {}, " "), table.concat(resNames, " "),
    }, " ")
    hay = U.lower(hay)
    if not hay:find(q, 1, true) then return false end
  end
  if self.profession ~= "all" then
    local found = false
    for _, p in ipairs(route.professions or {}) do if p == self.profession then found = true; break end end
    if not found then
      for _, r in ipairs(route.resources or {}) do if r.kind == self.profession then found = true; break end end
    end
    if not found then return false end
  end
  if self.resource ~= "all" then
    local found = false
    for _, r in ipairs(route.resources or {}) do if r.kind == self.resource then found = true; break end end
    if not found then return false end
  end
  if self.faction ~= "all" then
    if route.faction ~= self.faction and route.faction ~= "Any" then return false end
  end
  if self.routeType ~= "all" and route.routeType ~= self.routeType then return false end
  if self.zone ~= "all" and route.zone ~= self.zone then return false end
  if self.level ~= "all" then
    local lo, hi = levelRange(self.level)
    local rlo, rhi = route.levelMin, route.levelMax
    if lo and rlo and rhi then
      if rhi < lo or rlo > hi then return false end
    end
  end
  return true
end

local function sortPopularity(a, b)
  local as = (a.stats and (a.stats.runs or 0) * math.max(1, a.stats.contributors or 0)) or 0
  local bs = (b.stats and (b.stats.runs or 0) * math.max(1, b.stats.contributors or 0)) or 0
  if as ~= bs then return as > bs end
  return (a.updatedAt or 0) > (b.updatedAt or 0)
end

local function sortList(list, mode)
  table.sort(list, function(a, b)
    local av, bv = validated(a), validated(b)
    if mode ~= "recent" and mode ~= "popularity" and av ~= bv then return av end
    if mode == "recent" then
      if (a.updatedAt or 0) ~= (b.updatedAt or 0) then return (a.updatedAt or 0) > (b.updatedAt or 0) end
    elseif mode == "gph" then
      local x = (a.stats and a.stats.gph) or 0
      local y = (b.stats and b.stats.gph) or 0
      if x ~= y then return x > y end
    elseif mode == "xph" then
      local x = (a.stats and a.stats.xph) or 0
      local y = (b.stats and b.stats.xph) or 0
      if x ~= y then return x > y end
    elseif mode == "duration" then
      local x = (a.stats and a.stats.loop) or 0
      local y = (b.stats and b.stats.loop) or 0
      if x ~= y then
        if x == 0 then return false end
        if y == 0 then return true end
        return x < y
      end
    elseif mode == "rating" then
      local x = (a.stats and a.stats.rating) or 0
      local y = (b.stats and b.stats.rating) or 0
      if x ~= y then return x > y end
    end
    if mode ~= "popularity" then return sortPopularity(a, b) end
    return sortPopularity(a, b)
  end)
end

function V:Refresh()
  if not self.frame then return end
  self.sortBtn:SetText("Sort: " .. labelFor(SORTS, self.sort))
  local active = self:ActiveFilterCount()
  self.filtersBtn:SetText(active > 0 and ("Filters: " .. active) or "Filters")
  self:RefreshFilterDialog()
  self:RefreshList()
end

function V:RefreshList()
  if not self.frame then return end
  if self.zone ~= "all" then
    local found = false
    for _, z in ipairs(self:ZoneList()) do if z == self.zone then found = true; break end end
    if not found then self.zone = "all" end
  end
  local all = self:AllRoutes()
  self.allRoutes = all
  local filtered = {}
  for _, route in ipairs(all) do if self:Matches(route) then filtered[#filtered + 1] = route end end
  sortList(filtered, self.sort)
  if self.selectedID and not self:FindRoute(self.selectedID) then self.selectedID = nil end
  self.filtered = filtered
  self.hint:SetText(("%d route%s in the local community library · no automatic uploads")
    :format(#all, #all == 1 and "" or "s"))
  self.emptyList:SetShown(#filtered == 0)
  if #all == 0 then
    self.emptyDetail:SetText("No routes are loaded yet. Use Import to paste route text from another player.")
    self.emptyList:SetText("No routes loaded.\nUse Import to paste route text from another player.")
  elseif #filtered == 0 then
    self.emptyList:SetText("No routes match these filters. Use Clear to see the whole library.")
  end

  local sequence = {}
  local featured = {}
  if #filtered >= 3 then
    local candidates = {}
    for i, r in ipairs(filtered) do candidates[i] = r end
    table.sort(candidates, sortPopularity)
    featured[1] = candidates[1]
    featured[2] = candidates[2]
  end
  local featuredSet = {}
  if #featured > 0 then
    sequence[#sequence + 1] = { header = "Featured · popular this week" }
    for _, route in ipairs(featured) do
      featuredSet[route.id] = true
      sequence[#sequence + 1] = { route = route }
    end
  end
  local rest = {}
  for _, route in ipairs(filtered) do if not featuredSet[route.id] then rest[#rest + 1] = route end end
  if #rest > 0 then
    sequence[#sequence + 1] = { header = ("All routes · %d"):format(#filtered) }
    for _, route in ipairs(rest) do sequence[#sequence + 1] = { route = route } end
  end
  if #sequence == 0 then
    sequence[#sequence + 1] = { header = "No routes" }
  end

  local y, rowIndex, headerIndex = 0, 0, 0
  for _, item in ipairs(sequence) do
    if item.header then
      headerIndex = headerIndex + 1
      local h = self.headerRows[headerIndex]
      if not h then
        h = W.CreateLabel(self.content, "", 9, W.COLORS.muted)
        h:SetWidth(390); h:SetJustifyH("LEFT")
        self.headerRows[headerIndex] = h
      end
      h:ClearAllPoints(); h:SetPoint("TOPLEFT", self.content, "TOPLEFT", 4, -y)
      h:SetText(item.header); h:Show()
      y = y + 18
    else
      rowIndex = rowIndex + 1
      local b = self.rows[rowIndex]
      if not b then
        b = self:_CreateRow()
        self.rows[rowIndex] = b
      end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
      b:SetPoint("TOPRIGHT", self.content, "TOPRIGHT", -18, -y)
      self:_FillRow(b, item.route)
      b:Show()
      y = y + 78
    end
  end
  for i = rowIndex + 1, #self.rows do self.rows[i]:Hide() end
  for i = headerIndex + 1, #self.headerRows do self.headerRows[i]:Hide() end
  self.content:SetHeight(math.max(1, y + 6))
  self:HighlightRows()

  local keep = false
  for _, route in ipairs(filtered) do if route.id == self.selectedID then keep = true; break end end
  if not keep then self.selectedID = filtered[1] and filtered[1].id or nil end
  self:Select(self.selectedID)
end

function V:_CreateRow()
  local b = CreateFrame("Button", nil, self.content, "BackdropTemplate")
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
      edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    b:SetBackdropColor(0, 0, 0, 0); b:SetBackdropBorderColor(0, 0, 0, 0)
  end
  b:SetHeight(74)
  b.selectedBg = b:CreateTexture(nil, "ARTWORK", nil, -7)
  b.selectedBg:SetPoint("TOPLEFT", b, "TOPLEFT"); b.selectedBg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT")
  b.selectedBg:Hide()
  local ac = W.COLORS.accent
  b.selectedBg:SetColorTexture(ac[1], ac[2], ac[3], 0.15)
  b.selectedBar = b:CreateTexture(nil, "ARTWORK", nil, -6)
  b.selectedBar:SetPoint("TOPLEFT", b, "TOPLEFT"); b.selectedBar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT")
  b.selectedBar:SetWidth(3); b.selectedBar:Hide()
  b.selectedBar:SetColorTexture(ac[1], ac[2], ac[3], 0.95)
  b.icon = W.CreateIcon(b, 26)
  b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
  b.name = W.CreateLabel(b, "", 10, W.COLORS.text)
  b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 42, -6); b.name:SetWidth(215); b.name:SetJustifyH("LEFT")
  if b.name.SetWordWrap then b.name:SetWordWrap(false) end
  if b.name.SetMaxLines then b.name:SetMaxLines(1) end
  b.sub = W.CreateLabel(b, "", 8, W.COLORS.dim)
  b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -1); b.sub:SetWidth(235); b.sub:SetJustifyH("LEFT")
  b.res = W.CreateLabel(b, "", 8, W.COLORS.teal)
  b.res:SetPoint("TOPLEFT", b.sub, "BOTTOMLEFT", 0, -1); b.res:SetWidth(235); b.res:SetJustifyH("LEFT")
  b.badge = W.CreateLabel(b, "", 7, W.COLORS.muted)
  b.badge:SetPoint("TOPLEFT", b.res, "BOTTOMLEFT", 0, -1); b.badge:SetWidth(235); b.badge:SetJustifyH("LEFT")
  b.gph = W.CreateLabel(b, "", 11, W.COLORS.accent)
  b.gph:SetPoint("TOPRIGHT", b, "TOPRIGHT", -10, -7); b.gph:SetWidth(120); b.gph:SetJustifyH("RIGHT")
  b.xph = W.CreateLabel(b, "", 8, W.COLORS.dim)
  b.xph:SetPoint("TOPRIGHT", b.gph, "BOTTOMRIGHT", 0, -1); b.xph:SetWidth(120); b.xph:SetJustifyH("RIGHT")
  b.sample = W.CreateLabel(b, "", 7, W.COLORS.muted)
  b.sample:SetPoint("TOPRIGHT", b.xph, "BOTTOMRIGHT", 0, -2); b.sample:SetWidth(150); b.sample:SetJustifyH("RIGHT")
  b.updated = W.CreateLabel(b, "", 7, W.COLORS.muted)
  b.updated:SetPoint("TOPRIGHT", b.sample, "BOTTOMRIGHT", 0, -1); b.updated:SetWidth(150); b.updated:SetJustifyH("RIGHT")
  b:SetScript("OnEnter", function(self)
    if not self.isSelected and self.SetBackdropColor then
      local c = W.COLORS.panelAlt
      self:SetBackdropColor(c[1], c[2], c[3], 0.55)
    end
  end)
  b:SetScript("OnLeave", function(self)
    if not self.isSelected and self.SetBackdropColor then self:SetBackdropColor(0, 0, 0, 0) end
  end)
  b:SetScript("OnClick", function(self) V:Select(self.routeID) end)
  return b
end

function V:_FillRow(b, route)
  b.routeID = route.id
  b.name:SetText(short(route.name or route.id, 36))
  local level = levelText(route)
  b.sub:SetText(("%s · %s · %s · %s"):format(route.zone or "?", factionText(route), level, typeLabel(route)))
  b.res:SetText(resourceText(route))
  local status = selectedStatus(route.id)
  local badge = route._localOnly and "LOCAL COPY · SOURCE REMOVED"
    or (validated(route) and "COMMUNITY-VALIDATED"
      or (route.stats and (route.stats.runs or 0) > 0 and "LOW SAMPLE SIZE" or "NO PERFORMANCE DATA"))
  if status == "update_available" then badge = badge .. " · UPDATE AVAILABLE" end
  b.badge:SetText(badge)
  b.badge:SetTextColor((validated(route) and W.COLORS.good or W.COLORS.warn)[1],
    (validated(route) and W.COLORS.good or W.COLORS.warn)[2],
    (validated(route) and W.COLORS.good or W.COLORS.warn)[3])
  b.gph:SetText(gphText(route))
  b.xph:SetText(xphText(route))
  b.sample:SetText(sampleText(route))
  local loop = route.stats and route.stats.loop
  local loopText = loop and loop > 0 and (U.fmtDuration(loop) .. " loop · ") or ""
  b.updated:SetText(loopText .. (route.updatedAt and ("updated " .. U.fmtAgo(route.updatedAt)) or ""))
  local first = route.resources and route.resources[1]
  local icon = first and first.itemID and first.itemID > 0 and ns.Compat.GetItemIcon(first.itemID) or nil
  if not icon then
    local kind = first and first.kind
    icon = kind == "ore" and W.ICONS.ore or kind == "herb" and W.ICONS.herb
      or kind == "skin" and W.ICONS.skin or kind == "fish" and W.ICONS.fish
      or kind == "mob" and W.ICONS.mob or W.ICONS.map
  end
  b.icon:SetIcon(icon)
end

function V:HighlightRows()
  for _, b in ipairs(self.rows) do
    local on = b.routeID == self.selectedID and b:IsShown()
    b.isSelected = on and true or false
    if b.selectedBg then b.selectedBg:SetShown(on) end
    if b.selectedBar then b.selectedBar:SetShown(on) end
    if b.name then
      if on then b.name:SetTextColor(W.COLORS.accent[1], W.COLORS.accent[2], W.COLORS.accent[3])
      else b.name:SetTextColor(W.COLORS.text[1], W.COLORS.text[2], W.COLORS.text[3]) end
    end
  end
end

-- --- detail ---------------------------------------------------------------

function V:Select(id)
  self.selectedID = id
  self.selectedRoute = id and self:FindRoute(id) or nil
  if not self.selectedRoute then self:ClearDetail(); return end
  self:RefreshDetail(self.selectedRoute)
  self:HighlightRows()
end

function V:RefreshDetail(route)
  for _, w in ipairs(self.detailWidgets) do w:Show() end
  self.emptyDetail:Hide()
  self.dTitle:SetText(short(route.name or route.id, 58))
  self.dSub:SetText(("%s · %s · %s · %s"):format(route.zone or "?", factionText(route), levelText(route), typeLabel(route)))
  local public = route.attribution == "public"
  self.dAuthor:SetText(("by %s · %s · route v%d"):format(
    public and (route.authorCharacter or route.author) or "Anonymous",
    route.updatedAt and U.fmtDate(route.updatedAt) or "date unknown", route.version or 1))
  self:DrawPreview(route)

  local st = route.stats
  local cards = {
    { gphText(route), "Gold / hour", st and st.gph and "estimate" or "no data", W.COLORS.accent },
    { xphText(route), "XP / hour", st and st.xph and "estimate" or "no data", W.COLORS.teal },
    { st and st.kph and (U.fmtNumber(st.kph) .. "/h") or "—", "Kills / hour", st and st.kph and "estimate" or "no data", W.COLORS.good },
    { st and st.loop and U.fmtDuration(st.loop) or "—", "Avg loop", st and st.loop and "per completed loop" or "no data", W.COLORS.warn },
  }
  for i, c in ipairs(self.cards) do
    local d = cards[i]
    c:SetCard(d[1], d[2], d[3], d[4])
  end
  local conf, confColor = confidenceText(route)
  local sample = sampleText(route)
  if st and st.lastAt and st.lastAt > 0 then
    sample = sample .. " · last " .. U.fmtAgo(st.lastAt)
  end
  self.sampleLine:SetText(sample .. " · " .. conf)
  self.sampleLine:SetTextColor(confColor[1], confColor[2], confColor[3])
  local localPerf = S:GetLocalPerformance(route.id, route.version)
  if localPerf.sessions > 0 then
    self.localLine:SetText(("Your local samples: %d session%s · %d completed run%s · ~%s gold/hour · ~%s XP/hour")
      :format(localPerf.sessions, localPerf.sessions == 1 and "" or "s",
        localPerf.runs, localPerf.runs == 1 and "" or "s",
        U.fmtMoneyRate(localPerf.gph), U.fmtNumber(localPerf.xph)))
  else
    self.localLine:SetText("Your local samples: none for this route version yet. Opt in under Settings → Sharing & Privacy.")
  end

  local mats = route.resources or {}
  self.noMaterials:SetShown(#mats == 0)
  self.materialRows = self.materialRows or {}
  for i = 1, 5 do
    local row = self.materialRows[i]
    if not row then
      row = CreateFrame("Frame", nil, self.dcontent)
      row:SetSize(430, 18)
      row.icon = W.CreateIcon(row, 16); row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
      row.name = W.CreateLabel(row, "", 8, W.COLORS.text); row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0); row.name:SetWidth(185)
      row.value = W.CreateLabel(row, "", 8, W.COLORS.accent); row.value:SetPoint("RIGHT", row, "RIGHT", -2, 0)
      row.value:SetWidth(225); row.value:SetJustifyH("RIGHT")
      self.materialRows[i] = row
    end
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.dcontent, "TOPLEFT", 2, -374 - (i - 1) * 18)
    local res = mats[i]
    if res then
      local icon
      if res.itemID and res.itemID > 0 then icon = ns.Compat.GetItemIcon(res.itemID)
      elseif res.kind == "ore" then icon = W.ICONS.ore
      elseif res.kind == "herb" then icon = W.ICONS.herb
      elseif res.kind == "skin" then icon = W.ICONS.skin
      elseif res.kind == "fish" then icon = W.ICONS.fish
      elseif res.kind == "mob" then icon = W.ICONS.mob
      else icon = W.ICONS.item end
      row.icon:SetIcon(icon)
      row.name:SetText(res.name or ("Resource " .. tostring(i)))
      local value = "—"
      if (res.perLoop or 0) > 0 or (res.perHour or 0) > 0 then
        value = ("x%s / loop"):format(U.fmtNumber(res.perLoop or 0))
        if (res.perHour or 0) > 0 then value = value .. (" · %s/h"):format(U.fmtNumber(res.perHour)) end
        if res.itemID and res.itemID > 0 and ns.Valuation then
          local facts = ns.Valuation:GetItemFacts(res.itemID)
          if facts and facts.best and (res.perLoop or 0) > 0 then
            value = value .. (" · ~%s est."):format(U.fmtMoney(facts.best * res.perLoop))
          end
        end
      end
      row.value:SetText(value)
      row:Show()
    else row:Hide() end
  end

  local status, farm = selectedStatus(route.id)
  local lines = {
    ("Author: %s · %s"):format(public and (route.authorCharacter or route.author) or "Anonymous",
      public and "public character attribution (self-declared)" or "anonymous publication"),
    ("Route v%d · interface %s%s"):format(route.version or 1, tostring(route.interface or "?"),
      route.addonVersion and (" · exported by FarmSense " .. route.addonVersion) or ""),
    st and st.rating and ("Rating %.1f/5 from %d review%s · %d runs"):format(st.rating, st.reviews or 0,
      (st.reviews or 0) == 1 and "" or "s", st.runs or 0)
      or (st and ("%d runs · %d contributors"):format(st.runs or 0, st.contributors or 0) or "No ratings or runs yet"),
    "",
  }
  if status == "source_missing" then
    lines[4] = "The published source is no longer in the loaded library. Your imported copy is kept locally."
  elseif status == "current" then
    lines[4] = ("In My Farms as '%s' · imported copy is up to date."):format(farm and farm.name or route.name)
  elseif status == "update_available" then
    lines[4] = ("In My Farms as '%s' · v%d available; your copy stays unchanged until you choose Update copy.")
      :format(farm and farm.name or route.name, route.version or 1)
  elseif status == "not_imported" then
    lines[4] = "Not in My Farms yet. Add to My Farms keeps the author and route id as metadata."
  elseif status == "local_newer" then
    lines[4] = ("In My Farms as '%s' · the local copy is newer than this catalog entry."):format(farm and farm.name or route.name)
  end
  for i = 1, 4 do
    self.communityLines[i]:SetText(lines[i] or "")
    self.communityLines[i]:Show()
  end

  local history = route.history or {}
  self.noHistory:SetShown(#history == 0)
  self.historyRows = self.historyRows or {}
  local startI = math.max(1, #history - 3)
  local n = 0
  for i = startI, #history do
    n = n + 1
    local row = self.historyRows[n]
    if not row then
      row = W.CreateLabel(self.dcontent, "", 8, W.COLORS.dim)
      row:SetWidth(430); row:SetJustifyH("LEFT")
      self.historyRows[n] = row
    end
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.dcontent, "TOPLEFT", 4, -576 - (n - 1) * 14)
    row:SetText(("v%d · %s · %s"):format(history[i].version or 1,
      history[i].at and U.fmtDate(history[i].at) or "date unknown", history[i].note or ""))
    row:Show()
  end
  for i = n + 1, #self.historyRows do self.historyRows[i]:Hide() end
  self.dcontent:SetHeight(620)

  self:RefreshActions(route, status, farm)
end

function V:RefreshActions(route, status, farm)
  self.actionStatus:SetText("")
  self.addBtn:Show(); self.mapBtn:Show()
  self.updateBtn:Hide(); self.renameBtn:Hide()
  if status == "not_imported" then
    self.addBtn:SetText("Add to My Farms"); self.addBtn:SetEnabled(true)
  elseif status == "update_available" then
    self.addBtn:SetText("Imported v" .. tostring(farm and farm.community and farm.community.version or "?"))
    self.addBtn:SetEnabled(false)
    self.updateBtn:Show(); self.renameBtn:Show()
  elseif status == "current" then
    self.addBtn:SetText("In My Farms"); self.addBtn:SetEnabled(false)
    self.renameBtn:Show()
  elseif status == "source_missing" then
    self.addBtn:SetText("Source removed"); self.addBtn:SetEnabled(false)
    self.renameBtn:Show()
  elseif status == "local_newer" then
    self.addBtn:SetText("In My Farms (newer)"); self.addBtn:SetEnabled(false)
    self.renameBtn:Show()
  else
    self.addBtn:SetText("Add to My Farms"); self.addBtn:SetEnabled(true)
  end
end

function V:DrawPreview(route)
  local p = self.preview
  p:Show()
  local w, h = 430, 160
  local note = ("%s · %d waypoints · %s"):format(route.zone or "?", #(route.waypoints or {}), typeLabel(route))
  p.note:SetText(note)
  local dotIndex, lineIndex, pipIndex = 0, 0, 0
  local points = route.waypoints or {}
  local function screen(pt)
    return (pt.x / 100) * w, -(pt.y / 100) * h
  end
  local accent = W.COLORS.accent
  for i = 2, #points do
    local x1, y1 = screen(points[i - 1])
    local x2, y2 = screen(points[i])
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    lineIndex = lineIndex + 1
    local t = p.lines[lineIndex]
    if not t then
      t = p:CreateTexture(nil, "ARTWORK")
      p.lines[lineIndex] = t
    end
    t:ClearAllPoints()
    t:SetPoint("CENTER", p, "TOPLEFT", (x1 + x2) / 2, (y1 + y2) / 2)
    t:SetSize(math.max(2, len), 2.5)
    t:SetRotation(math.atan2(-dy, dx))
    if t.SetColorTexture then t:SetColorTexture(accent[1], accent[2], accent[3], 0.9)
    else t:SetTexture("Interface\\Buttons\\WHITE8x8"); t:SetVertexColor(accent[1], accent[2], accent[3], 0.9) end
    t:Show()
    -- A dotted trace on top of the rotated segment: some client/UI-scale
    -- combinations make thin rotated textures hard to see, and this keeps the
    -- route visibly connected even then.
    local steps = math.max(1, math.floor(len / 10))
    for k = 1, steps - 1 do
      pipIndex = pipIndex + 1
      local pip = p.pips[pipIndex]
      if not pip then
        pip = p:CreateTexture(nil, "ARTWORK")
        pip:SetSize(2.5, 2.5)
        p.pips[pipIndex] = pip
      end
      local f = k / steps
      pip:ClearAllPoints()
      pip:SetPoint("CENTER", p, "TOPLEFT", x1 + dx * f, y1 + dy * f)
      if pip.SetColorTexture then pip:SetColorTexture(accent[1], accent[2], accent[3], 0.85) end
      pip:Show()
    end
  end
  for i, pt in ipairs(points) do
    dotIndex = dotIndex + 1
    local t = p.dots[dotIndex]
    if not t then
      t = p:CreateTexture(nil, "ARTWORK")
      t:SetSize(5, 5)
      p.dots[dotIndex] = t
    end
    local x, y = screen(pt)
    t:ClearAllPoints()
    t:SetPoint("CENTER", p, "TOPLEFT", x, y)
    local c = pt.kind == "hub" and W.COLORS.accent or pt.kind == "mob" and W.COLORS.bad
      or (pt.kind == "node" and W.COLORS.teal) or W.COLORS.text
    if t.SetColorTexture then t:SetColorTexture(c[1], c[2], c[3], 1)
    else t:SetTexture("Interface\\Buttons\\WHITE8x8"); t:SetVertexColor(c[1], c[2], c[3], 1) end
    if pt.kind == "hub" then t:SetSize(7, 7) else t:SetSize(5, 5) end
    t:Show()
  end
  for i = dotIndex + 1, #p.dots do p.dots[i]:Hide() end
  for i = lineIndex + 1, #p.lines do p.lines[i]:Hide() end
  for i = pipIndex + 1, #p.pips do p.pips[i]:Hide() end
end

-- --- actions --------------------------------------------------------------

function V:Add()
  local route = self.selectedRoute
  if not route then return end
  local farm, err, status = S:ImportRoute(route)
  if farm then
    self.actionStatus:SetText("Added to My Farms.")
    ns:Print(("Added '%s' to My Farms."):format(route.name))
    self:RefreshList()
    if ns.UI then ns.UI:ScheduleRefresh("farms") end
  else
    self.actionStatus:SetText(err or "Could not import this route.")
    if status == "update_available" then self:RefreshDetail(route) end
    ns:Print(err or "Could not import this route.")
  end
end

function V:UpdateCopy()
  local route = self.selectedRoute
  if not route then return end
  local status, farm = S:GetUpdateStatus(route.id)
  if status ~= "update_available" then self.actionStatus:SetText("No update is available."); return end
  local function apply(force)
    local updated, err, edited = S:ApplyUpdate(route.id, { force = force })
    if updated then
      self.actionStatus:SetText(edited and "Updated copy; local edits were replaced." or "Updated copy.")
      ns:Print(("Updated '%s' in My Farms."):format(route.name))
      self:RefreshList()
      if ns.UI then ns.UI:ScheduleRefresh("farms") end
    else
      self.actionStatus:SetText(err or "Update failed.")
      ns:Print(err or "Update failed.")
    end
  end
  local localEdited = farm and farm.community and farm.community.farmFingerprint
    and S:FarmFingerprint(farm) ~= farm.community.farmFingerprint
  if localEdited then
    ns.UI:Confirm("This imported route has local edits. Applying the update will replace them. Continue?", function()
      apply(true)
    end)
  else
    apply(false)
  end
end

function V:MapRoute()
  local route = self.selectedRoute
  if not (route and route.map) then return end
  if ns.MapOverlay and ns.MapOverlay.SetRoute then
    ns.MapOverlay:SetRoute({ name = route.name, map = route.map, points = route.waypoints or {} })
  end
  ns.UI:ShowMap(route.map)
end

-- --- dialogs ---------------------------------------------------------------

function V:_TextDialog()
  if self.textDialog then return self.textDialog end
  local f = W.CreatePanel(UIParent, "FarmSenseCommunityText")
  f:SetSize(660, 470)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f.title = W.CreateLabel(f, "", 14, W.COLORS.accent)
  f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
  f.title:SetWidth(590); f.title:SetJustifyH("LEFT")
  f.hint = W.CreateLabel(f, "", 9, W.COLORS.dim)
  f.hint:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
  f.hint:SetWidth(590); f.hint:SetJustifyH("LEFT"); f.hint:SetWordWrap(true)
  -- The text area is anchored between the hint and the footer, not given a
  -- free-standing height. That keeps it from ever covering the footer buttons
  -- when the edit box wraps/reflows at different UI scales.
  f.box = W.CreateEditBox(f, 628, nil)
  f.box:ClearAllPoints()
  f.box:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -62)
  f.box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 80)
  f.box:SetFrameLevel((f:GetFrameLevel() or 0) + 1)
  if f.box.SetMultiLine then pcall(f.box.SetMultiLine, f.box, true) end
  if f.box.SetMaxLetters then pcall(f.box.SetMaxLetters, f.box, S.MAX_TEXT) end
  if f.box.SetTextInsets then pcall(f.box.SetTextInsets, f.box, 6, 6, 6, 6) end
  if f.box.SetAutoFocus then f.box:SetAutoFocus(false) end
  f.status = W.CreateLabel(f, "", 8, W.COLORS.warn)
  f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 48)
  f.status:SetWidth(600); f.status:SetJustifyH("LEFT"); f.status:SetWordWrap(true)
  f.closeX = W.CreateButton(f, "X", 24, 22)
  f.closeX:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)
  f.closeX:SetFrameLevel((f:GetFrameLevel() or 0) + 20)
  f.closeX:SetScript("OnClick", function() f:Hide() end)
  f.selectBtn = W.CreateButton(f, "Select all text", 104, 22)
  f.selectBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
  f.selectBtn:SetFrameLevel((f:GetFrameLevel() or 0) + 10)
  f.selectBtn:SetScript("OnClick", function()
    if f.box.SetFocus then f.box:SetFocus() end
    if f.box.HighlightText then f.box:HighlightText() end
    f.status:SetText("Text selected — press Ctrl+C to copy it to another player.")
  end)
  f.importBtn = W.CreateButton(f, "Import routes", 104, 22)
  f.importBtn:SetPoint("LEFT", f.selectBtn, "RIGHT", 6, 0)
  f.importBtn:SetFrameLevel((f:GetFrameLevel() or 0) + 10)
  f.importBtn:SetScript("OnClick", function()
    local parsed, err = S:ImportCatalog(f.box:GetText() or "")
    if not parsed then
      f.status:SetText("Import rejected: " .. tostring(err))
      return
    end
    f.status:SetText(("Imported %d new route%s, %d updated, %d skipped."):format(
      parsed.added, parsed.added == 1 and "" or "s", parsed.updated, parsed.skipped))
    ns:Print(("Local route library updated: %d new, %d updated, %d skipped."):format(parsed.added, parsed.updated, parsed.skipped))
    V:Refresh()
  end)
  f.closeBtn = W.CreateButton(f, "Close", 84, 22)
  f.closeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
  f.closeBtn:SetFrameLevel((f:GetFrameLevel() or 0) + 10)
  f.closeBtn:SetScript("OnClick", function() f:Hide() end)
  self.textDialog = f
  return f
end

function V:ShowText(title, hint, text, mode)
  local f = self:_TextDialog()
  f.title:SetText(title or "")
  f.hint:SetText(hint or "")
  f.box:SetText(text or "")
  f.status:SetText("")
  f.importBtn:SetShown(mode == "import")
  f:Show(); f:Raise()
  if mode == "import" and f.box.SetFocus then f.box:SetFocus() end
  return f
end

function V:ShowImport()
  self:ShowText("Import route text",
    "Paste route text copied from another player. This is data, not an addon file: it is validated strictly, never executed, and only saved after validation.",
    "", "import")
end

function V:ShowShare()
  local f = self.shareDialog
  if not f then
    f = W.CreatePanel(UIParent, "FarmSenseShareRoute")
    f:SetSize(600, 430)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f.title = W.CreateLabel(f, "Export a route", 14, W.COLORS.accent)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
    f.attr = W.CreateLabel(f, "", 9, W.COLORS.teal)
    f.attr:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.attr:SetWidth(560); f.attr:SetJustifyH("LEFT")
    f.note = W.CreateLabel(f, "Nothing is uploaded. The addon prepares text; copy it to another player.", 8, W.COLORS.dim)
    f.note:SetPoint("TOPLEFT", f.attr, "BOTTOMLEFT", 0, -1); f.note:SetWidth(560); f.note:SetJustifyH("LEFT")
    local scroll, content = W.CreateScroll(f, 570, 250)
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -66)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 50)
    f.scroll, f.content = scroll, content
    f.status = W.CreateLabel(f, "", 8, W.COLORS.warn)
    f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 30); f.status:SetWidth(440); f.status:SetJustifyH("LEFT")
    f.closeBtn = W.CreateButton(f, "Close", 84, 22)
    f.closeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 12)
    f.closeBtn:SetScript("OnClick", function() f:Hide() end)
    f.rows = {}
    self.shareDialog = f
  end
  local public = ns.db.settings.shareCharacterAttribution == true
  f.attr:SetText(public and ("Attribution: %s (public character name and realm)"):format(ns.Compat.GetFullName())
    or "Attribution: Anonymous (no character name or realm)")
  f.status:SetText("")
  local farms = {}
  for _, farm in ipairs(ns.Farms:GetSaved()) do
    if not farm.community then farms[#farms + 1] = farm end
  end
  for i, farm in ipairs(farms) do
    local row = f.rows[i]
    if not row then
      row = CreateFrame("Frame", nil, f.content)
      row:SetSize(550, 40)
      row.name = W.CreateLabel(row, "", 10, W.COLORS.text); row.name:SetPoint("LEFT", row, "LEFT", 4, 6); row.name:SetWidth(360)
      row.sub = W.CreateLabel(row, "", 8, W.COLORS.dim); row.sub:SetPoint("LEFT", row, "LEFT", 4, -8); row.sub:SetWidth(380)
      row.btn = W.CreateButton(row, "Share", 60, 20); row.btn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      row.btn:SetScript("OnClick", function(btn)
        local text, err = S:ExportFarm(btn.farmID)
        if not text then
          f.status:SetText(err or "Could not prepare this route.")
          return
        end
        f:Hide()
        V:ShowText("Route ready to share",
          "Review the text, then copy it to another player. Character identity is included only if you enabled public attribution.",
          text, "export")
      end)
      f.rows[i] = row
    end
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -((i - 1) * 44))
    row.name:SetText(farm.name or farm.id)
    row.sub:SetText(("%s · %s · %s"):format(farm.zone or "?", farm.recorded and "Recorded" or (farm.generated and "Generated" or "Saved"),
      farm.savedAt and U.fmtDate(farm.savedAt) or "not saved"))
    row.btn.farmID = farm.id
    row.btn:Show(); row:Show()
  end
  for i = #farms + 1, #f.rows do f.rows[i]:Hide() end
  f.content:SetHeight(math.max(1, #farms * 44))
  if #farms == 0 then f.status:SetText("No shareable saved farms yet. Record or generate a farm first, then return here.") end
  f:Show(); f:Raise()
end

function V:ShowRename()
  local route = self.selectedRoute
  if not route then return end
  local status, farm = S:GetUpdateStatus(route.id)
  if not farm then return end
  local f = self.renameDialog
  if not f then
    f = W.CreatePanel(UIParent, "FarmSenseRenameImport")
    f:SetSize(420, 150)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f.title = W.CreateLabel(f, "Rename imported copy", 12, W.COLORS.accent)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    f.box = W.CreateEditBox(f, 380, "New local name")
    f.box:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -42)
    f.status = W.CreateLabel(f, "", 8, W.COLORS.warn)
    f.status:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 14, 42); f.status:SetWidth(380); f.status:SetJustifyH("LEFT")
    f.save = W.CreateButton(f, "Save", 84, 22)
    f.save:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
    f.cancel = W.CreateButton(f, "Cancel", 84, 22)
    f.cancel:SetPoint("RIGHT", f.save, "LEFT", -6, 0)
    f.cancel:SetScript("OnClick", function() f:Hide() end)
    f.save:SetScript("OnClick", function()
      if not f.routeID then f.status:SetText("No imported route selected."); return end
      local ok, err = S:RenameImported("community:" .. f.routeID, f.box:GetText() or "")
      if not ok then f.status:SetText(err or "Rename failed."); return end
      f:Hide(); V:RefreshList(); ns:Print("Imported route renamed locally. The shared route name is unchanged.")
    end)
    self.renameDialog = f
  end
  f.routeID = route.id
  f.box:SetText(farm.name or route.name or "")
  f.status:SetText("")
  f:Show(); f:Raise()
end
