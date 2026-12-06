-- FarmSense page: Market (price trends, signals, item lookup).
local ADDON, ns = ...
local C, U, W = ns.Compat, ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Market", order = 4, filters = false,
            subtitle = "Price history from your Auctionator scans: what is up, what is down, what to farm or sell." }

local FILTERS = {
  { key = "all", label = "All" }, { key = "alerts", label = "Alerts" },
  { key = "signals", label = "Signals" }, { key = "rising", label = "Rising" }, { key = "falling", label = "Falling" },
  { key = "held", label = "In bags/bank" }, { key = "farmable", label = "Farmable" }, { key = "watched", label = "Watched" },
}
local SIGNAL = { sell = "|cff4ade80Sell|r", farm = "|cff8eb0ffFarm|r", hold = "|cff8a8f99Hold|r" }
local ALERT = { buy = "|cff4ade80Buy!|r", sell = "|cfff2c45aSell!|r" }

-- Market always opens on All.
function P:OnOpen()
  self.filter = "all"
end

function P:Build(parent)
  local leftW = 430
  local rightW = Main.CW - leftW - 8
  self.filter = "all"
  self.seg = W.Segments(parent, FILTERS, function(k) P.filter = k; P:Refresh() end, 22)
  self.seg:SetPoint("TOPLEFT", 0, 0)
  self.buyList = W.Button(parent, "Buy-target list", 100, 18, function()
    local okL, err = ns.Alerts:ShoppingList()
    if okL then ns:Print("Created Auctionator shopping list \"FarmSense: buy targets\".") else ns:Print("Could not create the list: %s", tostring(err)) end
  end)
  self.buyList:SetTip("Buy-target shopping list", { "Creates an Auctionator shopping list of every item with a buy target, so you can check them all in one search." })
  self.search = W.Input(parent, 150, 22, "Search items", function(t) P.query = t:lower(); P:Refresh() end)
  self.search:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

  self.status = W.Label(parent, "", 11, W.C.muted)
  self.status:SetPoint("TOPLEFT", 0, -30)
  self.status:SetWidth(leftW)
  self.sampleBtn = W.Button(parent, "Sync now", 86, 18, function() ns.Prices:SampleAll() end)
  self.sampleBtn:SetTip("Sync with Auctionator", {
    "FarmSense syncs automatically: as soon as it sees an Auctionator scan refresh prices at the auction house (checked every 20 s), when you close the auction house, 20 s after login and every 30 minutes. You never need to press this.",
    "Syncing copies Auctionator's current prices into FarmSense's own daily history, which Rising, Falling, Signals and the charts use. Price alerts read Auctionator's live price, so they don't wait for a sync.",
    "It doesn't scan the auction house: run the scan in Auctionator.",
  })
  self.sampleBtn:SetPoint("TOPLEFT", leftW - 86, -28)
  self.buyList:SetPoint("RIGHT", self.sampleBtn, "LEFT", -4, 0)
  self.sampleBtn:SetTip("Sample now", {
    "Saves today's Auctionator price for every item you track into FarmSense's own price history (one point per item per day). That history is what Rising, Falling, Signals and the 30-day charts are built from.",
    "It does not scan the auction house: it reads the prices Auctionator already has. Scan with Auctionator first for new prices.",
    "This also happens by itself 20 s after login, 3 s after you close the auction house and every 30 minutes.",
  })

  self.list = W.Table(parent, leftW, Main.CH - 52, {
    { key = "name", title = "Item", icon = function(r) return r.id end, text = function(r) return ns.Items:Colored(r.id, true) end,
      sort = function(r) return ns.Items:Name(r.id) end },
    { key = "cur", title = "Price", width = 74, align = "RIGHT", num = true, text = function(r) return U.money(r.cur, true) end },
    { key = "c7", title = "7d", width = 42, align = "RIGHT", num = true, text = function(r) return r.c7 and U.signedPct(r.c7) or "" end },
    { key = "c30", title = "30d", width = 42, align = "RIGHT", num = true, text = function(r) return r.c30 and U.signedPct(r.c30) or "" end },
    { key = "held", title = "Held", width = 36, align = "RIGHT", num = true, text = function(r) return r.held > 0 and r.held or "" end },
    { key = "signal", title = "", width = 34, text = function(r)
        if r.alert then return ALERT[r.alert] or "|cff767d8aset|r" end
        return SIGNAL[r.signal] or "" end },
  }, { sortKey = "score", keyOf = function(r) return r.id end, empty = "No price history yet. Open the auction house and let Auctionator scan.",
       onClick = function(r) P.selected = r.id; P:ShowItem() end })
  self.list:SetPoint("TOPLEFT", 0, -52)

  local d = W.Panel(parent, rightW, Main.CH - 30, W.C.panel, W.C.border)
  d:SetPoint("TOPLEFT", leftW + 8, -30)
  self.detail = d
  self.icon = W.ItemIcon(d, 30)
  self.icon:SetPoint("TOPLEFT", 12, -12)
  self.dName = W.Label(d, "", 15, W.C.text, "title")
  self.dName:SetPoint("TOPLEFT", self.icon, "TOPRIGHT", 8, -1)
  self.dName:SetWidth(rightW - 140)
  self.dSub = W.Label(d, "", 11, W.C.dim)
  self.dSub:SetPoint("TOPLEFT", self.dName, "BOTTOMLEFT", 0, -3)
  self.dSub:SetWidth(rightW - 140)
  self.watchBtn = W.Button(d, "Watch", 70, 20, function()
    if not P.selected then return end
    ns.db.watch[P.selected] = not ns.db.watch[P.selected] or nil
    ns.Prices:Sample(P.selected)
    P:ShowItem()
  end)
  self.watchBtn:SetPoint("TOPRIGHT", -10, -12)
  self.watchBtn:SetTip("Watch list", { "Watched items are sampled every time Auctionator has a new price, even if you never loot them." })
  self.ahBtn = W.Button(d, "Search AH", 70, 20, function()
    if P.selected then local ok, err = ns.Prices:SearchAH({ P.selected }); if not ok then ns:Print("Open the auction house first (%s).", tostring(err)) end end
  end)
  self.ahBtn:SetPoint("TOPRIGHT", self.watchBtn, "TOPLEFT", -4, 0)

  -- Price alert: buy at or below / sell at or above.
  local aw = math.floor((rightW - 24 - 2 * 50 - 3 * 4) / 2)
  self.buyIn = W.Input(d, aw, 22, "Buy at or below")
  self.buyIn:SetPoint("TOPLEFT", 12, -46)
  self.sellIn = W.Input(d, aw, 22, "Sell at or above")
  self.sellIn:SetPoint("LEFT", self.buyIn, "RIGHT", 4, 0)
  self.alertSet = W.Button(d, "Set", 50, 22, function() P:SaveAlert() end, "primary")
  self.alertSet:SetPoint("LEFT", self.sellIn, "RIGHT", 4, 0)
  self.alertSet:SetTip("Price alert", {
    "Type a price like 1g 20s, 45s or 1.5 (gold). FarmSense alerts you once when Auctionator's price (lowest buyout from your last scan) crosses it: a HUD line, a chat line and a sound.",
    "It alerts again only after the price moves back and crosses the target again.",
  })
  self.alertClear = W.Button(d, "Clear", 50, 22, function() if P.selected then ns.Alerts:Set(P.selected, nil, nil); P:Refresh() end end)
  self.alertClear:SetPoint("LEFT", self.alertSet, "RIGHT", 4, 0)
  self.alertNote = W.Label(d, "", 10, W.C.muted)
  self.alertNote:SetPoint("TOPLEFT", 12, -70)
  self.alertNote:SetWidth(rightW - 24)

  self.chart = ns.Charts:Line(d, rightW - 20, 170, "AUCTION PRICE, LAST 90 DAYS")
  self.chart:SetPoint("TOPLEFT", 10, -82)

  self.stats = {}
  for i = 1, 8 do
    local l = W.Label(d, "", 11, W.C.dim)
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    l:SetPoint("TOPLEFT", 12 + col * ((rightW - 24) / 2), -262 - row * 17)
    l:SetWidth((rightW - 24) / 2 - 6)
    self.stats[i] = l
  end
  self.advice = W.Label(d, "", 12, W.C.text)
  self.advice:SetPoint("TOPLEFT", 12, -336)
  self.advice:SetWidth(rightW - 24)
  self.advice:SetWordWrap(true)

  self.sources = W.Table(d, rightW - 20, 110, {
    { key = "name", title = "Where you get it", text = function(r)
        local kind = r.kind == "pickpocket" and " |cffa985fa(pickpocket)|r" or (r.kind ~= "mob" and (" |cff6fd3a0(" .. r.kind .. ")|r") or "")
        return r.name .. kind end },
    { key = "rate", title = "Chance", width = 56, align = "RIGHT", num = true, text = function(r) return (r.kind == "mob" or r.kind == "pickpocket") and U.pct(r.rate) or "" end },
    { key = "perKill", title = "Each", width = 50, align = "RIGHT", num = true, text = function(r) return ("%.2f"):format(r.perKill) end },
  }, { sortKey = "perKill", empty = "You have not looted this yet." })
  self.sources:SetPoint("TOPLEFT", 10, -382)
  self.empty = W.Label(d, "Pick an item to see its price history and where you get it.", 12, W.C.muted)
  self.empty:SetPoint("CENTER")
end

-- Build list rows for the current filter.
function P:Rows()
  local A = ns.Advisor
  local signals = {}
  for _, s in ipairs(A:Signals()) do signals[s.id] = s.signal end
  local farmable = {}
  for _, m in pairs(ns.db.mobs) do for id in pairs(m.drops or {}) do farmable[id] = true end end
  for _, n in pairs(ns.db.nodes) do for id in pairs(n.drops) do farmable[id] = true end end
  local rows = {}
  for id in pairs(ns.Prices:Watchlist()) do
    local t = ns.Prices:Trend(id)
    if not t and ns.db.alerts[id] then t = { cur = 0 } end
    if t then
      local held = ns.Characters:Holdings(id)
      local r = { id = id, cur = t.cur, c7 = t.change7, c30 = t.change30, held = held, signal = signals[id], trend = t,
                  farmable = farmable[id] }
      r.score = math.abs(t.change30 or 0) * math.max(t.cur, held * t.cur)
      local keep = true
      local f = self.filter
      if f == "signals" then keep = r.signal ~= nil
      elseif f == "rising" then keep = (r.c30 or 0) > 0.05
      elseif f == "falling" then keep = (r.c30 or 0) < -0.05
      elseif f == "held" then keep = held > 0
      elseif f == "farmable" then keep = farmable[id] == true
      elseif f == "watched" then keep = ns.db.watch[id] == true
      elseif f == "alerts" then keep = ns.db.alerts[id] ~= nil end
      if ns.db.alerts[id] and (f == "alerts" or f == "all" or f == "watched") then
        r.alert = ns.Alerts:State(id) or "set"
        if r.alert ~= "set" then r.score = 1e12 + r.score end
      end
      if keep and self.query and self.query ~= "" then keep = ns.Items:Name(id):lower():find(self.query, 1, true) ~= nil end
      if keep then rows[#rows + 1] = r end
    end
  end
  return rows
end

function P:Refresh()
  local has = ns.Prices:HasAuctionator()
  local tracked = U.count(ns.db.prices)
  local last = ns.db.meta.lastPriceSample
  self.status:SetText(has and ("%d items with history  ·  synced with Auctionator %s (automatic)"):format(tracked, U.ago(last))
    or "|cfff87171Auctionator not detected|r: install it to get auction prices and trends.")
  self.sampleBtn:SetEnabled(has)
  self.seg:Select(self.filter)
  local rows = self:Rows()
  self.list:SetRows(rows, true)
  self.buyList:SetShown(self.filter == "alerts")
  self.buyList:SetEnabled(has)
  if self.filter == "alerts" and #rows == 0 then
    self.list.emptyText:SetText("No price alerts yet. Pick an item and set a buy or sell target.")
  elseif self.filter == "signals" and #rows == 0 then
    self.list.emptyText:SetText("No strong signals right now. Signals need about a week of price samples.")
  else
    self.list.emptyText:SetText("No items match.")
  end
  self.list.selected = self.selected
  self.list:Render()
  self:ShowItem()
end

function P:ShowItem()
  local id = self.selected
  local show = id ~= nil
  for _, w in ipairs({ self.icon, self.dName, self.dSub, self.watchBtn, self.ahBtn, self.chart, self.advice, self.sources,
                       self.buyIn, self.sellIn, self.alertSet, self.alertClear, self.alertNote }) do w:SetShown(show) end
  for _, l in ipairs(self.stats) do l:SetShown(show) end
  self.empty:SetShown(not show)
  if not show then return end
  self.icon:SetItem(id)
  self.dName:SetText(ns.Items:Colored(id, true))
  local unit, src, vendor, net = ns.Prices:Unit(id)
  self.dSub:SetText(("%s  ·  vendor %s"):format(ns.Items:Category(id), vendor and vendor > 0 and U.money(vendor, true) or "none"))
  self.watchBtn:SetText(ns.db.watch[id] and "Unwatch" or "Watch")
  self.ahBtn:SetEnabled(ns.Prices:HasAuctionator())
  local al = ns.Alerts:Get(id)
  if self.alertFor ~= id then
    self.alertFor = id
    self.buyIn:SetText(al and al.buy and U.moneyPlain(al.buy) or "")
    self.sellIn:SetText(al and al.sell and U.moneyPlain(al.sell) or "")
  end
  self.alertClear:SetEnabled(al ~= nil)
  local st, price = ns.Alerts:State(id)
  if not al then
    self.alertNote:SetText("Price alert: set a buy and/or sell target to be told when the auction price crosses it.")
  elseif st == "buy" then
    self.alertNote:SetText(("|cff4ade80Buy now:|r %s is at or below your %s target."):format(U.money(price, true), U.money(al.buy, true)))
  elseif st == "sell" then
    self.alertNote:SetText(("|cfff2c45aSell now:|r %s is at or above your %s target."):format(U.money(price, true), U.money(al.sell, true)))
  else
    self.alertNote:SetText(("Watching: buy %s · sell %s · now %s"):format(al.buy and ("<= " .. U.money(al.buy, true)) or "-",
      al.sell and (">= " .. U.money(al.sell, true)) or "-", price and U.money(price, true) or "no price"))
  end

  local series = ns.Prices:Series(id, 90)
  local pts = {}
  for _, s in ipairs(series) do pts[#pts + 1] = { s[1], s[2], U.dayLabel(s[1]) } end
  self.chart:SetData(pts, { fmt = function(v) return U.money(v, true) end, color = W.C.teal, yName = "Price" })

  local t = ns.Prices:Trend(id) or {}
  local held, per = ns.Characters:Holdings(id)
  local sales = ns.Mail:ItemSummary(U.now() - 90 * 86400)[id]
  local lines = {
    ("Now  |cffffffff%s|r"):format(t.cur and U.money(t.cur, true) or "-"),
    ("7-day avg  |cffffffff%s|r  %s"):format(t.avg7 and U.money(t.avg7, true) or "-", t.change7 and U.signedPct(t.change7) or ""),
    ("30-day avg  |cffffffff%s|r  %s"):format(t.avg30 and U.money(t.avg30, true) or "-", t.change30 and U.signedPct(t.change30) or ""),
    ("30-day range  |cffffffff%s - %s|r"):format(t.min30 and U.money(t.min30, true) or "-", t.max30 and U.money(t.max30, true) or "-"),
    ("Volatility  |cffffffff%s|r"):format(t.vol and U.pct(t.vol) or "-"),
    ("Price days  |cffffffff%d|r"):format(t.points or 0),
    ("Held  |cffffffff%d|r%s"):format(held, held > 0 and (" (" .. U.money(held * (net or unit), true) .. ")") or ""),
    sales and ("Your AH sales  |cffffffff%d at %s|r%s"):format(sales.units, U.money(sales.avgUnit or 0, true),
      sales.sellThrough and (", " .. U.pct(sales.sellThrough) .. " sold") or "") or "Your AH sales  |cffffffffnone yet|r",
    sales and sales.lastUnit and ("Last sold  |cffffffff%s each|r  %s"):format(U.money(sales.lastUnit, true),
      sales.lastCount and sales.lastCount > 1 and ("x" .. sales.lastCount .. ", ") .. U.ago(sales.last) or U.ago(sales.last)) or "",
  }
  for i, l in ipairs(self.stats) do l:SetText(lines[i] or "") end

  -- Plain-language advice.
  local advice
  if not t.cur then
    advice = "No auction price recorded yet."
  elseif (t.n30 or 0) < 4 then
    advice = "Only a few price samples so far. Scan with Auctionator on a few different days to see a trend."
  else
    local c = t.change30 or 0
    if c >= 0.2 then
      advice = held > 0 and ("Price is well above its 30-day average: a good time to |cff4ade80sell|r the " .. held .. " you hold.")
        or "Price is well above its 30-day average: a good time to |cff8eb0fffarm|r it if you can get it."
    elseif c <= -0.2 then
      advice = "Price is well below its 30-day average: |cff8a8f99hold|r what you have rather than sell cheap, or buy if you need it."
    else
      advice = "Price is close to its usual level."
    end
    if t.bestDay ~= nil and t.weekdayLift and t.weekdayLift > 0.08 then
      advice = advice .. (" It tends to be highest on |cffffffff%s|r and lowest on %s (%s difference)."):format(
        U.WEEKDAYS[t.bestDay], U.WEEKDAYS[t.worstDay], U.pct(t.weekdayLift))
    end
  end
  self.advice:SetText(advice)
  self.sources:SetRows(ns.Advisor:SourcesOf(id), true)
end

function P:SaveAlert()
  local id = self.selected
  if not id then return end
  local bt, stx = U.trim(self.buyIn:GetText()), U.trim(self.sellIn:GetText())
  local buy, sell = U.parseMoney(bt), U.parseMoney(stx)
  if (bt ~= "" and not buy) or (stx ~= "" and not sell) then
    ns:Print("Couldn't read that price. Use something like 1g 20s, 45s, 30c or 1.5 (gold).")
    return
  end
  if buy and sell and buy >= sell then
    ns:Print("The buy target should be below the sell target.")
    return
  end
  ns.Alerts:Set(id, buy, sell)
  self.alertFor = nil
  self:Refresh()
end

Main:Register("market", P)
