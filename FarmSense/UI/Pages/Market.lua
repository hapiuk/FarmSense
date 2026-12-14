-- FarmSense page: Market (price trends, signals, item lookup).
local ADDON, ns = ...
local C, U, W = ns.Compat, ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Market", order = 4, filters = false,
            subtitle = "What is worth farming, what you pick up regularly, and when to sell it. Prices from your Auctionator scans." }

local FILTERS = {
  { key = "farm", label = "Worth farming" }, { key = "regulars", label = "Regular pickups" },
  { key = "sell", label = "When to sell" }, { key = "gear", label = "Gear" },
  { key = "alerts", label = "Alerts" }, { key = "watched", label = "Watched" },
}
local SIGNAL = { sell = "|cff4ade80Sell|r", farm = "|cff8eb0ffFarm|r", hold = "|cff8a8f99Hold|r" }
local ALERT = { buy = "|cff4ade80Buy!|r", sell = "|cfff2c45aSell!|r" }
local VERDICT = { sell = "|cff4ade80Sell now|r", ok = "|cffd6dae0OK|r", wait = "|cfff2c45aWait|r", unknown = "|cff6f7580-|r" }
P.VERDICT = VERDICT

-- Market always opens on Worth farming.
function P:OnOpen()
  self.filter = "farm"
end

function P:Build(parent)
  local leftW = 430
  local rightW = Main.CW - leftW - 8
  self.filter = "farm"
  self.seg = W.Segments(parent, FILTERS, function(k) P.filter = k; P:Refresh() end, 22)
  self.seg:SetPoint("TOPLEFT", 0, 0)
  self.buyList = W.Button(parent, "Buy-target list", 100, 18, function()
    local okL, err = ns.Alerts:ShoppingList()
    if okL then ns:Print("Created Auctionator shopping list \"FarmSense: buy targets\".") else ns:Print("Could not create the list: %s", tostring(err)) end
  end)
  self.buyList:SetTip("Buy-target shopping list", { "Creates an Auctionator shopping list of every item with a buy target, so you can check them all in one search." })
  self.query = ""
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

  local nameCol = { key = "name", title = "Item", icon = function(r) return r.id end, text = function(r) return ns.Items:Colored(r.id, true) end,
    sort = function(r) return ns.Items:Name(r.id) end }
  local priceCol = { key = "cur", title = "Price", width = 70, align = "RIGHT", num = true, text = function(r) return r.cur and r.cur > 0 and U.money(r.cur, true) or "" end }
  local c30Col = { key = "c30", title = "30d", width = 40, align = "RIGHT", num = true, text = function(r) return r.c30 and U.signedPct(r.c30) or "" end }
  local heldCol = { key = "held", title = "Held", width = 36, align = "RIGHT", num = true, text = function(r) return r.held > 0 and r.held or "" end }
  local sigCol = { key = "signal", title = "", width = 34, text = function(r)
      if r.alert then return ALERT[r.alert] or "|cff767d8aset|r" end
      return SIGNAL[r.signal] or "" end }
  local verdictCol = { key = "vscore", title = "Sell?", width = 52, num = true, text = function(r) return VERDICT[r.verdict] or "" end }
  local function onClick(r) P.selected = r.id; P:ShowItem() end
  local function tbl(cols, sortKey, empty)
    local t = W.Table(parent, leftW, Main.CH - 52, cols, { sortKey = sortKey, keyOf = function(r) return r.id end, empty = empty, onClick = onClick })
    t:SetPoint("TOPLEFT", 0, -52)
    t:Hide()
    return t
  end
  self.tables = {
    farm = tbl({ nameCol, priceCol, c30Col,
      { key = "gph", title = "If farmed", width = 70, align = "RIGHT", num = true, text = function(r) return r.gph and U.money(r.gph, true) .. "/h" or "" end },
      sigCol }, "gph", "Nothing measured yet. Farm a while: every reagent you loot is ranked here by what it pays per hour."),
    regulars = tbl({ nameCol,
      { key = "days", title = "Days", width = 34, align = "RIGHT", num = true, text = function(r) return r.days end },
      { key = "perDay", title = "/day", width = 38, align = "RIGHT", num = true, text = function(r) return ("%.0f"):format(r.perDay) end },
      priceCol, heldCol, verdictCol }, "days", "Nothing yet. Items you loot on 3 or more days out of 30 show up here."),
    sell = tbl({ nameCol, heldCol,
      { key = "hv", title = "Worth", width = 70, align = "RIGHT", num = true, text = function(r) return U.money(r.hv, true) end },
      c30Col, verdictCol }, "rank", "Nothing to sell: no auctionable items in your bags or bank."),
    gear = tbl({ nameCol, priceCol,
      { key = "looted", title = "Looted", width = 44, align = "RIGHT", num = true, text = function(r) return r.looted > 0 and r.looted or "" end },
      heldCol,
      { key = "sold", title = "Sold", width = 36, align = "RIGHT", num = true, text = function(r) return r.sold > 0 and r.sold or "" end } },
      "cur", "No gear looted yet. Weapons and armour (green or better), recipes and blue items are counted as gear."),
    alerts = tbl({ nameCol, priceCol,
      { key = "c7", title = "7d", width = 40, align = "RIGHT", num = true, text = function(r) return r.c7 and U.signedPct(r.c7) or "" end },
      c30Col, heldCol, sigCol }, "score", "No price alerts yet. Pick an item and set a buy or sell target."),
    watched = tbl({ nameCol, priceCol,
      { key = "c7", title = "7d", width = 40, align = "RIGHT", num = true, text = function(r) return r.c7 and U.signedPct(r.c7) or "" end },
      c30Col, heldCol, sigCol }, "score", "Nothing watched. Pick an item and press Watch."),
  }
  self.list = self.tables.farm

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
  self.kindBtn = W.Button(d, "Is gear", 64, 18, function()
    local id = P.selected
    if not id then return end
    local want = ns.Items:Kind(id) == "gear" and "farm" or "gear"
    ns.db.kinds[id] = nil
    local auto = ns.Items:Kind(id)
    ns.Items:SetKind(id, want ~= auto and want or nil)
    P:Refresh()
  end)
  self.kindBtn:SetPoint("TOPRIGHT", -10, -330)
  self.kindBtn:SetTip("Gear or farmable", {
    "Gear (weapons and armour of green quality or better, recipes, blue items) is a lucky drop: it is left out of gold/hour, route rankings and Worth farming, and listed under Gear.",
    "Use this to move an item to the other side if FarmSense guessed wrong.",
  })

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
  self.advice = W.Label(d, "", 11, W.C.text)
  self.advice:SetPoint("TOPLEFT", 12, -332)
  self.advice:SetWidth(rightW - 92)
  self.kindBtn:SetFrameLevel(d:GetFrameLevel() + 5)
  self.advice:SetWordWrap(true)

  self.sources = W.Table(d, rightW - 20, 80, {
    { key = "name", title = "Where you get it", text = function(r)
        local kind = r.kind == "pickpocket" and " |cffa985fa(pickpocket)|r" or (r.kind ~= "mob" and (" |cff6fd3a0(" .. r.kind .. ")|r") or "")
        return r.name .. kind end },
    { key = "rate", title = "Chance", width = 56, align = "RIGHT", num = true, text = function(r) return (r.kind == "mob" or r.kind == "pickpocket") and U.pct(r.rate) or "" end },
    { key = "perKill", title = "Each", width = 50, align = "RIGHT", num = true, text = function(r) return ("%.2f"):format(r.perKill) end },
    { key = "gph", title = "If farmed", width = 64, align = "RIGHT", num = true, text = function(r) return r.gph and U.money(r.gph, true) or "" end },
  }, { sortKey = "perKill", empty = "You have not looted this yet." })
  self.sources:SetPoint("TOPLEFT", 10, -416)
  self.empty = W.Label(d, "Pick an item to see its price history and where you get it.", 12, W.C.muted)
  self.empty:SetPoint("CENTER")
end

-- Build list rows for the current view.
function P:Rows()
  local f = self.filter
  local A, Pr, I, Tm = ns.Advisor, ns.Prices, ns.Items, ns.Timing
  local signals = {}
  for _, sg in ipairs(A:Signals()) do signals[sg.id] = sg.signal end
  local function base(id)
    local t = Pr:Trend(id)
    local held = ns.Characters:Holdings(id)
    local r = { id = id, cur = t and t.cur or Pr:Auction(id) or 0, c7 = t and t.change7, c30 = t and t.change30, held = held,
                trend = t, signal = signals[id] }
    r.score = math.abs(r.c30 or 0) * math.max(r.cur, held * r.cur)
    if ns.db.alerts[id] then
      r.alert = ns.Alerts:State(id) or "set"
      if r.alert ~= "set" then r.score = 1e12 + r.score end
    end
    return r
  end
  local ids = {}
  if f == "farm" then
    -- Farmable items you can get, ranked by what farming their best source pays.
    local set = {}
    for _, m in pairs(ns.db.mobs) do
      for id in pairs(m.drops or {}) do set[id] = true end
      if m.pp then for id in pairs(m.pp.drops or {}) do set[id] = true end end
    end
    for _, n in pairs(ns.db.nodes) do for id in pairs(n.drops or {}) do set[id] = true end end
    for id in pairs(set) do
      local it = I:Get(id)
      if not I:IsGear(id) and not (it and it.soulbound) and (it and (it.quality or 1) >= 1) then ids[#ids + 1] = id end
    end
  elseif f == "regulars" then
    self.regs = {}
    for _, r in ipairs(Tm:Regulars()) do self.regs[r.id] = r; ids[#ids + 1] = r.id end
  elseif f == "sell" then
    local set = {}
    for _, c in pairs(ns.db.chars) do
      for id in pairs(c.bags or {}) do set[id] = true end
      for id in pairs(c.bank or {}) do set[id] = true end
    end
    for id in pairs(set) do
      local it = I:Get(id)
      if it and not it.soulbound and (it.quality or 1) >= 1 and ns.Characters:Holdings(id) > 0 then ids[#ids + 1] = id end
    end
  elseif f == "gear" then
    local set = {}
    for id in pairs(ns.db.items) do if I:IsGear(id) then set[id] = true end end
    for _, s in ipairs(ns.db.auctions.sales) do if s.id and I:IsGear(s.id) then set[s.id] = true end end
    for id in pairs(set) do ids[#ids + 1] = id end
    self.gearSold = {}
    for _, s in ipairs(ns.db.auctions.sales) do if s.id then self.gearSold[s.id] = (self.gearSold[s.id] or 0) + (s.count or 1) end end
  elseif f == "alerts" then
    for id in pairs(ns.db.alerts) do ids[#ids + 1] = id end
  elseif f == "watched" then
    for id in pairs(ns.db.watch) do ids[#ids + 1] = id end
  end
  local rows = {}
  local q = self.query ~= "" and self.query or nil
  for _, id in ipairs(ids) do
    if not q or I:Name(id):lower():find(q, 1, true) then
      local r = base(id)
      local keep = true
      if f == "farm" then
        local rate = A:ItemRate(id)
        r.gph = rate and rate.gph
        r.rate = rate
        keep = rate ~= nil
      elseif f == "regulars" or f == "sell" then
        local adv = Tm:Advice(id)
        r.verdict = adv.verdict
        r.vscore = adv.verdict == "unknown" and -99 or adv.score
        local reg = self.regs and self.regs[id]
        if reg then r.days, r.perDay = reg.days, reg.perDay end
        r.hv = r.held * (Pr:Unit(id) or 0)
        r.rank = (adv.score + 3) * r.hv
      elseif f == "gear" then
        r.looted = ns.db.items[id] and ns.db.items[id].n or 0
        r.sold = self.gearSold[id] or 0
      end
      if keep then rows[#rows + 1] = r end
    end
  end
  return rows
end

function P:Refresh()
  local has = ns.Prices:HasAuctionator()
  local tracked = U.count(ns.db.prices)
  local last = ns.db.meta.lastPriceSample
  local note = ""
  if self.filter == "farm" then note = "  ·  gold/h if you farmed its best source"
  elseif self.filter == "regulars" then note = "  ·  looted on 3+ of the last 30 days" end
  self.status:SetText(has and ("%d items with history  ·  synced %s%s"):format(tracked, U.ago(last), note)
    or "|cfff87171Auctionator not detected|r: install it to get auction prices and trends.")
  self.sampleBtn:SetEnabled(has)
  self.seg:Select(self.filter)
  for k, t in pairs(self.tables) do t:SetShown(k == self.filter) end
  self.list = self.tables[self.filter] or self.tables.farm
  local rows = self:Rows()
  self.list:SetRows(rows, true)
  self.buyList:SetShown(self.filter == "alerts")
  self.buyList:SetEnabled(has)
  self.list.selected = self.selected
  self.list:Render()
  self:ShowItem()
end

function P:ShowItem()
  local id = self.selected
  local show = id ~= nil
  for _, w in ipairs({ self.icon, self.dName, self.dSub, self.watchBtn, self.ahBtn, self.kindBtn, self.chart, self.advice, self.sources,
                       self.buyIn, self.sellIn, self.alertSet, self.alertClear, self.alertNote }) do w:SetShown(show) end
  for _, l in ipairs(self.stats) do l:SetShown(show) end
  self.empty:SetShown(not show)
  if not show then return end
  self.icon:SetItem(id)
  self.dName:SetText(ns.Items:Colored(id, true))
  local unit, src, vendor, net = ns.Prices:Unit(id)
  local kind = ns.Items:Kind(id)
  self.kindFor, self.kindNow = id, kind
  self.dSub:SetText(("%s  ·  %s  ·  vendor %s"):format(ns.Items:Category(id),
    kind == "gear" and "|cffa78bfagear (not in gold/h)|r" or "|cff6fd3a0farmable|r", vendor and vendor > 0 and U.money(vendor, true) or "none"))
  self.kindBtn:SetText(kind == "gear" and "Farmable" or "Is gear")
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

  -- Plain-language advice: the trend, then when to sell.
  local adv = ns.Timing:Advice(id)
  local lines2 = {}
  if not t.cur then
    lines2[1] = "No auction price recorded yet."
  elseif (t.n30 or 0) < 4 then
    lines2[1] = "Only a few price days so far: scan with Auctionator on a few different days to see a trend."
  end
  local head = ("|cffffffffWhen to sell:|r %s"):format(P.VERDICT[adv.verdict] or adv.text)
  if adv.verdict ~= "unknown" then head = head .. " (" .. adv.text:lower() .. ")" end
  if adv.best then head = head .. ("  ·  best |cffffffff%s|r"):format(adv.best) end
  lines2[#lines2 + 1] = head
  for i = 1, math.min(2, #adv.reasons) do lines2[#lines2 + 1] = "|cffa0a6b0- " .. adv.reasons[i] .. "|r" end
  local sp = adv.speed
  if sp and (sp.sold > 0 or sp.expired > 0) then
    lines2[#lines2 + 1] = ("|cffa0a6b0Your auctions: %d sold, %d expired%s|r"):format(sp.sold, sp.expired,
      sp.medianHours and (", usually sold in " .. U.duration(sp.medianHours * 3600)) or "")
  end
  local rate = ns.Items:IsGear(id) and nil or ns.Advisor:ItemRate(id)
  if rate then
    lines2[#lines2 + 1] = ("|cffa0a6b0Worth farming: about %s/h of this from %s.|r"):format(U.money(rate.gph, true), rate.source.name)
  end
  local advice = table.concat(lines2, "\n")
  self.advice:SetText(advice)
  local srcRows = ns.Advisor:SourcesOf(id)
  local unitV = ns.Prices:SteadyUnit(id)
  local kph = ns.Advisor:KillRate()
  for _, r in ipairs(srcRows) do if r.kind == "mob" then r.gph = r.perKill * kph * unitV end end
  self.sources:SetRows(srcRows, true)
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
