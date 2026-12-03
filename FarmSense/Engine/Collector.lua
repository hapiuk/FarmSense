-- FarmSense: loot/kill observation bridge.
--
-- Reads only the loot window and unit events. No combat-log or chat parsing.
-- A slot is counted when it is cleared; if the client auto-loots without
-- firing LOOT_SLOT_CLEARED, the snapshot is counted once at LOOT_CLOSED.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local Col = { snapshot = nil, killSeen = {}, guidInfo = {}, skinUntil = 0, fishingUntil = 0, lastTargetGUID = nil }
ns.Collector = Col

local MONEY_TYPE = (Enum and Enum.LootSlotType and Enum.LootSlotType.Money) or LOOT_SLOT_MONEY or 2
local ITEM_TYPE = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or LOOT_SLOT_ITEM or 1

local function now() return U.now() end
local function clock() return C.GetTime() end

local function npcIDFromGUID(guid)
  if type(guid) ~= "string" then return nil end
  local parts = {}
  for p in guid:gmatch("[^-]+") do parts[#parts + 1] = p end
  return tonumber(parts[#parts - 1]) or tonumber(parts[#parts])
end

local function guidType(guid)
  if type(guid) ~= "string" then return nil end
  return guid:match("^(%a+)%-")
end

local function coinFromText(name)
  if type(name) ~= "string" then return 0 end
  local total = 0
  local function amount(pattern)
    if type(pattern) ~= "string" then return 0 end
    local ok, n = pcall(string.match, name, pattern:gsub("%%d", "(%%d+)"))
    return ok and tonumber(n) or 0
  end
  total = amount(GOLD_AMOUNT) * 10000 + amount(SILVER_AMOUNT) * 100 + amount(COPPER_AMOUNT)
  if total == 0 then
    local g = tonumber(name:match("(%d+)%s*[Gg]old")) or 0
    local s = tonumber(name:match("(%d+)%s*[Ss]ilver")) or 0
    local c = tonumber(name:match("(%d+)%s*[Cc]opper")) or 0
    total = g * 10000 + s * 100 + c
  end
  return total
end

local function isPickpocket(sourceGUID)
  if not sourceGUID or not ns:CanPickpocket() then return false end
  local target = UnitGUID and UnitGUID("target")
  if target ~= sourceGUID then return false end
  local alive = true
  if UnitIsDead then local ok, v = pcall(UnitIsDead, "target"); if ok then alive = not v end end
  local hostile = true
  if UnitCanAttack then local ok, v = pcall(UnitCanAttack, "player", "target"); if ok then hostile = v == true end end
  local ctype
  if UnitCreatureType then local ok, v = pcall(UnitCreatureType, "target"); if ok then ctype = v end end
  if not (alive and hostile) then return false end
  if type(ctype) ~= "string" then return false end
  local upper = ctype:upper()
  return upper == "HUMANOID" or upper == "UNDEAD" or upper == (HUMANOID or ""):upper() or upper == (UNDEAD or ""):upper()
end

function Col:Init()
  self.snapshot = nil
  self.killSeen, self.guidInfo = {}, {}
  self.skinUntil, self.fishingUntil = 0, 0
end

function Col:OnTargetChanged()
  local guid = UnitGUID and UnitGUID("target")
  if not guid then return end
  local map = C.GetMapID()
  local px, py = C.GetPlayerMapPosition(map)
  local name = UnitName and UnitName("target")
  self.lastTargetGUID = guid
  self.guidInfo[guid] = {
    guid = guid, npcID = npcIDFromGUID(guid), name = name,
    map = map, x = px, y = py, at = now(), target = true,
  }
  -- Bound the cache.
  local n = 0
  for k in pairs(self.guidInfo) do n = n + 1 end
  if n > 200 then self.guidInfo = { [guid] = self.guidInfo[guid] } end
end

function Col:OnNamePlate(unit)
  local guid = UnitGUID and UnitGUID(unit)
  if not guid or not guid:match("^Creature%-") then return end
  local map = C.GetMapID()
  local px, py = C.GetPlayerMapPosition(map)
  self.guidInfo[guid] = {
    guid = guid, npcID = npcIDFromGUID(guid), name = UnitName and UnitName(unit),
    map = map, x = px, y = py, at = now(), target = false,
  }
end

function Col:OnUnitDied(guid)
  if ns.db and ns.db.settings.trackKills == false then return end
  if type(guid) ~= "string" or not guid:match("^Creature%-") then return end
  if self.killSeen[guid] then return end
  -- UNIT_DIED is broadcast for nearby units, not just the player's victim.
  -- Only count a death when the corpse is still the player's current target
  -- and the client has not marked it as tapped by another player. Loot-window
  -- attribution remains the fallback when target state was lost.
  local targetGUID = UnitGUID and UnitGUID("target")
  if not targetGUID or targetGUID ~= guid then return end
  local denied = false
  if UnitIsTapDenied then
    local ok, v = pcall(UnitIsTapDenied, "target")
    if ok then denied = v == true end
  end
  if denied then return end
  local info = self.guidInfo[guid]
  local map = info and info.map or C.GetMapID()
  local px, py = info and info.x, info and info.y
  if not px or not py then px, py = C.GetPlayerMapPosition(map) end
  local npcID = info and info.npcID or npcIDFromGUID(guid)
  local name = info and info.name or (UnitName and UnitName("target")) or (npcID and ns.Data.NpcByID and ns.Data.NpcByID[npcID] and ns.Data.NpcByID[npcID].name)
  if not npcID then return end
  self.killSeen[guid] = now()
  if npcID and map and ns.Session then ns.Session:RecordKill(npcID, name, map, px, py, guid) end
  if npcID and map and ns.Observed then ns.Observed:RecordKill(npcID, name, map, px, py, guid) end
  if ns.Journal then ns.Journal:Add("kill", "Killed " .. tostring(name or ("NPC " .. tostring(npcID))), { npcID = npcID, name = name, map = map }) end
  if ns.Navigation and ns.Navigation.RecordObservation then ns.Navigation:RecordObservation("kill", { npcID = npcID, name = name, map = map }) end
  self:TrimKillSeen()
  ns:Emit("KILL_RECORDED", npcID, name)
end

function Col:TrimKillSeen()
  local n, cutoff = 0, now() - 300
  for k, v in pairs(self.killSeen) do
    if v < cutoff then self.killSeen[k] = nil else n = n + 1 end
  end
  if n > 300 then
    local oldest, oldestAt
    for k, v in pairs(self.killSeen) do
      if not oldestAt or v < oldestAt then oldest, oldestAt = k, v end
    end
    if oldest then self.killSeen[oldest] = nil end
  end
end

function Col:OnLootOpened()
  -- Skinning needs the loot snapshot even if ordinary loot tracking is off.
  local trackLoot = not (ns.db and ns.db.settings.trackLoot == false)
  local trackSkin = not (ns.db and ns.db.settings.trackSkinning == false)
  local trackProjected = not (ns.db and ns.db.settings.trackProjectedSales == false)
  if not (trackLoot or trackSkin or trackProjected) then return end
  if type(GetNumLootItems) ~= "function" then return end
  local okN, n = pcall(GetNumLootItems)
  n = okN and U.safeNum(n) or 0
  if not n or n <= 0 then return end

  local guid
  if type(GetLootSourceInfo) == "function" then
    local ok, g = pcall(GetLootSourceInfo, 1)
    if ok and type(g) == "string" then guid = g end
  end
  -- Some clients do not return a source GUID for skinning loot. The player's
  -- current target is the corpse in that case, so use it while the skinning
  -- window is armed.
  if not guid and self.skinUntil and self.skinUntil >= now() then
    guid = UnitGUID and UnitGUID("target") or nil
  end
  local stype = guidType(guid)
  local map = C.GetMapID()
  local px, py = C.GetPlayerMapPosition(map)
  if not (map and px and py) then return end
  local t = clock()
  if self.snapshot and self.snapshot.guid == guid and (t - self.snapshot.at) < 0.5 then return end

  local corpseSource = stype == "Creature" or stype == "Vehicle"
    or stype == "CORPSE" or stype == "Corpse"
    or (type(guid) == "string" and guid:match("^Creature%-") ~= nil)
  local npcID = corpseSource and npcIDFromGUID(guid) or nil
  local targetName = UnitName and UnitName("target")
  local npcName = targetName
  if not npcName and npcID and ns.Data and ns.Data.NpcByID and ns.Data.NpcByID[npcID] then
    npcName = ns.Data.NpcByID[npcID].name
  end
  local snap = {
    guid = guid, sourceType = stype, npcID = npcID, name = npcName,
    map = map, x = px, y = py, zone = C.GetMapName(map),
    at = t, slots = {}, confirmed = {}, anyConfirmed = false,
    acquiredItems = {}, acquiredCoin = 0,
    pickpocket = isPickpocket(guid),
  }
  for slot = 1, n do
    local ok, icon, name, qty, currencyID, quality, locked, isQuestItem = pcall(GetLootSlotInfo, slot)
    if ok then
      local link, slotType
      if type(GetLootSlotLink) == "function" then
        local okL, l = pcall(GetLootSlotLink, slot); if okL then link = l end
      end
      if type(GetLootSlotType) == "function" then
        local okT, v = pcall(GetLootSlotType, slot); if okT then slotType = U.safeNum(v) end
      end
      local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
      local money = 0
      if slotType == MONEY_TYPE or (not id and slotType ~= ITEM_TYPE) then money = coinFromText(name) end
      if id or money > 0 then
        snap.slots[slot] = {
          id = id, count = U.safeNum(qty) or 1, money = money, type = slotType,
          name = name, quality = quality, quest = isQuestItem == true or isQuestItem == 1,
        }
      end
    end
  end
  self.snapshot = snap
end

function Col:ConfirmSlot(slot)
  local snap = self.snapshot
  if not snap then return end
  local s = snap.slots[slot]
  if not s or snap.confirmed[slot] then return end
  snap.confirmed[slot] = true
  snap.anyConfirmed = true
  if s.id then snap.acquiredItems[s.id] = (snap.acquiredItems[s.id] or 0) + (s.count or 1) end
  if s.money and s.money > 0 then snap.acquiredCoin = (snap.acquiredCoin or 0) + s.money end
end

function Col:OnLootSlotCleared(slot)
  if not self.snapshot then return end
  slot = U.safeNum(slot)
  if not slot then return end
  self:ConfirmSlot(slot)
end

function Col:OnLootClosed()
  local snap = self.snapshot
  if not snap then return end
  if not snap.anyConfirmed then
    -- Auto-loot frequently clears the window without per-slot events. Count
    -- the snapshot once; a manual looter who left items is handled by the
    -- confirmed-slot path instead.
    for slot in pairs(snap.slots) do self:ConfirmSlot(slot) end
  end
  self.snapshot = nil
  local items = snap.acquiredItems
  local anyItem = next(items) ~= nil
  if not anyItem and (snap.acquiredCoin or 0) <= 0 then return end

  local source = snap.pickpocket and "pickpocket" or "loot"
  if ns.db.settings.trackLoot ~= false then
    if ns.Session then
      ns.Session:RecordLootWindow()
      for id, count in pairs(items) do
        ns.Session:AddLoot(id, count, source, C.GetItemName(id))
        if ns.Journal then ns.Journal:Add("loot", ("Looted %s x%d"):format(C.GetItemName(id), count), { itemID = id, count = count, map = snap.map }) end
        if ns.Navigation and ns.Navigation.RecordObservation then ns.Navigation:RecordObservation("loot", { itemID = id, count = count, name = C.GetItemName(id), map = snap.map }) end
      end
      if snap.acquiredCoin > 0 then ns.Session:AddCoin(snap.acquiredCoin, source); if ns.Journal then ns.Journal:Add("loot", "Looted " .. U.fmtMoney(snap.acquiredCoin), { map = snap.map }) end end
    end
    if snap.npcID and (snap.sourceType == "Creature" or snap.sourceType == "Vehicle") then
      local killAlready = snap.guid and self.killSeen[snap.guid]
      if not killAlready and not snap.pickpocket and ns.db.settings.trackKills ~= false then
        if ns.Session then ns.Session:RecordKill(snap.npcID, nil, snap.map, snap.x, snap.y, snap.guid) end
        if ns.Observed then ns.Observed:RecordKill(snap.npcID, nil, snap.map, snap.x, snap.y, snap.guid) end
        if snap.guid then self.killSeen[snap.guid] = now() end
      end
      if ns.Observed then
        ns.Observed:RecordLootWindow(snap.npcID, snap.map, snap.x, snap.y, items, { kill = false, source = source })
      end
    elseif snap.sourceType == "GameObject" then
      if ns.Gathering and ns.db.settings.trackGathering ~= false then
        local isFish = false
        for id in pairs(items) do
          local kind = select(1, ns.Gathering:ClassifyItem(id))
          if kind == "fish" then isFish = true; break end
        end
        if isFish then
          if ns.db.settings.trackFishing ~= false then ns.Gathering:AddFish(snap.map, snap.x, snap.y, items) end
        else
          ns.Gathering:RecordGameObjectLoot(snap.map, snap.x, snap.y, items)
        end
      end
    end
    if ns.Observed then
      for id, count in pairs(items) do ns.Observed:RecordLootItem(id, count, snap.map, snap.x, snap.y, source) end
    end
  end
  -- Skinning is independent of ordinary loot tracking: a player may disable
  -- loot recording and still want skinning observations.
  if snap.npcID and self.skinUntil and self.skinUntil >= now() and ns.Gathering and ns.db.settings.trackSkinning ~= false then
    local info = self.guidInfo[snap.guid]
    ns.Gathering:AddSkin(snap.npcID, info and info.name or snap.name, snap.map, snap.x, snap.y, items)
    self.skinUntil = 0
  end
  -- Capture an Auctionator price sample for every item picked up, even when
  -- projected-sales recording is disabled or the item is skipped as quest/BoP.
  if ns.Finance and ns.Finance.SamplePickupPrice then
    for id in pairs(items) do ns.Finance:SamplePickupPrice(id) end
  end
  -- Projected sales are automatic: snapshot the market value at the moment the
  -- item was looted. This is not cash and never enters session cash/GPH.
  if ns.Finance and ns.Finance.RecordProjectedSale then
    for id, count in pairs(items) do
      ns.Finance:RecordProjectedSale(id, count, {
        at = U.now(), map = snap.map, npcID = snap.npcID, zone = snap.zone,
      })
    end
  end
  ns:Emit("LOOT_RECORDED", snap)
end

function Col:OnSpellCast(unit, castGUID, spellID)
  if unit ~= "player" then return end
  local name = C.GetSpellName(spellID)
  local id = U.safeNum(spellID)
  -- Classic/Forever Skinning ranks use these IDs; also accept the localized
  -- spell name. Older builds only checked rank 1 (8613), so rank 2+ casts were
  -- never armed for the next corpse loot.
  local skinIDs = { [8613] = true, [8617] = true, [8618] = true, [10768] = true, [32678] = true, [50305] = true, [50306] = true }
  if (name and tostring(name):lower():find("skinning", 1, true)) or (id and skinIDs[id]) then
    self.skinUntil = now() + 15
  elseif (name and tostring(name):lower():find("fishing", 1, true)) or id == 7620 then
    self.fishingUntil = now() + 30
  end
end

function Col:GetLastLoot()
  if ns.Session and ns.Session.data then return ns.Session.data.recentLoot or {} end
  return {}
end
