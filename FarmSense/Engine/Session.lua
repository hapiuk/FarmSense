-- FarmSense: farming session tracking.
--
-- XP comes from UnitXP deltas. Kills come from UNIT_DIED and from a creature
-- loot window that was not already counted as a kill. Loot comes from the loot
-- window. Cash comes from PLAYER_MONEY deltas; vendor/market item values are
-- estimates and are never added to the cash ledger.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local S = {
  active = false, paused = false, data = nil,
  lastXP = 0, lastMaxXP = 0, lastLevel = 1, lastMoney = 0,
  merchantOpen = false, mailOpen = false,
  lastKillAt = 0, lastKillNpcID = nil, lastKillGUID = nil,
  valuesDirty = false,
}
ns.Session = S

local function now() return U.now() end

local function newData(farm)
  local p = ns:GetPlayer()
  local farmName = farm and farm.name or "Free farming"
  return {
    id = tostring(now()) .. "-" .. tostring(math.random(1000, 9999)),
    charKey = ns.DB:GetCharKey(),
    charName = p.name, charRealm = p.realm, className = p.className,
    farmID = farm and farm.id or nil,
    farmName = farmName,
    map = farm and farm.map or p.mapID,
    zone = farm and farm.zone or p.zone,
    subzone = p.subzone,
    routeID = farm and ("generated:" .. farm.id) or nil,
    routeName = farm and ((farm.name or "Farm") .. " loop") or nil,
    startedAt = now(), endedAt = nil, lastSeen = now(),
    pausedTotal = 0, pausedAt = nil, offlineSeconds = 0,
    startMoney = C.GetMoney(), money = C.GetMoney(),
    startLevel = p.level, lastLevel = p.level, levels = 0,
    startXP = C.GetXP(), lastXP = C.GetXP(), lastMaxXP = C.GetXPMax(),
    xpGained = 0, killXP = 0, xpSamples = 0,
    kills = 0, loots = 0, lootWindows = 0, coinLoot = 0,
    items = {}, itemCount = 0, recentLoot = {},
    vendorValue = 0, marketValue = 0, bestValue = 0,
    cashDelta = 0, vendorSales = 0, mailSales = 0, mailGold = 0, purchases = 0, otherCash = 0,
    killsByMob = {},
    quality = "OBSERVED",
  }
end

function S:Init()
  self.active, self.paused, self.data = false, false, nil
  self.lastMoney, self.lastXP, self.lastMaxXP, self.lastLevel = C.GetMoney(), C.GetXP(), C.GetXPMax(), C.GetLevel()
  self.merchantOpen, self.mailOpen = false, false
  -- The active session is restored on PLAYER_LOGIN; keep it on disk until then.
end

function S:Restore()
  local saved = ns.char.activeSession
  if type(saved) ~= "table" or not saved.startedAt then
    -- No session belongs to this character. Clear any in-memory session left
    -- by the previous character when the client switched without reloading.
    self.active, self.paused, self.data = false, false, nil
    self.lastMoney, self.lastXP, self.lastMaxXP, self.lastLevel = C.GetMoney(), C.GetXP(), C.GetXPMax(), C.GetLevel()
    return false
  end
  self.data = saved
  self.active = true
  self.paused = false
  local gap = math.max(0, now() - (tonumber(saved.lastSeen) or now()))
  saved.offlineSeconds = (tonumber(saved.offlineSeconds) or 0) + gap
  saved.lastSeen = now()
  saved.endedAt = nil
  saved.pausedAt = nil
  self.lastMoney = C.GetMoney(); saved.money = self.lastMoney
  self.lastXP = C.GetXP(); saved.lastXP = self.lastXP
  self.lastMaxXP = C.GetXPMax(); saved.lastMaxXP = self.lastMaxXP
  self.lastLevel = C.GetLevel(); saved.lastLevel = self.lastLevel
  if ns.db.settings.autoAdvance ~= false then
    -- no movement: only the navigation target may be re-established by the UI
  end
  ns:Print(("Recovered active session: %s (%.0fs offline excluded)."):format(saved.farmName or "farm", gap))
  ns:Emit("SESSION_UPDATED")
  return true
end

function S:Start(farmID, opts)
  opts = opts or {}
  local farm = farmID and ns.Farms:Get(farmID) or nil
  if self.active then self:Stop(true) end
  if ns.CurrentRates then ns.CurrentRates:Stop() end
  local data = newData(farm)
  if opts.routeID ~= nil then data.routeID = opts.routeID end
  if opts.routeName ~= nil then data.routeName = opts.routeName end
  self.data, self.active, self.paused = data, true, false
  self.lastMoney, self.lastXP, self.lastMaxXP, self.lastLevel = data.startMoney, data.startXP, data.lastMaxXP, data.startLevel
  self.lastKillAt, self.lastKillNpcID, self.lastKillGUID = 0, nil, nil
  self.merchantOpen, self.mailOpen = false, false
  ns.char.activeSession = data
  if farm then ns.char.lastFarmID = farm.id end
  ns.db.settings.lastFarmID = farm and farm.id or nil
  ns:Emit("SESSION_STARTED", data)
  if ns.Journal then ns.Journal:Add("session", "Started " .. tostring(data.farmName), { map = data.map }) end
  ns:Print(("Session started: %s"):format(data.farmName))
  return data
end

function S:Stop(silent)
  if not self.active or not self.data then return false end
  local d = self.data
  self:Recalc()
  d.endedAt = now()
  d.lastSeen = d.endedAt
  d.seconds = self:Elapsed()
  d.completedLoops = ns.Navigation and ns.Navigation:GetCompletedLoops() or 0
  d.fullLoop = (d.completedLoops or 0) >= 1
  local compact = self:Compact(d)
  local seconds = d.seconds or 0
  if seconds > 0 then
    ns.char.lastRates = {
      at = now, seconds = seconds,
      goldPerHour = ((d.cashDelta or 0) + (d.bestValue or 0)) * 3600 / seconds,
      xpPerHour = (d.xpGained or 0) * 3600 / seconds,
      cash = d.cashDelta or 0, best = d.bestValue or 0,
      xp = d.xpGained or 0, level = d.lastLevel or C.GetLevel(),
      xpNow = C.GetXP(), xpMax = C.GetXPMax(),
    }
  end
  table.insert(ns.char.sessions, d)
  while #ns.char.sessions > 100 do table.remove(ns.char.sessions, 1) end
  table.insert(ns.db.history, compact)
  local maxSessions = tonumber(ns.db.settings.maxSessions) or 500
  while #ns.db.history > maxSessions do table.remove(ns.db.history, 1) end
  self:UpdateAggregates(d)
  ns.char.activeSession = nil
  self.active, self.paused, self.data = false, false, nil
  -- A stopped farm must not leave navigation guidance or map pins behind.
  if ns.Navigation and ns.Navigation:IsActive() then ns.Navigation:Stop(true) end
  if ns.CurrentRates then ns.CurrentRates:Start() end
  if ns.Characters then ns.Characters:UpdateCurrent() end
  ns:Emit("SESSION_ENDED", compact)
  if ns.Journal then ns.Journal:Add("session", ("Stopped %s · %s XP · %s cash"):format(d.farmName or "farm", U.fmtNumber(d.xpGained or 0), U.fmtMoney(d.cashDelta or 0)), { map = d.map }) end
  ns:Emit("SESSION_UPDATED")
  if not silent then
    ns:Print(("Session stopped: %s · %s · %s XP · %s cash"):format(
      d.farmName or "farm", U.fmtDuration(d.seconds or 0), U.fmtNumber(d.xpGained or 0), U.fmtMoney(d.cashDelta or 0)))
  end
  return true
end

function S:Compact(d)
  local mats = {}
  for id, n in pairs(d.items or {}) do mats[#mats + 1] = { id = id, count = n } end
  table.sort(mats, function(a, b) return (a.count or 0) > (b.count or 0) end)
  while #mats > 20 do table.remove(mats) end
  return {
    id = d.id, charKey = d.charKey, charName = d.charName, charRealm = d.charRealm,
    farmID = d.farmID, farmName = d.farmName, map = d.map, zone = d.zone,
    routeID = d.routeID, routeName = d.routeName, subzone = d.subzone,
    startedAt = d.startedAt, endedAt = d.endedAt, seconds = d.seconds,
    completedLoops = d.completedLoops or 0, fullLoop = d.fullLoop == true,
    kills = d.kills, xp = d.xpGained, levels = d.levels,
    vendor = d.vendorValue, market = d.marketValue, marketNet = d.marketNetValue, best = d.bestValue,
    cash = d.cashDelta, mailGold = d.mailGold, coinLoot = d.coinLoot, loots = d.lootWindows or d.loots, itemCount = d.itemCount,
    materials = mats, quality = "OBSERVED",
    fullLoop = d.fullLoop == true, completedLoops = d.completedLoops or 0,
  }
end

function S:UpdateAggregates(d)
  local char = ns.char
  local t = char.totals
  t.sessions = (t.sessions or 0) + 1
  t.seconds = (t.seconds or 0) + (d.seconds or 0)
  t.kills = (t.kills or 0) + (d.kills or 0)
  t.xp = (t.xp or 0) + (d.xpGained or 0)
  t.vendor = (t.vendor or 0) + (d.vendorValue or 0)
  t.market = (t.market or 0) + (d.marketValue or 0)
  t.cash = (t.cash or 0) + (d.cashDelta or 0)
  local key = d.farmID or "free"
  local st = char.stats[key]
  if type(st) ~= "table" then st = { sessions = 0, seconds = 0, kills = 0, xp = 0, vendor = 0, market = 0, cash = 0 }; char.stats[key] = st end
  st.sessions = (st.sessions or 0) + 1
  st.seconds = (st.seconds or 0) + (d.seconds or 0)
  st.kills = (st.kills or 0) + (d.kills or 0)
  st.xp = (st.xp or 0) + (d.xpGained or 0)
  st.vendor = (st.vendor or 0) + (d.vendorValue or 0)
  st.market = (st.market or 0) + (d.marketValue or 0)
  st.cash = (st.cash or 0) + (d.cashDelta or 0)
  st.farmName = d.farmName
  st.lastAt = d.endedAt
end

function S:Pause()
  if not self.active or self.paused then return false end
  self.paused = true
  self.data.pausedAt = now()
  self.data.lastSeen = now()
  ns:Emit("SESSION_UPDATED")
  ns:Print("Session paused.")
  return true
end

function S:Resume()
  if not self.active or not self.paused then return false end
  local d = self.data
  if d.pausedAt then d.pausedTotal = (d.pausedTotal or 0) + math.max(0, now() - d.pausedAt) end
  d.pausedAt = nil
  self.paused = false
  self.lastMoney = C.GetMoney(); d.money = self.lastMoney
  self.lastXP = C.GetXP(); d.lastXP = self.lastXP
  self.lastMaxXP = C.GetXPMax(); d.lastMaxXP = self.lastMaxXP
  self.lastLevel = C.GetLevel(); d.lastLevel = self.lastLevel
  d.lastSeen = now()
  ns:Emit("SESSION_UPDATED")
  ns:Print("Session resumed.")
  return true
end

function S:TogglePause()
  if not self.active then return self:Start(ns.db.settings.lastFarmID) end
  if self.paused then return self:Resume() end
  return self:Pause()
end

function S:Elapsed()
  local d = self.data
  if not d then return 0 end
  local endAt = d.endedAt or (self.paused and d.pausedAt) or now()
  local paused = (tonumber(d.pausedTotal) or 0) + (tonumber(d.offlineSeconds) or 0)
  return math.max(0, endAt - (tonumber(d.startedAt) or endAt) - paused)
end

function S:Recalc()
  local d = self.data
  if not d then return end
  local v = ns.Valuation:ValueItems(d.items, true)
  d.vendorValue, d.marketValue, d.marketNetValue, d.bestValue = v.vendor, v.market, v.netMarket, v.best
  d.itemCount = v.count
  self.valuesDirty = false
end

function S:MarkDirty() self.valuesDirty = true end

function S:AddLoot(itemID, count, source, name)
  local d = self.data
  itemID = tonumber(itemID); count = U.safeNum(count) or 0
  if not d or not itemID or count <= 0 then return end
  d.items[itemID] = (d.items[itemID] or 0) + count
  d.itemCount = (d.itemCount or 0) + count
  d.lastLootAt = now()
  table.insert(d.recentLoot, 1, {
    id = itemID, count = count, name = name or C.GetItemName(itemID),
    source = source or "loot", at = now(),
  })
  while #d.recentLoot > 8 do table.remove(d.recentLoot) end
  self:MarkDirty()
  ns:Emit("SESSION_LOOT", itemID, count, source)
end

function S:RecordLootWindow()
  if not self.active or not self.data then return end
  self.data.loots = (self.data.loots or 0) + 1
  self.data.lootWindows = (self.data.lootWindows or 0) + 1
end

function S:AddCoin(copper, source)
  local d = self.data
  copper = U.safeNum(copper) or 0
  if not d or copper <= 0 then return end
  d.coinLoot = (d.coinLoot or 0) + copper
  table.insert(d.recentLoot, 1, { coin = copper, source = source or "coin", at = now() })
  while #d.recentLoot > 8 do table.remove(d.recentLoot) end
  ns:Emit("SESSION_LOOT", nil, nil, "coin")
end

function S:RecordKill(npcID, name, map, x, y, guid)
  if not self.active or not self.data then return end
  local d = self.data
  d.kills = (d.kills or 0) + 1
  d.lastKillAt = now()
  if npcID then
    d.killsByMob[npcID] = (d.killsByMob[npcID] or 0) + 1
    self.lastKillNpcID = npcID
    self.lastKillAt = now()
  else
    self.lastKillNpcID = nil
  end
  ns:Emit("SESSION_UPDATED")
end

function S:OnXPChanged()
  if not self.active or not self.data or self.paused then return end
  local d = self.data
  local xp, maxXP, level = C.GetXP(), C.GetXPMax(), C.GetLevel()
  local delta = 0
  if level > (self.lastLevel or level) then
    local remaining = math.max(0, (self.lastMaxXP or 0) - (self.lastXP or 0))
    delta = remaining + xp
    d.levels = (d.levels or 0) + (level - self.lastLevel)
  elseif xp >= (self.lastXP or 0) then
    delta = xp - (self.lastXP or 0)
  end
  if delta > 0 then
    d.xpGained = (d.xpGained or 0) + delta
    d.killXP = (d.killXP or 0) + delta
    d.xpSamples = (d.xpSamples or 0) + 1
    -- Attribute XP to the last kill only within a short window; this is an
    -- observation, not a claim that every point came from that mob.
    if self.lastKillNpcID and (now() - (self.lastKillAt or 0)) <= 10 then
      if ns.Observed then ns.Observed:RecordXP(self.lastKillNpcID, delta) end
    end
    ns:Emit("SESSION_UPDATED")
  end
  self.lastXP, self.lastMaxXP, self.lastLevel = xp, maxXP, level
  d.lastXP, d.lastMaxXP, d.lastLevel = xp, maxXP, level
end

function S:OnLevelUp(level)
  if not self.active or not self.data then return end
  -- Do not move the XP baseline here: PLAYER_LEVEL_UP can arrive before the
  -- XP update. OnXPChanged detects the level change and adds the remaining XP
  -- from the old level plus the new level's progress.
  self.pendingLevel = tonumber(level) or C.GetLevel()
  ns:Emit("SESSION_UPDATED")
  if C_Timer and C_Timer.After then
    C_Timer.After(0.5, function() if S.active then S:OnXPChanged() end end)
  end
end

function S:OnMoneyChanged()
  local money = C.GetMoney()
  local delta = money - (self.lastMoney or money)
  self.lastMoney = money
  -- Mailbox gold is actual cash, but it is not farming income: auction
  -- proceeds, player gifts and COD all arrive this way. Log it for Actual
  -- sales and keep it out of session cash/GPH (and the live current rate).
  local mail = self.mailOpen and delta ~= 0
  local vendor = self.merchantOpen and delta ~= 0
  if ns.Finance then
    if mail then ns.Finance:RecordMailGold(delta)
    elseif vendor then ns.Finance:RecordVendorGold(delta) end
  end
  if not self.active or not self.data then return end
  local d = self.data
  d.money = money
  if mail then
    d.mailGold = (d.mailGold or 0) + delta
  else
    d.cashDelta = (d.cashDelta or 0) + delta
    if vendor then
      if delta > 0 then d.vendorSales = (d.vendorSales or 0) + delta
      else d.purchases = (d.purchases or 0) + (-delta) end
    elseif delta > 0 then
      d.otherCash = (d.otherCash or 0) + delta
    elseif delta < 0 then
      d.purchases = (d.purchases or 0) + (-delta)
    end
  end
  ns:Emit("SESSION_UPDATED")
end

function S:OnEnteringWorld()
  if not self.active or not self.data then
    self.lastMoney, self.lastXP, self.lastMaxXP, self.lastLevel = C.GetMoney(), C.GetXP(), C.GetXPMax(), C.GetLevel()
    return
  end
  local d = self.data
  local gap = math.max(0, now() - (tonumber(d.lastSeen) or now()))
  if gap > 5 then d.offlineSeconds = (tonumber(d.offlineSeconds) or 0) + gap end
  d.lastSeen = now()
  self.lastMoney, self.lastXP, self.lastMaxXP, self.lastLevel = C.GetMoney(), C.GetXP(), C.GetXPMax(), C.GetLevel()
  d.money, d.lastXP, d.lastMaxXP, d.lastLevel = self.lastMoney, self.lastXP, self.lastMaxXP, self.lastLevel
  ns:Emit("SESSION_UPDATED")
end

function S:Persist()
  if self.data then self.data.lastSeen = now() end
  ns.char.activeSession = self.active and self.data or nil
end

function S:GetStats()
  local d = self.data
  if not d then return nil end
  if self.valuesDirty then self:Recalc() end
  local secs = self:Elapsed()
  local function perHour(v) return secs > 0 and (v or 0) * 3600 / secs or 0 end
  local auctionator = ns.db.settings.useAuctionator ~= false and ns.Auctionator and ns.Auctionator.available and (d.marketValue or 0) > 0
  return {
    active = self.active, paused = self.paused, data = d,
    seconds = secs, xp = d.xpGained or 0, kills = d.kills or 0,
    xpPerHour = perHour(d.xpGained), killsPerHour = perHour(d.kills),
    goldPerHour = perHour((d.cashDelta or 0) + (d.bestValue or 0)),
    vendor = d.vendorValue or 0, market = d.marketValue or 0, marketNet = d.marketNetValue or 0, best = d.bestValue or 0,
    vendorPerHour = perHour(d.vendorValue), cash = d.cashDelta or 0,
    cashPerHour = perHour(d.cashDelta), items = d.items, itemCount = d.itemCount or 0,
    loots = d.lootWindows or d.loots or 0, coinLoot = d.coinLoot or 0,
    useAuctionator = auctionator and true or false,
    displayValue = auctionator and (d.marketValue or 0) or (d.vendorValue or 0),
    quality = "OBSERVED",
  }
end

function S:GetLastRates()
  if ns.char and ns.char.lastRates then return ns.char.lastRates end
  local key = ns.DB:GetCharKey()
  for i = #(ns.db.history or {}), 1, -1 do
    local s = ns.db.history[i]
    if s.charKey == key and (s.seconds or 0) > 0 then
      return {
        at = s.endedAt, seconds = s.seconds,
        goldPerHour = ((s.cash or 0) + (s.best or s.vendor or 0)) * 3600 / s.seconds,
        xpPerHour = (s.xp or 0) * 3600 / s.seconds,
        cash = s.cash or 0, best = s.best or s.vendor or 0, xp = s.xp or 0,
        level = s.level, xpNow = C.GetXP(), xpMax = C.GetXPMax(), inferred = true,
      }
    end
  end
  return nil
end

-- Two different rate views:
--   farming: completed-loop sessions only, so an AFK/partial session does not
--            destroy the rate the player actually farms at;
--   general: every recorded session, useful as an always-on baseline.
-- Both use cash + estimated loot value over total recorded time.
local function historyRates(history, completedOnly, charKey)
  local seconds, value, xp, runs = 0, 0, 0, 0
  for _, h in ipairs(history or {}) do
    local complete = h.fullLoop == true or (tonumber(h.completedLoops) or 0) > 0
    if (not charKey or h.charKey == charKey) and (not completedOnly or complete) then
      seconds = seconds + (tonumber(h.seconds) or 0)
      value = value + (tonumber(h.cash) or 0) + (tonumber(h.best) or tonumber(h.vendor) or 0)
      xp = xp + (tonumber(h.xp) or 0)
      runs = runs + 1
    end
  end
  local hours = seconds / 3600
  return {
    seconds = seconds, runs = runs,
    goldPerHour = hours > 0 and value / hours or 0,
    xpPerHour = hours > 0 and xp / hours or 0,
    value = value, xp = xp,
  }
end

function S:GetFarmingRates(charKey)
  local out = historyRates(ns.db.history or {}, true, charKey)
  out.source = "farming"
  return out
end

function S:GetGeneralRates(charKey)
  local out = historyRates(ns.db.history or {}, false, charKey)
  out.source = "general"
  return out
end

function S:GetActive() return self.active end
function S:GetData() return self.data end
