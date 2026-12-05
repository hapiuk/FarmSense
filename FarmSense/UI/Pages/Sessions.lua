local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Sessions", order = 2, filters = true, live = true,
            subtitle = "Every run, including automatic ones while you just play." }

local filterKind = "all"

local FILTERS = {
  { key = "all",  label = "All" },
  { key = "farm", label = "Farming" },
  { key = "auto", label = "Automatic" },
}

local COLUMNS = {
  { key = "start", title = "When", width = 92,
    text = function(r) return r.live and "|cff4ade80Now|r" or date("%d %b %H:%M", r.start or 0) end,
    sort = function(r) return r.start or 0 end },
  { key = "kind", title = "Type", width = 70,
    text = function(r) return Main.KIND[r.kind] or r.kind or "" end,
    sort = function(r) return r.kind or "" end },
  { key = "char", title = "Character", width = 90,
    text = function(r) return Main:CharName(r.char) end,
    sort = function(r) return r.char or "" end },
  { key = "zone", title = "Where",
    text = function(r) return r.name or r.zone or "|cff6f7580-|r" end,
    sort = function(r) return r.name or r.zone or "" end },
  { key = "sec", title = "Time", width = 58, align = "RIGHT", num = true,
    text = function(r) return U.duration(r.rates.sec or r.sec or 0) end,
    sort = function(r) return r.rates.sec or r.sec or 0 end },
  { key = "gph", title = "Gold/h", width = 82, align = "RIGHT", num = true,
    text = function(r) return U.money(r.rates.gph or 0, true) end,
    sort = function(r) return r.rates.gph or 0 end },
  { key = "xph", title = "XP/h", width = 64, align = "RIGHT", num = true,
    text = function(r) return U.number(r.rates.xph or 0) end,
    sort = function(r) return r.rates.xph or 0 end },
  { key = "kills", title = "Kills", width = 52, align = "RIGHT", num = true,
    text = function(r) return U.number(r.kills or 0) end,
    sort = function(r) return r.kills or 0 end },
  { key = "earned", title = "Earned", width = 92, align = "RIGHT", num = true,
    text = function(r) return U.money(r.rates.earned or 0, true) end,
    sort = function(r) return r.rates.earned or 0 end },
}

local ITEM_COLUMNS = {
  { key = "name", title = "Items", icon = function(r) return r.id end,
    text = function(r) return ns.Items:Colored(r.id, true) end,
    sort = function(r) return ns.Items:Name(r.id) or "" end },
  { key = "n", title = "Qty", width = 44, align = "RIGHT", num = true,
    text = function(r) return U.number(r.n) end,
    sort = function(r) return r.n end },
  { key = "source", title = "Source", width = 86,
    text = function(r) return r.source end,
    sort = function(r) return r.source end },
  { key = "value", title = "Value", width = 84, align = "RIGHT", num = true,
    text = function(r) return U.money(r.value, true) end,
    sort = function(r) return r.value end },
}

local MOB_COLUMNS = {
  { key = "name", title = "Mobs killed",
    text = function(r) return r.name end,
    sort = function(r) return r.name end },
  { key = "kills", title = "Kills", width = 52, align = "RIGHT", num = true,
    text = function(r) return U.number(r.kills) end,
    sort = function(r) return r.kills end },
  { key = "vpk", title = "Value/kill", width = 92, align = "RIGHT", num = true,
    text = function(r) return U.money(r.vpk, true) end,
    sort = function(r) return r.vpk end },
}

function P:Build(parent)
  local cw = Main.CW

  self.seg = W.Segments(parent, FILTERS, function(k)
    filterKind = k
    Main:QueueRefresh()
  end, 22)
  self.seg:SetPoint("TOPLEFT", 0, 0)
  self.seg:Select(filterKind, false)

  self.table = W.Table(parent, cw, 220, COLUMNS, {
    sortKey = "start", sortDesc = true,
    empty = "No sessions in this period.",
    keyOf = function(r) return r.id end,
    onClick = function(r)
      self.selectedId = r and r.id
      Main:QueueRefresh()
    end,
  })
  self.table:SetPoint("TOPLEFT", 0, -32)

  -- Detail: five cards.
  local cardW = (cw - 4 * 8) / 5
  self.cards = {}
  local defs = {
    { "earned", "Earned", W.C.gold },
    { "gph", "Gold/hour", W.C.gold },
    { "xph", "XP/hour", W.C.teal },
    { "kills", "Kills", W.C.orange },
    { "pp", "Pickpocket", W.C.purple },
  }
  for i, d in ipairs(defs) do
    local c = W.Card(parent, cardW, 60, d[2], d[3])
    c:SetPoint("TOPLEFT", (i - 1) * (cardW + 8), -260)
    self.cards[d[1]] = c
  end

  self.hint = W.Label(parent, "Select a session to see its loot and kills.", 12, W.C.muted)
  self.hint:SetPoint("TOPLEFT", 0, -268)
  self.hint:SetWidth(cw)

  local half = (cw - 8) / 2
  self.items = W.Table(parent, half, 140, ITEM_COLUMNS, {
    sortKey = "value", sortDesc = true, empty = "No items in this session.",
  })
  self.items:SetPoint("TOPLEFT", 0, -332)

  self.mobs = W.Table(parent, half, 140, MOB_COLUMNS, {
    sortKey = "kills", sortDesc = true, empty = "No kills in this session.",
  })
  self.mobs:SetPoint("TOPLEFT", half + 8, -332)

  self.delete = W.Button(parent, "Delete session", 130, 22, function() self:DeleteSelected() end, "danger")
  self.delete:SetPoint("TOPRIGHT", 0, -480)
end

function P:DeleteSelected()
  local id = self.selectedId
  if not id then return end
  local rec
  for _, s in ipairs(ns.db.sessions or {}) do
    if s.id == id then rec = s; break end
  end
  if not rec or rec.live then return end
  W.Confirm("Delete this session? Its loot and kills will be removed.", function()
    local list = ns.db.sessions
    if not list then return end
    for i = #list, 1, -1 do
      if list[i].id == id then table.remove(list, i) end
    end
    self.selectedId = nil
    Main:QueueRefresh()
  end, "Delete")
end

function P:Refresh()
  local S = ns.Stats
  local opts = Main:Filter() or {}
  local kinds
  if filterKind == "farm" then
    kinds = { farm = true, record = true }
  elseif filterKind == "auto" then
    kinds = { live = true }
  else
    kinds = { live = true, farm = true, record = true }
  end
  opts.kinds = kinds
  opts.includeLive = true

  local list = S:Sessions(opts) or {}
  local rows = {}
  for _, r in ipairs(list) do
    local rates = ns.Tracker:RatesOf(r) or {}
    rows[#rows + 1] = {
      id = r.id, rec = r, start = r.start or 0, kind = r.kind, char = r.char,
      live = r.live, name = r.name, zone = r.zone, sec = r.sec, kills = r.kills or 0,
      rates = rates,
    }
  end
  self.table:SetRows(rows, true)

  local sel
  if self.selectedId then
    for _, row in ipairs(rows) do
      if row.id == self.selectedId then sel = row; break end
    end
  end
  if not sel then self.selectedId = nil end

  local show = sel ~= nil
  for _, c in pairs(self.cards) do
    if show then c:Show() else c:Hide() end
  end
  if show then
    self.items:Show()
    self.mobs:Show()
    self.delete:Show()
  else
    self.items:Hide()
    self.mobs:Hide()
    self.delete:Hide()
  end
  self.hint:SetShown(not show)

  if not show then return end

  local r = sel.rec
  local rates = sel.rates

  self.cards.earned:Set(U.money(rates.earned or 0, true), U.duration(rates.sec or r.sec or 0))
  self.cards.gph:Set(U.money(rates.gph or 0, true), "per hour")
  self.cards.xph:Set(U.number(rates.xph or 0), "per hour")
  self.cards.kills:Set(U.number(r.kills or 0), ("%s / hour"):format(U.number(rates.kph or 0)))

  local ppA = r.ppA or 0
  if ppA > 0 then
    local ppS = r.ppS or 0
    self.cards.pp:Set(("%s / %s"):format(U.number(ppS), U.number(ppA)), U.pct(ppS / ppA))
  else
    self.cards.pp:Set("-", "")
  end

  self.delete:SetEnabled(not r.live)

  -- Work out which source each item came from.
  local sourceOf = {}
  for src, map in pairs(r.src or {}) do
    if type(map) == "table" then
      for id in pairs(map) do
        if not sourceOf[id] then sourceOf[id] = src end
      end
    end
  end

  local itemRows = {}
  for id, n in pairs(r.items or {}) do
    local src = sourceOf[id] or "mob"
    local unit = ns.Prices:Unit(id)
    local value = (unit or 0) * n
    itemRows[#itemRows + 1] = {
      id = id, n = n, value = value,
      source = ns.Loot.SOURCES[src] or "Mobs",
    }
  end
  self.items:SetRows(itemRows, true)

  local mobRows = {}
  for key, kills in pairs(r.mobs or {}) do
    local info = ns.db.mobs and ns.db.mobs[key]
    local st = ns.Combat and ns.Combat.MobStats and ns.Combat:MobStats(key)
    mobRows[#mobRows + 1] = {
      key = key,
      name = (info and info.name) or tostring(key),
      kills = kills,
      vpk = (st and st.valuePerKill) or 0,
    }
  end
  self.mobs:SetRows(mobRows, true)
end

Main:Register("sessions", P)