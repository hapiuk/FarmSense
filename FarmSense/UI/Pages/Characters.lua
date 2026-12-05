-- FarmSense page: Characters.
local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Characters", order = 7, filters = false,
            subtitle = "Every character on this account." }

local LEFT_W = 420
local PANEL_X = 428

function P:Build(parent)
  local cw = Main.CW
  local cardW = (cw - 3 * 8) / 4

  self.cards = {}
  local defs = {
    { "gold", "Total gold", W.C.gold },
    { "worth", "Net worth", W.C.teal },
    { "chars", "Characters", W.C.blue },
    { "time", "Time farmed", W.C.purple },
  }
  for i, d in ipairs(defs) do
    local c = W.Card(parent, cardW, 64, d[2], d[3])
    c:SetPoint("TOPLEFT", (i - 1) * (cardW + 8), 0)
    self.cards[d[1]] = c
  end
  W.OnTip(self.cards.worth, function()
    return "Net worth", { "Gold plus the current value of everything in bags and banks on this account." }
  end)
  W.OnTip(self.cards.time, function()
    return "Time farmed", { "Total tracked time across every character and session, all time." }
  end)

  -- Character table.
  self.tbl = W.Table(parent, LEFT_W, 430, {
    { key = "name", title = "Character",
      text = function(r) return ns.Characters:Display(r.c) .. "  |cff6f7580" .. tostring(r.c.level or 0) .. "|r" end,
      sort = function(r) return ("%s-%s"):format(r.c.name or "", r.c.realm or "") end },
    { key = "gold", title = "Gold", width = 88, align = "RIGHT", num = true,
      text = function(r) return U.money(r.c.gold or 0, true) end },
    { key = "worth", title = "Worth", width = 88, align = "RIGHT", num = true,
      text = function(r) return U.money(r.worth or 0, true) end },
    { key = "last", title = "Last seen", width = 90, align = "RIGHT",
      text = function(r) return r.c.key == ns.DB.key and "online" or U.ago(r.c.lastSeen) end,
      sort = function(r) return r.c.key == ns.DB.key and math.huge or (r.c.lastSeen or 0) end },
  }, {
    sortKey = "gold", sortDesc = true,
    empty = "Log in on a character and it appears here.",
    keyOf = function(r) return r.key end,
    onClick = function(row) self.sel = row.key; self:Refresh() end,
  })
  self.tbl:SetPoint("TOPLEFT", 0, -74)

  -- Detail panel.
  local panelW = cw - PANEL_X
  local panel = W.Panel(parent, panelW, 430, W.C.panel, W.C.border)
  panel:SetPoint("TOPLEFT", PANEL_X, -74)
  self.panel = panel
  local pw = panelW - 20

  self.pName = W.Label(panel, "", 14, W.C.text, "title")
  self.pName:SetPoint("TOPLEFT", 10, -10)
  self.pName:SetWidth(pw)

  self.pSub = W.Label(panel, "", 11, W.C.dim)
  self.pSub:SetPoint("TOPLEFT", 10, -30)
  self.pSub:SetWidth(pw)

  self.xpLabel = W.Label(panel, "", 11, W.C.muted)
  self.xpLabel:SetPoint("TOPLEFT", 10, -48)
  self.xpLabel:SetWidth(pw)

  self.xpBar = W.Bar(panel, pw, 8, W.C.teal)
  self.xpBar:SetPoint("TOPLEFT", 10, -64)

  W.Divider(panel, pw):SetPoint("TOPLEFT", 10, -80)

  -- Professions.
  self.profs = {}
  for i = 1, 4 do
    local y = -88 - (i - 1) * 13
    local lab = W.Label(panel, "", 11, W.C.text)
    lab:SetPoint("TOPLEFT", 10, y)
    lab:SetWidth(170)
    local bar = W.Bar(panel, pw - 180, 5, W.C.accent)
    bar:SetPoint("TOPLEFT", 190, y - 4)
    self.profs[i] = { label = lab, bar = bar }
  end
  self.profEmpty = W.Label(panel, "No professions recorded.", 11, W.C.muted)
  self.profEmpty:SetPoint("TOPLEFT", 10, -88)
  self.profEmpty:SetWidth(pw)

  W.Divider(panel, pw):SetPoint("TOPLEFT", 10, -142)

  -- Summary lines.
  self.lines = {}
  local lineDefs = {
    { "gold", "Gold" }, { "bags", "Bags value" }, { "bank", "Bank value" },
    { "time", "Time farmed" }, { "earned", "Earned all time" }, { "gph", "Gold / hour" },
  }
  for i, d in ipairs(lineDefs) do
    local y = -150 - (i - 1) * 17
    local k = W.Label(panel, d[2], 11, W.C.muted)
    k:SetPoint("TOPLEFT", 10, y)
    k:SetWidth(110)
    local v = W.Label(panel, "-", 11, W.C.text)
    v:SetPoint("TOPRIGHT", -10, y)
    v:SetWidth(pw - 110)
    v:SetJustifyH("RIGHT")
    self.lines[d[1]] = { key = k, value = v }
  end

  local head = W.Label(panel, "MOST VALUABLE ITEMS", 11, W.C.dim, "title")
  head:SetPoint("TOPLEFT", 10, -252)

  self.items = W.Table(panel, pw, 118, {
    { key = "name", title = "Item", icon = function(r) return r.id end,
      text = function(r) return ns.Items:Colored(r.id, true) end,
      sort = function(r) return ns.Items:Name(r.id) or "" end },
    { key = "n", title = "Qty", width = 46, align = "RIGHT", num = true,
      text = function(r) return U.number(r.n) end },
    { key = "value", title = "Value", width = 82, align = "RIGHT", num = true,
      text = function(r) return U.money(r.value, true) end },
  }, { sortKey = "value", sortDesc = true, empty = "Nothing held in bags or bank." })
  self.items:SetPoint("TOPLEFT", 10, -270)

  self.remove = W.Button(panel, "Remove character", 140, 22, function()
    local key = self.removeKey
    if not key or key == ns.DB.key then return end
    local c = self.byKey and self.byKey[key]
    local name = (c and c.name) or key
    W.Confirm(("Remove %s?"):format(name), function()
      ns.Characters:Remove(key)
      if self.sel == key then self.sel = ns.DB.key end
      self:Refresh()
    end, "Remove")
  end, "danger")
  self.remove:SetPoint("BOTTOMRIGHT", -10, 10)
  self.remove:SetTip("Remove character", { "Removes a character's stored data from FarmSense. You cannot remove the character you are playing." })
end

function P:Refresh()
  local C = ns.Characters
  local list = C:List() or {}

  local rows, byKey = {}, {}
  local gold, worth = 0, 0
  for _, c in ipairs(list) do
    local total = C:Worth(c) or 0
    gold = gold + (c.gold or 0)
    worth = worth + total
    local row = { key = c.key, c = c, worth = total }
    rows[#rows + 1] = row
    byKey[c.key] = c
  end
  self.byKey = byKey

  local t = ns.Stats:Totals(ns.Stats:Sessions({ period = "all", scope = "all" }))
  self.cards.gold:Set(U.money(gold, true), ("%d character%s"):format(#list, #list == 1 and "" or "s"))
  self.cards.worth:Set(U.money(worth, true), "bags and banks")
  self.cards.chars:Set(U.number(#list), "on this account")
  self.cards.time:Set(U.duration(t.sec or 0), ("%d session%s"):format(t.sessions or 0, (t.sessions or 0) == 1 and "" or "s"))

  -- Selection.
  local sel
  for _, r in ipairs(rows) do
    if r.key == self.sel then sel = r; break end
  end
  if not sel then
    self.sel = ns.DB.key
    for _, r in ipairs(rows) do
      if r.key == self.sel then sel = r; break end
    end
  end
  if not sel and rows[1] then sel = rows[1]; self.sel = sel.key end

  self.tbl:SetRows(rows, true)

  if not sel then
    self.pName:SetText("No characters")
    self.pSub:SetText("Log in on a character and it appears here.")
    self.xpLabel:SetText("")
    self.xpBar:SetValue(0)
    for _, r in ipairs(self.profs) do r.label:Hide(); r.bar:Hide() end
    self.profEmpty:Show()
    for _, l in pairs(self.lines) do l.value:SetText("-") end
    self.items:SetRows({}, true)
    self.remove:SetEnabled(false)
    self.removeKey = nil
    return
  end

  local c = sel.c
  self.pName:SetText(C:Display(c))
  local parts = {}
  if c.level then parts[#parts + 1] = "Level " .. c.level end
  if c.race and c.race ~= "" then parts[#parts + 1] = c.race end
  if c.className and c.className ~= "" then parts[#parts + 1] = c.className end
  local sub = table.concat(parts, " ")
  if c.zone and c.zone ~= "" then sub = sub .. "  |cff3a3f48·|r  " .. c.zone end
  self.pSub:SetText(sub)

  local frac = (c.xpMax and c.xpMax > 0) and ((c.xp or 0) / c.xpMax) or 0
  self.xpBar:SetValue(math.max(0, math.min(1, frac)))
  local rested = c.rested or 0
  self.xpLabel:SetText(("Experience  %s%s"):format(U.pct(frac),
    rested > 0 and ("  |cff6f7580·  " .. U.number(rested) .. " rested|r") or ""))

  local profs = c.professions or {}
  local anyProf = false
  for i, row in ipairs(self.profs) do
    local p = profs[i]
    if p and p.name then
      anyProf = true
      row.label:SetText(("%s  |cff6f7580%d / %d|r"):format(p.name, p.rank or 0, p.max or 0))
      row.bar:SetValue((p.max and p.max > 0) and math.min(1, (p.rank or 0) / p.max) or 0)
      row.label:Show()
      row.bar:Show()
    else
      row.label:Hide()
      row.bar:Hide()
    end
  end
  self.profEmpty:SetShown(not anyProf)

  local _, bagsV, bankV = C:Worth(c)
  local stats = ns.Stats:Totals(ns.Stats:Sessions({ period = "all", scope = c.key }))
  self.lines.gold.value:SetText(U.money(c.gold or 0, true))
  self.lines.bags.value:SetText(U.money(bagsV or 0, true))
  if c.bankAt then
    self.lines.bank.value:SetText(U.money(bankV or 0, true))
  else
    self.lines.bank.value:SetText("|cff6f7580visit your bank to record it|r")
  end
  self.lines.time.value:SetText(U.duration(stats.sec or 0))
  self.lines.earned.value:SetText(U.money(stats.earned or 0, true))
  self.lines.gph.value:SetText(U.money(stats.gph or 0, true))

  -- Held items: bags + bank merged.
  local held = {}
  for id, n in pairs(c.bags or {}) do held[id] = (held[id] or 0) + n end
  for id, n in pairs(c.bank or {}) do held[id] = (held[id] or 0) + n end
  local irows = {}
  for id, n in pairs(held) do
    local unit = ns.Prices:Unit(id) or 0
    irows[#irows + 1] = { id = id, n = n, value = unit * n }
  end
  table.sort(irows, function(a, b) return a.value > b.value end)
  local top = {}
  for i = 1, math.min(50, #irows) do top[i] = irows[i] end
  self.items:SetRows(top, true)

  self.removeKey = c.key
  self.remove:SetEnabled(c.key ~= ns.DB.key)
end

Main:Register("characters", P)