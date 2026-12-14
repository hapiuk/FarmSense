-- FarmSense page: Settings.
local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Settings", order = 8, filters = false,
            subtitle = "How FarmSense looks and behaves." }

function P:Build(parent)
  local cw, ch = Main.CW, Main.CH
  local sf = W.Scroll(parent, cw, ch)
  sf:SetPoint("TOPLEFT", 0, 0)
  local c = sf.content
  self.sf = sf
  self.controls = {}

  -- Two columns; each helper places at (X, y) of the current column.
  local colW = math.floor(cw / 2) - 20
  local X = 8
  local SW = colW - 10
  local y = 6
  local col, colY = 1, { 6, 6 }
  local function column(n)
    colY[col] = y
    col = n
    X = (n == 1) and 8 or (math.floor(cw / 2) + 8)
    y = colY[n]
  end

  local function heading(text)
    local h = W.Heading(c, text)
    h:SetWidth(colW)
    h:SetPoint("TOPLEFT", X, -y)
    y = y + 26
    return h
  end

  local function desc(text)
    local f = W.Label(c, text, 11, W.C.muted)
    f:SetPoint("TOPLEFT", X + 2, -y)
    f:SetWidth(colW)
    f:SetWordWrap(true)
    y = y + 20
    return f
  end

  local function gap(n) y = y + (n or 8) end

  local function toggle(key, label, after, tip)
    local t = W.Toggle(c, label,
      function() return ns.db.settings[key] end,
      function(v) ns.DB:Set(key, v); if after then after(v) end end, tip)
    t:SetPoint("TOPLEFT", X, -y)
    y = y + 24
    self.controls[#self.controls + 1] = t
    return t
  end

  local function slider(key, label, min, max, step, fmt, after)
    local s = W.Slider(c, label, min, max, step,
      function() return ns.db.settings[key] end,
      function(v) ns.DB:Set(key, v); if after then after(v) end end, fmt, SW)
    s:SetPoint("TOPLEFT", X, -y)
    y = y + 36
    self.controls[#self.controls + 1] = s
    return s
  end

  local function dropdown(key, items, label, width)
    local l = W.Label(c, label, 12, W.C.text)
    l:SetPoint("TOPLEFT", X, -y)
    y = y + 18
    local dd = W.Dropdown(c, width or SW, items,
      function() return ns.db.settings[key] end,
      function(v) ns.DB:Set(key, v) end)
    dd:SetPoint("TOPLEFT", X, -y)
    y = y + 30
    self.controls[#self.controls + 1] = dd
    return dd
  end

  local function button(text, width, style, onClick)
    local b = W.Button(c, text, width, 22, onClick, style)
    b:SetPoint("TOPLEFT", X, -y)
    y = y + 28
    return b
  end

  -- HUD ----------------------------------------------------------------
  heading("HUD")
  toggle("hudShow", "Show HUD")
  toggle("hudLocked", "Lock position")
  toggle("hudCompact", "Compact mode")
  slider("hudScale", "Scale", 0.6, 1.6, 0.05, function(v) return ("%.2f"):format(v) end)
  slider("hudAlpha", "Overall opacity", 0.3, 1, 0.05, function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end)
  slider("hudBg", "Background darkness (brightens on hover)", 0, 1, 0.05, function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end)
  slider("hudWidth", "Width (or drag the corner grip)", 210, 480, 2, function(v) return ("%d px"):format(v) end)
  toggle("hudGraph", "Live gold/hour graph behind the HUD")
  gap(12)

  -- Loot log -----------------------------------------------------------
  heading("LOOT LOG")
  slider("hudFeedLines", "Lines shown", 0, 6, 1, function(v) return ("%d"):format(v) end)
  slider("hudFeedFade", "Fade after seconds", 0, 120, 5, function(v) return v == 0 and "never" or ("%d s"):format(v) end)
  dropdown("hudFeedMinQuality", {
    { 0, "Poor (grey) and up" }, { 1, "Common (white) and up" }, { 2, "Uncommon (green) and up" }, { 3, "Rare (blue) and up" }, { 4, "Epic (purple) only" },
  }, "Minimum item quality in the loot log")
  toggle("hudFeedCoin", "Show coin pickups")
  gap(12)

  -- Tracking -----------------------------------------------------------
  heading("TRACKING")
  slider("idleMinutes", "Idle reset minutes", 1, 15, 1, function(v) return ("%d"):format(v) end)
  desc("After this long without loot, coin, XP or kills the live rates reset to zero.")
  toggle("pauseOnIdle", "Pause farming sessions when idle")
  slider("saveMinMinutes", "Minimum minutes to save an automatic session", 0, 10, 1, function(v) return ("%d"):format(v) end)
  gap(12)

  -- Prices -------------------------------------------------------------
  column(2)
  heading("PRICES")
  dropdown("valueMode", {
    { "best", "Best of vendor and auction" },
    { "vendor", "Vendor only" },
    { "auction", "Auction (Auctionator)" },
  }, "Value items at")
  slider("ahCut", "Auction house cut %", 0, 15, 1, function(v) return ("%d%%"):format(v) end)
  slider("staleDays", "Treat auction prices as stale after days", 1, 21, 1, function(v) return ("%d"):format(v) end)
  toggle("priceSampling", "Record price history")
  toggle("gearInGph", "Count gear in gold/hour", nil,
    "Off (default): weapons, armour, recipes and blue drops are lucky finds, shown on their own as gear and left out of gold/hour, route rankings and suggestions. On: everything counts.")
  toggle("itemTooltips", "Show FarmSense info on item tooltips", nil,
    "Adds looted count, auction and vendor value, trend, best source, holdings and your AH sales to item tooltips.")
  self.auctionator = W.Label(c, "", 11, W.C.muted)
  self.auctionator:SetPoint("TOPLEFT", X + 2, -y)
  self.auctionator:SetWidth(colW)
  y = y + 20
  button("Sync with Auctionator now", 170, "normal", function() ns.Prices:SampleAll() end)
  desc("Not needed: FarmSense syncs by itself as soon as an Auctionator scan refreshes prices.")
  gap(12)

  -- Price alerts --------------------------------------------------------
  heading("PRICE ALERTS")
  toggle("alertsOn", "Alert me when a price crosses a buy or sell target")
  toggle("alertSound", "Play a sound for price alerts")
  dropdown("alertSoundKind", (function()
    local out = {}
    for _, snd in ipairs(ns.Scans.SOUNDS) do out[#out + 1] = { snd[1], snd[2] } end
    return out
  end)(), "Alert sound")
  desc("Set targets per item on the Market page (Alerts tab lists them).")
  gap(12)

  -- Scan reminder -------------------------------------------------------
  heading("SCAN REMINDER")
  toggle("ahRemind", "Remind me when Auctionator prices are old")
  slider("ahStaleHours", "Remind when the last scan is older than", 1, 48, 1, function(v) return ("%d h"):format(v) end)
  slider("ahRemindEvery", "Repeat while still old", 0, 24, 1, function(v) return v == 0 and "once" or ("every %d h"):format(v) end)
  toggle("ahRemindSound", "Play a sound")
  dropdown("ahRemindSoundKind", (function()
    local out = {}
    for _, snd in ipairs(ns.Scans.SOUNDS) do out[#out + 1] = { snd[1], snd[2] } end
    return out
  end)(), "Sound")
  button("Test sound", 100, "normal", function() ns.Scans:PlaySound() end)
  self.scanStatus = W.Label(c, "", 11, W.C.muted)
  self.scanStatus:SetPoint("TOPLEFT", X + 2, -y)
  self.scanStatus:SetWidth(colW)
  self.scanStatus:SetWordWrap(true)
  y = y + 34
  gap(12)

  -- Map & routes -------------------------------------------------------
  column(1)
  heading("MAP & ROUTES")
  toggle("minimapRoute", "Draw route on minimap")
  toggle("worldMapRoute", "Draw route on world map")
  local iconToggle = W.Toggle(c, "Show minimap icon",
    function()
      local m = ns.db.settings.minimap
      return not (m and m.hide)
    end,
    function(v)
      ns.db.settings.minimap = ns.db.settings.minimap or {}
      ns.db.settings.minimap.hide = not v
      if ns.MinimapIcon then ns.MinimapIcon:Refresh() end
    end)
  iconToggle:SetPoint("TOPLEFT", X, -y)
  y = y + 24
  self.controls[#self.controls + 1] = iconToggle
  slider("recordSpacing", "Recording point spacing yards", 10, 60, 5, function(v) return ("%d yd"):format(v) end)
  slider("arrivalYards", "Waypoint arrival yards", 20, 100, 5, function(v) return ("%d yd"):format(v) end)
  gap(12)

  -- Navigation arrow ----------------------------------------------------
  heading("NAVIGATION ARROW")
  dropdown("navArrow", {
    { "farmsense", "FarmSense arrow" },
    { "polestar", "Polestar's arrow" },
    { "journey", "Journey's arrow" },
  }, "Arrow while following a farm")
  self.navStatus = W.Label(c, "", 11, W.C.muted)
  self.navStatus:SetPoint("TOPLEFT", X + 2, -y)
  self.navStatus:SetWidth(colW)
  self.navStatus:SetWordWrap(true)
  y = y + 32
  toggle("arrowShow", "Show the FarmSense arrow")
  toggle("arrowLocked", "Lock arrow position")
  slider("arrowScale", "Arrow scale", 0.6, 1.8, 0.05, function(v) return ("%.2f"):format(v) end)
  gap(4)
  slider("mainScale", "Main window scale", 0.7, 1.3, 0.05,
    function(v) return ("%.2f"):format(v) end,
    function(v) if ns.Main.frame then ns.Main.frame:SetScale(v) end end)
  gap(12)

  -- Sharing ------------------------------------------------------------
  column(2)
  heading("SHARING")
  local aliasLabel = W.Label(c, "Author name for exported routes", 11, W.C.text)
  aliasLabel:SetPoint("TOPLEFT", X, -y)
  aliasLabel:SetWidth(400)
  y = y + 16
  self.aliasInput = W.Input(c, SW, 24, "Anonymous", function(text)
    ns.DB:Set("shareAlias", (text or ""):sub(1, 32))
  end)
  self.aliasInput:SetPoint("TOPLEFT", X, -y)
  y = y + 30
  desc("Shown as the author when you export a route. Leave empty to stay anonymous.")
  gap(12)

  -- Data ---------------------------------------------------------------
  heading("DATA")
  slider("retentionDays", "Keep sessions for days", 0, 730, 30,
    function(v) return v == 0 and "forever" or ("%d days"):format(v) end)
  slider("maxSessions", "Max sessions", 500, 5000, 250, function(v) return U.number(v) end)
  button("Reset live rates", 150, "normal", function() ns.Tracker:ResetLive() end)
  button("Delete all data", 150, "danger", function()
    W.Confirm("Delete all FarmSense data? This cannot be undone.", function() ns.DB:Reset(true) end, "Delete")
  end)

  self.migLabel = W.Label(c, "", 11, W.C.muted)
  self.migLabel:SetPoint("TOPLEFT", X + 2, -y)
  self.migLabel:SetWidth(colW)
  self.migLabel:SetWordWrap(true)
  y = y + 22
  self.migBtn = W.Button(c, "Delete 3.x backup", 160, 22, function()
    W.Confirm("Delete the converted 3.x backup data?", function()
      ns.db.v1 = nil
      if self.migLabel then self.migLabel:SetText(""); self.migLabel:Hide() end
      if self.migBtn then self.migBtn:Hide() end
    end, "Delete")
  end, "danger")
  self.migBtn:SetPoint("TOPLEFT", X, -y)
  y = y + 30
  gap(12)

  -- Updates ------------------------------------------------------------
  heading("UPDATES")
  toggle("versionCheck", "Hear about new versions from guild and group members")
  desc("Sends only your FarmSense version number to other FarmSense users in your guild or group, and listens for theirs. Nothing else is sent.")
  y = y + 14
  gap(12)

  -- Debug --------------------------------------------------------------
  heading("DEBUG")
  toggle("debug", "Enable debug messages")
  gap(12)

  colY[col] = y
  sf:SetContentHeight(math.max(colY[1], colY[2]) + 24)
end

function P:Refresh()
  for _, ctl in ipairs(self.controls or {}) do
    if ctl.Refresh then ctl:Refresh() end
  end

  if self.aliasInput and not self.aliasInput.edit:HasFocus() then self.aliasInput:SetText(ns.db.settings.shareAlias or "") end
  if self.auctionator then
    if ns.Prices:HasAuctionator() then
      self.auctionator:SetText("|cff4ade80Auctionator detected.|r Auction prices are used.")
    else
      self.auctionator:SetText("|cffffcc4dNo Auctionator detected.|r Only vendor prices are available.")
    end
  end

  if self.scanStatus then
    local age, how = ns.Scans:Age()
    local t
    if not age then t = "Needs Auctionator."
    elseif how == "scan" then t = ("Last scan seen %s. One reminder per stale spell, never a backlog after logging out."):format(U.ago(ns.db.meta.ahLastScan))
    elseif how == "today" then t = "Auctionator has prices from today; FarmSense will note the exact time at your next scan."
    elseif how == "never" then t = "No Auctionator prices yet."
    else t = ("Freshest Auctionator price is %d days old."):format(math.floor(age / 86400)) end
    self.scanStatus:SetText(t)
  end

  if self.navStatus then
    local want, B = ns.db.settings.navArrow, ns.NavBridge
    local name = B.NAMES[want]
    if not name then
      self.navStatus:SetText("FarmSense's own arrow points to the next waypoint while you farm a route.")
    elseif not B:Installed(want) then
      self.navStatus:SetText(("|cffffcc4d%s isn't loaded.|r The FarmSense arrow is used instead."):format(name))
    else
      self.navStatus:SetText(("|cff4ade80%s detected.|r It gets the next waypoint only while you follow a farm."):format(name))
    end
  end

  local v1 = ns.db.v1
  if v1 and self.migLabel and self.migBtn then
    local r = v1.report or {}
    local untilT = (v1.migratedAt or time()) + 60 * 86400
    self.migLabel:SetText(("3.x data was converted: %d sessions, %d farms, %d mobs, %d prices (backup kept until %s)")
      :format(r.sessions or 0, r.farms or 0, r.mobs or 0, r.prices or 0, date("%d %b %Y", untilT)))
    self.migLabel:Show()
    self.migBtn:Show()
  elseif self.migLabel and self.migBtn then
    self.migLabel:SetText("")
    self.migLabel:Hide()
    self.migBtn:Hide()
  end
end

Main:Register("settings", P)