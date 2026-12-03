-- FarmSense: Settings tab. Every control writes a setting that a real system reads.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util

local S = { toggles = {}, cycles = {} }
ns.UI.Settings = S

local function addToggle(self, content, key, label, y, onChange, x)
  local row = W.CreateToggle(content, label, ns.db.settings[key], function(v)
    ns.db.settings[key] = v
    ns:Emit("SETTINGS_CHANGED", key, v)
    if onChange then onChange(v) end
  end)
  row:SetPoint("TOPLEFT", content, "TOPLEFT", x or 4, -y)
  self.toggles[key] = row
  return row
end

local function addCycle(self, content, key, label, y, values, formatter, onChange, x)
  local row = CreateFrame("Button", nil, content)
  row:SetSize(430, 26)
  row:SetPoint("TOPLEFT", content, "TOPLEFT", x or 4, -y)
  row.label = W.CreateLabel(row, label, 11, W.COLORS.text)
  row.label:SetPoint("LEFT", row, "LEFT", 4, 0)
  row.label:SetWidth(300)
  row.value = W.CreateLabel(row, "", 10, W.COLORS.accent)
  row.value:SetPoint("RIGHT", row, "RIGHT", -8, 0)
  row.value:SetJustifyH("RIGHT")
  row.key, row.values, row.formatter = key, values, formatter
  function row:Refresh()
    local v = ns.db.settings[self.key]
    self.value:SetText(self.formatter and self.formatter(v) or tostring(v))
  end
  row:SetScript("OnClick", function(self)
    local idx = 1
    for i, v in ipairs(self.values) do if v == ns.db.settings[self.key] then idx = i; break end end
    idx = (idx % #self.values) + 1
    ns.db.settings[self.key] = self.values[idx]
    self:Refresh()
    ns:Emit("SETTINGS_CHANGED", self.key, self.values[idx])
    if onChange then onChange(self.values[idx]) end
  end)
  self.cycles[key] = row
  row:Refresh()
  return row
end

function S:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  local scroll, content = W.CreateScroll(f, 900, 420)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.scroll, self.content = scroll, content

  local LEFT, RIGHT = 4, 450
  local yL, yR = 4, 4
  local function heading(text, x, y)
    local l = W.CreateLabel(content, text, 12, W.COLORS.accent)
    l:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
    l:SetWidth(420)
    l:SetJustifyH("LEFT")
    local line = W.CreateDivider(content, 420)
    line:SetPoint("TOPLEFT", content, "TOPLEFT", x, -(y + 18))
    y = y + 26
    return y
  end
  local function noteAt(text, x, y)
    local l = W.CreateLabel(content, text, 9, W.COLORS.dim)
    l:SetPoint("TOPLEFT", content, "TOPLEFT", x + 2, -y)
    l:SetWidth(416)
    l:SetJustifyH("LEFT")
    l:SetWordWrap(true)
    y = y + math.max(1, math.ceil(#tostring(text or "") / 80)) * 13 + 6
    return y
  end
  local function toggleAt(key, label, x, y, onChange)
    addToggle(self, content, key, label, y, onChange, x)
    return y + 30
  end
  local function cycleAt(key, label, x, y, values, formatter, onChange)
    addCycle(self, content, key, label, y, values, formatter, onChange, x)
    return y + 28
  end

  -- Left: what the addon records and how navigation behaves.
  yL = heading("Tracking", LEFT, yL)
  yL = toggleAt("trackLoot", "Record loot windows and item counts", LEFT, yL)
  yL = toggleAt("trackKills", "Record kills and kill timing", LEFT, yL)
  yL = toggleAt("trackGathering", "Record gathering nodes", LEFT, yL)
  yL = toggleAt("trackSkinning", "Record skinning after your own Skinning cast", LEFT, yL)
  yL = toggleAt("trackFishing", "Record fishing catches", LEFT, yL)
  yL = toggleAt("trackProjectedSales", "Record projected loot sales automatically", LEFT, yL)

  yL = heading("Navigation", LEFT, yL)
  yL = toggleAt("autoAdvance", "Automatically advance approach waypoints", LEFT, yL)
  yL = toggleAt("autoNavigateOnStart", "Start navigation when a session starts", LEFT, yL)
  yL = toggleAt("announceArrival", "Print arrival messages", LEFT, yL)
  yL = toggleAt("useRoadGraph", "Record a local movement graph for approach routes", LEFT, yL)
  yL = cycleAt("arrivalRadius", "Waypoint detection radius", LEFT, yL, { 60, 90, 105, 120 }, function(v) return (v or 90) .. " yd" end)
  yL = cycleAt("dwellSeconds", "Arrival dwell", LEFT, yL, { 1, 1.5, 2.5 }, function(v) return tostring(v) .. " s" end)
  yL = cycleAt("antiThrashSeconds", "Minimum time between advances", LEFT, yL, { 2, 3, 5 }, function(v) return tostring(v) .. " s" end)
  yL = cycleAt("recordIntervalSeconds", "Route recording snapshot interval", LEFT, yL, { 15, 30, 60, 120 }, function(v) return tostring(v or 60) .. " s" end)

  yL = heading("Display", LEFT, yL)
  yL = cycleAt("theme", "Theme", LEFT, yL, { "dark", "wow" }, function(v) return v == "wow" and "WoW" or "Dark" end, function() ns.Theme:SetMode(ns.db.settings.theme) end)
  yL = toggleAt("showArrow", "Show navigation arrow", LEFT, yL)
  yL = toggleAt("lockArrow", "Lock arrow position", LEFT, yL)
  yL = cycleAt("arrowScale", "Arrow scale", LEFT, yL, { 0.8, 1.0, 1.2, 1.4 }, function(v) return tostring(v) .. "x" end)
  yL = toggleAt("drawWorldMap", "Draw route lines on the world map", LEFT, yL)
  yL = toggleAt("drawMinimapRoute", "Draw route points on the minimap", LEFT, yL)
  yL = toggleAt("minimapButton", "Show minimap button", LEFT, yL, function() if ns.MinimapButton then ns.MinimapButton:Refresh() end end)
  yL = toggleAt("showHUD", "Show compact HUD", LEFT, yL, function() if ns.HUD then ns.HUD:Refresh() end end)

  -- Right: privacy, pricing and maintenance. Keeping these separate makes the
  -- long flat list scannable and keeps data-destructive actions away from the
  -- ordinary toggles.
  yR = heading("Sharing & Privacy", RIGHT, yR)
  yR = noteAt("Community features are opt-in and independent. FarmSense has no network connection and no server: routes and performance records move only as text you explicitly copy to or from another player. Anonymous is the default.", RIGHT, yR)
  yR = toggleAt("sharePerformanceAnonymous", "Collect anonymous performance samples locally", RIGHT, yR, function() S:Refresh() end)
  yR = toggleAt("sharePerformanceCommunity", "Include my samples in performance exports", RIGHT, yR, function(v)
    if not v and ns.Sharing then ns.Sharing:WithdrawContributions() end
    S:Refresh()
  end)
  yR = toggleAt("shareCharacterAttribution", "Display my character name and realm as author", RIGHT, yR, function() S:Refresh() end)
  self.attributionLabel = W.CreateLabel(content, "", 9, W.COLORS.teal)
  self.attributionLabel:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  self.attributionLabel:SetWidth(416); self.attributionLabel:SetJustifyH("LEFT")
  yR = yR + 20
  self.sharingLabel = W.CreateLabel(content, "", 8, W.COLORS.dim)
  self.sharingLabel:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  self.sharingLabel:SetWidth(416); self.sharingLabel:SetJustifyH("LEFT")
  yR = yR + 20
  local exportPerf = W.CreateButton(content, "Export performance", 128, 20)
  exportPerf:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  exportPerf:SetScript("OnClick", function()
    local text, count = ns.Sharing:ExportContributions()
    if not text then ns:Print(count or "No performance data is ready to export."); return end
    ns.UI.SharedRoutes:ShowText("Export anonymous performance data",
      ("%d opted-in completed run%s. Contains no character name, realm, account id or IP address. Copy it to another player or a tool you trust."):format(count, count == 1 and "" or "s"),
      text, "export")
  end)
  local clearPerf = W.CreateButton(content, "Clear performance", 128, 20)
  clearPerf:SetPoint("LEFT", exportPerf, "RIGHT", 6, 0)
  clearPerf:SetScript("OnClick", function()
    ns.UI:Confirm("Clear all locally stored community performance samples? Imported routes and published-route metadata are kept.", function()
      ns.Sharing:ClearContributions()
      S:Refresh()
      ns:Print("Local performance samples cleared.")
    end)
  end)
  local clearLibrary = W.CreateButton(content, "Clear library", 112, 20)
  clearLibrary:SetPoint("LEFT", clearPerf, "RIGHT", 6, 0)
  clearLibrary:SetScript("OnClick", function()
    ns.UI:Confirm("Clear the local route library? Routes already imported into My Farms are kept.", function()
      ns.Sharing:ClearCatalog()
      S:Refresh()
      ns:Print("Local route library cleared.")
    end)
  end)
  yR = yR + 34

  yR = heading("Pricing and Auctionator", RIGHT, yR)
  yR = toggleAt("useAuctionator", "Use live Auctionator market estimates", RIGHT, yR, function()
    if ns.Auctionator then ns.Auctionator:Refresh() end
    if ns.Valuation then ns.Valuation:Invalidate() end
    ns.Discovery:Invalidate()
  end)
  yR = cycleAt("staleDays", "Market data stale after", RIGHT, yR, { 3, 7, 14, 21 }, function(v) return (v or 7) .. " days" end)
  yR = cycleAt("ahCutPercent", "Auction house cut", RIGHT, yR, { 0, 5, 10, 15 }, function(v) return (v or 5) .. "%" end)
  yR = cycleAt("depositPercent", "Deposit adjustment", RIGHT, yR, { 0, 2, 5 }, function(v) return (v or 0) .. "%" end)
  yR = toggleAt("trackPriceHistory", "Record item price history locally", RIGHT, yR, function() S:Refresh() end)
  yR = cycleAt("priceSampleMinutes", "Price sample at most once per", RIGHT, yR, { 15, 30, 60, 360, 1440 }, function(v)
    v = tonumber(v) or 60
    if v >= 1440 then return "1 day" end
    if v >= 60 then return ("%d hour%s"):format(v / 60, v == 60 and "" or "s") end
    return ("%d min"):format(v)
  end)
  yR = cycleAt("goldSampleMinutes", "Gold snapshot every", RIGHT, yR, { 15, 30, 60, 120 }, function(v)
    v = tonumber(v) or 30
    if v >= 60 then return ("%d hour%s"):format(v / 60, v == 60 and "" or "s") end
    return ("%d min"):format(v)
  end)
  yR = cycleAt("priceHistoryDays", "Keep price history", RIGHT, yR, { 30, 90, 180, 365 }, function(v) return tostring(v or 180) .. " days" end, function() ns.DB:Prune() end)
  self.integrationLabel = W.CreateLabel(content, "", 9, W.COLORS.dim)
  self.integrationLabel:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  self.integrationLabel:SetWidth(416)
  self.integrationLabel:SetJustifyH("LEFT")
  self.integrationLabel:SetWordWrap(true)
  yR = yR + 36
  local refreshPrices = W.CreateButton(content, "Refresh prices", 110, 20)
  refreshPrices:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  refreshPrices:SetScript("OnClick", function()
    if ns.Auctionator then ns.Auctionator:Refresh() end
    if ns.Valuation then ns.Valuation:Invalidate() end
    if ns.Discovery then ns.Discovery:Invalidate() end
    local sampled, checked = 0, 0
    if ns.Finance then sampled, checked = ns.Finance:SampleTrackedItems() end
    if checked > 0 then
      ns:Print(("Price cache cleared; captured %d new sample%s from %d tracked item%s.")
        :format(sampled, sampled == 1 and "" or "s", checked, checked == 1 and "" or "s"))
    else
      ns:Print("Price cache cleared; enable Auctionator and track farms/loot to capture price history.")
    end
    S:Refresh()
  end)
  yR = yR + 30

  yR = heading("Data & Maintenance", RIGHT, yR)
  yR = cycleAt("retentionDays", "Delete sessions older than", RIGHT, yR, { 30, 90, 180, 365, 0 }, function(v) return (v == 0) and "Never" or ((v or 90) .. " days") end, function() ns.DB:Prune() end)
  yR = cycleAt("maxSessions", "Maximum stored sessions", RIGHT, yR, { 200, 500, 1000 }, function(v) return tostring(v) end, function() ns.DB:Prune() end)
  yR = toggleAt("debug", "Debug messages", RIGHT, yR)
  local reset = W.CreateButton(content, "Reset FarmSense data", 150, 22)
  reset:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  reset:SetScript("OnClick", function()
    ns.UI:Confirm("Reset all FarmSense saved data? This removes saved farms, routes, observations, sessions and settings.", function()
      ns.DB:Reset()
      ns.Farms:Init()
      ns.Observed:Init()
      ns.Gathering:Init()
      ns.Session:Init()
      ns.Characters:Init()
      if ns.Finance then ns.Finance:Init() end
      ns.Journal:Init()
      if ns.DevData then ns.DevData:Clear() end
      ns.Graph:OnEnteringWorld()
      ns.Discovery:Invalidate()
      ns.UI:Recreate()
      ns:Print("FarmSense data reset.")
    end)
  end)
  local clearGraph = W.CreateButton(content, "Clear movement graph", 150, 22)
  clearGraph:SetPoint("LEFT", reset, "RIGHT", 8, 0)
  clearGraph:SetScript("OnClick", function()
    ns.UI:Confirm("Clear the local movement graph? Approach routes will fall back to direct lines until you walk again.", function()
      ns.db.graph = {}
      ns.Graph:OnEnteringWorld()
      ns:Print("Movement graph cleared.")
    end)
  end)
  yR = yR + 30
  local clearObs = W.CreateButton(content, "Clear observations", 150, 22)
  clearObs:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  clearObs:SetScript("OnClick", function()
    ns.UI:Confirm("Clear observed mobs, loot and gathering nodes?", function()
      ns.db.observed = { mobs = {}, loot = {}, regions = {}, revision = 0 }
      ns.db.gathering = { nodes = {}, skins = {}, fish = {}, revision = 0 }
      ns.db.autoFarms = {}
      ns.db.autoDismissed = {}
      ns.db.journal = {}
      for id, route in pairs(ns.db.routes) do if route.auto then ns.db.routes[id] = nil end end
      ns.Observed:Init()
      ns.Gathering:Init()
      ns.Farms:InvalidateObserved()
      ns.Discovery:Invalidate()
      ns.UI:RefreshAll()
      ns:Print("Observations cleared (including generated farms).")
    end)
  end)
  yR = yR + 30

  local clearFinance = W.CreateButton(content, "Clear finance history", 170, 22)
  clearFinance:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT + 2, -yR)
  clearFinance:SetScript("OnClick", function()
    ns.UI:Confirm("Clear carried-gold samples, item price history, projected loot sales, mailbox gold and vendor sales? Saved farms, sessions, routes and settings are kept.", function()
      if ns.Finance then ns.Finance:ClearHistory() end
      ns:Print("Finance history cleared.")
      S:Refresh()
    end)
  end)
  yR = yR + 34

  content:SetHeight(math.max(yL, yR) + 20)
  self:Refresh()
end

function S:Refresh()
  if not self.frame then return end
  for key, row in pairs(self.toggles) do row:SetValue(ns.db.settings[key] == true) end
  for key, row in pairs(self.cycles) do row:Refresh() end
  local ah = ns.Auctionator and ns.Auctionator:GetStatus() or { available = false, reason = "not installed" }
  local q = ns.Questie and ns.Questie:GetStatus() or { available = false, reason = "not installed" }
  local fd = ns.ForeverData and ns.ForeverData:GetStatus() or { available = false, reason = "not installed" }
  local om = ns.OpenMap and ns.OpenMap:GetStatus() or { available = false, stitched = false, reason = "not detected" }
  if self.attributionLabel then
    if ns.db.settings.shareCharacterAttribution == true then
      self.attributionLabel:SetText(("Will display as author: %s (name and realm are public)"):format(ns.Compat.GetFullName()))
      self.attributionLabel:SetTextColor(W.COLORS.warn[1], W.COLORS.warn[2], W.COLORS.warn[3])
    else
      self.attributionLabel:SetText("Will display as author: Anonymous (no character details)")
      self.attributionLabel:SetTextColor(W.COLORS.teal[1], W.COLORS.teal[2], W.COLORS.teal[3])
    end
  end
  if self.sharingLabel then
    local st = ns.Sharing and ns.Sharing:Status() or { routes = 0, contributions = 0, contributing = 0, token = "?" }
    self.sharingLabel:SetText(("Local only · %d community route%s loaded · %d run%s stored · %d contributed · pseudonymous id %s"):format(
      st.routes or 0, (st.routes or 0) == 1 and "" or "s",
      st.contributions or 0, (st.contributions or 0) == 1 and "" or "s",
      st.contributing or 0, tostring(st.token or "?")))
  end
  self.integrationLabel:SetText(("Auctionator: %s (%s) · QuestieDB: %s · Forever data: %s · OpenMap: %s%s\nOptional providers only; FarmSense works without them. Market values are estimates."):format(
    ah.available and "detected" or "absent", ah.reason or "?",
    q.available and "detected" or "absent", fd.available and "detected" or "absent",
    om.available and (om.stitched and "stitched" or "detected") or "absent", om.reason and (" (" .. om.reason .. ")") or ""))
end
