-- FarmSense page: Dashboard.
local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Dashboard", order = 1, filters = true, live = true,
            subtitle = "Everything you earned, valued at today's prices." }

local SRC_COLORS = {
  coin = W.C.gold, mob = { 0.95, 0.62, 0.30, 1 }, pickpocket = W.C.purple, gather = W.C.green,
  skin = { 0.55, 0.80, 0.45, 1 }, fish = W.C.blue, box = { 0.78, 0.58, 0.96, 1 },
}

function P:Build(parent)
  local cw = Main.CW
  local cardW = (cw - 5 * 8) / 6
  self.cards = {}
  local defs = {
    { "earned", "Earned", W.C.gold }, { "gph", "Gold / hour", W.C.gold }, { "xph", "XP / hour", W.C.teal },
    { "time", "Time tracked", W.C.blue }, { "kills", "Kills", W.C.orange }, { "net", "Net gold change", W.C.green },
  }
  for i, d in ipairs(defs) do
    local c = W.Card(parent, cardW, 64, d[2], d[3])
    c:SetPoint("TOPLEFT", (i - 1) * (cardW + 8), 0)
    self.cards[d[1]] = c
  end
  W.OnTip(self.cards.net, function() return "Net gold change", { "Income minus spending from the gold ledger (vendor, auction, repairs, flights...). See Finance for the breakdown." } end)
  W.OnTip(self.cards.earned, function() return "Earned", { "Coin looted plus the value of every item picked up, at current prices." } end)
  W.OnTip(self.cards.gph, function() return "Gold / hour", { "Coin plus farmable items (cloth, leather, herbs, ore, meat, junk...) per hour.", "Gear drops are lucky finds and left out; they still count in Earned. Change this in Settings > Prices." } end)

  self.chart = ns.Charts:Bars(parent, 500, 196, "EARNINGS BY DAY")
  self.chart:SetPoint("TOPLEFT", 0, -74)

  -- Right now panel.
  local now = W.Panel(parent, cw - 508, 196, W.C.panel, W.C.border)
  now:SetPoint("TOPLEFT", 508, -74)
  local h = W.Label(now, "WHAT TO FARM", 11, W.C.dim, "title")
  h:SetPoint("TOPLEFT", 10, -8)
  self.headline = W.Label(now, "", 12, W.C.text)
  self.headline:SetPoint("TOPLEFT", 10, -26)
  self.headline:SetWidth(cw - 528)
  self.headline:SetWordWrap(true)
  self.nowRows = {}
  for i = 1, 5 do
    local r = W.Label(now, "", 11, W.C.dim)
    r:SetPoint("TOPLEFT", 10, -70 - (i - 1) * 17)
    r:SetWidth(cw - 528)
    self.nowRows[i] = r
  end
  local more = W.Button(now, "Open Farms & Market", 150, 20, function() Main:Open("farms") end)
  more:SetPoint("BOTTOMRIGHT", -8, 8)

  self.share = ns.Charts:ShareBar(parent, cw, 8)
  self.share:SetPoint("TOPLEFT", 0, -278)
  self.shareText = W.Label(parent, "", 11, W.C.dim)
  self.shareText:SetPoint("TOPLEFT", 0, -290)
  self.shareText:SetWidth(cw)

  local half = (cw - 8) / 2
  self.items = W.Table(parent, half, 226, {
    { key = "name", title = "Top items", icon = function(r) return r.id end, text = function(r) return ns.Items:Colored(r.id, true) end },
    { key = "n", title = "Qty", width = 50, align = "RIGHT", num = true, text = function(r) return U.number(r.n) end },
    { key = "value", title = "Value", width = 90, align = "RIGHT", num = true, text = function(r) return U.money(r.value, true) end },
    { key = "share", title = "Share", width = 48, align = "RIGHT", num = true, text = function(r) return U.pct(r.share) end },
  }, { sortKey = "value", empty = "Loot something and it shows up here." })
  self.items:SetPoint("TOPLEFT", 0, -308)

  self.sessions = W.Table(parent, half, 226, {
    { key = "start", title = "Recent sessions", text = function(r)
        return (r.live and "|cff4ade80Now|r " or date("%d %b %H:%M ", r.start)) .. (r.name or r.zone or "") end },
    { key = "sec", title = "Time", width = 54, align = "RIGHT", num = true, text = function(r) return U.duration(r.sec) end },
    { key = "gph", title = "Gold/h", width = 84, align = "RIGHT", num = true, text = function(r) return U.money(r.gph, true) end },
  }, { sortKey = "start", empty = "No sessions in this period.", onClick = function() Main:Open("sessions") end })
  self.sessions:SetPoint("TOPLEFT", half + 8, -308)
end

function P:Refresh()
  local S = ns.Stats
  local opts = Main:Filter()
  local list = S:Sessions(opts)
  local t = S:Totals(list)
  local prev = S:Previous(opts.period, opts.scope)
  local function delta(cur, old)
    if not prev or not old or old == 0 then return "" end
    return U.signedPct(cur / old - 1) .. " |cff6f7580vs previous|r"
  end
  self.cards.earned:Set(U.money(t.earned, true), delta(t.earned, prev and prev.earned))
  self.cards.gph:Set(U.money(t.gph, true), delta(t.gph, prev and prev.gph))
  self.cards.xph:Set(U.number(t.xph), delta(t.xph, prev and prev.xph))
  self.cards.time:Set(U.duration(t.sec), ("%d session%s"):format(#list, #list == 1 and "" or "s"))
  self.cards.kills:Set(U.number(t.kills), ("%s / hour"):format(U.number(t.kph)))
  local from, to = U.periodRange(opts.period)
  local income, spend = ns.Ledger:Summary(ns.Characters:Scope(opts.scope), from, to)
  local inc, out = 0, 0
  for _, v in pairs(income) do inc = inc + v end
  for _, v in pairs(spend) do out = out + v end
  self.cards.net:Set(U.money(inc - out, true), ("in %s  out %s"):format(U.money(inc, true), U.money(out, true)))

  -- Chart: earnings per day split by source.
  local _, _, days = U.periodRange(opts.period)
  days = math.max(14, math.min(days or 60, 60))
  local byDay = {}
  for _, r in ipairs(list) do
    local d = U.day(r.start)
    local b = byDay[d] or { coin = 0, src = {} }
    byDay[d] = b
    b.coin = b.coin + (r.cLoot or 0) + (r.cPP or 0) + (r.cBox or 0)
    b.items = b.items or {}
    U.addAll(b.items, r.items)
    for src, items in pairs(r.src or {}) do b.src[src] = b.src[src] or {}; U.addAll(b.src[src], items) end
  end
  local data, today = {}, U.day()
  for d = today - days + 1, today do
    local b = byDay[d]
    local stacks = {}
    if b then
      local tagged, other = {}, {}
      stacks[#stacks + 1] = { b.coin, SRC_COLORS.coin, "Coin" }
      for src, items in pairs(b.src) do
        if src ~= "other" then
          U.addAll(tagged, items)
          stacks[#stacks + 1] = { ns.Prices:ValueItems(items), SRC_COLORS[src] or W.C.dim, ns.Loot.SOURCES[src] or src }
        end
      end
      for id, n in pairs(b.items) do local rest = n - (tagged[id] or 0); if rest > 0 then other[id] = rest end end
      table.insert(stacks, 2, { ns.Prices:ValueItems(other), SRC_COLORS.mob, "Mob loot" })
    end
    data[#data + 1] = { label = U.dayLabel(d), stacks = stacks }
  end
  self.chart:SetData(data, { fmt = function(v) return U.money(v, true) end })
  self.chart.note:SetText(days .. " days")

  -- Source split for the period.
  local parts, names = {}, {}
  parts[#parts + 1] = { t.coin, SRC_COLORS.coin, "Coin" }
  for src, v in pairs(t.valueBySource) do
    parts[#parts + 1] = { v, SRC_COLORS[src] or W.C.dim, src == "mob" and "Mob loot" or (ns.Loot.SOURCES[src] or src) }
  end
  table.sort(parts, function(a, b) return a[1] > b[1] end)
  self.share:SetData(parts, function(v) return U.money(v, true) end)
  local total = 0
  for _, p in ipairs(parts) do total = total + p[1] end
  for _, p in ipairs(parts) do
    if p[1] > 0 then
      local hex = ("%02x%02x%02x"):format(p[2][1] * 255, p[2][2] * 255, p[2][3] * 255)
      names[#names + 1] = ("|cff%s%s|r %s"):format(hex, p[3], U.pct(total > 0 and p[1] / total or 0))
    end
  end
  self.shareText:SetText(#names > 0 and table.concat(names, "   ") or "")

  -- What to farm.
  local headline = ns.Advisor:Headline()
  self.headline:SetText(headline)
  local rows = {}
  for _, f in ipairs(ns.Advisor:Farms()) do
    if f.gph and #rows < 2 then
      rows[#rows + 1] = ("|cffffffff%s|r  %s/h%s"):format(f.farm.name, U.money(f.gph, true), f.lift and ("  " .. U.signedPct(f.lift)) or "")
    end
  end
  for _, sig in ipairs(ns.Advisor:Signals()) do
    if #rows >= 5 then break end
    local verb = sig.signal == "sell" and "|cff4ade80Sell|r" or (sig.signal == "farm" and "|cff8eb0ffFarm|r" or "|cff8a8f99Hold|r")
    rows[#rows + 1] = ("%s %s  %s vs 30d"):format(verb, ns.Items:Colored(sig.id, true), U.signedPct(sig.trend.change30))
  end
  for i, fs in ipairs(self.nowRows) do fs:SetText(rows[i] or "") end

  local itemRows = S:ItemRows(t)
  self.items:SetRows(itemRows, true)
  local srows = {}
  for _, r in ipairs(list) do
    local rates = ns.Tracker:RatesOf(r)
    srows[#srows + 1] = { start = r.start, sec = r.sec, gph = rates.gph, name = r.name, zone = r.zone, live = r.live, id = r.id }
  end
  self.sessions:SetRows(srows, true)
end

Main:Register("dashboard", P)
