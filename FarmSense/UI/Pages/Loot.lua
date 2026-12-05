-- FarmSense page: Loot & Mobs.
local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = {
  label = "Loot & Mobs", order = 5, filters = true, live = true,
  subtitle = "What you picked up, what drops it and how often.",
}

local lastTab = "items"

local function levelText(r)
  if not r.lmin then return "?" end
  if r.lmax and r.lmax ~= r.lmin then return ("%d-%d"):format(r.lmin, r.lmax) end
  return tostring(r.lmin)
end

local function srcText(s)
  if s == "auction" then return "AH" end
  if s == "vendor" then return "Vendor" end
  return "-"
end

function P:Build(parent)
  local cw = Main.CW
  local ch = Main.CH - 32

  local seg = W.Segments(parent, {
    { key = "items", label = "Items" },
    { key = "mobs", label = "Mobs" },
    { key = "pick", label = "Pickpocket" },
    { key = "gather", label = "Gathering" },
  }, function(key) self:ShowTab(key) end, 24)
  seg:SetPoint("TOPLEFT", 0, 0)
  seg:SetWidth(cw)
  self.segments = seg

  self.pages = {}
  local function newPage(key)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", 0, -32)
    f:SetWidth(cw)
    f:SetHeight(ch)
    f:Hide()
    self.pages[key] = f
    return f
  end

  ---------------------------------------------------------------- ITEMS
  local ip = newPage("items")
  self.itemsTbl = W.Table(ip, cw, 500, {
    { key = "name", title = "Item", icon = function(r) return r.id end,
      text = function(r) return ns.Items:Colored(r.id, true) end },
    { key = "cat", title = "Category", width = 110,
      text = function(r) return ns.Items:Category(r.id) or "-" end,
      sort = function(r) return ns.Items:Category(r.id) or "" end },
    { key = "n", title = "Qty", width = 70, align = "RIGHT", num = true,
      text = function(r) return U.number(r.n or 0) end },
    { key = "perHour", title = "Per hour", width = 80, align = "RIGHT", num = true,
      text = function(r) local v = r.perHour or 0; return v > 0 and ("%.1f"):format(v) or "-" end,
      sort = function(r) return r.perHour or 0 end },
    { key = "unit", title = "Unit price", width = 90, align = "RIGHT", num = true,
      text = function(r) return U.money(r.unit or 0, true) end },
    { key = "value", title = "Value", width = 90, align = "RIGHT", num = true,
      text = function(r) return U.money(r.value or 0, true) end },
    { key = "src", title = "Price source", width = 80, align = "RIGHT",
      text = function(r) return srcText(r.priceSrc) end,
      sort = function(r) return srcText(r.priceSrc) end },
  }, { sortKey = "value", empty = "Loot something and it shows up here." })
  self.itemsTbl:SetPoint("TOPLEFT", 0, 0)

  ---------------------------------------------------------------- MOBS
  local mp = newPage("mobs")
  local mnote = W.Label(mp, "All characters, all time. The filter bar above does not apply here.", 11, W.C.muted)
  mnote:SetPoint("TOPLEFT", 0, 0)
  mnote:SetWidth(cw)

  self.mobsTbl = W.Table(mp, 470, 480, {
    { key = "name", title = "Mob", text = function(r) return r.name or "?" end },
    { key = "kills", title = "Kills", width = 55, align = "RIGHT", num = true,
      text = function(r) return U.number(r.kills or 0) end },
    { key = "level", title = "Level", width = 55, align = "RIGHT",
      text = function(r) return levelText(r) end,
      sort = function(r) return r.lmin or 0 end },
    { key = "vpk", title = "Value/kill", width = 80, align = "RIGHT", num = true,
      text = function(r) return U.money(r.valuePerKill or 0, true) end,
      sort = function(r) return r.valuePerKill or 0 end },
    { key = "xpk", title = "XP/kill", width = 70, align = "RIGHT", num = true,
      text = function(r) return U.number(r.xpPerKill or 0) end,
      sort = function(r) return r.xpPerKill or 0 end },
    { key = "pp", title = "Pickpocket", width = 70, align = "RIGHT", num = true,
      text = function(r) return r.pp and U.pct(r.pp.rate or 0) or "-" end,
      sort = function(r) return r.pp and (r.pp.rate or 0) or -1 end },
  }, { sortKey = "kills", empty = "Kill something and it shows up here.",
       keyOf = function(r) return r.key end,
       onClick = function(r) self:ShowMob(r) end })
  self.mobsTbl:SetPoint("TOPLEFT", 0, -18)

  local rp = W.Panel(mp, cw - 478, 480, W.C.panel, W.C.border)
  rp:SetPoint("TOPLEFT", 478, -18)
  local iw = cw - 498
  self.mobTitle = W.Label(rp, "Select a mob", 13, W.C.text, "title")
  self.mobTitle:SetPoint("TOPLEFT", 10, -8)
  self.mobTitle:SetWidth(iw)
  self.mobStats = {}
  for i = 1, 5 do
    local l = W.Label(rp, "", 11, W.C.dim)
    l:SetPoint("TOPLEFT", 10, -30 - (i - 1) * 15)
    l:SetWidth(iw)
    self.mobStats[i] = l
  end
  self.mobDrop = W.Table(rp, iw, 355, {
    { key = "name", title = "Drop", icon = function(x) return x.id end,
      text = function(x) return ns.Items:Colored(x.id, true) end },
    { key = "rate", title = "Drop %", width = 56, align = "RIGHT", num = true,
      text = function(x) return U.pct(x.rate or 0) end },
    { key = "perKill", title = "Per kill", width = 56, align = "RIGHT", num = true,
      text = function(x) return ("%.2f"):format(x.perKill or 0) end },
    { key = "value", title = "Value/kill", width = 70, align = "RIGHT", num = true,
      text = function(x) return U.money(x.value or 0, true) end },
  }, { sortKey = "value", empty = "" })
  self.mobDrop:SetPoint("TOPLEFT", 10, -110)

  ---------------------------------------------------------------- PICKPOCKET
  local pp = newPage("pick")
  local cardW = (cw - 5 * 8) / 6
  self.ppCards = {}
  local pdefs = {
    { "attempts", "Attempts", W.C.orange }, { "rate", "Success rate", W.C.teal },
    { "coin", "Coin", W.C.gold }, { "items", "Items value", W.C.green },
    { "boxes", "Lockboxes", W.C.purple }, { "ph", "Per hour", W.C.gold },
  }
  for i, d in ipairs(pdefs) do
    local c = W.Card(pp, cardW, 64, d[2], d[3])
    c:SetPoint("TOPLEFT", (i - 1) * (cardW + 8), 0)
    self.ppCards[d[1]] = c
  end

  self.ppNote = W.Label(pp, "Pick pocket a humanoid and FarmSense tracks attempts, coin, items and lockboxes separately.", 11, W.C.muted)
  self.ppNote:SetPoint("TOPLEFT", 0, -72)
  self.ppNote:SetWidth(cw)

  local half = (cw - 8) / 2
  self.ppTargets = W.Table(pp, half, 400, {
    { key = "name", title = "Best targets", text = function(r) return r.name or "?" end },
    { key = "attempts", title = "Attempts", width = 64, align = "RIGHT", num = true,
      text = function(r) return U.number(r.pp and r.pp.attempts or 0) end,
      sort = function(r) return r.pp and (r.pp.attempts or 0) or 0 end },
    { key = "rate", title = "Success", width = 64, align = "RIGHT", num = true,
      text = function(r) return U.pct(r.pp and r.pp.rate or 0) end,
      sort = function(r) return r.pp and (r.pp.rate or 0) or 0 end },
    { key = "vpa", title = "Value/attempt", width = 96, align = "RIGHT", num = true,
      text = function(r) return U.money(r.pp and r.pp.perAttempt or 0, true) end,
      sort = function(r) return r.pp and (r.pp.perAttempt or 0) or 0 end },
  }, { sortKey = "vpa", empty = "No pickpocket targets yet." })
  self.ppTargets:SetPoint("TOPLEFT", 0, -92)

  self.ppItems = W.Table(pp, half, 400, {
    { key = "name", title = "Pickpocketed items", icon = function(r) return r.id end,
      text = function(r) return ns.Items:Colored(r.id, true) end },
    { key = "n", title = "Qty", width = 60, align = "RIGHT", num = true,
      text = function(r) return U.number(r.n or 0) end },
    { key = "value", title = "Value", width = 90, align = "RIGHT", num = true,
      text = function(r) return U.money(r.value or 0, true) end },
  }, { sortKey = "value", empty = "Nothing pickpocketed in this period." })
  self.ppItems:SetPoint("TOPLEFT", half + 8, -92)

  ---------------------------------------------------------------- GATHERING
  local gp = newPage("gather")
  local gcardW = (cw - 3 * 8) / 4
  self.gCards = {}
  local gdefs = {
    { "nodes", "Nodes gathered", W.C.green }, { "mining", "Mining", W.C.orange },
    { "herb", "Herbs", W.C.green }, { "fish", "Fishing", W.C.blue },
  }
  for i, d in ipairs(gdefs) do
    local c = W.Card(gp, gcardW, 64, d[2], d[3])
    c:SetPoint("TOPLEFT", (i - 1) * (gcardW + 8), 0)
    self.gCards[d[1]] = c
  end

  self.gatherTbl = W.Table(gp, 470, 424, {
    { key = "name", title = "Node", text = function(r) return r.name or "?" end },
    { key = "kind", title = "Kind", width = 70, text = function(r) return r.kind or "-" end },
    { key = "n", title = "Gathered", width = 70, align = "RIGHT", num = true,
      text = function(r) return U.number(r.n or 0) end },
    { key = "perNode", title = "Value/node", width = 90, align = "RIGHT", num = true,
      text = function(r) return U.money(r.perNode or 0, true) end },
    { key = "value", title = "Total value", width = 90, align = "RIGHT", num = true,
      text = function(r) return U.money(r.value or 0, true) end },
  }, { sortKey = "value", empty = "Gather a node and it shows up here.",
       keyOf = function(r) return r.name end,
       onClick = function(r) self:ShowNode(r) end })
  self.gatherTbl:SetPoint("TOPLEFT", 0, -72)

  local gp2 = W.Panel(gp, cw - 478, 424, W.C.panel, W.C.border)
  gp2:SetPoint("TOPLEFT", 478, -72)
  local giw = cw - 498
  self.nodeTitle = W.Label(gp2, "Select a node", 13, W.C.text, "title")
  self.nodeTitle:SetPoint("TOPLEFT", 10, -8)
  self.nodeTitle:SetWidth(giw)
  self.nodeDrop = W.Table(gp2, giw, 380, {
    { key = "name", title = "Drop", icon = function(x) return x.id end,
      text = function(x) return ns.Items:Colored(x.id, true) end },
    { key = "n", title = "Total qty", width = 70, align = "RIGHT", num = true,
      text = function(x) return U.number(x.n or 0) end },
    { key = "perNode", title = "Per node", width = 70, align = "RIGHT", num = true,
      text = function(x) return ("%.2f"):format(x.perNode or 0) end },
  }, { sortKey = "n", empty = "" })
  self.nodeDrop:SetPoint("TOPLEFT", 10, -30)

  self:ShowTab(lastTab)
end

function P:ShowTab(key)
  if not (self.pages and self.pages[key]) then key = "items" end
  lastTab = key
  for k, f in pairs(self.pages) do
    if k == key then f:Show() else f:Hide() end
  end
  if self.segments then self.segments:Select(key, false) end
end

function P:ShowMob(r)
  self.selMob = r
  if not r then
    self.mobTitle:SetText("Select a mob")
    for i = 1, 5 do self.mobStats[i]:SetText("") end
    self.mobDrop:SetRows({}, false)
    return
  end
  self.mobTitle:SetText(r.name or "?")
  local lines = {
    ("Kills %s"):format(U.number(r.kills or 0)),
    ("Loot windows %s"):format(U.number(r.loots or 0)),
    ("Coin per loot %s"):format(U.money(r.coinPerLoot or 0, true)),
    ("Item value per loot %s"):format(U.money(r.itemPerLoot or 0, true)),
    ("XP per kill %s"):format(U.number(r.xpPerKill or 0)),
  }
  for i = 1, 5 do self.mobStats[i]:SetText(lines[i] or "") end
  local rows = {}
  for _, d in ipairs(r.drops or {}) do
    rows[#rows + 1] = { id = d.id, n = d.n, rate = d.rate, perKill = d.perKill, value = d.value }
  end
  self.mobDrop:SetRows(rows, true)
end

function P:ShowNode(r)
  self.selNode = r
  if not r then
    self.nodeTitle:SetText("Select a node")
    self.nodeDrop:SetRows({}, false)
    return
  end
  self.nodeTitle:SetText(r.name or "?")
  local rows = {}
  local n = r.n or 0
  for id, count in pairs(r.drops or {}) do
    rows[#rows + 1] = { id = id, n = count, perNode = n > 0 and count / n or 0 }
  end
  self.nodeDrop:SetRows(rows, true)
end

function P:Refresh()
  if not self.pages then return end
  local S = ns.Stats
  local opts = Main:Filter()
  local list = S:Sessions(opts)
  local t = S:Totals(list)

  ---------------------------------------------------------------- ITEMS
  self.itemsTbl:SetRows(S:ItemRows(t), true)

  ---------------------------------------------------------------- MOBS
  local mobs = S:Mobs()
  self.mobsTbl:SetRows(mobs, true)
  if self.selMob then
    local found
    for _, m in ipairs(mobs) do
      if m.key == self.selMob.key then found = m break end
    end
    self:ShowMob(found)
  end

  ---------------------------------------------------------------- PICKPOCKET
  local pk = S:Pickpocket(t)
  local attempts = pk.attempts or 0
  self.ppCards.attempts:Set(U.number(attempts), ("%s succeeded"):format(U.number(pk.success or 0)))
  self.ppCards.rate:Set(U.pct(pk.rate or 0), ("%s / %s"):format(U.number(pk.success or 0), U.number(attempts)))
  self.ppCards.coin:Set(U.money(pk.coin or 0, true), ("per attempt %s"):format(U.money(pk.perAttempt or 0, true)))
  self.ppCards.items:Set(U.money(pk.itemValue or 0, true), ("box contents %s"):format(U.money(pk.boxContents or 0, true)))
  self.ppCards.boxes:Set(U.number(pk.boxes or 0), ("%s coin"):format(U.money(pk.boxCoin or 0, true)))
  self.ppCards.ph:Set(U.money(pk.perHour or 0, true), "earned / hour")
  if attempts > 0 then self.ppNote:Hide() else self.ppNote:Show() end

  self.ppTargets:SetRows(S:PickTargets(), true)

  local prow = {}
  for id, count in pairs(t.src and t.src.pickpocket or {}) do
    local unit = ns.Prices:Unit(id)
    prow[#prow + 1] = { id = id, n = count, value = (unit or 0) * count }
  end
  self.ppItems:SetRows(prow, true)

  ---------------------------------------------------------------- GATHERING
  local nodes = S:Nodes()
  local nk = t.nodes or {}
  local totalNodes = 0
  for _, v in pairs(nk) do totalNodes = totalNodes + v end
  self.gCards.nodes:Set(U.number(totalNodes), "")
  self.gCards.mining:Set(U.number(nk.mining or 0), "")
  self.gCards.herb:Set(U.number(nk.herb or 0), "")
  self.gCards.fish:Set(U.number(nk.fish or 0), "")

  self.gatherTbl:SetRows(nodes, true)
  if self.selNode then
    local found
    for _, nd in ipairs(nodes) do
      if nd.name == self.selNode.name then found = nd break end
    end
    self:ShowNode(found)
  end
end

Main:Register("loot", P)