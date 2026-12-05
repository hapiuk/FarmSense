-- FarmSense page: Farms (saved routes, performance, suggestions, sharing).
local ADDON, ns = ...
local C, U, W = ns.Compat, ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Farms & Routes", order = 3, filters = false, live = true,
            subtitle = "Your routes ranked by what they earn at today's prices." }

local KIND = { recorded = "|cfff87171Recorded|r", built = "|cff4ade80Built|r", imported = "|cff62a9faShared|r" }

function P:Build(parent)
  local leftW = 360
  local rightW = Main.CW - leftW - 8

  -- Toolbar.
  local rec = W.Button(parent, "Record new route", 130, 22, function()
    if ns.Tracker:IsRecording() then ns.Tracker:Stop() else ns.Tracker:Start("record") end
  end, "record")
  rec:SetPoint("TOPLEFT", 0, 0)
  self.recBtn = rec
  local imp = W.Button(parent, "Import", 70, 22, function() P:Import() end)
  imp:SetPoint("LEFT", rec, "RIGHT", 6, 0)

  self.list = W.Table(parent, leftW, 262, {
    { key = "name", title = "Farm", text = function(r)
        return (r.farm.fav and "|cffffcc4d*|r " or "") .. r.farm.name end },
    { key = "runs", title = "Runs", width = 38, align = "RIGHT", num = true, text = function(r) return r.runs > 0 and r.runs or "-" end },
    { key = "gph", title = "Gold/h", width = 78, align = "RIGHT", num = true, text = function(r)
        if not r.gph then return "|cff6f7580no runs|r" end
        return (r.sharedOnly and "|cff62a9fa~|r" or "") .. U.money(r.gph, true) end },
    { key = "lift", title = "Prices", width = 48, align = "RIGHT", num = true, text = function(r) return r.lift and U.signedPct(r.lift) or "" end },
  }, { sortKey = "gph", keyOf = function(r) return r.farm.id end, empty = "No farms yet. Record one or import a route.",
       onClick = function(r) P.selected = r.farm.id; P:ShowFarm() end,
       onEnter = function(r, line)
         W.Tip(line, r.farm.name, { { "Zone", r.farm.zone or "?" }, { "Type", KIND[r.farm.kind] or r.farm.kind or "" },
           { "Confidence", r.confidence or "no runs yet" },
           r.lift and ("Its loot is priced " .. U.signedPct(r.lift) .. " against the 30-day average.") or "Prices vs usual: not enough price history yet." })
       end })
  self.list:SetPoint("TOPLEFT", 0, -30)

  local sh = W.Heading(parent, "SUGGESTED FROM YOUR KILLS", "")
  sh:SetWidth(leftW)
  sh:SetPoint("TOPLEFT", 0, -300)
  self.sugNote = sh.note
  self.sugs = W.Table(parent, leftW, Main.CH - 320, {
    { key = "name", title = "Mob", text = function(r) return r.name .. " |cff6f7580" .. (r.zone or "") .. "|r" end },
    { key = "gph", title = "Est. gold/h", width = 84, align = "RIGHT", num = true, text = function(r) return U.money(r.gph, true) end },
    { key = "kills", title = "Kills", width = 44, align = "RIGHT", num = true, sort = function(r) return r.stats.kills end,
      text = function(r) return U.number(r.stats.kills) end },
  }, { sortKey = "gph", empty = "Kill a few mobs (8+) and the best ones for your level appear here.",
       onClick = function(r)
         W.Confirm(("Build a farm loop through the places you killed |cffffffff%s|r?"):format(r.name), function()
           local farm, err = ns.Routes:BuildFrom({ mobs = { r.key } }, r.name .. " loop")
           if farm then P.selected = farm.id; Main:QueueRefresh(); ns:Print("Built \"%s\" with %d points.", farm.name, #farm.points)
           else ns:Print(err or "Could not build a route.") end
         end, "Build route")
       end,
       onEnter = function(r, line)
         local lines = { { "Value per kill", U.money(r.stats.valuePerKill, true) }, { "Kills measured", U.number(r.stats.kills) } }
         if r.xph then lines[#lines + 1] = { "Est. XP/h", U.number(r.xph) } end
         lines[#lines + 1] = r.measuredRate and "Uses your own average kill rate." or "Uses 60 kills/hour until you have more sessions."
         lines[#lines + 1] = "Click to build a route through where you killed them."
         W.Tip(line, r.name, lines)
       end })
  self.sugs:SetPoint("TOPLEFT", 0, -320)

  -- Detail.
  local d = W.Panel(parent, rightW, Main.CH - 30, W.C.panel, W.C.border)
  d:SetPoint("TOPLEFT", leftW + 8, -30)
  self.detail = d
  self.dName = W.Label(d, "", 16, W.C.text, "title")
  self.dName:SetPoint("TOPLEFT", 12, -12)
  self.dName:SetWidth(rightW - 60)
  self.favBtn = W.Button(d, "*", 22, 22, function() if P.selected then ns.Routes:ToggleFav(P.selected) end end, "ghost")
  self.favBtn:SetPoint("TOPRIGHT", -8, -8)
  self.favBtn:SetTip("Favourite", { "Favourites stay at the top of the list." })
  self.dMeta = W.Label(d, "", 11, W.C.dim)
  self.dMeta:SetPoint("TOPLEFT", 12, -34)
  self.dMeta:SetWidth(rightW - 24)

  local cw = (rightW - 24 - 3 * 6) / 4
  self.cards = {}
  for i, def in ipairs({ { "gph", "Gold / hour", W.C.gold }, { "xph", "XP / hour", W.C.teal }, { "runs", "Runs", W.C.blue }, { "loop", "Loop time", W.C.orange } }) do
    local c = W.Card(d, cw, 58, def[2], def[3])
    c:SetPoint("TOPLEFT", 12 + (i - 1) * (cw + 6), -54)
    self.cards[def[1]] = c
  end
  self.dLift = W.Label(d, "", 11, W.C.dim)
  self.dLift:SetPoint("TOPLEFT", 12, -120)
  self.dLift:SetWidth(rightW - 24)
  self.dLift:SetWordWrap(true)

  self.items = W.Table(d, rightW - 24, 196, {
    { key = "name", title = "Loot per hour", icon = function(r) return r.id end, text = function(r) return ns.Items:Colored(r.id, true) end },
    { key = "perHour", title = "Qty/h", width = 52, align = "RIGHT", num = true, text = function(r) return ("%.1f"):format(r.perHour) end },
    { key = "vph", title = "Value/h", width = 80, align = "RIGHT", num = true, text = function(r) return U.money(r.vph, true) end },
    { key = "trend", title = "30d", width = 46, align = "RIGHT", num = true, text = function(r) return r.trend and U.signedPct(r.trend) or "" end },
  }, { sortKey = "vph", empty = "Run this farm to measure what it drops." })
  self.items:SetPoint("TOPLEFT", 12, -152)

  local by = -360
  self.startBtn = W.Button(d, "Start farming", 110, 24, function() P:Start() end, "primary")
  self.startBtn:SetPoint("TOPLEFT", 12, by)
  self.mapBtn = W.Button(d, "Show on map", 92, 24, function()
    if ns.MapDraw:Previewing() == P.selected then ns.MapDraw:ClearPreview() else ns.MapDraw:Preview(P.selected) end
    Main:QueueRefresh()
  end)
  self.mapBtn:SetPoint("LEFT", self.startBtn, "RIGHT", 6, 0)
  self.exportBtn = W.Button(d, "Export", 64, 24, function() P:Export() end)
  self.exportBtn:SetPoint("LEFT", self.mapBtn, "RIGHT", 6, 0)
  self.shopBtn = W.Button(d, "Shopping list", 96, 24, function() P:ShoppingList() end)
  self.shopBtn:SetPoint("LEFT", self.exportBtn, "RIGHT", 6, 0)
  self.shopBtn:SetTip("Auctionator shopping list", { "Creates an Auctionator shopping list of everything this farm drops, so you can check prices in one search." })

  self.renameInput = W.Input(d, 200, 22, "New name")
  self.renameInput:SetPoint("TOPLEFT", 12, by - 34)
  self.renameBtn = W.Button(d, "Rename", 70, 22, function()
    local t = U.trim(P.renameInput:GetText())
    if t ~= "" and P.selected then ns.Routes:Rename(P.selected, t); P.renameInput:SetText("") end
  end)
  self.renameBtn:SetPoint("LEFT", self.renameInput, "RIGHT", 6, 0)
  self.delBtn = W.Button(d, "Delete", 70, 22, function()
    local f = ns.Routes:Get(P.selected)
    if f then W.Confirm(("Delete \"%s\"? Its past sessions are kept."):format(f.name), function() ns.Routes:Delete(f.id); P.selected = nil end, "Delete") end
  end, "danger")
  self.delBtn:SetPoint("TOPRIGHT", -12, by - 34)

  self.dNotes = W.Label(d, "", 11, W.C.muted)
  self.dNotes:SetPoint("TOPLEFT", 12, by - 66)
  self.dNotes:SetWidth(rightW - 24)
  self.dNotes:SetWordWrap(true)

  self.empty = W.Label(d, "Select a farm, record a new route, or build one from the suggestions.", 12, W.C.muted)
  self.empty:SetPoint("CENTER")
  self.detailWidgets = { self.dName, self.favBtn, self.dMeta, self.dLift, self.items, self.startBtn, self.mapBtn,
    self.exportBtn, self.shopBtn, self.renameInput, self.renameBtn, self.delBtn, self.dNotes }
  for _, c in pairs(self.cards) do table.insert(self.detailWidgets, c) end
end

function P:Refresh()
  self.recBtn:SetText(ns.Tracker:IsRecording() and "Stop recording" or "Record new route")
  self.rows = ns.Advisor:Farms()
  self.list:SetRows(self.rows, true)
  if not self.selected and self.rows[1] then self.selected = self.rows[1].farm.id end
  self.list.selected = self.selected
  self.list:Render()
  local sugs = ns.Advisor:Mobs(30)
  self.sugs:SetRows(sugs, true)
  local kph, measured = ns.Advisor:KillRate()
  self.sugNote:SetText(("at %d kills/h%s"):format(kph, measured and "" or " (default)"))
  self:ShowFarm()
end

function P:ShowFarm()
  local f = self.selected and ns.Routes:Get(self.selected)
  for _, w in ipairs(self.detailWidgets) do w:SetShown(f ~= nil) end
  self.empty:SetShown(f == nil)
  if not f then return end
  local row
  for _, r in ipairs(self.rows or {}) do if r.farm.id == f.id then row = r end end
  local st = row and row.stats or ns.Stats:Farm(f.id)
  self.dName:SetText(f.name)
  self.favBtn:SetText(f.fav and "|cffffcc4d*|r" or "*")
  local meta = { KIND[f.kind] or f.kind or "", f.zone or C.MapName(f.map), ("%d points"):format(#(f.points or {})) }
  if f.length and f.length > 0 then meta[#meta + 1] = ("%d yd loop"):format(f.length) end
  if f.levelMin then meta[#meta + 1] = ("level %d%s"):format(f.levelMin, (f.levelMax and f.levelMax ~= f.levelMin) and ("-" .. f.levelMax) or "") end
  if f.share and f.share.author then meta[#meta + 1] = "by " .. f.share.author .. (f.share.version and (" v" .. f.share.version) or "") end
  self.dMeta:SetText(table.concat(meta, "  ·  "))

  local hasRuns = st.runs > 0 and st.sec > 0
  if hasRuns then
    self.cards.gph:Set(U.money(st.gph, true), st.histGph and ("was " .. U.money(st.histGph, true) .. " at the time") or "")
    self.cards.xph:Set(U.number(st.xph), ("%s kills/h"):format(U.number(st.kph)))
    self.cards.runs:Set(tostring(st.runs), U.duration(st.sec) .. " total")
    self.cards.loop:Set(st.loopSec and U.duration(st.loopSec) or "-", st.loops > 0 and (st.loops .. " loops") or "no loops counted")
  elseif f.shared and f.shared.gph then
    self.cards.gph:Set("~" .. U.money(f.shared.gph, true), "shared by the author")
    self.cards.xph:Set(f.shared.xph and ("~" .. U.number(f.shared.xph)) or "-", "shared")
    self.cards.runs:Set("0", (f.shared.runs or 0) .. " runs by author")
    self.cards.loop:Set(f.shared.loop and U.duration(f.shared.loop) or "-", "")
  else
    for _, c in pairs(self.cards) do c:Set("-", "no runs yet") end
  end
  if row and row.lift then
    local drv = row.driver and (" Biggest mover: " .. ns.Items:Colored(row.driver, true) .. ".") or ""
    self.dLift:SetText(("What this farm drops is priced %s against its 30-day average.%s"):format(U.signedPct(row.lift), drv))
  elseif hasRuns then
    self.dLift:SetText("Not enough price history yet to compare today's prices with usual. Scan the auction house with Auctionator now and then.")
  else
    self.dLift:SetText("Start farming this route to measure it. FarmSense times your loops and values everything you pick up.")
  end
  local rows = {}
  local hours = math.max(st.sec, 60) / 3600
  for id, n in pairs(st.items or {}) do
    local unit = ns.Prices:Unit(id)
    local t = ns.Prices:Trend(id)
    rows[#rows + 1] = { id = id, perHour = n / hours, vph = unit * n / hours, trend = t and (t.n30 or 0) >= 3 and t.change30 or nil }
  end
  self.items:SetRows(rows, true)
  local active = ns.Tracker:IsFarming() and ns.Tracker:Seg().farm == f.id
  self.startBtn:SetText(active and "Stop farming" or "Start farming")
  self.startBtn:SetEnabled(not ns.Tracker:IsRecording())
  self.mapBtn:SetText(ns.MapDraw:Previewing() == f.id and "Hide map" or "Show on map")
  self.shopBtn:SetEnabled(ns.Prices:HasAuctionator() and next(st.items or {}) ~= nil)
  self.dNotes:SetText(f.notes or "")
end

function P:Start()
  local f = ns.Routes:Get(self.selected)
  if not f then return end
  local T = ns.Tracker
  if T:IsFarming() and T:Seg().farm == f.id then T:Stop()
  else
    ns.db.settings.lastFarm = f.id
    T:Start("farm", { farm = f.id, name = f.name })
  end
  Main:QueueRefresh()
end

function P:Export()
  local text, err = ns.Sharing:Export(self.selected)
  if not text then ns:Print(err); return end
  W.TextDialog("Export route", text, nil, nil, "Press Ctrl+C to copy, then paste it to a friend. They import it from Farms > Import.")
end

function P:Import()
  local dlg
  dlg = W.TextDialog("Import route", "", function(text)
    local farm, err = ns.Sharing:Parse(text)
    if not farm then dlg.status:SetText("|cfff87171" .. err .. "|r"); return end
    local saved, how, existing = ns.Sharing:Import(farm, false)
    if how == "exists" then
      if (farm.share.version or 0) > (existing.share.version or 0) then
        W.Confirm(("You already have \"%s\" (v%d). Update it to v%d? Your name for it is kept."):format(existing.name, existing.share.version or 0, farm.share.version),
          function() ns.Sharing:Import(farm, true); P.selected = existing.id; dlg:Hide(); Main:QueueRefresh() end, "Update")
      else
        dlg.status:SetText("You already have this version (or a newer one).")
      end
      return
    end
    P.selected = saved.id
    dlg:Hide()
    ns:Print("Imported \"%s\".", saved.name)
    Main:QueueRefresh()
  end, "Import", "Paste a FarmSense route below (it starts with FARMSENSE-ROUTE).")
end

function P:ShoppingList()
  local f = ns.Routes:Get(self.selected)
  if not f then return end
  local st = ns.Stats:Farm(f.id)
  local ids = {}
  for id in pairs(st.items or {}) do if not ns.Items:Get(id).soulbound then ids[#ids + 1] = id end end
  local ok, err = ns.Prices:MakeShoppingList("FarmSense: " .. f.name, ids)
  if ok then ns:Print("Created Auctionator shopping list \"FarmSense: %s\".", f.name) else ns:Print("Could not create the list: %s", tostring(err)) end
end

Main:Register("farms", P)
