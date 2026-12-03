-- FarmSense: Statistics dashboard.
--
-- All figures come from the recorded session history. The selected scope and
-- period are evaluated once per refresh into a single data table; every
-- section below consumes that table instead of recomputing totals. Actual cash
-- changes are kept separate from vendor/Auctionator estimates everywhere.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util
local C = ns.Compat

local S = {
  scope = "char", period = "7", view = "overview",
  cards = {}, earnRows = {}, chartBars = {},
  matRows = {}, farmRows = {}, routeRows = {}, historyRows = {},
  viewButtons = {}, viewScrolls = {},
  cardSets = {}, tableSets = {}, chartSets = {}, noteSets = {}, headingSets = {},
}
ns.UI.Stats = S

local PERIODS = {
  { key = "1", label = "Today" }, { key = "7", label = "7 days" },
  { key = "month", label = "This month" }, { key = "30", label = "30 days" },
  { key = "all", label = "All" },
}

local VIEWS = {
  { key = "overview", label = "Overview" },
  { key = "gold", label = "Gold" },
  { key = "routes", label = "Routes" },
  { key = "prices", label = "Prices" },
  { key = "projected", label = "Projected" },
  { key = "actual", label = "Actual" },
}
local GAP = 8
local TREND_COLORS = { "accent", "teal", "good" }

local function dayStart(offset)
  local t = date("*t")
  t.hour, t.min, t.sec = 0, 0, 0
  return time(t) - (offset or 0) * 86400
end

local function emptyTotals()
  return {
    sessions = 0, seconds = 0, xp = 0, kills = 0, cash = 0,
    vendor = 0, market = 0, netMarket = 0, best = 0, items = 0,
    materials = {}, loops = 0, loopSessions = 0, levels = 0,
  }
end

local function dataNum(v) return U.safeNum(v) or 0 end

local function loopCount(s)
  local n = dataNum(s.completedLoops)
  if n <= 0 and s.fullLoop == true then n = 1 end
  return n
end

local function isCompleteLoop(s) return loopCount(s) > 0 end

local function sessionItems(s)
  local n = dataNum(s.itemCount)
  if n > 0 then return n end
  local total = 0
  for _, m in ipairs(s.materials or {}) do total = total + dataNum(m.count) end
  return total
end

local function addMaterials(into, materials)
  for _, m in ipairs(materials or {}) do
    local id = tonumber(m.id)
    if id and dataNum(m.count) > 0 then into[id] = (into[id] or 0) + dataNum(m.count) end
  end
end

local function materialCount(materials)
  local n = 0
  for _, c in pairs(materials or {}) do n = n + c end
  return n
end

local function rate(value, seconds)
  seconds = dataNum(seconds)
  if seconds <= 0 then return 0 end
  return dataNum(value) * 3600 / seconds
end

local function fmtMoneySigned(copper)
  local c = math.floor(dataNum(copper) + 0.5)
  if c < 0 then return "-" .. U.fmtMoney(-c) end
  return U.fmtMoney(c)
end

local function fmtRateSigned(copper)
  local c = math.floor(dataNum(copper) + 0.5)
  if c < 0 then return "-" .. U.fmtMoneyRate(-c) end
  return U.fmtMoneyRate(c)
end

local function changeText(current, previous)
  current, previous = dataNum(current), dataNum(previous)
  if previous > 0 then
    local pct = (current - previous) / previous * 100
    local color = pct >= 0 and "|cff66d98c" or "|cffef6b5e"
    return color .. (pct >= 0 and "+" or "") .. ("%.0f%%"):format(pct) .. " vs previous|r", pct >= 0
  end
  if current > 0 then return "|cff66d98cnew vs previous|r", true end
  return "no prior period", false
end

local function shortRoute(name, limit)
  name = tostring(name or "route")
  limit = limit or 30
  if #name > limit then return name:sub(1, limit - 3) .. "..." end
  return name
end

local function shortFarm(name, limit)
  name = tostring(name or "farm")
  limit = limit or 34
  if #name > limit then return name:sub(1, limit - 3) .. "..." end
  return name
end

function S:Init(parent)
  -- UI:Recreate re-runs Init on the same module table; drop every widget pool
  -- so no render path reuses frames parented to the destroyed window.
  self.cards, self.earnRows, self.chartBars = {}, {}, {}
  self.matRows, self.farmRows, self.routeRows, self.historyRows = {}, {}, {}, {}
  self.charts, self.viewButtons, self.viewScrolls = {}, {}, {}
  self.cardSets, self.tableSets, self.chartSets = {}, {}, {}
  self.noteSets, self.headingSets = {}, {}
  self.priceSearchBox, self.priceSearchHint = nil, nil
  self.priceSearchTimer = nil
  self.projectedFrames = {}
  self.priceSearch = self.priceSearch or ""
  self.view = self.view or "overview"
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.title = W.CreateLabel(f, "Statistics", 14, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.hint = W.CreateLabel(f, "Farming performance and local finance: gold over time, current route value, item prices, projected loot sales and actual mailbox gold. Cash is actual; vendor and Auctionator values are estimates.", 9, W.COLORS.dim)
  self.hint:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -2)
  self.hint:SetWidth(700)
  self.hint:SetJustifyH("LEFT")
  self.hint:SetWordWrap(true)

  self.scopeButtons = {}
  local last = nil
  for _, sc in ipairs({ { "char", "This character" }, { "all", "All characters" } }) do
    local b = W.CreateButton(f, sc[2], 110, 20)
    if last then b:SetPoint("LEFT", last, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -50) end
    b:SetScript("OnClick", function() S.scope = sc[1]; S:Refresh() end)
    self.scopeButtons[sc[1]] = b
    last = b
  end
  self.periodButtons = {}
  for _, p in ipairs(PERIODS) do
    local b = W.CreateButton(f, p.label, 70, 20)
    b:SetPoint("LEFT", last, "RIGHT", 4, 0)
    b:SetScript("OnClick", function() S.period = p.key; S:Refresh() end)
    self.periodButtons[p.key] = b
    last = b
  end

  -- Finance views live under the same scope/period controls. Each view gets
  -- its own scroll frame so the existing overview layout stays untouched.
  local vx = 0
  for _, v in ipairs(VIEWS) do
    local b = W.CreateButton(f, v.label, 84, 20)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", vx, -76)
    b:SetScript("OnClick", function() S.view = v.key; S:Refresh() end)
    self.viewButtons[v.key] = b
    vx = vx + 88
  end

  local scroll, content = W.CreateScroll(f, 900, 400)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -102)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.scroll, self.content = scroll, content
  self.viewScrolls.overview = { scroll = scroll, content = content }

  for i = 1, 6 do
    local c = W.CreateStatCard(content, 280, 64)
    c:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
    self.cards[i] = c
  end
  self.overviewNote = W.CreateLabel(content, "", 9, W.COLORS.muted)
  self.overviewNote:SetJustifyH("LEFT")
  self.overviewNote:SetWordWrap(true)

  self.trendsTitle = W.CreateLabel(content, "Performance trends", 11, W.COLORS.accent)
  self.trendsTitle:SetJustifyH("LEFT")
  self.trendsCompare = W.CreateLabel(content, "", 9, W.COLORS.dim)
  self.trendsCompare:SetJustifyH("LEFT")
  self.trendsCompare:SetWordWrap(true)
  self.charts = {}
  for i = 1, 3 do
    local wrap = CreateFrame("Frame", nil, content)
    wrap:SetSize(280, 110)
    wrap.title = W.CreateLabel(wrap, "", 10, W.COLORS.accent)
    wrap.title:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, 0)
    wrap.title:SetJustifyH("LEFT")
    wrap.chart = W.CreateChart(wrap, 280, 86)
    wrap.chart:SetPoint("TOPLEFT", wrap.title, "BOTTOMLEFT", 0, -2)
    self.charts[i] = wrap
  end

  self.earningsTitle = W.CreateLabel(content, "Earnings basis", 11, W.COLORS.accent)
  self.earningsTitle:SetJustifyH("LEFT")
  self.earningsNote = W.CreateLabel(content, "Estimates are not sales and are not included in gold/hour.", 8, W.COLORS.muted)
  self.earningsNote:SetJustifyH("LEFT")
  self.earningsNote:SetWordWrap(true)
  self.earnRows = {}

  self.materialsTitle = W.CreateLabel(content, "Materials gathered", 11, W.COLORS.accent)
  self.materialsTitle:SetJustifyH("LEFT")
  self.materialsNote = W.CreateLabel(content, "Estimated value uses vendor prices, or net Auctionator prices when available.", 8, W.COLORS.muted)
  self.materialsNote:SetJustifyH("LEFT")
  self.materialsNote:SetWordWrap(true)
  self.materialsHeader = {}
  for i = 1, 5 do
    local l = W.CreateLabel(content, "", 8, W.COLORS.dim)
    l:SetJustifyH(i == 1 and "LEFT" or "RIGHT")
    self.materialsHeader[i] = l
  end
  self.matRows = {}
  self.materialsEmpty = W.CreateLabel(content, "", 9, W.COLORS.muted)
  self.materialsEmpty:SetJustifyH("LEFT")

  self.farmsTitle = W.CreateLabel(content, "Farm performance", 11, W.COLORS.accent)
  self.farmsTitle:SetJustifyH("LEFT")
  self.farmsNote = W.CreateLabel(content, "Ranked by actual cash per hour; estimated loot is shown separately.", 8, W.COLORS.muted)
  self.farmsNote:SetJustifyH("LEFT")
  self.farmHeader = {}
  for i = 1, 6 do
    local l = W.CreateLabel(content, "", 8, W.COLORS.dim)
    l:SetJustifyH(i == 1 and "LEFT" or "RIGHT")
    self.farmHeader[i] = l
  end
  self.farmRows = {}
  self.farmsEmpty = W.CreateLabel(content, "", 9, W.COLORS.muted)
  self.farmsEmpty:SetJustifyH("LEFT")

  self.routesTitle = W.CreateLabel(content, "Route efficiency", 11, W.COLORS.accent)
  self.routesTitle:SetJustifyH("LEFT")
  self.routeSummary = W.CreateLabel(content, "", 9, W.COLORS.text)
  self.routeSummary:SetJustifyH("LEFT")
  self.routeSummary:SetWordWrap(true)
  self.routeNote = W.CreateLabel(content, "Only sessions that completed at least one route loop contribute to loop averages.", 8, W.COLORS.muted)
  self.routeNote:SetJustifyH("LEFT")
  self.routeNote:SetWordWrap(true)
  self.routeHeader = {}
  for i = 1, 6 do
    local l = W.CreateLabel(content, "", 8, W.COLORS.dim)
    l:SetJustifyH(i == 1 and "LEFT" or "RIGHT")
    self.routeHeader[i] = l
  end
  self.routeRows = {}
  self.routesEmpty = W.CreateLabel(content, "", 9, W.COLORS.muted)
  self.routesEmpty:SetJustifyH("LEFT")

  self.historyTitle = W.CreateLabel(content, "Recent sessions", 11, W.COLORS.accent)
  self.historyTitle:SetJustifyH("LEFT")
  self.historyHeader = {}
  for i = 1, 8 do
    local l = W.CreateLabel(content, "", 8, W.COLORS.dim)
    l:SetJustifyH(i <= 3 and "LEFT" or "RIGHT")
    self.historyHeader[i] = l
  end
  self.historyRows = {}
  self.historyEmpty = W.CreateLabel(content, "", 9, W.COLORS.muted)
  self.historyEmpty:SetJustifyH("LEFT")

  self.footerNote = W.CreateLabel(content, "", 8, W.COLORS.muted)
  self.footerNote:SetJustifyH("LEFT")
  self.footerNote:SetWordWrap(true)

  self:Refresh()
end

function S:GetCutoff(period)
  if period == "all" then return 0, 0 end
  if period == "1" then return dayStart(0), dayStart(1) end
  if period == "month" then
    local t = date("*t")
    local start = time({ year = t.year, month = t.month, day = 1, hour = 0, min = 0, sec = 0 })
    local pm, py = t.month - 1, t.year
    if pm == 0 then pm, py = 12, py - 1 end
    local prev = time({ year = py, month = pm, day = 1, hour = 0, min = 0, sec = 0 })
    return start, prev
  end
  local days = tonumber(period) or 7
  -- Calendar-aligned windows so the trend buckets and the overview totals
  -- describe exactly the same days.
  local start = dayStart(0) - (days - 1) * 86400
  return start, start - days * 86400
end

function S:Collect()
  local charKey = self.scope == "char" and ns.DB:GetCharKey() or nil
  local cutoff, prevCutoff = self:GetCutoff(self.period)
  local source = ns.db.history or {}
  local fallback = false
  if #source == 0 and charKey then source = ns.char.sessions or {}; fallback = true end
  local data = {
    charKey = charKey, cutoff = cutoff, prevCutoff = prevCutoff,
    totals = emptyTotals(), farming = emptyTotals(), prev = emptyTotals(),
    farms = {}, routes = {}, sessions = {}, sourceKind = fallback and "character" or "history",
  }
  local function addTotals(t, s, isRoute)
    local seconds = dataNum(s.seconds)
    t.sessions = t.sessions + 1
    t.seconds = t.seconds + seconds
    t.xp = t.xp + dataNum(s.xp)
    t.kills = t.kills + dataNum(s.kills)
    t.cash = t.cash + dataNum(s.cash)
    t.vendor = t.vendor + dataNum(s.vendor)
    t.market = t.market + dataNum(s.market)
    t.netMarket = t.netMarket + dataNum(s.marketNet or s.market)
    t.best = t.best + dataNum(s.best or s.vendor)
    t.items = t.items + sessionItems(s)
    t.levels = t.levels + dataNum(s.levels)
    t.loops = t.loops + loopCount(s)
    if isCompleteLoop(s) then t.loopSessions = t.loopSessions + 1 end
    addMaterials(t.materials, s.materials)
  end
  for _, s in ipairs(source) do
    local okScope = fallback or not charKey or s.charKey == charKey
    local ended = dataNum(s.endedAt)
    if okScope and ended > 0 and ended >= cutoff then
      addTotals(data.totals, s, false)
      if isCompleteLoop(s) then addTotals(data.farming, s, true) end
      data.sessions[#data.sessions + 1] = s
      local fk = s.farmID or s.farmName or "free"
      local fr = data.farms[fk]
      if not fr then
        fr = { key = fk, name = s.farmName or "Free farming", sessions = 0, seconds = 0, xp = 0,
          kills = 0, cash = 0, vendor = 0, market = 0, best = 0, items = 0, loops = 0, materials = {} }
        data.farms[fk] = fr
      end
      fr.sessions = fr.sessions + 1; fr.seconds = fr.seconds + dataNum(s.seconds)
      fr.xp = fr.xp + dataNum(s.xp); fr.kills = fr.kills + dataNum(s.kills)
      fr.cash = fr.cash + dataNum(s.cash); fr.vendor = fr.vendor + dataNum(s.vendor)
      fr.market = fr.market + dataNum(s.market); fr.best = fr.best + dataNum(s.best or s.vendor)
      fr.items = fr.items + sessionItems(s); fr.loops = fr.loops + loopCount(s)
      addMaterials(fr.materials, s.materials)
      local routeName = s.routeName or s.routeID
      if routeName then
        local rk = tostring(routeName)
        local rr = data.routes[rk]
        if not rr then
          rr = { key = rk, name = routeName, totalSessions = 0, loopSessions = 0, completedLoops = 0,
            seconds = 0, loopSeconds = 0, cash = 0, loopCash = 0, best = 0, loopBest = 0,
            items = 0, loopItems = 0, xp = 0, loopXp = 0, kills = 0, loopKills = 0 }
          data.routes[rk] = rr
        end
        rr.totalSessions = rr.totalSessions + 1
        rr.seconds = rr.seconds + dataNum(s.seconds)
        rr.cash = rr.cash + dataNum(s.cash)
        rr.best = rr.best + dataNum(s.best or s.vendor)
        rr.items = rr.items + sessionItems(s)
        rr.xp = rr.xp + dataNum(s.xp)
        rr.kills = rr.kills + dataNum(s.kills)
        if isCompleteLoop(s) then
          rr.loopSessions = rr.loopSessions + 1
          rr.completedLoops = rr.completedLoops + loopCount(s)
          rr.loopSeconds = rr.loopSeconds + dataNum(s.seconds)
          rr.loopCash = rr.loopCash + dataNum(s.cash)
          rr.loopBest = rr.loopBest + dataNum(s.best or s.vendor)
          rr.loopItems = rr.loopItems + sessionItems(s)
          rr.loopXp = rr.loopXp + dataNum(s.xp)
          rr.loopKills = rr.loopKills + dataNum(s.kills)
        end
      end
    elseif okScope and ended > 0 and prevCutoff > 0 and ended >= prevCutoff and ended < cutoff then
      addTotals(data.prev, s, true)
    end
  end
  table.sort(data.sessions, function(a, b) return dataNum(a.endedAt) > dataNum(b.endedAt) end)
  data.cashPerHour = rate(data.totals.cash, data.totals.seconds)
  data.xpPerHour = rate(data.totals.xp, data.totals.seconds)
  data.killsPerHour = rate(data.totals.kills, data.totals.seconds)
  -- Farming rates: completed-loop sessions only, so AFK/partial sessions do
  -- not drag down the rate a player actually farms at. General rates: every
  -- recorded session, useful as an all-time baseline.
  data.farmingGoldPerHour = rate(data.farming.cash, data.farming.seconds)
  data.farmingXpPerHour = rate(data.farming.xp, data.farming.seconds)
  data.generalGoldPerHour = rate(data.totals.cash, data.totals.seconds)
  data.generalXpPerHour = rate(data.totals.xp, data.totals.seconds)
  data.prevCashPerHour = rate(data.prev.cash, data.prev.seconds)
  data.prevXpPerHour = rate(data.prev.xp, data.prev.seconds)
  data.prevKillsPerHour = rate(data.prev.kills, data.prev.seconds)
  data.materialsGathered = data.totals.items > 0 and data.totals.items or materialCount(data.totals.materials)
  data.materialTypes = U.count(data.totals.materials)
  data.series = self:BuildSeries(data, cutoff)
  return data
end

function S:BuildSeries(data, cutoff)
  local buckets = {}
  local byKey = {}
  local function add(key, label)
    local b = { key = key, label = label, cash = 0, xp = 0, kills = 0, sessions = 0 }
    buckets[#buckets + 1] = b
    byKey[key] = b
  end
  local period = self.period
  local title
  if period == "1" then
    local start = dayStart(0)
    for h = 0, 23 do add(date("%Y-%m-%d %H", start + h * 3600), ("%02d"):format(h)) end
    title = "Today by hour"
  elseif period == "7" or period == "30" then
    local days = period == "7" and 7 or 30
    for i = days - 1, 0, -1 do
      local ts = dayStart(0) - i * 86400
      add(date("%Y-%m-%d", ts), date("%d %b", ts))
    end
    title = ("Last %d days"):format(days)
  elseif period == "month" then
    local t = date("*t")
    local start = time({ year = t.year, month = t.month, day = 1, hour = 0, min = 0, sec = 0 })
    for i = 0, t.day - 1 do add(date("%Y-%m-%d", start + i * 86400), date("%d", start + i * 86400)) end
    title = "This month by day"
  else
    local earliest
    for _, s in ipairs(data.sessions or {}) do
      local e = dataNum(s.endedAt)
      if e > 0 and (not earliest or e < earliest) then earliest = e end
    end
    if not earliest then earliest = time() end
    local t = date("*t", earliest)
    local monthStart = time({ year = t.year, month = t.month, day = 1, hour = 0, min = 0, sec = 0 })
    local now = time()
    local allMonths = {}
    local cursor = monthStart
    while cursor <= now and #allMonths < 60 do
      allMonths[#allMonths + 1] = cursor
      local d = date("*t", cursor)
      local nm, ny = d.month + 1, d.year
      if nm > 12 then nm, ny = 1, ny + 1 end
      cursor = time({ year = ny, month = nm, day = 1, hour = 0, min = 0, sec = 0 })
    end
    if #allMonths == 0 then allMonths[1] = now end
    local months = allMonths
    if #allMonths > 12 then
      months = {}
      for i = #allMonths - 11, #allMonths do months[#months + 1] = allMonths[i] end
    end
    for _, ts in ipairs(months) do add(date("%Y-%m", ts), date("%b %y", ts)) end
    title = (#allMonths > 12 and "All time (last 12 months)" or "All time by month")
  end
  local function keyFor(ts)
    if period == "1" then return date("%Y-%m-%d %H", ts) end
    if period == "month" or period == "7" or period == "30" then return date("%Y-%m-%d", ts) end
    return date("%Y-%m", ts)
  end
  for _, s in ipairs(data.sessions or {}) do
    local ended = dataNum(s.endedAt)
    local b = byKey[keyFor(ended)]
    if b and ended >= cutoff then
      b.cash = b.cash + dataNum(s.cash)
      b.xp = b.xp + dataNum(s.xp)
      b.kills = b.kills + dataNum(s.kills)
      b.sessions = b.sessions + 1
    end
  end
  local gold, xp, kills, labels = {}, {}, {}, {}
  for _, b in ipairs(buckets) do
    gold[#gold + 1] = math.max(0, b.cash)
    xp[#xp + 1] = b.xp
    kills[#kills + 1] = b.kills
    labels[#labels + 1] = b.label
  end
  return { gold = gold, xp = xp, kills = kills, labels = labels, buckets = buckets, title = title }
end

function S:CompareText(data)
  if self.period == "all" then return "All-time view; a previous-period comparison is not available." end
  local parts = {}
  local function add(label, cur, prev)
    local text = changeText(cur, prev)
    parts[#parts + 1] = label .. " " .. text
  end
  add("Gold/h", data.cashPerHour, data.prevCashPerHour)
  add("XP/h", data.xpPerHour, data.prevXpPerHour)
  add("Kills/h", data.killsPerHour, data.prevKillsPerHour)
  add("Time", data.totals.seconds, data.prev.seconds)
  add("Sessions", data.totals.sessions, data.prev.sessions)
  return "Versus previous period: " .. table.concat(parts, "  ·  ")
end

local function paintTab(button, on)
  if not (button and button.SetBackdropColor) then return end
  local c = on and W.COLORS.accent or W.COLORS.panelAlt
  button:SetBackdropColor(c[1] * (on and 0.38 or 1), c[2] * (on and 0.38 or 1), c[3] * (on and 0.38 or 1), 1)
end

function S:Refresh()
  if not self.frame then return end
  for k, b in pairs(self.scopeButtons) do paintTab(b, k == self.scope) end
  for k, b in pairs(self.periodButtons) do paintTab(b, k == self.period) end
  local view = self.view or "overview"
  for k, b in pairs(self.viewButtons) do paintTab(b, k == view) end
  local active = self:EnsureViewScroll(view)
  for k, vs in pairs(self.viewScrolls) do
    if k == view then vs.scroll:Show() else vs.scroll:Hide() end
  end
  local data = self:Collect()
  self.data = data
  local w = self:LayoutWidth()
  if view == "overview" then
    local y = self:RenderOverview(data, w)
    y = self:RenderTrends(data, w, y)
    y = self:RenderEarningsAndMaterials(data, w, y)
    y = self:RenderFarms(data, w, y)
    y = self:RenderRoutes(data, w, y)
    y = self:RenderHistory(data, w, y)
    self.footerNote:ClearAllPoints()
    self.footerNote:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -y)
    self.footerNote:SetWidth(w - 4)
    self.footerNote:SetText(("Source: %d recorded session%s · scope: %s · period: %s. Estimated loot is never counted as cash.")
      :format(data.totals.sessions, data.totals.sessions == 1 and "" or "s",
        self.scope == "char" and "this character" or "all characters",
        self.period == "all" and "all time" or (self.period == "1" and "today" or self.period == "7" and "last 7 days" or self.period == "30" and "last 30 days" or "this month")))
    self.content:SetHeight(y + 42)
  elseif view == "gold" then
    self:RenderGoldTab(data, active.content, w)
  elseif view == "routes" then
    self:RenderRoutesTab(data, active.content, w)
  elseif view == "prices" then
    self:RenderPricesTab(data, active.content, w)
  elseif view == "projected" then
    self:RenderProjectedTab(data, active.content, w)
  elseif view == "actual" then
    self:RenderActualTab(data, active.content, w)
  end
  self.chartBars = {}
  if view == "overview" then
    for _, wrap in ipairs(self.charts) do
      for _, bar in ipairs(wrap.chart.bars or {}) do self.chartBars[#self.chartBars + 1] = bar end
    end
  else
    local chartKeys = { gold = "goldChart", prices = "priceChart", projected = "projectedChart", actual = "actualChart" }
    local chartKey = chartKeys[view]
    local set = chartKey and self.chartSets[chartKey]
    if set then for _, bar in ipairs(set.chart.bars or {}) do self.chartBars[#self.chartBars + 1] = bar end end
  end
end

function S:GetDashboard()
  return self.data
end

function S:EnsureViewScroll(key)
  if self.viewScrolls[key] then return self.viewScrolls[key] end
  local scroll, content = W.CreateScroll(self.frame, 900, 400)
  scroll:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -102)
  scroll:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, 0)
  scroll:Hide()
  self.viewScrolls[key] = { scroll = scroll, content = content }
  content:SetWidth(900)
  return self.viewScrolls[key]
end

function S:LayoutWidth()
  local active = self.viewScrolls[self.view or "overview"] or self.viewScrolls.overview
  local w = active and active.scroll:GetWidth() or (self.scroll and self.scroll:GetWidth()) or 900
  w = math.max(520, math.min(1200, (U.safeNum(w) or 900) - 24))
  for _, vs in pairs(self.viewScrolls) do if vs.content then vs.content:SetWidth(w) end end
  return w
end

-- --- Shared finance-view widgets ------------------------------------------

local function periodLabel(period)
  if period == "all" then return "all time" end
  if period == "1" then return "today" end
  if period == "7" then return "last 7 days" end
  if period == "30" then return "last 30 days" end
  return "this month"
end

local function fmtSignedMoney(c)
  c = math.floor((U.safeNum(c) or 0) + 0.5)
  if c > 0 then return "|cff66d98c+" .. U.fmtMoney(c) .. "|r" end
  if c < 0 then return "|cffef6b5e-" .. U.fmtMoney(-c) .. "|r" end
  return U.fmtMoney(0)
end

local function fmtChange(c, pct)
  c = U.safeNum(c) or 0
  if c == 0 then return "0c" end
  local sign = c > 0 and "+" or "-"
  return sign .. ("%.0f%%"):format(math.abs(U.safeNum(pct) or 0))
end

function S:FinanceCards(key, content, items, w, y)
  local cards = self.cardSets[key]
  if not cards then cards = {}; self.cardSets[key] = cards end
  local cols = 3
  if #items == 4 and w >= 760 then cols = 4 end
  if w < 700 then cols = 2 end
  local cw = math.floor((w - GAP * (cols - 1)) / cols)
  local ch = 64
  for i = 1, #items do
    local c = cards[i]
    if not c then c = W.CreateStatCard(content, cw, ch); cards[i] = c end
    local row, col = math.floor((i - 1) / cols), (i - 1) % cols
    c:SetSize(cw, ch)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", content, "TOPLEFT", col * (cw + GAP), -(y + row * (ch + GAP)))
    c.value:SetWidth(cw - 18)
    c.name:SetWidth(cw - 18)
    c.sub:SetWidth(cw - 18)
    c:SetCard(items[i][1] or "-", items[i][2] or "", items[i][3] or "", items[i][4])
    c:Show()
  end
  for i = #items + 1, #cards do cards[i]:Hide() end
  local rows = math.ceil(#items / cols)
  return y + rows * ch + math.max(0, rows - 1) * GAP + 8
end

function S:FinanceChart(key, content, y, w, title, series, color, opts)
  local set = self.chartSets[key]
  if not set then
    local wrap = CreateFrame("Frame", nil, content)
    local titleLabel = W.CreateLabel(wrap, "", 10, W.COLORS.accent)
    titleLabel:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, 0)
    local chart = W.CreateChart(wrap, w, 100)
    chart:SetPoint("TOPLEFT", titleLabel, "BOTTOMLEFT", 0, -2)
    set = { wrap = wrap, title = titleLabel, chart = chart }
    self.chartSets[key] = set
  end
  set.wrap:ClearAllPoints()
  set.wrap:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
  set.wrap:SetSize(w, 122)
  set.title:SetWidth(w)
  set.title:SetText(title or "")
  set.chart:SetSize(w, 100)
  set.chart:SetData(series and series.values or {}, series and series.labels or {}, color, opts)
  set.wrap:Show()
  return y + 126
end

function S:FinanceNote(key, content, y, w, text)
  local label = self.noteSets[key]
  if not label then label = W.CreateLabel(content, "", 8, W.COLORS.muted); self.noteSets[key] = label end
  label:ClearAllPoints()
  label:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
  label:SetWidth(w - 4)
  label:SetJustifyH("LEFT")
  label:SetWordWrap(true)
  label:SetText(text or "")
  label:Show()
  return y + math.max(14, math.ceil(#tostring(text or "") / 120) * 12 + 4)
end

function S:FinanceHeading(key, content, y, w, text)
  local label = self.headingSets[key]
  if not label then
    label = W.CreateLabel(content, "", 10, W.COLORS.accent)
    label:SetJustifyH("LEFT")
    self.headingSets[key] = label
  end
  label:ClearAllPoints()
  label:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
  label:SetWidth(w - 4)
  label:SetText(text or "")
  label:Show()
  return y + 18
end

-- headers/spec: { key, width, align, size, color, icon, fmt }
function S:FinanceTable(key, content, y, w, headers, rows, spec, opts)
  opts = opts or {}
  local t = self.tableSets[key]
  if not t then t = { headers = {}, rows = {} }; self.tableSets[key] = t end
  local totalW, xs, widths, x = 0, {}, {}, 0
  for _, sp in ipairs(spec) do totalW = totalW + (sp.width or 1) end
  for i, sp in ipairs(spec) do
    local cw = math.floor((sp.width or 1) / totalW * w)
    xs[i] = x
    widths[i] = cw
    x = x + cw
  end
  for i, h in ipairs(headers) do
    local l = t.headers[i]
    if not l then l = W.CreateLabel(content, "", 8, W.COLORS.dim); t.headers[i] = l end
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", content, "TOPLEFT", xs[i] + 2, -y)
    l:SetWidth(math.max(20, widths[i] - 4))
    l:SetJustifyH(spec[i].align or "LEFT")
    l:SetText(h)
    l:Show()
  end
  for i = 1, #rows do
    local data = rows[i]
    local row = t.rows[i]
    if not row then
      row = CreateFrame(opts.onClick and "Button" or "Frame", nil, content)
      row:SetHeight(20)
      row.cells = {}
      for j, sp in ipairs(spec) do
        local cell = {}
        if sp.icon then cell.icon = W.CreateIcon(row, 16) end
        cell.label = W.CreateLabel(row, "", sp.size or 9, sp.color or W.COLORS.text)
        cell.label:SetJustifyH(sp.align or "LEFT")
        row.cells[j] = cell
      end
      if opts.onClick then
        row:SetScript("OnClick", function() if row.data then opts.onClick(row.data) end end)
      end
      t.rows[i] = row
    end
    row.data = data
    row:ClearAllPoints()
    row:SetSize(w, 20)
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -(y + 18 + (i - 1) * 20))
    local rowColor = opts.rowColor and opts.rowColor(data) or nil
    for j, sp in ipairs(spec) do
      local cell = row.cells[j]
      local v = data[sp.key]
      if sp.fmt then v = sp.fmt(v, data) end
      if sp.icon then
        local iconID = sp.iconID and data[sp.iconID] or data.id
        if iconID then
          W.SetItemIcon(cell.icon.icon, iconID)
          cell.icon:Show()
        else
          cell.icon:Hide()
        end
        cell.label:ClearAllPoints()
        cell.label:SetPoint("LEFT", row, "LEFT", xs[j] + 20, 0)
        cell.label:SetWidth(math.max(20, widths[j] - 24))
      else
        cell.label:ClearAllPoints()
        cell.label:SetPoint("LEFT", row, "LEFT", xs[j], 0)
        cell.label:SetWidth(math.max(20, widths[j] - 4))
      end
      cell.label:SetText(v == nil and "" or tostring(v))
      local base = rowColor or sp.color or W.COLORS.text
      cell.label:SetTextColor(base[1], base[2], base[3], base[4] or 1)
      cell.label:Show()
    end
    row:Show()
  end
  for i = #rows + 1, #t.rows do t.rows[i]:Hide() end
  for i = #headers + 1, #t.headers do if t.headers[i] then t.headers[i]:Hide() end end
  local empty = t.empty
  if opts.emptyText and #rows == 0 then
    local emptyY = y + 18
    if not empty then empty = W.CreateLabel(content, "", 9, W.COLORS.muted); t.empty = empty end
    empty:ClearAllPoints()
    empty:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -emptyY)
    empty:SetWidth(w - 4)
    empty:SetJustifyH("LEFT")
    empty:SetText(opts.emptyText)
    empty:Show()
  elseif empty then
    empty:Hide()
  end
  return y + 18 + math.max(1, #rows) * 20 + (opts.extra or 6)
end

-- --- Gold view -------------------------------------------------------------

function S:RenderGoldTab(data, content, w)
  local charKey = self.scope == "char" and ns.DB:GetCharKey() or nil
  local chars = ns.Characters:GetAll()
  local current = 0
  if charKey then
    current = ns.Characters:GetCurrentPurse() or 0
  else
    for _, ch in ipairs(chars) do current = current + (ch.gold or 0) end
  end
  local series = ns.Finance:GetGoldSeries(charKey, self.period, data.cutoff)
  local first = series.values[1] or current
  local change = current - first
  local high, low = current, current
  for _, v in ipairs(series.values) do
    local g = v or 0
    if g > high then high = g end
    if g < low then low = g end
  end
  local y = 2
  y = self:FinanceCards("gold", content, {
    { U.fmtMoney(current), "Gold carried", self.scope == "char" and "live purse" or "sum of latest snapshots", W.COLORS.accent },
    { fmtSignedMoney(change), "Change", periodLabel(self.period), change >= 0 and W.COLORS.good or W.COLORS.bad },
    { U.fmtMoney(high), "High", periodLabel(self.period), W.COLORS.teal },
    { U.fmtMoney(low), "Low", periodLabel(self.period), W.COLORS.warn },
    { fmtSignedMoney(data.totals.cash), "Actual cash", "recorded sessions", W.COLORS.good },
    { U.fmtMoney(data.totals.best), "Est. loot value", "vendor/market estimate", W.COLORS.teal },
  }, w, y)
  y = self:FinanceChart("goldChart", content, y, w,
    "Gold carried · " .. (series.title or periodLabel(self.period)),
    series, W.COLORS.accent,
    { emptyText = "No gold snapshots in this period" })

  local nameByKey = {}
  for _, ch in ipairs(chars) do nameByKey[ch.key] = ch.name end
  local charRows = {}
  for _, ch in ipairs(chars) do
    local rate = (ch.seconds or 0) > 0 and (ch.cash or 0) * 3600 / ch.seconds or 0
    charRows[#charRows + 1] = {
      id = ch.key, name = shortFarm(ch.name, 22),
      level = ch.level or 0,
      gold = U.fmtMoney(ch.gold or 0),
      last = U.fmtAgo(ch.lastSeen),
      sessions = ch.sessions or 0,
      rate = rate > 0 and U.fmtMoneyRate(rate) or "—",
      current = ch.current == true,
    }
  end
  y = self:FinanceHeading("goldCharsTitle", content, y, w,
    ("Characters · %d snapshot%s · account-wide"):format(#charRows, #charRows == 1 and "" or "s"))
  y = self:FinanceTable("goldChars", content, y, w,
    { "Character", "Lv", "Gold", "Last seen", "Sessions", "Cash / h" },
    charRows,
    {
      { key = "name", width = 2.2 },
      { key = "level", width = 0.6, align = "RIGHT" },
      { key = "gold", width = 1.4, align = "RIGHT" },
      { key = "last", width = 1.4, align = "RIGHT" },
      { key = "sessions", width = 0.9, align = "RIGHT" },
      { key = "rate", width = 1.2, align = "RIGHT" },
    },
    { emptyText = "No character snapshots yet. Log in and the current purse is captured automatically." })

  -- Recent purse samples with per-character deltas.
  local ordered = ns.Finance:GetPurseSamples(charKey, 0)
  local lastByChar, changes = {}, {}
  for _, s in ipairs(ordered) do
    local prev = lastByChar[s.charKey]
    local delta = prev and ((s.gold or 0) - prev) or 0
    lastByChar[s.charKey] = s.gold or 0
    if (s.at or 0) >= data.cutoff then
      changes[#changes + 1] = { at = s.at, charKey = s.charKey, gold = s.gold or 0, change = delta }
    end
  end
  local changeRows = {}
  for i = #changes, math.max(1, #changes - 7), -1 do
    local s = changes[i]
    changeRows[#changeRows + 1] = {
      at = U.fmtDate(s.at, true),
      name = shortFarm(nameByKey[s.charKey] or s.charKey or "?", 20),
      gold = U.fmtMoney(s.gold),
      change = fmtSignedMoney(s.change),
    }
  end
  y = self:FinanceHeading("goldSamplesTitle", content, y, w,
    ("Recent purse snapshots · %d in this period"):format(#changes))
  y = self:FinanceTable("goldSamples", content, y, w,
    { "When", "Character", "Gold", "Change" },
    changeRows,
    {
      { key = "at", width = 1.8 },
      { key = "name", width = 1.8 },
      { key = "gold", width = 1.2, align = "RIGHT" },
      { key = "change", width = 1.2, align = "RIGHT" },
    },
    { emptyText = "No gold snapshots in this period. Money changes are captured automatically; a heartbeat sample is added every 30 minutes by default." })
  y = self:FinanceNote("goldNote", content, y, w,
    "Gold samples are taken on money changes and periodically. The all-character chart sums each character's latest known purse, so switching characters does not look like lost gold. Offline characters keep their last snapshot.")
  content:SetHeight(y + 20)
end

-- --- Current route value ---------------------------------------------------

function S:RenderRoutesTab(data, content, w)
  local rows = ns.Finance:GetFarmRanking()
  local best, withData = nil, 0
  for _, r in ipairs(rows) do
    if (r.currentGPH or 0) > 0 then
      withData = withData + 1
      if not best then best = r end
    end
  end
  local y = 2
  y = self:FinanceCards("routes", content, {
    { best and U.fmtMoneyRate(best.currentGPH) or "—", "Best current GPH", best and shortFarm(best.name, 24) or "no priced farm", W.COLORS.good },
    { tostring(#rows), "Saved farms", "account-wide", W.COLORS.text },
    { tostring(withData), "With loop data", "can be repriced", W.COLORS.teal },
    { best and U.fmtMoney(best.current.value) or "—", "Best value / loop", best and (best.current.source or "") or "run a loop first", W.COLORS.accent },
  }, w, y)
  y = self:FinanceNote("routesNote", content, y, w,
    "Current GPH reprices each saved farm's recorded loot with live Auctionator prices (vendor fallback). Historical GPH is what the recorded sessions actually earned. A farm with no recorded loop cannot be repriced honestly and is shown as no loop data.")
  local tableRows = {}
  for i, r in ipairs(rows) do
    if i > 20 then break end
    tableRows[#tableRows + 1] = {
      id = r.id,
      name = shortFarm(r.name, 26),
      zone = r.zone or "?",
      currentGPH = (r.currentGPH or 0) > 0 and U.fmtMoneyRate(r.currentGPH) or "—",
      value = r.current and U.fmtMoney(r.current.value) or "—",
      historical = (r.historicalGPH or 0) > 0 and U.fmtMoneyRate(r.historicalGPH) or "—",
      coverage = r.current and ("%.0f%%"):format((r.current.coverage or 0) * 100) or "—",
      source = r.source or "no loop data",
    }
  end
  y = self:FinanceTable("routeValue", content, y, w,
    { "Saved farm", "Zone", "Current GPH", "Value / loop", "Historical GPH", "Priced", "Evidence" },
    tableRows,
    {
      { key = "name", width = 2.2 },
      { key = "zone", width = 1.0 },
      { key = "currentGPH", width = 1.1, align = "RIGHT" },
      { key = "value", width = 1.1, align = "RIGHT" },
      { key = "historical", width = 1.1, align = "RIGHT" },
      { key = "coverage", width = 0.8, align = "RIGHT" },
      { key = "source", width = 1.4 },
    },
    { emptyText = "No saved farms. Save or record a farm, run a completed loop, then return here to rank it by current value." })
  y = self:FinanceNote("routesFoot", content, y, w,
    ("Price basis: Auctionator when fresh, vendor otherwise. Scope is account-wide; period is %s. Coverage is the share of recorded items that had a usable price.%s")
      :format(periodLabel(self.period), #rows > 20 and (" Showing the top 20 of %d saved farms."):format(#rows) or ""))
  content:SetHeight(y + 20)
end

-- --- Item price history ----------------------------------------------------

function S:RenderPricesTab(data, content, w)
  local items = ns.Finance:GetPriceItems(data.cutoff)
  local status = ns.Finance:GetStatus()
  local fresh = 0
  for _, it in ipairs(items) do
    if (it.ageDays or 999) <= 2 then fresh = fresh + 1 end
  end
  local query = U.lower(U.trim(self.priceSearch or ""))
  local filtered = {}
  for _, it in ipairs(items) do
    local name = U.lower(it.name or ("Item " .. it.id))
    if query == "" or name:find(query, 1, true) or tostring(it.id):find(query, 1, true) then
      filtered[#filtered + 1] = it
    end
  end
  local y = 2
  local search = self.priceSearchBox
  if not search then
    search = W.CreateEditBox(content, 280, "Search item name or ID")
    search:SetScript("OnEnterPressed", function(box) box:ClearFocus(); self:Refresh() end)
    local function onSearchChanged(box)
      if box.placeholder then box.placeholder:SetShown((box:GetText() or "") == "") end
      self.priceSearch = box:GetText() or ""
      if self.priceSearchTimer and self.priceSearchTimer.Cancel then self.priceSearchTimer:Cancel() end
      if C_Timer and C_Timer.After then
        self.priceSearchTimer = C_Timer.After(0.15, function() if self.view == "prices" then self:Refresh() end end)
      else
        self:Refresh()
      end
    end
    if search.HookScript then
      search:HookScript("OnTextChanged", onSearchChanged)
    else
      search:SetScript("OnTextChanged", onSearchChanged)
    end
    self.priceSearchBox = search
  end
  search:ClearAllPoints()
  search:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
  search:SetWidth(math.min(320, math.max(180, math.floor(w * 0.34))))
  search:Show()
  local searchHint = self.priceSearchHint
  if not searchHint then
    searchHint = W.CreateLabel(content, "", 9, W.COLORS.muted)
    searchHint:SetJustifyH("LEFT")
    self.priceSearchHint = searchHint
  end
  searchHint:ClearAllPoints()
  searchHint:SetPoint("LEFT", search, "RIGHT", 8, 0)
  searchHint:SetWidth(math.max(80, w - search:GetWidth() - 16))
  if query == "" then
    searchHint:SetText(("%d tracked · type to search"):format(#items))
  else
    searchHint:SetText(("%d match%s · %d tracked"):format(#filtered, #filtered == 1 and "" or "es", #items))
  end
  searchHint:Show()
  y = y + 30

  y = self:FinanceCards("prices", content, {
    { tostring(#items), "Items tracked", periodLabel(self.period), W.COLORS.text },
    { tostring(status.priceSamples), "Price samples", "all time", W.COLORS.teal },
    { tostring(fresh), "Fresh prices", "<= 2 days old", W.COLORS.good },
    { status.lastPriceAt > 0 and U.fmtAgo(status.lastPriceAt) or "never", "Last scan", "Auctionator reads", W.COLORS.accent },
  }, w, y)

  local selected
  for _, it in ipairs(items) do
    if it.id == self.priceSelected then selected = it; break end
  end
  if query ~= "" then
    local match
    for _, it in ipairs(filtered) do if it.id == self.priceSelected then match = it; break end end
    if not match then
      selected = filtered[1]
      self.priceSelected = selected and selected.id or nil
    end
  elseif not selected then
    selected = items[1]
    self.priceSelected = selected and selected.id or nil
  end
  if selected then
    local series = ns.Finance:GetPriceSeries(selected.id, self.period, data.cutoff)
    y = self:FinanceChart("priceChart", content, y, w,
      ("Price history · %s"):format(shortFarm(selected.name or ("Item " .. selected.id), 36)),
      series, W.COLORS.accent,
      { emptyText = "No price samples for this item in the period" })
  elseif self.chartSets.priceChart then
    self.chartSets.priceChart.wrap:Hide()
  end

  local rows = {}
  local shown = math.min(#filtered, query ~= "" and 30 or 20)
  for i = 1, shown do
    local it = filtered[i]
    rows[#rows + 1] = {
      id = it.id,
      name = shortFarm(it.name or ("Item " .. it.id), 28),
      last = U.fmtMoney(it.last),
      change = (it.change or 0) == 0 and "0c"
        or (fmtSignedMoney(it.change) .. " (" .. fmtChange(it.change, it.changePct) .. ")"),
      min = U.fmtMoney(it.min),
      max = U.fmtMoney(it.max),
      samples = it.samples,
      lastAt = it.lastAt > 0 and U.fmtAgo(it.lastAt) or "—",
      lastProjected = it.lastProjected and U.fmtMoney(it.lastProjected.unitPrice) or "—",
    }
  end
  local emptyText
  if #items == 0 then
    emptyText = "No item price history yet. Prices are captured automatically as you loot; make sure Auctionator is installed and enabled."
  elseif query ~= "" and #filtered == 0 then
    emptyText = ("No tracked items match '%s'."):format(query)
  end
  y = self:FinanceTable("prices", content, y, w,
    { "Item", "Latest", "Change", "Min", "Max", "Samples", "Last seen", "Last projected" },
    rows,
    {
      { key = "name", width = 2.4, icon = true },
      { key = "last", width = 1.1, align = "RIGHT" },
      { key = "change", width = 1.3, align = "RIGHT" },
      { key = "min", width = 1.0, align = "RIGHT" },
      { key = "max", width = 1.0, align = "RIGHT" },
      { key = "samples", width = 0.7, align = "RIGHT" },
      { key = "lastAt", width = 1.1, align = "RIGHT" },
      { key = "lastProjected", width = 1.1, align = "RIGHT" },
    },
    {
      onClick = function(row)
        self.priceSelected = row.id
        self:Refresh()
      end,
      rowColor = function(row)
        return row.id == self.priceSelected and W.COLORS.accent or nil
      end,
      emptyText = emptyText,
      extra = 4,
    })
  if #filtered > shown then
    y = self:FinanceNote("pricesMore", content, y, w,
      ("Showing the first %d of %d matches. Type more of the item name or its ID to narrow the list."):format(shown, #filtered))
  elseif self.noteSets.pricesMore then
    self.noteSets.pricesMore:Hide()
  end
  y = self:FinanceNote("pricesNote", content, y, w,
    "Prices are Auctionator estimates, not sales. A sample is captured automatically for every item picked up, at most once per the interval in Settings → Pricing. Click an item to chart it; Last projected is the price used when that item was looted.")
  content:SetHeight(y + 20)
end

-- --- Projected sales ------------------------------------------------------

function S:RenderProjectedTab(data, content, w)
  local charKey = self.scope == "char" and ns.DB:GetCharKey() or nil
  local summary = ns.Finance:GetProjectedSummary(data.cutoff, charKey)
  local entries = ns.Finance:GetProjectedSales(data.cutoff, charKey)
  local series = ns.Finance:GetProjectedSeries(data.cutoff, self.period, charKey)
  local mail = ns.Finance:GetMailSummary(data.cutoff, charKey)
  local y = 2
  y = self:FinanceCards("projected", content, {
    { U.fmtMoney(summary.total), "Projected value", "looted items at loot-time price", W.COLORS.accent },
    { U.fmtNumber(summary.qty), "Items projected", ("%.0f%% priced"):format((summary.coverage or 0) * 100), W.COLORS.teal },
    { U.fmtMoney(mail.collected), "Mail collected", "actual, same period", W.COLORS.good },
    { fmtSignedMoney((mail.collected or 0) - (summary.total or 0)), "Mail vs projected", "different basis, not a match", (mail.collected or 0) >= (summary.total or 0) and W.COLORS.warn or W.COLORS.dim },
  }, w, y)
  y = self:FinanceChart("projectedChart", content, y, w,
    "Projected loot value · " .. (series.title or periodLabel(self.period)),
    series, W.COLORS.accent,
    { emptyText = "No projected sales in this period" })
  y = self:FinanceNote("projectedNote", content, y, w,
    "Projected sales value each item at the Auctionator price when it was looted (net of AH cut, vendor fallback). This is not cash and it is not proof of a sale: a stack may sell partially or not at all. Mailbox gold is the actual side.")
  local itemRows = {}
  for i = 1, math.min(8, #summary.byItem) do
    local r = summary.byItem[i]
    itemRows[#itemRows + 1] = {
      id = r.id,
      name = shortFarm(r.name, 28),
      count = U.fmtNumber(r.count),
      total = U.fmtMoney(r.total),
      avg = U.fmtMoney(r.avg),
      basis = r.last and (r.last.basis or "?") or "?",
    }
  end
  local recent = {}
  for i = 1, math.min(10, #entries) do
    local e = entries[i]
    recent[#recent + 1] = {
      id = e.itemID,
      at = U.fmtAgo(e.at),
      name = shortFarm(C.GetItemName(e.itemID), 24),
      count = e.count,
      unit = U.fmtMoney(e.unitPrice),
      total = U.fmtMoney(e.total),
    }
  end
  self.projectedFrames = self.projectedFrames or {}
  local function frameFor(key)
    local f = self.projectedFrames[key]
    if not f then
      f = CreateFrame("Frame", nil, content)
      self.projectedFrames[key] = f
    end
    return f
  end
  local function drawTable(frame, width, title, headingKey, tableKey, headers, rows, spec, emptyText)
    frame:SetWidth(width)
    local fy = 0
    fy = self:FinanceHeading(headingKey, frame, fy, width, title)
    fy = self:FinanceTable(tableKey, frame, fy, width, headers, rows, spec, { emptyText = emptyText })
    frame:SetHeight(fy + 4)
    return fy
  end
  local left = frameFor("left")
  local right = frameFor("right")
  if w >= 760 then
    local leftW = math.floor((w - GAP) / 2)
    local rightW = w - leftW - GAP
    left:ClearAllPoints(); left:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y); left:SetSize(leftW, 10)
    right:ClearAllPoints(); right:SetPoint("TOPLEFT", content, "TOPLEFT", leftW + GAP, -y); right:SetSize(rightW, 10)
    local lh = drawTable(left, leftW, "Projected by item", "projectedItemsTitle", "projectedItems",
      { "Item", "Qty", "Projected", "Avg unit", "Basis" }, itemRows,
      {
        { key = "name", width = 2.4, icon = true },
        { key = "count", width = 0.7, align = "RIGHT" },
        { key = "total", width = 1.1, align = "RIGHT" },
        { key = "avg", width = 1.0, align = "RIGHT" },
        { key = "basis", width = 0.8 },
      },
      "Loot an item to create a projected sale automatically. Quest items and bind-on-pickup items are skipped.")
    local rh = drawTable(right, rightW, "Recently picked up", "projectedRecentTitle", "projectedRecent",
      { "When", "Item", "Qty", "Unit", "Total" }, recent,
      {
        { key = "at", width = 1.1 },
        { key = "name", width = 2.2, icon = true },
        { key = "count", width = 0.55, align = "RIGHT" },
        { key = "unit", width = 0.9, align = "RIGHT" },
        { key = "total", width = 0.9, align = "RIGHT" },
      },
      "No projected sales yet in this period.")
    y = y + math.max(lh, rh) + 8
  else
    left:ClearAllPoints(); left:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y); left:SetSize(w, 10)
    local lh = drawTable(left, w, "Projected by item", "projectedItemsTitle", "projectedItems",
      { "Item", "Qty", "Projected", "Avg unit", "Basis" }, itemRows,
      {
        { key = "name", width = 2.4, icon = true },
        { key = "count", width = 0.7, align = "RIGHT" },
        { key = "total", width = 1.1, align = "RIGHT" },
        { key = "avg", width = 1.0, align = "RIGHT" },
        { key = "basis", width = 0.8 },
      },
      "Loot an item to create a projected sale automatically. Quest items and bind-on-pickup items are skipped.")
    right:ClearAllPoints(); right:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + lh + 6)); right:SetSize(w, 10)
    local rh = drawTable(right, w, "Recently picked up", "projectedRecentTitle", "projectedRecent",
      { "When", "Item", "Qty", "Unit", "Total" }, recent,
      {
        { key = "at", width = 1.1 },
        { key = "name", width = 2.2, icon = true },
        { key = "count", width = 0.55, align = "RIGHT" },
        { key = "unit", width = 0.9, align = "RIGHT" },
        { key = "total", width = 0.9, align = "RIGHT" },
      },
      "No projected sales yet in this period.")
    y = y + lh + 6 + rh + 8
  end
  y = self:FinanceNote("projectedFoot", content, y, w,
    ("Scope: %s · period: %s. Projected entries are recorded automatically from loot windows; no manual entry."):format(
      self.scope == "char" and "this character" or "all characters", periodLabel(self.period)))
  content:SetHeight(y + 20)
end

-- --- Actual mailbox gold --------------------------------------------------

function S:RenderActualTab(data, content, w)
  local charKey = self.scope == "char" and ns.DB:GetCharKey() or nil
  local summary = ns.Finance:GetActualSummary(data.cutoff, charKey)
  local entries = ns.Finance:GetActualGold(data.cutoff, charKey)
  local series = ns.Finance:GetActualSeries(data.cutoff, self.period, charKey)
  local projected = ns.Finance:GetProjectedSummary(data.cutoff, charKey)
  local y = 2
  y = self:FinanceCards("actual", content, {
    { U.fmtMoney(summary.totalSales), "Actual sales", "mail + vendor", W.COLORS.good },
    { U.fmtMoney(summary.mailCollected), "Mail collected", "auction/player/COD", W.COLORS.accent },
    { U.fmtMoney(summary.vendorSales), "Vendor sales", "realised at merchants", W.COLORS.teal },
    { U.fmtMoney(summary.mailPaid), "Mail paid", "COD / mailbox debits", W.COLORS.warn },
    { U.fmtMoney(summary.vendorPaid), "Vendor paid", "merchant purchases", W.COLORS.warn },
    { fmtSignedMoney(summary.net), "Net actual", "sales - paid", summary.net >= 0 and W.COLORS.accent or W.COLORS.bad },
  }, w, y)
  y = self:FinanceChart("actualChart", content, y, w,
    "Actual gold received · " .. (series.title or periodLabel(self.period)),
    series, W.COLORS.good,
    { emptyText = "No actual sales in this period" })
  y = self:FinanceNote("actualNote", content, y, w,
    "Actual sales are real cash: mailbox gold plus vendor sales. Mailbox gold is unallocated (auction proceeds, player gifts and COD); a 40-item listing is not assumed sold. Vendor sales are the greys/items you actually sold to a merchant. Mailbox gold is excluded from farming/current GPH; vendor sales remain part of the loot-to-gold farming rate.")
  local nameByKey = {}
  for _, ch in ipairs(ns.Characters:GetAll()) do nameByKey[ch.key] = ch.name end
  local liveKey = ns.DB:GetCharKey()
  local liveName = ns.player and ns.player.name
  local rows = {}
  for i = 1, math.min(12, #entries) do
    local e = entries[i]
    local charName = nameByKey[e.charKey] or (e.charKey == liveKey and liveName) or e.charKey or "?"
    rows[#rows + 1] = {
      at = U.fmtDate(e.at, true),
      source = e.source == "vendor" and "Vendor" or "Mail",
      name = shortFarm(charName, 18),
      amount = fmtSignedMoney(e.amount),
      direction = e.amount >= 0 and "sale" or "paid",
    }
  end
  y = self:FinanceHeading("actualRecentTitle", content, y, w, ("Recent actual sales · %d in this period"):format(#entries))
  y = self:FinanceTable("actualRecent", content, y, w,
    { "When", "Source", "Character", "Amount", "Direction" },
    rows,
    {
      { key = "at", width = 1.5 },
      { key = "source", width = 0.8 },
      { key = "name", width = 1.5 },
      { key = "amount", width = 1.1, align = "RIGHT" },
      { key = "direction", width = 0.8 },
    },
    { emptyText = "No actual sales in this period. Sell to a vendor or collect mail gold and entries are logged automatically." })
  y = self:FinanceNote("actualCompare", content, y, w,
    ("Projected loot value in this period: %s. Actual sales: %s (mail %s + vendor %s). These are not directly comparable: mail may pay for earlier listings, partial stacks or player gifts. Use Projected for what the loot was worth when it dropped, Actual for cash that arrived."):format(
      U.fmtMoney(projected.total), U.fmtMoney(summary.totalSales),
      U.fmtMoney(summary.mailCollected), U.fmtMoney(summary.vendorSales)))
  content:SetHeight(y + 20)
end

function S:RenderOverview(data, w)
  local totals = data.totals
  local farming = data.farming
  local cards = {
    { farming.seconds > 0 and fmtRateSigned(data.farmingGoldPerHour) or "0c/h", "Farming GPH", "completed loops · actual cash", W.COLORS.good },
    { farming.seconds > 0 and U.fmtNumber(data.farmingXpPerHour) or "0 XP/h", "Farming EPH", "completed loops only", W.COLORS.teal },
    { totals.seconds > 0 and fmtRateSigned(data.generalGoldPerHour) or "0c/h", "General GPH", "all tracked sessions · actual cash", W.COLORS.accent },
    { totals.seconds > 0 and U.fmtNumber(data.generalXpPerHour) or "0 XP/h", "General EPH", "all tracked sessions", W.COLORS.teal },
    { U.fmtDuration(totals.seconds), "Time tracked", ("%d completed loop%s"):format(totals.loops, totals.loops == 1 and "" or "s"), W.COLORS.text },
    { tostring(totals.sessions), "Sessions", ("%d completed-loop session%s"):format(farming.sessions, farming.sessions == 1 and "" or "s"), W.COLORS.text },
  }
  local cols = w >= 760 and 3 or 2
  local cw = math.floor((w - GAP * (cols - 1)) / cols)
  local ch = 64
  for i, c in ipairs(self.cards) do
    local col = (i - 1) % cols
    local row = math.floor((i - 1) / cols)
    c:SetSize(cw, ch)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", self.content, "TOPLEFT", col * (cw + GAP), -(row * (ch + GAP)))
    c.value:SetWidth(cw - 18)
    c.name:SetWidth(cw - 18)
    c.sub:SetWidth(cw - 18)
    c:SetCard(cards[i][1], cards[i][2], cards[i][3], cards[i][4])
  end
  local rows = math.ceil(#cards / cols)
  local y = rows * ch + (rows - 1) * GAP + 6
  self.overviewNote:ClearAllPoints()
  self.overviewNote:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -y)
  self.overviewNote:SetWidth(w - 4)
  if totals.sessions == 0 then
    self.overviewNote:SetText("No sessions recorded in this period. Start a session (or choose All) and the dashboard will fill in from recorded data.")
  else
    self.overviewNote:SetText(("Farming GPH/EPH use completed-loop sessions only; General GPH/EPH use every recorded session. Gold rates use actual cash only; estimated loot stays separate. Actual cash: %s · estimated loot: %s.")
      :format(fmtMoneySigned(totals.cash), U.fmtMoney(totals.best)))
  end
  return y + (w < 700 and 34 or 18)
end

function S:RenderTrends(data, w, y)
  self.trendsTitle:ClearAllPoints()
  self.trendsTitle:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -y)
  self.trendsTitle:SetText("Performance trends · " .. (data.series.title or "period"))
  y = y + 18
  self.trendsCompare:ClearAllPoints()
  self.trendsCompare:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -y)
  self.trendsCompare:SetWidth(w - 4)
  self.trendsCompare:SetText(self:CompareText(data))
  y = y + (w < 700 and 30 or 16)
  local narrow = w < 700
  local chartW = narrow and w or math.floor((w - 2 * GAP) / 3)
  local chartH = narrow and 78 or 88
  for i, wrap in ipairs(self.charts) do
    wrap:SetSize(chartW, chartH + 16)
    wrap:ClearAllPoints()
    if narrow then
      wrap:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -(y + (i - 1) * (chartH + 24)))
    else
      wrap:SetPoint("TOPLEFT", self.content, "TOPLEFT", (i - 1) * (chartW + GAP), -y)
    end
    wrap.title:SetWidth(chartW)
    wrap.chart:SetSize(chartW, chartH)
  end
  local series = {
    { title = "Gold (actual cash)", values = data.series.gold, color = W.COLORS[TREND_COLORS[1]] },
    { title = "XP gained", values = data.series.xp, color = W.COLORS[TREND_COLORS[2]] },
    { title = "Kills", values = data.series.kills, color = W.COLORS[TREND_COLORS[3]] },
  }
  for i, wrap in ipairs(self.charts) do
    local s = series[i]
    wrap.title:SetText(s.title)
    wrap.chart:SetData(s.values, data.series.labels, s.color, { emptyText = "No sessions in this period" })
  end
  if narrow then return y + 3 * (chartH + 24) + 4 end
  return y + chartH + 20
end

function S:EarnRow(i, parent, width)
  local row = self.earnRows[i]
  if not row then
    row = CreateFrame("Frame", nil, parent)
    row:SetSize(width or 300, 20)
    row.name = W.CreateLabel(row, "", 9, W.COLORS.text)
    row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name:SetWidth(150)
    row.name:SetJustifyH("LEFT")
    row.bar = W.CreateBar(row, 130, 5)
    row.bar:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.value = W.CreateLabel(row, "", 9, W.COLORS.accent)
    row.value:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.value:SetJustifyH("RIGHT")
    self.earnRows[i] = row
  end
  return row
end

function S:RenderEarnings(data, x, y, width)
  local totals = data.totals
  self.earningsTitle:ClearAllPoints()
  self.earningsTitle:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
  self.earningsTitle:SetText("Earnings basis")
  self.earningsNote:ClearAllPoints()
  self.earningsNote:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -(y + 17))
  self.earningsNote:SetWidth(width)
  local entries = {
    { "Actual cash change", totals.cash, W.COLORS.good },
    { "Vendor loot estimate", totals.vendor, W.COLORS.accent },
    { "Auctionator net estimate", totals.netMarket, W.COLORS.teal },
    { "Cash + estimated loot", totals.cash + totals.best, W.COLORS.accent2 or W.COLORS.accent },
  }
  local maxV = 1
  for _, e in ipairs(entries) do if math.abs(e[2] or 0) > maxV then maxV = math.abs(e[2] or 0) end end
  local baseY = y + 34
  for i, e in ipairs(entries) do
    local row = self:EarnRow(i, self.content, width)
    row:ClearAllPoints()
    row:SetSize(width, 20)
    row:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -(baseY + (i - 1) * 22))
    local barW = math.max(50, math.floor(width * 0.38))
    local valueW = 90
    local nameW = math.max(70, width - 6 - barW - valueW - 10)
    row.name:SetWidth(nameW)
    row.bar:SetWidth(barW)
    row.value:SetWidth(valueW)
    row.name:SetText(e[1])
    row.bar:SetValue(math.min(1, math.abs(e[2] or 0) / maxV))
    row.value:SetText(fmtMoneySigned(e[2] or 0))
    row:Show()
  end
  for i = #entries + 1, #self.earnRows do self.earnRows[i]:Hide() end
  return 34 + #entries * 22 + 6
end

function S:MatRow(i, width)
  local row = self.matRows[i]
  if not row then
    row = CreateFrame("Frame", nil, self.content)
    row:SetSize(width or 300, 20)
    row.icon = W.CreateIcon(row, 18)
    row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name = W.CreateLabel(row, "", 9, W.COLORS.text)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetJustifyH("LEFT")
    row.qty = W.CreateLabel(row, "", 9, W.COLORS.accent)
    row.qty:SetJustifyH("RIGHT")
    row.unit = W.CreateLabel(row, "", 8, W.COLORS.dim)
    row.unit:SetJustifyH("RIGHT")
    row.total = W.CreateLabel(row, "", 9, W.COLORS.text)
    row.total:SetJustifyH("RIGHT")
    row.shareBar = W.CreateBar(row, 70, 4)
    row.share = W.CreateLabel(row, "", 8, W.COLORS.dim)
    row.share:SetJustifyH("RIGHT")
    self.matRows[i] = row
  end
  return row
end

function S:RenderMaterials(data, x, y, width)
  self.materialsTitle:ClearAllPoints()
  self.materialsTitle:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
  self.materialsTitle:SetText("Materials gathered")
  self.materialsNote:ClearAllPoints()
  self.materialsNote:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -(y + 17))
  self.materialsNote:SetWidth(width)
  local headers = { "Material", "Qty", "Unit est.", "Total est.", "Share" }
  local nameW = math.max(130, math.floor(width * 0.34))
  local rest = math.max(90, width - nameW)
  local colW = math.floor(rest / 4)
  local xs = { 0, nameW, nameW + colW, nameW + colW * 2, nameW + colW * 3 }
  for i, l in ipairs(self.materialsHeader) do
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", self.content, "TOPLEFT", x + xs[i], -(y + 34))
    l:SetWidth(i == 1 and nameW or colW)
    l:SetText(headers[i])
  end
  local rows = {}
  for id, n in pairs(data.totals.materials) do
    local f = ns.Valuation:GetItemFacts(id)
    local unit = f and (f.best or f.vendor) or 0
    rows[#rows + 1] = { id = id, n = n, unit = unit, total = unit * n, facts = f }
  end
  table.sort(rows, function(a, b)
    if (a.n or 0) ~= (b.n or 0) then return (a.n or 0) > (b.n or 0) end
    return (a.total or 0) > (b.total or 0)
  end)
  local maxTotal = 1
  for _, r in ipairs(rows) do if r.total > maxTotal then maxTotal = r.total end end
  local totalEst = 0
  for _, r in ipairs(rows) do totalEst = totalEst + (r.total or 0) end
  local shown = math.min(8, #rows)
  for i = 1, shown do
    local r = rows[i]
    local row = self:MatRow(i, width)
    row:ClearAllPoints()
    row:SetSize(width, 20)
    row:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -(y + 52 + (i - 1) * 22))
    row.icon:Show()
    W.SetItemIcon(row.icon.icon, r.id)
    row.name:SetText(ns.Compat.GetItemName(r.id))
    row.name:SetWidth(math.max(70, nameW - 24))
    row.qty:ClearAllPoints(); row.qty:SetPoint("LEFT", row, "LEFT", xs[2], 0); row.qty:SetWidth(colW)
    row.qty:SetText("x" .. tostring(r.n))
    row.unit:ClearAllPoints(); row.unit:SetPoint("LEFT", row, "LEFT", xs[3], 0); row.unit:SetWidth(colW)
    row.unit:SetText(U.fmtMoney(r.unit))
    row.total:ClearAllPoints(); row.total:SetPoint("LEFT", row, "LEFT", xs[4], 0); row.total:SetWidth(colW)
    row.total:SetText(U.fmtMoney(r.total))
    row.shareBar:ClearAllPoints(); row.shareBar:SetPoint("LEFT", row, "LEFT", xs[5], 0); row.shareBar:SetWidth(math.max(20, colW - 36))
    row.shareBar:SetValue(totalEst > 0 and (r.total or 0) / totalEst or 0)
    row.share:ClearAllPoints(); row.share:SetPoint("RIGHT", row, "RIGHT", 0, 0); row.share:SetWidth(32)
    row.share:SetText(totalEst > 0 and ("%.0f%%"):format((r.total or 0) / totalEst * 100) or "—")
    row:Show()
  end
  for i = shown + 1, #self.matRows do self.matRows[i]:Hide() end
  self.materialsEmpty:ClearAllPoints()
  local emptyY = (#rows == 0) and (y + 52) or (y + 52 + shown * 22 + 2)
  self.materialsEmpty:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -emptyY)
  self.materialsEmpty:SetWidth(width)
  if #rows == 0 then
    self.materialsEmpty:SetText("No materials recorded in this period.")
    self.materialsEmpty:Show()
  elseif #rows > shown then
    self.materialsEmpty:SetText(("Showing the %d most frequently gathered of %d materials."):format(shown, #rows))
    self.materialsEmpty:Show()
  else
    self.materialsEmpty:Hide()
  end
  return 52 + math.max(1, shown) * 22 + 4 + (#rows > shown and 16 or 0)
end

function S:RenderEarningsAndMaterials(data, w, y)
  if w >= 760 then
    local leftW = math.floor((w - GAP) / 2)
    local rightW = w - leftW - GAP
    local h1 = self:RenderEarnings(data, 0, y, leftW)
    local h2 = self:RenderMaterials(data, leftW + GAP, y, rightW)
    return y + math.max(h1, h2) + 10
  end
  local h1 = self:RenderEarnings(data, 0, y, w)
  local h2 = self:RenderMaterials(data, 0, y + h1 + 8, w)
  return y + h1 + h2 + 16
end

function S:FarmRow(i, width)
  local row = self.farmRows[i]
  if not row then
    row = CreateFrame("Frame", nil, self.content)
    row:SetSize(width or 300, 20)
    row.name = W.CreateLabel(row, "", 9, W.COLORS.text)
    row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name:SetJustifyH("LEFT")
    row.gph = W.CreateLabel(row, "", 9, W.COLORS.good); row.gph:SetJustifyH("RIGHT")
    row.xph = W.CreateLabel(row, "", 9, W.COLORS.teal); row.xph:SetJustifyH("RIGHT")
    row.kph = W.CreateLabel(row, "", 9, W.COLORS.dim); row.kph:SetJustifyH("RIGHT")
    row.time = W.CreateLabel(row, "", 9, W.COLORS.dim); row.time:SetJustifyH("RIGHT")
    row.est = W.CreateLabel(row, "", 8, W.COLORS.dim); row.est:SetJustifyH("RIGHT")
    self.farmRows[i] = row
  end
  return row
end

function S:RenderFarms(data, w, y)
  self.farmsTitle:ClearAllPoints()
  self.farmsTitle:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -y)
  self.farmsNote:ClearAllPoints()
  self.farmsNote:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(y + 17))
  self.farmsNote:SetWidth(w - 4)
  local nameW = math.max(160, math.floor(w * 0.30))
  local rest = math.max(200, w - nameW)
  local colW = math.floor(rest / 5)
  local xs = { 0, nameW, nameW + colW, nameW + colW * 2, nameW + colW * 3, nameW + colW * 4 }
  local headers = { "Farm", "Gold / h", "XP / h", "Kills / h", "Time", "Est. loot / h" }
  for i, l in ipairs(self.farmHeader) do
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2 + xs[i], -(y + 34))
    l:SetWidth(i == 1 and nameW or colW)
    l:SetText(headers[i])
  end
  local list = {}
  for _, fr in pairs(data.farms) do
    fr.gph = rate(fr.cash, fr.seconds)
    fr.xph = rate(fr.xp, fr.seconds)
    fr.kph = rate(fr.kills, fr.seconds)
    fr.estPerHour = rate(fr.best, fr.seconds)
    list[#list + 1] = fr
  end
  table.sort(list, function(a, b)
    if (a.gph or 0) ~= (b.gph or 0) then return (a.gph or 0) > (b.gph or 0) end
    if (a.xph or 0) ~= (b.xph or 0) then return (a.xph or 0) > (b.xph or 0) end
    return (a.seconds or 0) > (b.seconds or 0)
  end)
  local shown = math.min(8, #list)
  for i = 1, shown do
    local fr = list[i]
    local row = self:FarmRow(i, w)
    row:ClearAllPoints()
    row:SetSize(w, 20)
    row:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(y + 52 + (i - 1) * 22))
    row.name:SetText(shortFarm(fr.name, 30))
    row.name:SetWidth(nameW - 10)
    local function place(label, idx, text)
      label:ClearAllPoints(); label:SetPoint("LEFT", row, "LEFT", xs[idx], 0)
      label:SetWidth(colW); label:SetText(text)
    end
    place(row.gph, 2, fmtRateSigned(fr.gph or 0))
    place(row.xph, 3, U.fmtNumber(fr.xph or 0))
    place(row.kph, 4, U.fmtNumber(fr.kph or 0))
    place(row.time, 5, U.fmtDuration(fr.seconds or 0) .. (" · %d"):format(fr.sessions or 0))
    place(row.est, 6, U.fmtMoneyRate(fr.estPerHour or 0))
    row:Show()
  end
  for i = shown + 1, #self.farmRows do self.farmRows[i]:Hide() end
  self.farmsEmpty:ClearAllPoints()
  self.farmsEmpty:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(y + 52))
  self.farmsEmpty:SetWidth(w - 4)
  if #list == 0 then
    self.farmsEmpty:SetText("No farm sessions recorded in this period.")
    self.farmsEmpty:Show()
  else
    self.farmsEmpty:Hide()
  end
  return y + 52 + math.max(1, shown) * 22 + 10
end

function S:RouteRow(i, width)
  local row = self.routeRows[i]
  if not row then
    row = CreateFrame("Frame", nil, self.content)
    row:SetSize(width or 300, 20)
    row.name = W.CreateLabel(row, "", 9, W.COLORS.text); row.name:SetJustifyH("LEFT")
    row.loops = W.CreateLabel(row, "", 9, W.COLORS.dim); row.loops:SetJustifyH("RIGHT")
    row.avg = W.CreateLabel(row, "", 9, W.COLORS.dim); row.avg:SetJustifyH("RIGHT")
    row.items = W.CreateLabel(row, "", 9, W.COLORS.dim); row.items:SetJustifyH("RIGHT")
    row.cash = W.CreateLabel(row, "", 9, W.COLORS.good); row.cash:SetJustifyH("RIGHT")
    row.est = W.CreateLabel(row, "", 8, W.COLORS.dim); row.est:SetJustifyH("RIGHT")
    self.routeRows[i] = row
  end
  return row
end

function S:RenderRoutes(data, w, y)
  self.routesTitle:ClearAllPoints()
  self.routesTitle:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -y)
  self.routeNote:ClearAllPoints()
  self.routeNote:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(y + 17))
  self.routeNote:SetWidth(w - 4)
  local list = {}
  local loopSessions, completedLoops, loopSeconds = 0, 0, 0
  local loopCash, loopItems, loopBest = 0, 0, 0
  for _, rr in pairs(data.routes) do
    loopSessions = loopSessions + rr.loopSessions
    completedLoops = completedLoops + rr.completedLoops
    loopSeconds = loopSeconds + rr.loopSeconds
    loopCash = loopCash + rr.loopCash
    loopItems = loopItems + rr.loopItems
    loopBest = loopBest + rr.loopBest
    if rr.loopSessions > 0 then
      rr.avgSeconds = rr.loopSeconds / rr.loopSessions
      rr.cashPerHour = rate(rr.loopCash, rr.loopSeconds)
      rr.estPerHour = rate(rr.loopBest, rr.loopSeconds)
      rr.itemsPerLoop = rr.loopItems / rr.loopSessions
      list[#list + 1] = rr
    end
  end
  local summary
  if loopSessions == 0 then
    summary = "No completed route loops in this period."
  else
    summary = ("Completed loops: %d  ·  Loop sessions: %d  ·  Avg loop: %s  ·  Resources / loop: %s  ·  Cash / h: %s  ·  Est. loot / h: %s")
      :format(completedLoops, loopSessions, U.fmtDuration(loopSeconds / loopSessions),
        U.fmtNumber(loopItems / loopSessions), fmtRateSigned(rate(loopCash, loopSeconds)),
        U.fmtMoneyRate(rate(loopBest, loopSeconds)))
  end
  self.routeSummary:ClearAllPoints()
  self.routeSummary:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(y + 34))
  self.routeSummary:SetWidth(w - 4)
  self.routeSummary:SetText(summary)
  local summaryH = w < 700 and 32 or 16
  table.sort(list, function(a, b)
    if (a.cashPerHour or 0) ~= (b.cashPerHour or 0) then return (a.cashPerHour or 0) > (b.cashPerHour or 0) end
    return (a.loopSessions or 0) > (b.loopSessions or 0)
  end)
  local nameW = math.max(150, math.floor(w * 0.30))
  local rest = math.max(200, w - nameW)
  local colW = math.floor(rest / 5)
  local xs = { 0, nameW, nameW + colW, nameW + colW * 2, nameW + colW * 3, nameW + colW * 4 }
  local headers = { "Route", "Loops", "Avg loop", "Items / loop", "Cash / h", "Est. loot / h" }
  local headerY = y + 34 + summaryH + 4
  for i, l in ipairs(self.routeHeader) do
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2 + xs[i], -headerY)
    l:SetWidth(i == 1 and nameW or colW)
    l:SetText(headers[i])
  end
  local shown = math.min(6, #list)
  for i = 1, shown do
    local rr = list[i]
    local row = self:RouteRow(i, w)
    row:ClearAllPoints()
    row:SetSize(w, 20)
    row:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(headerY + 18 + (i - 1) * 22))
    row.name:SetText(shortRoute(rr.name, 28))
    row.name:SetWidth(nameW - 10)
    local function place(label, idx, text)
      label:ClearAllPoints(); label:SetPoint("LEFT", row, "LEFT", xs[idx], 0)
      label:SetWidth(colW); label:SetText(text)
    end
    place(row.loops, 2, tostring(rr.completedLoops))
    place(row.avg, 3, U.fmtDuration(rr.avgSeconds))
    place(row.items, 4, U.fmtNumber(rr.itemsPerLoop))
    place(row.cash, 5, fmtRateSigned(rr.cashPerHour))
    place(row.est, 6, U.fmtMoneyRate(rr.estPerHour))
    row:Show()
  end
  for i = shown + 1, #self.routeRows do self.routeRows[i]:Hide() end
  local partial = 0
  for _, rr in pairs(data.routes) do partial = partial + math.max(0, rr.totalSessions - rr.loopSessions) end
  self.routesEmpty:ClearAllPoints()
  local emptyY = (#list == 0) and (headerY + 18) or (headerY + 18 + shown * 22 + 2)
  self.routesEmpty:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -emptyY)
  self.routesEmpty:SetWidth(w - 4)
  if #list == 0 then
    self.routesEmpty:SetText("No completed route loops in this period. Partial runs are listed under Recent sessions but are excluded from loop averages.")
    self.routesEmpty:Show()
  elseif partial > 0 then
    self.routesEmpty:SetText(("Note: %d partial route session%s excluded from loop-specific averages."):format(partial, partial == 1 and "" or "s"))
    self.routesEmpty:Show()
  else
    self.routesEmpty:Hide()
  end
  return headerY + 18 + math.max(1, shown) * 22 + (partial > 0 and 16 or 10)
end

function S:HistoryRow(i, width)
  local row = self.historyRows[i]
  if not row then
    row = CreateFrame("Frame", nil, self.content)
    row:SetSize(width or 300, 18)
    row.date = W.CreateLabel(row, "", 8, W.COLORS.muted); row.date:SetJustifyH("LEFT")
    row.farm = W.CreateLabel(row, "", 9, W.COLORS.text); row.farm:SetJustifyH("LEFT")
    row.route = W.CreateLabel(row, "", 8, W.COLORS.dim); row.route:SetJustifyH("LEFT")
    row.duration = W.CreateLabel(row, "", 8, W.COLORS.dim); row.duration:SetJustifyH("RIGHT")
    row.cash = W.CreateLabel(row, "", 8, W.COLORS.good); row.cash:SetJustifyH("RIGHT")
    row.est = W.CreateLabel(row, "", 8, W.COLORS.accent); row.est:SetJustifyH("RIGHT")
    row.xp = W.CreateLabel(row, "", 8, W.COLORS.teal); row.xp:SetJustifyH("RIGHT")
    row.kills = W.CreateLabel(row, "", 8, W.COLORS.dim); row.kills:SetJustifyH("RIGHT")
    self.historyRows[i] = row
  end
  return row
end

function S:RelativeDate(ts)
  ts = dataNum(ts)
  if ts <= 0 then return "never" end
  local today = dayStart(0)
  local yesterday = dayStart(1)
  if ts >= today then return "Today " .. date("%H:%M", ts) end
  if ts >= yesterday then return "Yesterday " .. date("%H:%M", ts) end
  return date("%Y-%m-%d", ts)
end

function S:RenderHistory(data, w, y)
  self.historyTitle:ClearAllPoints()
  self.historyTitle:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -y)
  self.historyTitle:SetText(("Recent sessions (%d)"):format(#data.sessions))
  local nameW = math.max(80, math.floor(w * 0.12))
  local farmW = math.max(120, math.floor(w * 0.20))
  local routeW = math.max(100, math.floor(w * 0.18))
  local rest = math.max(300, w - nameW - farmW - routeW)
  local colW = math.floor(rest / 5)
  local xs = { 0, nameW, nameW + farmW, nameW + farmW + routeW,
    nameW + farmW + routeW + colW, nameW + farmW + routeW + colW * 2,
    nameW + farmW + routeW + colW * 3, nameW + farmW + routeW + colW * 4 }
  local headers = { "Date", "Farm", "Route", "Duration", "Cash", "Est. loot", "XP", "Kills" }
  for i, l in ipairs(self.historyHeader) do
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2 + xs[i], -(y + 18))
    l:SetWidth((i == 1 and nameW) or (i == 2 and farmW) or (i == 3 and routeW) or colW)
    l:SetText(headers[i])
  end
  local shown = math.min(15, #data.sessions)
  for i = 1, shown do
    local s = data.sessions[i]
    local row = self:HistoryRow(i, w)
    row:ClearAllPoints()
    row:SetSize(w, 18)
    row:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(y + 36 + (i - 1) * 20))
    local function place(label, idx, width, text)
      label:ClearAllPoints(); label:SetPoint("LEFT", row, "LEFT", xs[idx], 0)
      label:SetWidth(width); label:SetText(text)
    end
    place(row.date, 1, nameW, self:RelativeDate(s.endedAt))
    place(row.farm, 2, farmW, shortFarm(s.farmName, 22))
    place(row.route, 3, routeW, shortRoute(s.routeName or "—", 20))
    place(row.duration, 4, colW, U.fmtDuration(s.seconds or 0))
    place(row.cash, 5, colW, fmtMoneySigned(s.cash or 0))
    place(row.est, 6, colW, U.fmtMoney(s.best or s.vendor or 0))
    place(row.xp, 7, colW, U.fmtNumber(s.xp or 0))
    place(row.kills, 8, colW, tostring(math.floor(dataNum(s.kills))))
    row.farm:SetTextColor(W.COLORS.text[1], W.COLORS.text[2], W.COLORS.text[3])
    row.route:SetTextColor(isCompleteLoop(s) and W.COLORS.dim[1] or W.COLORS.muted[1],
      isCompleteLoop(s) and W.COLORS.dim[2] or W.COLORS.muted[2],
      isCompleteLoop(s) and W.COLORS.dim[3] or W.COLORS.muted[3])
    row:Show()
  end
  for i = shown + 1, #self.historyRows do self.historyRows[i]:Hide() end
  self.historyEmpty:ClearAllPoints()
  self.historyEmpty:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -(y + 36))
  self.historyEmpty:SetWidth(w - 4)
  if #data.sessions == 0 then
    self.historyEmpty:SetText("No sessions recorded in this period.")
    self.historyEmpty:Show()
  else
    self.historyEmpty:Hide()
  end
  return y + 36 + math.max(1, shown) * 20 + 10
end
