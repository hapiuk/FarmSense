-- FarmSense: bootstrap, module wiring, player snapshot and core events.
local ADDON, ns = ...

ns.name = ADDON
ns.version = ns.Compat.GetAddOnVersion(ADDON) or "dev"
ns.debugLog = {}
ns.initialized = false
ns.initErrors = {}

local function recordError(stage, err)
  local msg = ("%s: %s"):format(stage, tostring(err))
  ns.initErrors[#ns.initErrors + 1] = msg
  if ns.db and ns.db.settings and ns.db.settings.debug then
    ns:Print("|cffff5555init error|r " .. msg)
  end
end

function ns:Debug(msg)
  if not (self.db and self.db.settings and self.db.settings.debug) then return end
  local line = ("[%s] %s"):format(date("%H:%M:%S"), tostring(msg))
  self.debugLog[#self.debugLog + 1] = line
  while #self.debugLog > 200 do table.remove(self.debugLog, 1) end
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff9a9a9aFarmSense debug:|r " .. tostring(msg))
  end
end

function ns:Print(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cffd8a93fFarmSense|r: " .. tostring(msg))
  end
end

function ns:Initialize()
  if self.initialized then return end
  self.version = self.Compat.GetAddOnVersion(ADDON) or self.version
  self.DB:Init()
  self:Debug("bootstrap")

  -- Fast lookups over the bundled reference data.
  self.Data.ByID = self.Data.ByID or {}
  self.Data.NpcByID = {}
  for _, farm in ipairs(self.Data.Farms or {}) do
    self.Data.ByID[farm.id] = farm
    for _, npc in ipairs(farm.npcs or {}) do
      if npc.id and not self.Data.NpcByID[npc.id] then
        self.Data.NpcByID[npc.id] = {
          id = npc.id, name = npc.name, min = npc.min, max = npc.max,
          rank = npc.rank, farmID = farm.id,
        }
      end
    end
  end
  for _, area in ipairs(self.Data.Gather or {}) do self.Data.ByID[area.id] = area end

  self.Events:Init()
  self:RefreshPlayer()
  self.Theme:Init()

  local order = {
    "Auctionator", "Questie", "ForeverData", "Valuation", "Observed", "Gathering",
    "Session", "Journal", "Collector", "Characters", "Graph", "Farms", "Finance", "Sharing", "Discovery", "Navigation", "Demand", "RouteBuilder", "AutoRoutes", "Suggestions", "CurrentRates", "DevData",
    "UI", "Commands",
  }
  for _, name in ipairs(order) do
    local mod = self[name]
    if mod and type(mod.Init) == "function" then
      local ok, err = pcall(mod.Init, mod)
      if not ok then recordError(name .. ".Init", err) end
    end
  end

  self:CleanupGeneratedData()
  self:CleanupSeedData()
  self:RegisterCoreEvents()
  self:ImportLegacyFarms()
  if self.UI and self.UI.RefreshAll then self.UI:RefreshAll() end
  self.initialized = true
  self:Emit("INITIALIZED")
  if #self.initErrors > 0 then
    self:Print(("%d initialization warning(s); use /fs debug for details."):format(#self.initErrors))
  end
  self:Debug(("initialized v%s, schema %d, %d reference farms, %d gathering areas"):format(
    tostring(self.version), tonumber(self.db.schema) or 0,
    #(self.Data.Farms or {}), #(self.Data.Gather or {})))
end

function ns:CleanupGeneratedData(force)
  if not (self.db and self.db.routes) then return 0 end
  local version = tonumber(self.db.meta and self.db.meta.generatedCleanupVersion) or 0
  if not force and version >= 2 then return 0 end
  local removed = 0
  for id, route in pairs(self.db.routes or {}) do
    if route.auto or tostring(id):match("^autoRoute:") then
      self.db.routes[id] = nil
      removed = removed + 1
    end
  end
  for _ in pairs(self.db.autoFarms or {}) do removed = removed + 1 end
  self.db.autoFarms = {}
  self.db.autoDismissed = {}
  if self.db.meta then self.db.meta.generatedCleanupVersion = 2 end
  self:Debug(("cleared %d auto-generated suggestion(s)"):format(removed))
  return removed
end

function ns:CleanupSeedData(force)
  if not (self.db and self.db.observed) then return 0 end
  local version = tonumber(self.db.meta and self.db.meta.seedCleanupVersion) or 0
  if not force and version >= 2 then return 0 end
  local removed = 0
  for id, mob in pairs(self.db.observed.mobs or {}) do
    if mob.seed then self.db.observed.mobs[id] = nil; removed = removed + 1 end
  end
  for key, node in pairs(self.db.gathering and self.db.gathering.nodes or {}) do
    if node.seed then self.db.gathering.nodes[key] = nil; removed = removed + 1 end
  end
  for key, fish in pairs(self.db.gathering and self.db.gathering.fish or {}) do
    if fish.seed then self.db.gathering.fish[key] = nil; removed = removed + 1 end
  end
  for key, skin in pairs(self.db.gathering and self.db.gathering.skins or {}) do
    if skin.seed then self.db.gathering.skins[key] = nil; removed = removed + 1 end
  end
  self.db.observed.revision = (self.db.observed.revision or 0) + (removed > 0 and 1 or 0)
  self.db.gathering.revision = (self.db.gathering.revision or 0) + (removed > 0 and 1 or 0)
  self.db.meta.seededVersion = 0
  self.db.meta.seedCleanupVersion = 2
  self:Debug(("cleared %d seeded record(s)"):format(removed))
  return removed
end

function ns:ImportLegacyFarms()
  local legacy = self.db.legacyFarms
  if type(legacy) ~= "table" then return end
  local imported = 0
  for _, id in ipairs(legacy) do
    if type(id) == "string" and self.Farms and self.Farms:SaveReference(id) then imported = imported + 1 end
  end
  self.db.legacyFarms = nil
  if imported > 0 then self:Debug(("imported %d legacy saved farm(s)"):format(imported)) end
end

function ns:RegisterCoreEvents()
  if self.coreEventsRegistered then return end
  self.coreEventsRegistered = true
  local E = self.Events

  E:Register("ADDON_LOADED", function(_, name)
    if name == "Auctionator" then
      if self.Auctionator then self.Auctionator:Refresh() end
      if self.Valuation then self.Valuation:Invalidate() end
      self:Emit("INTEGRATION_UPDATED", "Auctionator")
    elseif name == "Questie" or name == "QuestieDB" then
      if self.Questie then self.Questie:Refresh() end
      self:Emit("INTEGRATION_UPDATED", "Questie")
    elseif name == "LibForeverData" or name == "WoWForeverLibs" then
      if self.ForeverData then self.ForeverData:Refresh() end
      self:Emit("INTEGRATION_UPDATED", "ForeverData")
    end
  end)

  E:Register("PLAYER_LOGIN", function()
    -- Bind the SavedVariables tables for the character that just logged in
    -- before any per-character data is read or written.
    if self.DB and self.DB.Rebind then self.DB:Rebind() end
    self:RefreshPlayer()
    if self.Auctionator then self.Auctionator:Refresh() end
    if self.Questie then self.Questie:Refresh() end
    if self.ForeverData then self.ForeverData:Refresh() end
    if self.Characters then
      self.Characters:OnMoneyChanged()
      self.Characters:UpdateCurrent()
      self.Characters:MergeDuplicates()
    end
    if self.Finance then self.Finance:SamplePurse(true) end
    if self.CurrentRates then self.CurrentRates:Reset(); self.CurrentRates:Start() end
    if self.Session and self.Session.Restore then self.Session:Restore() end
    if self.UI then self.UI:RefreshAll() end
    self:Emit("PLAYER_UPDATED")
  end)

  E:Register("AUCTION_HOUSE_SHOW", function()
    if self.Auctionator then self.Auctionator:Refresh() end
    if self.Valuation then self.Valuation:Invalidate() end
  end)

  E:Register("PLAYER_ENTERING_WORLD", function()
    local wasZone = self.player and self.player.zone
    if self.DB and self.DB.Rebind then self.DB:Rebind() end
    self:RefreshPlayer()
    if self.Session then self.Session:OnEnteringWorld() end
    if self.Graph then self.Graph:OnEnteringWorld() end
    if self.Navigation then self.Navigation:OnEnteringWorld() end
    if self.MapOverlay and WorldMapFrame and not self.MapOverlay.inited then self.MapOverlay:Init() end
    if self.Characters then self.Characters:UpdateCurrent() end
    if self.Finance then self.Finance:SamplePurse() end
    if self.UI then self.UI:RefreshStatus() end
    if wasZone ~= self.player.zone then self:Emit("ZONE_CHANGED") end
    self:Emit("PLAYER_UPDATED")
  end)

  E:Register("ZONE_CHANGED_NEW_AREA", function()
    self:RefreshPlayer()
    if self.Navigation then self.Navigation:OnZoneChanged() end
    if self.Characters then self.Characters:UpdateCurrent() end
    if self.UI then self.UI:RefreshStatus() end
    self:Emit("PLAYER_UPDATED")
  end)

  E:Register("ZONE_CHANGED", function()
    self:RefreshPlayer()
    self:Emit("PLAYER_UPDATED")
  end)

  E:Register("PLAYER_LEVEL_UP", function(_, level)
    self:RefreshPlayer()
    if self.Session then self.Session:OnLevelUp(level) end
    if self.Characters then self.Characters:UpdateCurrent() end
    if self.Discovery then self.Discovery:Invalidate() end
    if self.UI then self.UI:RefreshAll() end
    self:Emit("PLAYER_UPDATED")
  end)

  E:Register("PLAYER_LEAVING_WORLD", function()
    -- Capture the purse while the player is still valid; PLAYER_LOGOUT can be
    -- too late on some clients, which is how an old 2g snapshot survived.
    if self.Characters then self.Characters:UpdateCurrent() end
    if self.Finance then self.Finance:SamplePurse(true) end
    if self.DB then self.DB:Save() end
  end)

  E:Register("PLAYER_LOGOUT", function()
    self:Persist()
  end)

  E:Register("ITEM_DATA_LOAD_RESULT", function(_, itemID, success)
    if success ~= false and self.Valuation then self.Valuation:OnItemDataLoaded(itemID) end
  end)

  E:Register("PLAYER_MONEY", function()
    self:RefreshPlayer()
    if self.Session then self.Session:OnMoneyChanged() end
    if self.CurrentRates then self.CurrentRates:OnMoneyChanged() end
    if self.Characters then
      self.Characters:OnMoneyChanged()
      self.Characters:UpdateCurrent()
    end
    if self.Finance then self.Finance:SamplePurse() end
    if self.UI then self.UI:RefreshStatus() end
    self:Emit("PLAYER_UPDATED")
  end)

  E:Register("PLAYER_XP_UPDATE", function()
    if self.Session then self.Session:OnXPChanged() end
    if self.Navigation then self.Navigation:OnXPChanged() end
    if self.CurrentRates then self.CurrentRates:OnXPChanged() end
  end)

  E:Register("PLAYER_TARGET_CHANGED", function()
    if self.Collector then self.Collector:OnTargetChanged() end
  end)
  E:Register("NAME_PLATE_UNIT_ADDED", function(_, unit)
    if self.Collector then self.Collector:OnNamePlate(unit) end
  end)

  E:Register("UNIT_DIED", function(_, guid)
    if self.Collector then self.Collector:OnUnitDied(guid) end
  end)

  E:Register("LOOT_OPENED", function()
    if self.Collector then self.Collector:OnLootOpened() end
  end)
  E:Register("LOOT_READY", function()
    if self.Collector then self.Collector:OnLootOpened() end
  end)
  E:Register("LOOT_SLOT_CLEARED", function(_, slot)
    if self.Collector then self.Collector:OnLootSlotCleared(slot) end
  end)
  E:Register("LOOT_CLOSED", function()
    if self.Collector then self.Collector:OnLootClosed() end
  end)

  E:Register("MERCHANT_SHOW", function() if self.Session then self.Session.merchantOpen = true end end)
  E:Register("MERCHANT_CLOSED", function() if self.Session then self.Session.merchantOpen = false end end)
  E:Register("MAIL_SHOW", function() if self.Session then self.Session.mailOpen = true end end)
  E:Register("MAIL_CLOSED", function() if self.Session then self.Session.mailOpen = false end end)

  E:Register("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, castGUID, spellID)
    if self.Collector then self.Collector:OnSpellCast(unit, castGUID, spellID) end
  end)

  E:Register("PLAYER_DEAD", function()
    if self.Navigation then self.Navigation:OnPlayerDead() end
  end)
end

function ns:RefreshPlayer()
  local p = {
    level = self.Compat.GetLevel(),
    classToken = self.Compat.GetClassToken(),
    className = self.Compat.GetClassName(),
    faction = self.Compat.GetFaction(),
    name = self.Compat.GetPlayerName(),
    realm = self.Compat.GetRealm(),
    fullName = self.Compat.GetFullName(),
    mapID = self.Compat.GetMapID(),
    zone = self.Compat.GetZoneText(),
    subzone = self.Compat.GetSubZoneText(),
    money = self.Compat.GetMoney(),
    xp = self.Compat.GetXP(),
    xpMax = self.Compat.GetXPMax(),
    professions = self.Compat.GetProfessions(),
  }
  p.canPickpocket = p.classToken == "ROGUE"
  self.player = p
  return p
end

function ns:GetPlayer()
  if not self.player then self:RefreshPlayer() end
  return self.player
end

-- Resolve an NPC's level range from the best available source. Observed data
-- is normally richest, but optional libraries can fill gaps when a mob was
-- first seen before its data was loaded. Used by difficulty and recording.
function ns:GetMobLevels(npcID)
  npcID = tonumber(npcID)
  if not npcID then return nil, nil, nil end
  local min, max, rank
  local rec = self.Observed and self.Observed:GetMob(npcID)
  if rec then
    min = tonumber(rec.levelMin)
    max = tonumber(rec.levelMax)
    rank = tonumber(rec.rank)
  end
  if (not min or not max) and self.ForeverData then
    local f = self.ForeverData:GetNPC(npcID)
    if f then
      min = min or tonumber(f.min)
      max = max or tonumber(f.max)
      rank = rank or tonumber(f.rank)
    end
  end
  if (not min or not max) and self.Questie then
    local q = self.Questie:GetNPC(npcID)
    if q then
      min = min or tonumber(q.min)
      max = max or tonumber(q.max)
      rank = rank or tonumber(q.rank)
    end
  end
  if min and not max then max = min end
  if max and not min then min = max end
  return min, max, rank
end

function ns:CanPickpocket()
  local p = self:GetPlayer()
  return p and p.classToken == "ROGUE"
end

function ns:GetMapID()
  local p = self:GetPlayer()
  return p and p.mapID
end

function ns:GetFarm(id)
  if self.Farms then return self.Farms:Get(id) end
  return self.Data.ByID and self.Data.ByID[id]
end

ns.GetCamp = ns.GetFarm

function ns:GetGatherProfessions()
  local out = { mining = false, herbalism = false, skinning = false, fishing = false }
  for _, prof in ipairs(self:GetPlayer().professions or {}) do
    local n = prof.name and prof.name:lower() or ""
    if n:find("mining", 1, true) then out.mining = true end
    if n:find("herbalism", 1, true) then out.herbalism = true end
    if n:find("skinning", 1, true) then out.skinning = true end
    if n:find("fishing", 1, true) then out.fishing = true end
  end
  return out
end

function ns:CanGather(kind)
  local p = self:GetGatherProfessions()
  if kind == "ore" then return p.mining end
  if kind == "herb" then return p.herbalism end
  if kind == "skin" then return p.skinning end
  if kind == "fish" then return p.fishing end
  return false
end

function ns:Persist()
  if self.Characters then self.Characters:UpdateCurrent() end
  if self.Session then self.Session:Persist() end
  if self.Graph then self.Graph:Prune() end
  if self.DB then self.DB:Prune(); self.DB:Save() end
end

-- Bootstrap: the addon's own ADDON_LOADED arrives after all files load.
local bootstrap = CreateFrame("Frame")
bootstrap:RegisterEvent("ADDON_LOADED")
bootstrap:SetScript("OnEvent", function(_, event, name)
  if name == ADDON then ns:Initialize() end
end)
ns.bootstrap = bootstrap
