-- FarmSense: main window, tab host and status bar.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util
local C = ns.Compat

local UI = ns.UI or {}
UI.tabs = UI.tabs or {}
UI.panels = UI.panels or {}
UI.selectedTab = UI.selectedTab or "farms"
UI.selectedFarmID = UI.selectedFarmID
ns.UI = UI

local TABS = {
  { key = "farms", label = "Farms" },
  { key = "routes", label = "Routes" },
  { key = "observations", label = "Observations" },
  { key = "characters", label = "Characters" },
  { key = "stats", label = "Statistics" },
  { key = "settings", label = "Settings" },
  { key = "help", label = "Help" },
}

local function defaultPanel(key)
  if key == "farms" then return ns.UI.Farms end
  if key == "routes" then return ns.UI.Routes end
  if key == "observations" then return ns.UI.Observations end
  if key == "characters" then return ns.UI.Characters end
  if key == "stats" then return ns.UI.Stats end
  if key == "settings" then return ns.UI.Settings end
  if key == "help" then return ns.UI.Help end
end

function UI:Init()
  self:Create()
  ns:On("SESSION_UPDATED", function() self:RefreshStatus() end)
  ns:On("SESSION_STARTED", function() self:RefreshStatus() end)
  ns:On("SESSION_ENDED", function() self:RefreshStatus(); self:ScheduleRefresh("stats"); self:ScheduleRefresh("farms"); self:ScheduleRefresh("characters") end)
  ns:On("NAV_UPDATED", function() self:RefreshStatus() end)
  ns:On("NAV_STARTED", function() self:RefreshStatus() end)
  ns:On("NAV_STOPPED", function() self:RefreshStatus() end)
  ns:On("FARMS_UPDATED", function() self:ScheduleRefresh("farms") end)
  ns:On("ROUTES_UPDATED", function() self:ScheduleRefresh("routes"); self:ScheduleRefresh("farms") end)
  ns:On("OBSERVED_UPDATED", function() self:ScheduleRefresh("farms"); self:ScheduleRefresh("observations") end)
  ns:On("JOURNAL_UPDATED", function() self:ScheduleRefresh("observations") end)
  ns:On("GATHERING_UPDATED", function() self:ScheduleRefresh("farms"); self:ScheduleRefresh("observations") end)
  ns:On("PLAYER_UPDATED", function() if self.panels.characters then self:ScheduleRefresh("characters") end end)
  ns:On("CHARACTERS_UPDATED", function() if self.panels.characters then self:ScheduleRefresh("characters") end end)
  ns:On("GOLD_SAMPLED", function() if self.panels.stats then self:ScheduleRefresh("stats") end end)
  ns:On("PRICE_SAMPLED", function() if self.panels.stats then self:ScheduleRefresh("stats") end end)
  ns:On("SALES_UPDATED", function() if self.panels.stats then self:ScheduleRefresh("stats") end end)
  ns:On("FINANCE_UPDATED", function() if self.panels.stats then self:ScheduleRefresh("stats") end end)
  ns:On("PROJECTED_SALE_RECORDED", function() if self.panels.stats then self:ScheduleRefresh("stats") end end)
  ns:On("MAIL_GOLD_RECORDED", function() if self.panels.stats then self:ScheduleRefresh("stats") end end)
  ns:On("VENDOR_GOLD_RECORDED", function() if self.panels.stats then self:ScheduleRefresh("stats") end end)
  ns:On("SETTINGS_CHANGED", function() self:RefreshStatus(); self:RefreshPanel("settings") end)
  if ns.MapOverlay then ns.MapOverlay:Init() end
  if ns.HUD then ns.HUD:Init() end
  if ns.MinimapButton then ns.MinimapButton:Init() end
  ns:On("PLAYER_ENTERING_WORLD", function()
    if ns.MapOverlay and not ns.MapOverlay.inited then ns.MapOverlay:Init() end
    if ns.MinimapButton then
      if not ns.MinimapButton.frame then ns.MinimapButton:Init() end
      ns.MinimapButton:Refresh()
    end
  end)
end

function UI:Create()
  W.SyncTheme()
  local f = W.CreatePanel(UIParent, nil)
  self.frame = f
  f:SetSize(940, 640)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    ns.db.settings.mainPos = { point = point, x = x, y = y }
  end)
  local pos = ns.db.settings.mainPos
  if pos and pos.point then f:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 30) end

  local title = W.CreateLabel(f, "FarmSense", 22, W.COLORS.accent)
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -14)
  local sub = W.CreateLabel(f, "Native farming, gathering and route guidance", 10, W.COLORS.dim)
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -1)
  self.subtitle = sub

  self.ahStatus = W.CreateLabel(f, "", 10, W.COLORS.dim)
  self.ahStatus:SetPoint("TOPRIGHT", f, "TOPRIGHT", -44, -18)
  self.ahStatus:SetJustifyH("RIGHT")
  self.navStatus = W.CreateLabel(f, "", 10, W.COLORS.dim)
  self.navStatus:SetPoint("TOPRIGHT", self.ahStatus, "BOTTOMRIGHT", 0, -2)
  self.navStatus:SetJustifyH("RIGHT")

  local close = W.CreateCloseButton(f)
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
  close:SetScript("OnClick", function() UI:Hide() end)

  local rule = W.CreateDivider(f, 900)
  rule:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -58)
  rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -58)

  self.tabButtons = {}
  self.tabOrder = {}
  local last
  for _, tab in ipairs(TABS) do
    self.tabOrder[#self.tabOrder + 1] = tab.key
    local b = W.CreateButton(f, tab.label, 96, 24)
    if last then b:SetPoint("LEFT", last, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -66) end
    b:SetScript("OnClick", function() UI:SelectTab(tab.key) end)
    self.tabButtons[tab.key] = b
    last = b
  end

  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -98)
  content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 62)
  self.content = content

  for _, tab in ipairs(TABS) do
    local panel = defaultPanel(tab.key)
    if panel then
      self.panels[tab.key] = panel
      if type(panel.Init) == "function" then
        local ok, err = pcall(panel.Init, panel, content)
        if not ok then ns.initErrors[#ns.initErrors + 1] = "UI." .. tab.key .. ": " .. tostring(err) end
      end
    end
  end

  -- Shared Routes no longer has its own tab. Its dialogs live on My Farms
  -- (Import/Export), but the panel is still constructed hidden so those
  -- dialogs and the Settings performance exporter keep one implementation.
  if ns.UI.SharedRoutes and (not ns.UI.SharedRoutes.frame or ns.UI.SharedRoutes.frame:GetParent() ~= content) then
    local ok, err = pcall(ns.UI.SharedRoutes.Init, ns.UI.SharedRoutes, content)
    if ok then
      ns.UI.SharedRoutes.frame:Hide()
    else
      ns.initErrors[#ns.initErrors + 1] = "UI.SharedRoutes: " .. tostring(err)
    end
  end

  local footer = W.CreatePanel(f, nil)
  footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
  footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
  footer:SetHeight(46)
  footer:SetFrameLevel((f:GetFrameLevel() or 0) + 2)

  self.sessionLabel = W.CreateLabel(footer, "No active session", 11, W.COLORS.text)
  self.sessionLabel:SetPoint("LEFT", footer, "LEFT", 10, 8)
  self.metricsLabel = W.CreateLabel(footer, "Start a farm to record real XP, kills and cash.", 9, W.COLORS.dim)
  self.metricsLabel:SetPoint("LEFT", footer, "LEFT", 10, -8)

  self.startBtn = W.CreateButton(footer, "Start session", 100, 22)
  self.startBtn:SetPoint("RIGHT", footer, "RIGHT", -8, 0)
  self.startBtn:SetScript("OnClick", function() UI:ToggleSession() end)
  self.pauseBtn = W.CreateButton(footer, "Pause", 62, 22)
  self.pauseBtn:SetPoint("RIGHT", self.startBtn, "LEFT", -6, 0)
  self.pauseBtn:SetScript("OnClick", function()
    local s = ns.Session
    if s and s:GetActive() then s:TogglePause(); UI:RefreshStatus() end
  end)
  self.navBtn = W.CreateButton(footer, "Stop nav", 76, 22)
  self.navBtn:SetPoint("RIGHT", self.pauseBtn, "LEFT", -6, 0)
  self.navBtn:SetScript("OnClick", function()
    if ns.Navigation:IsActive() then ns.Navigation:Stop() end
  end)
  self.nextBtn = W.CreateButton(footer, "Next", 52, 22)
  self.nextBtn:SetPoint("RIGHT", self.navBtn, "LEFT", -6, 0)
  self.nextBtn:SetScript("OnClick", function()
    if ns.Navigation:IsActive() then ns.Navigation:Next(); UI:RefreshStatus() end
  end)

  self:SelectTab(ns.db.settings.lastTab or "farms", true)
  f:Hide()
end

function UI:Recreate()
  local tab = self.selectedTab or "farms"
  if self.frame then
    self.frame:Hide()
    self.frame:SetParent(nil)
    self.frame = nil
  end
  self.tabs, self.panels, self.tabButtons = {}, {}, {}
  self:Create()
  self:SelectTab(tab, true)
  if self.shown then self:Show() end
end

function UI:SelectTab(key, force)
  if not self.panels[key] then key = "farms" end
  self.selectedTab = key
  ns.db.settings.lastTab = key
  for k, panel in pairs(self.panels) do
    if k == key then
      if panel.frame then panel.frame:Show() else panel:Show() end
    else
      if panel.frame then panel.frame:Hide() end
    end
  end
  for k, b in pairs(self.tabButtons) do
    if k == key then
      if b.SetBackdropColor then
        local c = W.COLORS.accent
        b:SetBackdropColor(c[1] * 0.35, c[2] * 0.35, c[3] * 0.35, 1)
        b.label:SetTextColor(c[1], c[2], c[3])
      end
    else
      if b.SetBackdropColor then
        local c = W.COLORS.panelAlt
        b:SetBackdropColor(c[1], c[2], c[3], c[4] or 1)
        b.label:SetTextColor(W.COLORS.text[1], W.COLORS.text[2], W.COLORS.text[3])
      end
    end
  end
  self:RefreshPanel(key)
  self:RefreshStatus()
end

function UI:ScheduleRefresh(key)
  self.pendingRefresh = self.pendingRefresh or {}
  self.pendingRefresh[key] = true
  if self.refreshScheduled then return end
  self.refreshScheduled = true
  local function flush()
    self.refreshScheduled = false
    local pending = self.pendingRefresh or {}
    self.pendingRefresh = {}
    for k in pairs(pending) do self:RefreshPanel(k) end
  end
  if C_Timer and C_Timer.After then C_Timer.After(1.0, flush) else flush() end
end

function UI:RefreshPanel(key)
  local panel = self.panels[key or self.selectedTab]
  if panel and type(panel.Refresh) == "function" and self.frame and self.frame:IsShown() then
    local ok, err = pcall(panel.Refresh, panel)
    if not ok then ns.initErrors[#ns.initErrors + 1] = "UI refresh: " .. tostring(err) end
  end
end

function UI:RefreshAll()
  if not self.frame then return end
  self:RefreshPanel(self.selectedTab)
  self:RefreshStatus()
end

function UI:RefreshStatus()
  if not self.frame then return end
  local s = ns.Session
  local nav = ns.Navigation
  if s and s:GetActive() then
    local stats = s:GetStats()
    local d = stats and stats.data
    self.sessionLabel:SetText(("Session: %s · %s%s"):format(d and d.farmName or "farm", U.fmtDuration(stats and stats.seconds or 0), s.paused and " · paused" or ""))
    self.metricsLabel:SetText(("%d kills · %s XP · %s cash · %d items"):format(
      stats and stats.kills or 0, U.fmtNumber(stats and stats.xp or 0),
      U.fmtMoney(stats and stats.cash or 0), stats and stats.itemCount or 0))
    self.startBtn:SetText("Stop session")
    self.pauseBtn:SetText(s.paused and "Resume" or "Pause")
  else
    local rec = ns.db.settings.lastFarmID and ns.Farms:Get(ns.db.settings.lastFarmID)
    self.sessionLabel:SetText(rec and ("Ready: " .. rec.name) or "No active session")
    self.metricsLabel:SetText("Start a farm to record real XP, kills and cash.")
    self.startBtn:SetText("Start session")
    self.pauseBtn:SetText("Pause")
  end
  local navText = nav and nav:GetStatusText() or "No active route"
  self.navStatus:SetText(navText)
  self.navBtn:SetEnabled(nav and nav:IsActive() or false)
  self.nextBtn:SetEnabled(nav and nav:IsActive() and nav:GetState() ~= "PAUSED" or false)
  local ah = ns.Auctionator and ns.Auctionator:GetStatus()
  if ah and ah.available then
    self.ahStatus:SetText(ah.ready and "Auctionator: ready" or "Auctionator: no price DB")
    self.ahStatus:SetTextColor(W.COLORS.teal[1], W.COLORS.teal[2], W.COLORS.teal[3])
  else
    self.ahStatus:SetText("Vendor prices only")
    self.ahStatus:SetTextColor(W.COLORS.dim[1], W.COLORS.dim[2], W.COLORS.dim[3])
  end
end

function UI:ToggleSession()
  local s = ns.Session
  if s:GetActive() then
    s:Stop()
    if ns.Navigation:IsActive() then ns.Navigation:Stop(true) end
    self:RefreshStatus()
    return
  end
  local farmID = self.selectedFarmID or ns.db.settings.lastFarmID
  local farm = farmID and ns.Farms:Get(farmID)
  if not farm then
    self:SelectTab("farms", true)
    ns:Print("Choose a farm first, then press Start.")
    return
  end
  s:Start(farm.id)
  if ns.db.settings.autoNavigateOnStart ~= false then
    local ok, err = ns.Navigation:StartFarm(farm)
    if not ok then ns:Print("Session started, but navigation could not start: " .. tostring(err)) end
  end
  self:RefreshStatus()
end

function UI:SelectFarm(farmID)
  self.selectedFarmID = farmID
  if ns.UI.Farms and ns.UI.Farms.Select then ns.UI.Farms:Select(farmID) end
end

function UI:ShowMap(mapID)
  local ok, err = C.OpenWorldMap(mapID)
  if not ok then ns:Print("Could not open the world map: " .. tostring(err)) end
end

function UI:Show()
  if not self.frame then self:Create() end
  self.frame:Show()
  self.shown = true
  self:RefreshAll()
end

function UI:Hide()
  if self.frame then self.frame:Hide() end
  self.shown = false
end

function UI:Toggle()
  if self.frame and self.frame:IsShown() then self:Hide() else self:Show() end
end

function UI:IsShown() return self.frame and self.frame:IsShown() end

function UI:Confirm(text, onYes)
  local f = self.confirmFrame
  if not f then
    f = W.CreatePanel(UIParent, "FarmSenseConfirm")
    f:SetSize(420, 160)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f.label = W.CreateLabel(f, "", 11, W.COLORS.text)
    f.label:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -18)
    f.label:SetWidth(388)
    f.label:SetJustifyH("LEFT")
    f.yes = W.CreateButton(f, "Confirm", 100, 24)
    f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    f.no = W.CreateButton(f, "Cancel", 100, 24)
    f.no:SetPoint("RIGHT", f.yes, "LEFT", -8, 0)
    f.no:SetScript("OnClick", function() f:Hide() end)
    self.confirmFrame = f
  end
  f.label:SetText(text or "")
  f.yes:SetScript("OnClick", function()
    f:Hide()
    if onYes then onYes() end
  end)
  f:Show()
  f:Raise()
end
