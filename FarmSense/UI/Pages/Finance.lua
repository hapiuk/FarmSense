local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Finance", order = 6, filters = true,
            subtitle = "Income, spending, auction sales and gold across characters." }

local KIND_HEX = { Sold = "4ade80", Bought = "e05a5a", Expired = "8a8f99", Cancelled = "8a8f99" }

local function catColor(cat)
  local c = ns.Ledger and ns.Ledger.COLORS and ns.Ledger.COLORS[cat]
  return c or W.C.teal
end

local function catName(cat, names)
  return (names and names[cat]) or cat
end

function P:Build(parent)
  local cw, ch = Main.CW, Main.CH
  local segH = 22
  self.seg = W.Segments(parent, {
    { key = "overview", label = "Overview" },
    { key = "auctions", label = "Auctions" },
    { key = "gold", label = "Gold" },
  }, function(key) self:ShowPage(key) end, segH)
  self.seg:SetPoint("TOPLEFT", 0, 0)

  local top = segH + 8
  self.pages = {}
  local function newPage(key)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(cw, ch - top)
    f:SetPoint("TOPLEFT", 0, -top)
    f:Hide()
    self.pages[key] = f
    return f
  end

  ---------------------------------------------------------------- Overview
  local ov = newPage("overview")
  local cardW = (cw - 4 * 8) / 5
  self.cards = {}
  local defs = {
    { "income", "Income", W.C.gold },
    { "spending", "Spending", W.C.orange },
    { "net", "Net", W.C.green },
    { "auction", "Auction sales", W.C.purple },
    { "gold", "Gold held", W.C.gold },
  }
  for i, d in ipairs(defs) do
    local c = W.Card(ov, cardW, 64, d[2], d[3])
    c:SetPoint("TOPLEFT", (i - 1) * (cardW + 8), 0)
    self.cards[d[1]] = c
  end

  self.incChart = ns.Charts:Bars(ov, cw, 190, "INCOME BY DAY")
  self.incChart:SetPoint("TOPLEFT", 0, -74)

  local half = (cw - 8) / 2
  local incHead = W.Label(ov, "INCOME BY CATEGORY", 11, W.C.dim, "title")
  incHead:SetPoint("TOPLEFT", 0, -268)
  local spdHead = W.Label(ov, "SPENDING BY CATEGORY", 11, W.C.dim, "title")
  spdHead:SetPoint("TOPLEFT", half + 8, -268)

  local catCols = {
    { key = "name", title = "Category", text = function(r) return r.name end },
    { key = "amount", title = "Amount", width = 100, align = "RIGHT", num = true, text = function(r) return U.money(r.amount, true) end },
    { key = "share", title = "Share", width = 60, align = "RIGHT", num = true, text = function(r) return U.pct(r.share) end },
  }
  self.incTable = W.Table(ov, half, 180, catCols, { sortKey = "amount", empty = "No income in this period." })
  self.incTable:SetPoint("TOPLEFT", 0, -284)
  self.spdTable = W.Table(ov, half, 180, catCols, { sortKey = "amount", empty = "No spending in this period." })
  self.spdTable:SetPoint("TOPLEFT", half + 8, -284)

  ---------------------------------------------------------------- Auctions
  local au = newPage("auctions")
  self.itemTable = W.Table(au, half, 450, {
    { key = "name", title = "Item", icon = function(r) return r.id end,
      text = function(r)
        if r.id then return ns.Items:Colored(r.id, true) end
        return r.name or "?"
      end },
    { key = "units", title = "Sold", width = 46, align = "RIGHT", num = true, text = function(r) return U.number(r.units or 0) end },
    { key = "avgUnit", title = "Avg", width = 72, align = "RIGHT", num = true, text = function(r) return U.money(r.avgUnit or 0, true) end },
    { key = "net", title = "Net", width = 72, align = "RIGHT", num = true, text = function(r) return U.money(r.net or 0, true) end },
    { key = "expired", title = "Expired", width = 50, align = "RIGHT", num = true, text = function(r) return U.number(r.expired or 0) end },
    { key = "sellThrough", title = "S/T", width = 46, align = "RIGHT", num = true, text = function(r) return U.pct(r.sellThrough or 0) end },
  }, { sortKey = "net", empty = "Open your mailbox to read auction results." })
  self.itemTable:SetPoint("TOPLEFT", 0, 0)

  self.eventTable = W.Table(au, half, 450, {
    { key = "t", title = "When", width = 92, text = function(r) return date("%d %b %H:%M", r.t) end },
    { key = "kind", title = "Type", width = 62, text = function(r)
        return ("|cff%s%s|r"):format(KIND_HEX[r.kind] or "ffffff", r.kind) end },
    { key = "name", title = "Item", icon = function(r) return r.id end,
      text = function(r)
        if r.id then return ns.Items:Colored(r.id, true) end
        return r.item or "?"
      end },
    { key = "qty", title = "Qty", width = 40, align = "RIGHT", num = true, text = function(r) return U.number(r.qty or 0) end },
    { key = "amount", title = "Amount", width = 84, align = "RIGHT", num = true, text = function(r) return U.money(r.amount or 0, true) end },
  }, { sortKey = "t", empty = "No auction activity in this period." })
  self.eventTable:SetPoint("TOPLEFT", half + 8, 0)

  self.auNote = W.Label(au, "Auction results are read from your mailbox invoices when you open the mailbox.", 11, W.C.muted)
  self.auNote:SetPoint("TOPLEFT", 0, -456)
  self.auNote:SetWidth(cw)

  ---------------------------------------------------------------- Gold
  local go = newPage("gold")
  self.goldChart = ns.Charts:Line(go, cw, 220, "GOLD OVER TIME")
  self.goldChart:SetPoint("TOPLEFT", 0, 0)

  self.charTable = W.Table(go, cw, 260, {
    { key = "name", title = "Character", text = function(r) return Main:CharName(r.key) end },
    { key = "level", title = "Level", width = 60, align = "RIGHT", num = true, text = function(r) return U.number(r.level or 0) end },
    { key = "gold", title = "Gold", width = 120, align = "RIGHT", num = true, text = function(r) return U.money(r.gold or 0, true) end },
    { key = "change", title = "Change", width = 120, align = "RIGHT", num = true, text = function(r)
        local v = r.change or 0
        return (v > 0 and "+" or "") .. U.money(v, true) end },
    { key = "worth", title = "Worth", width = 120, align = "RIGHT", num = true, text = function(r) return U.money(r.worth or 0, true) end },
  }, { sortKey = "gold", empty = "No characters in scope." })
  self.charTable:SetPoint("TOPLEFT", 0, -228)

  self.current = "overview"
  self.pages.overview:Show()
end

function P:ShowPage(key)
  self.current = key
  for k, f in pairs(self.pages or {}) do f:SetShown(k == key) end
  if self.seg then self.seg:Select(key, false) end
end

function P:Refresh()
  local opts = Main:Filter()
  local from, to, days = U.periodRange(opts.period)
  local keys = ns.Characters:Scope(opts.scope)

  local chars = ns.Characters:List() or {}
  local scoped = {}
  for _, c in ipairs(chars) do
    if not keys or keys[c.key] then scoped[#scoped + 1] = c end
  end

  local income, spend, byDay = ns.Ledger:Summary(keys, from, to)
  income, spend = income or {}, spend or {}

  local inc, out, catCount = 0, 0, 0
  for _, v in pairs(income) do if v and v > 0 then inc = inc + v; catCount = catCount + 1 end end
  for _, v in pairs(spend) do if v and v > 0 then out = out + v end end

  local goldHeld = 0
  for _, c in ipairs(scoped) do goldHeld = goldHeld + (c.gold or 0) end

  self.cards.income:Set(U.money(inc, true), ("%d categor%s"):format(catCount, catCount == 1 and "y" or "ies"))
  self.cards.spending:Set(U.money(out, true), "vendor, repair, travel")
  self.cards.net:Set(U.money(inc - out, true), ("in %s  out %s"):format(U.money(inc, true), U.money(out, true)))
  self.cards.auction:Set(U.money(income.auction or 0, true), "after auction cut")
  self.cards.gold:Set(U.money(goldHeld, true), ("%d character%s"):format(#scoped, #scoped == 1 and "" or "s"))

  ---------------------------------------------------------------- chart
  local ndays = math.max(14, math.min(days or 60, 60))
  local today = U.day()
  local data = {}
  for i = 1, ndays do
    local d = today - ndays + i
    local b = byDay and byDay[d]
    local stacks = {}
    if b and b.cats then
      for cat, v in pairs(b.cats) do
        if v and v > 0 then
          stacks[#stacks + 1] = { v, catColor(cat), catName(cat, ns.Ledger.INCOME) }
        end
      end
      table.sort(stacks, function(a, b2) return a[1] > b2[1] end)
    end
    local tip
    if b then tip = { ("Spending  %s"):format(U.money(b.out or 0, true)) } end
    data[#data + 1] = { label = U.dayLabel(d), stacks = stacks, tip = tip }
  end
  self.incChart:SetData(data, { fmt = function(v) return U.money(v, true) end })
  self.incChart.note:SetText(ndays .. " days")

  local function catRows(tbl, names)
    local total, rows = 0, {}
    for _, v in pairs(tbl) do if v and v > 0 then total = total + v end end
    for cat, v in pairs(tbl) do
      if v and v > 0 then
        rows[#rows + 1] = { name = catName(cat, names), amount = v, share = total > 0 and v / total or 0 }
      end
    end
    table.sort(rows, function(a, b2) return a.amount > b2.amount end)
    return rows
  end
  self.incTable:SetRows(catRows(income, ns.Ledger.INCOME), true)
  self.spdTable:SetRows(catRows(spend, ns.Ledger.SPEND), true)

  ---------------------------------------------------------------- auctions
  local cutoff = from or 0
  local summary = ns.Mail:ItemSummary(cutoff) or {}
  local itemRows = {}
  for _, r in pairs(summary) do itemRows[#itemRows + 1] = r end
  table.sort(itemRows, function(a, b)
    if (a.net or 0) ~= (b.net or 0) then return (a.net or 0) > (b.net or 0) end
    return (a.name or "") < (b.name or "")
  end)
  self.itemTable:SetRows(itemRows, true)

  local function inScope(ch)
    return (not keys) or (ch and keys[ch])
  end
  local function inRange(t)
    if not t or t < cutoff then return false end
    if to and t > to then return false end
    return true
  end

  local events = {}
  local au = ns.db.auctions
  if au then
    for _, e in ipairs(au.sales or {}) do
      if inRange(e.t) and inScope(e.char) then
        events[#events + 1] = { t = e.t, kind = "Sold", item = e.item, id = e.id, qty = e.count or 1, amount = e.net or e.price or 0 }
      end
    end
    for _, e in ipairs(au.buys or {}) do
      if inRange(e.t) and inScope(e.char) then
        events[#events + 1] = { t = e.t, kind = "Bought", item = e.item, id = e.id, qty = e.count or 1, amount = -(e.price or 0) }
      end
    end
    for _, e in ipairs(au.expired or {}) do
      if inRange(e.t) and inScope(e.char) then
        events[#events + 1] = { t = e.t, kind = e.cancelled and "Cancelled" or "Expired", item = e.item, id = e.id, qty = e.count or 1, amount = 0 }
      end
    end
  end
  table.sort(events, function(a, b) return a.t > b.t end)
  local recent = {}
  for i = 1, math.min(#events, 200) do recent[i] = events[i] end
  self.eventTable:SetRows(recent, true)

  ---------------------------------------------------------------- gold
  local gdays = math.max(14, math.min(days or 120, 120))
  local goldDb = ns.db.gold or {}
  local samples = {}
  for _, c in ipairs(scoped) do
    local list = goldDb[c.key]
    if list and #list > 0 then
      samples[#samples + 1] = { list = list, idx = 1, val = 0 }
    end
  end

  local pts = {}
  for i = 1, gdays do
    local d = today - gdays + i
    for _, s in ipairs(samples) do
      while s.idx <= #s.list and U.day(s.list[s.idx][1] or 0) <= d do
        s.val = s.list[s.idx][2] or s.val
        s.idx = s.idx + 1
      end
    end
    local total = 0
    for _, s in ipairs(samples) do total = total + s.val end
    pts[#pts + 1] = { d, total, U.dayLabel(d) }
  end
  self.goldChart:SetData(pts, { fmt = function(v) return U.money(v, true) end, yName = "Gold", color = W.C.gold, zero = true })

  local startDay = today - gdays + 1
  local rows = {}
  for _, c in ipairs(scoped) do
    local list = goldDb[c.key] or {}
    local earliest
    for _, s in ipairs(list) do
      if U.day(s[1] or 0) >= startDay then earliest = s; break end
    end
    earliest = earliest or list[1]
    local nowGold = c.gold or 0
    local change = earliest and (nowGold - (earliest[2] or 0)) or 0
    local worth = select(1, ns.Characters:Worth(c))
    rows[#rows + 1] = { key = c.key, name = c.name, level = c.level, gold = nowGold, change = change, worth = worth }
  end
  table.sort(rows, function(a, b) return (a.gold or 0) > (b.gold or 0) end)
  self.charTable:SetRows(rows, true)
end

Main:Register("finance", P)