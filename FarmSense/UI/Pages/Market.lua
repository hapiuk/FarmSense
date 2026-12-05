-- FarmSense page: Market (price trends, signals, item lookup).
local ADDON, ns = ...
local C, U, W = ns.Compat, ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Market", order = 4, filters = false,
            subtitle = "Price history from your Auctionator scans: what is up, what is down, what to farm or sell." }

local FILTERS = {
  { key = "all", label = "All" },
  { key = "signals", label = "Signals" }, { key = "rising", label = "Rising" }, { key = "falling", label = "Falling" },
  { key = "held", label = "In bags/bank" }, { key = "farmable", label = "Farmable" }, { key = "watched", label = "Watched" },
}
local SIGNAL = { sell = "|cff4ade80Sell|r", farm = "|cff8eb0ffFarm|r", hold = "|cff8a8f99Hold|r" }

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
  self.search = W.Input(parent, 150, 22, "Search items", function(t) P.query = t:lower(); P:Refresh() end)
  self.search:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

  self.status = W.Label(parent, "", 11, W.C.muted)
  self.status:SetPoint("TOPLEFT", 0, -30)
  self.status:SetWidth(leftW)
  self.sampleBtn = W.Button(parent, "Sample now", 86, 18, function() ns.Prices:SampleAll() end)
  self.sampleBtn:SetPoint("TOPLEFT", leftW - 86, -28)

  self.list = W.Table(parent, leftW, Main.CH - 52, {
    { key = "name", title = "Item", icon = function(r) return r.id end, text = function(r) return ns.Items:Colored(r.id, true) end,
      sort = function(r) return ns.Items:Name(r.id) end },
    { key = "cur", title = "Price", width = 74, align = "RIGHT", num = true, text = function(r) return U.money(r.cur, true) end },
    { key = "c7", title = "7d", width = 42, align = "RIGHT", num = true, text = function(r) return r.c7 and U.signedPct(r.c7) or "" end },
    { key = "c30", title = "30d", width = 42, align = "RIGHT", num = true, text = function(r) return r.c30 and U.signedPct(r.c30) or "" end },
    { key = "held", title = "Held", width = 36, align = "RIGHT", num = true, text = function(r) return r.held > 0 and r.held or "" end },
    { key = "signal", title = "", width = 34, text = function(r) return SIGNAL[r.signal] or "" end },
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

  self.chart = ns.Charts:Line(d, rightW - 20, 170, "AUCTION PRICE, LAST 90 DAYS")
  self.chart:SetPoint("TOPLEFT", 10, -52)

  self.stats = {}
  for i = 1, 8 do
    local l = W.Label(d, "", 11, W.C.dim)
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    l:SetPoint("TOPLEFT", 12 + col * ((rightW - 24) / 2), -232 - row * 17)
    l:SetWidth((rightW - 24) / 2 - 6)
    self.stats[i] = l
  end
  self.advice = W.Label(d, "", 12, W.C.text)
  self.advice:SetPoint("TOPLEFT", 12, -306)
  self.advice:SetWidth(rightW - 24)
  self.advice:SetWordWrap(true)

  self.sources = W.Table(d, rightW - 20, 140, {
    { key = "name", title = "Where you get it", text = function(r)
        local kind = r.kind == "pickpocket" and " |cffa985fa(pickpocket)|r" or (r.kind ~= "mob" and (" |cff6fd3a0(" .. r.kind .. ")|r") or "")
        return r.name .. kind end },
    { key = "rate", title = "Chance", width = 56, align = "RIGHT", num = true, text = function(r) return (r.kind == "mob" or r.kind == "pickpocket") and U.pct(r.rate) or "" end },
    { key = "perKill", title = "Each", width = 50, align = "RIGHT", num = true, text = function(r) return ("%.2f"):format(r.perKill) end },
  }, { sortKey = "perKill", empty = "You have not looted this yet." })
  self.sources:SetPoint("TOPLEFT", 10, -352)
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
      elseif f == "watched" then keep = ns.db.watch[id] == true end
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
  self.status:SetText(has and ("%d items with history  ·  sampled %s"):format(tracked, U.ago(last))
    or "|cfff87171Auctionator not detected|r: install it to get auction prices and trends.")
  self.sampleBtn:SetEnabled(has)
  self.seg:Select(self.filter)
  local rows = self:Rows()
  self.list:SetRows(rows, true)
  if self.filter == "signals" and #rows == 0 then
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
  for _, w in ipairs({ self.icon, self.dName, self.dSub, self.watchBtn, self.ahBtn, self.chart, self.advice, self.sources }) do w:SetShown(show) end
  for _, l in ipairs(self.stats) do l:SetShown(show) end
  self.empty:SetShown(not show)
  if not show then return end
  self.icon:SetItem(id)
  self.dName:SetText(ns.Items:Colored(id, true))
  local unit, src, vendor, net = ns.Prices:Unit(id)
  self.dSub:SetText(("%s  ·  vendor %s"):format(ns.Items:Category(id), vendor and vendor > 0 and U.money(vendor, true) or "none"))
  self.watchBtn:SetText(ns.db.watch[id] and "Unwatch" or "Watch")
  self.ahBtn:SetEnabled(ns.Prices:HasAuctionator())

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

Main:Register("market", P)
