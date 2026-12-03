-- FarmSense: SavedVariables, schema versioning and safe migration.
--
-- FarmSenseDB      account-wide knowledge (saved farms, observations, graph,
--                  character snapshots, cross-character session history).
-- FarmSenseCharDB  per-character session history and per-farm statistics.
local ADDON, ns = ...
local U = ns.Util

local DB = { schema = 4, charSchema = 1 }
ns.DB = DB

local function defaults()
  return {
    schema = 4,
    settings = {
      profile = "balanced",           -- balanced | xp | gold
      theme = "dark",                 -- dark | wow
      minimapButton = true,
      showHUD = true,
      hudCollapsed = false,
      autoNavigateOnStart = true,
      showArrow = true,
      lockArrow = false,
      arrowScale = 1.0,
      drawWorldMap = true,
      drawMinimapRoute = true,
      useRoadGraph = true,
      autoAdvance = true,
      arrivalRadius = 90,
      dwellSeconds = 1.5,
      antiThrashSeconds = 3,
      recordIntervalSeconds = 60,
      announceArrival = true,
      trackLoot = true,
      autoGenerateRoutes = false,
      -- Sharing & Privacy. Every community permission is independent and
      -- defaults to off. They gate local collection/export only; the addon
      -- never transmits anything.
      sharePerformanceAnonymous = false,
      sharePerformanceCommunity = false,
      shareCharacterAttribution = false,
      trackKills = true,
      trackGathering = true,
      trackSkinning = true,
      trackFishing = true,
      useAuctionator = true,
      staleDays = 7,
      ahCutPercent = 5,
      depositPercent = 0,
      trackPriceHistory = true,
      trackProjectedSales = true,
      priceSampleMinutes = 60,
      goldSampleMinutes = 30,
      priceHistoryDays = 180,
      retentionDays = 90,
      maxSessions = 500,
      debug = false,
      lastFarmID = false,
      lastTab = "farms",
      discoverScope = "level",
      discoverRegion = "all",
      discoverResource = "all",
      discoverSearch = "",
      minimapPos = 45,
      mainPos = false,
      hudPos = false,
      arrowPos = false,
    },
    savedFarms = {},                  -- [farmID] = full farm snapshot the user saved
    favoriteFarms = {},               -- [farmID] = pinned to the top of Farms
    autoFarms = {},                   -- [farmID] = generated-from-observations farm
    autoDismissed = {},               -- [farmID] = user removed this auto farm
    routes = {},                      -- [routeID] = named route with map/points/loop
    observed = {
      mobs = {}, loot = {}, regions = {}, revision = 0,
    },
    gathering = {
      nodes = {}, skins = {}, fish = {}, revision = 0,
    },
    graph = {},                       -- [mapID] = { nodes, edges, nextID }
    characters = {},                  -- [charKey] = snapshot
    history = {},                     -- account-wide compact session records
    journal = {},                     -- recent human-readable observations
    dev = { paths = {}, transit = {}, pois = {} }, -- optional local-only dev collection
    community = {
      catalog = {},                  -- [community routeID] = { route, importedAt, source }
      contributions = {},            -- anonymous completed-run samples (opt-in)
      published = {},                -- [farmID] = local publication bookkeeping
      contributorToken = nil,        -- random pseudonym, unrelated to the account
      lastImportAt = nil,
    },
    sales = {},                       -- legacy manual ledger (migration only; not used)
    priceHistory = {},                -- [itemID] = { { at, price, ageDays, exact, source } }
    purseHistory = {},                -- { { at, gold, charKey } } carried-gold snapshots
    projectedSales = {},              -- { { at, itemID, count, unitPrice, ... } } loot-time value
    mailGold = {},                    -- { { at, amount, charKey } } mailbox collections
    vendorGold = {},                  -- { { at, amount, charKey } } vendor sales/purchases
    meta = { created = nil, lastRun = nil, version = nil, seededVersion = 0 },
    legacyFarms = nil,                -- migration aid, cleared after import
  }
end

local function charDefaults()
  return {
    schema = 1,
    sessions = {},
    activeSession = nil,
    stats = {},                       -- [farmID] = aggregate
    totals = { sessions = 0, seconds = 0, kills = 0, xp = 0, vendor = 0, market = 0, cash = 0 },
    lastFarmID = nil,
    lastZone = nil,
  }
end

local function sanitiseSettings(s)
  if type(s) ~= "table" then return {} end
  -- Only keep keys that the current schema knows. This removes obsolete
  -- integration toggles from old attempts without retaining dead settings.
  local allowed = {}
  for k in pairs(defaults().settings) do allowed[k] = true end
  for k in pairs(s) do if not allowed[k] then s[k] = nil end end
  if s.theme == "auto" then s.theme = "dark" end
  if s.profile ~= "xp" and s.profile ~= "gold" and s.profile ~= "balanced" then s.profile = "balanced" end
  if s.theme ~= "wow" then s.theme = "dark" end
  if tonumber(s.arrivalRadius) and tonumber(s.arrivalRadius) < 60 then s.arrivalRadius = 60 end
  if tonumber(s.arrivalRadius) and tonumber(s.arrivalRadius) > 150 then s.arrivalRadius = 150 end
  return s
end

local function migrateAccount(db)
  local old = tonumber(db.schema or db.version) or 0
  if type(db.settings) ~= "table" then db.settings = {} end
  sanitiseSettings(db.settings)

  -- 3.5.0: waypoint detection was too tight (players had to stand almost on
  -- the point). Raise the previous default by roughly 30 yards once, while
  -- preserving deliberately larger values on later loads.
  if type(db.meta) ~= "table" then db.meta = {} end
  if not db.meta.arrivalRadiusBumped then
    local radius = tonumber(db.settings.arrivalRadius) or 60
    if radius < 90 then db.settings.arrivalRadius = math.min(120, radius + 30) end
    db.meta.arrivalRadiusBumped = true
  end

  -- Old attempts stored My Farms as a list of ids; keep it for import after
  -- the reference data is available in Init.
  if type(db.myFarms) == "table" then
    db.legacyFarms = db.legacyFarms or {}
    for k, v in pairs(db.myFarms) do
      if type(k) == "number" and type(v) == "string" then db.legacyFarms[#db.legacyFarms + 1] = v
      elseif type(k) == "string" and v then db.legacyFarms[#db.legacyFarms + 1] = k end
    end
  end
  db.myFarms = nil

  if type(db.savedFarms) ~= "table" then db.savedFarms = {} end
  if type(db.favoriteFarms) ~= "table" then db.favoriteFarms = {} end
  if type(db.autoFarms) ~= "table" then db.autoFarms = {} end
  if type(db.autoDismissed) ~= "table" then db.autoDismissed = {} end
  if type(db.journal) ~= "table" then db.journal = {} end
  if type(db.customRoutes) == "table" then
    db.routes = db.routes or {}
    for id, r in pairs(db.customRoutes) do if db.routes[id] == nil then db.routes[id] = r end end
    db.customRoutes = nil
  end
  if type(db.routes) ~= "table" then db.routes = {} end

  if type(db.observed) ~= "table" then db.observed = {} end
  db.observed.mobs = db.observed.mobs or {}
  db.observed.loot = db.observed.loot or {}
  db.observed.regions = db.observed.regions or {}
  db.observed.revision = tonumber(db.observed.revision) or 0
  db.observed.camps = nil       -- obsolete derived cache; recomputed from mobs
  db.observed.cells = nil       -- superseded by regions/mobs

  if type(db.gathering) ~= "table" then db.gathering = {} end
  db.gathering.nodes = db.gathering.nodes or {}
  db.gathering.skins = db.gathering.skins or {}
  db.gathering.fish = db.gathering.fish or {}
  db.gathering.revision = tonumber(db.gathering.revision) or 0

  if type(db.graph) ~= "table" then db.graph = {} end
  if type(db.characters) ~= "table" then db.characters = {} end
  if type(db.history) ~= "table" then db.history = {} end
  if type(db.community) ~= "table" then db.community = {} end
  db.community.catalog = type(db.community.catalog) == "table" and db.community.catalog or {}
  db.community.contributions = type(db.community.contributions) == "table" and db.community.contributions or {}
  db.community.published = type(db.community.published) == "table" and db.community.published or {}
  if type(db.community.contributorToken) ~= "string" then db.community.contributorToken = nil end
  if type(db.community.lastImportAt) ~= "number" then db.community.lastImportAt = nil end
  if type(db.sales) ~= "table" then db.sales = {} end
  -- Pre-3.7 builds kept one manual sale per item as { price, at }. Convert to
  -- the append-only ledger used by the finance views.
  for id, entry in pairs(db.sales) do
    if type(entry) ~= "table" then
      db.sales[id] = nil
    elseif entry.price ~= nil and entry[1] == nil then
      local price = tonumber(entry.price) or 0
      db.sales[id] = { {
        at = tonumber(entry.at) or U.now(), count = 1,
        unitPrice = price, total = price, note = "imported",
      } }
    else
      for i = #entry, 1, -1 do
        local row = entry[i]
        if type(row) ~= "table" or not tonumber(row.at) then
          table.remove(entry, i)
        else
          row.count = tonumber(row.count) or 1
          row.unitPrice = tonumber(row.unitPrice) or 0
          row.total = tonumber(row.total) or (row.count * row.unitPrice)
        end
      end
      if #entry == 0 then db.sales[id] = nil end
    end
  end
  if type(db.priceHistory) ~= "table" then db.priceHistory = {} end
  if type(db.purseHistory) ~= "table" then db.purseHistory = {} end
  if type(db.projectedSales) ~= "table" then db.projectedSales = {} end
  if type(db.mailGold) ~= "table" then db.mailGold = {} end
  if type(db.vendorGold) ~= "table" then db.vendorGold = {} end
  if type(db.meta) ~= "table" then db.meta = {} end
  db.itemCache = nil            -- derived item-name cache, rebuilt on demand
  db.filters = nil              -- superseded by Discover's live filters
  db.version = nil
  db.schema = 4

  -- Drop observations that cannot be interpreted safely.
  for id, mob in pairs(db.observed.mobs) do
    if type(mob) ~= "table" or type(mob.locations) ~= "table" then db.observed.mobs[id] = nil end
  end
  for id, node in pairs(db.gathering.nodes) do
    if type(node) ~= "table" or not node.map or not node.x or not node.y then db.gathering.nodes[id] = nil end
  end
  ns:Debug(("migrated account DB from schema %s to 4"):format(tostring(old)))
  return db
end

local function migrateChar(db)
  if type(db) ~= "table" then db = {} end
  if type(db.sessions) ~= "table" then db.sessions = {} end
  if type(db.stats) ~= "table" then db.stats = {} end
  if type(db.totals) ~= "table" then db.totals = {} end
  for k, v in pairs(charDefaults().totals) do db.totals[k] = tonumber(db.totals[k]) or v end
  db.schema = 1
  db.version = nil
  return db
end

function DB:Init()
  if type(_G.FarmSenseDB) ~= "table" then _G.FarmSenseDB = {} end
  if type(_G.FarmSenseCharDB) ~= "table" then _G.FarmSenseCharDB = {} end
  -- Flexible settings have a false/empty default but may legitimately hold a
  -- table (window position) or a string (last farm id). Preserve them across
  -- the type-normalising merge.
  local savedSettings = type(_G.FarmSenseDB.settings) == "table" and _G.FarmSenseDB.settings or {}
  local preserved = {}
  for _, key in ipairs({ "mainPos", "hudPos", "arrowPos", "lastFarmID", "lastTab", "minimapPos" }) do
    if savedSettings[key] ~= nil then preserved[key] = savedSettings[key] end
  end
  self.db = U.mergeDefaults(_G.FarmSenseDB, defaults())
  for k, v in pairs(preserved) do self.db.settings[k] = v end
  self.db = migrateAccount(self.db)
  self.char = U.mergeDefaults(_G.FarmSenseCharDB, charDefaults())
  self.char = migrateChar(self.char)
  self.char.charKey = self:GetCharKey()
  _G.FarmSenseDB, _G.FarmSenseCharDB = self.db, self.char
  ns.db, ns.char = self.db, self.char
  self.db.meta.lastRun = U.now()
  self.db.meta.created = self.db.meta.created or U.now()
  self.db.meta.version = ns.version
  self:Prune()
end

-- Pick up the SavedVariables table the client hands over when the player
-- switches characters. On a full UI reload DB:Init already did this, but on
-- clients that keep addons loaded across a character switch the live refs can
-- still point at the previous character; that is how totals/sessions (and the
-- snapshot row) were being written under the wrong character.
function DB:Rebind()
  local key = self:GetCharKey()
  local changed = false

  -- Account-wide: adopt a table the client supplied, but never discard the
  -- in-memory table just because the client failed to load SavedVariables.
  if type(_G.FarmSenseDB) == "table" and _G.FarmSenseDB ~= self.db then
    self.db = migrateAccount(U.mergeDefaults(_G.FarmSenseDB, defaults()))
    self.db.meta.lastRun = U.now()
    self.db.meta.created = self.db.meta.created or U.now()
    self.db.meta.version = ns.version
    ns.db = self.db
    changed = true
  end

  -- Per-character: the client either swaps in a new table or, if it did not
  -- reload addons, leaves the previous character's table in place. In the
  -- latter case start a fresh per-character table rather than mixing totals.
  local incoming = _G.FarmSenseCharDB
  if type(incoming) == "table" and incoming ~= self.char then
    self.char = migrateChar(U.mergeDefaults(incoming, charDefaults()))
    ns.char = self.char
    changed = true
  elseif self.char.charKey ~= key then
    self.char = U.mergeDefaults({}, charDefaults())
    ns.char = self.char
    changed = true
  end
  self.char.charKey = key

  _G.FarmSenseDB, _G.FarmSenseCharDB = self.db, self.char
  return changed
end

function DB:GetCharKey()
  local name = ns.Compat.GetFullName()
  return (ns.Util.normaliseName(name):gsub("[^%w%-_ ]", ""):gsub("%s+", "-"))
end

function DB:Char()
  return ns.char
end

function DB:Setting(key)
  return ns.db.settings[key]
end

function DB:SetSetting(key, value)
  ns.db.settings[key] = value
  ns:Emit("SETTINGS_CHANGED", key, value)
  return value
end

function DB:ToggleSetting(key)
  return self:SetSetting(key, not ns.db.settings[key])
end

function DB:Prune()
  local db = ns.db
  local now = U.now()
  local days = tonumber(db.settings.retentionDays) or 90
  local cutoff = days > 0 and (now - days * 86400) or nil
  if cutoff then
    for i = #db.history, 1, -1 do
      local s = db.history[i]
      if type(s) ~= "table" or (tonumber(s.endedAt) or 0) < cutoff then table.remove(db.history, i) end
    end
    for i = #ns.char.sessions, 1, -1 do
      local s = ns.char.sessions[i]
      if type(s) ~= "table" or (tonumber(s.endedAt) or 0) < cutoff then table.remove(ns.char.sessions, i) end
    end
  end
  local maxSessions = tonumber(db.settings.maxSessions) or 500
  while #db.history > maxSessions do table.remove(db.history, 1) end
  while #ns.char.sessions > math.min(maxSessions, 100) do table.remove(ns.char.sessions, 1) end

  -- Community performance samples are farming history too: apply the same
  -- retention window rather than keeping anonymous samples forever.
  if cutoff and type(db.community) == "table" and type(db.community.contributions) == "table" then
    for i = #db.community.contributions, 1, -1 do
      local r = db.community.contributions[i]
      if type(r) ~= "table" or (tonumber(r.at) or 0) < cutoff then table.remove(db.community.contributions, i) end
    end
  end

  -- Observations are bounded by count and age. Keys are kept deterministic so
  -- repeated visits aggregate instead of duplicating.
  local function capMap(t, max, timeKey)
    local items = {}
    for k, v in pairs(t) do items[#items + 1] = { k = k, v = v, t = type(v) == "table" and (tonumber(v[timeKey]) or 0) or 0 } end
    if #items <= max then return end
    table.sort(items, function(a, b) return a.t > b.t end)
    for i = max + 1, #items do t[items[i].k] = nil end
  end
  capMap(db.observed.mobs, 3000, "lastAt")
  capMap(db.observed.loot, 1500, "lastAt")
  capMap(db.observed.regions, 200, "lastAt")
  capMap(db.gathering.nodes, 6000, "lastAt")
  capMap(db.gathering.skins, 1000, "lastAt")

  -- Price/purse/sale history has its own retention and caps; Finance owns the
  -- shape so the finance views and tests share one implementation.
  if ns.Finance and ns.Finance.Prune then ns.Finance:Prune(now) end
end

function DB:Save()
  if ns.char then ns.char.charKey = self:GetCharKey() end
  _G.FarmSenseDB, _G.FarmSenseCharDB = ns.db, ns.char
  ns:Emit("DATA_SAVED")
end

-- Full reset, used only by an explicit confirmation in Settings.
function DB:Reset()
  _G.FarmSenseDB = {}
  _G.FarmSenseCharDB = {}
  ns.db = U.mergeDefaults({}, defaults())
  ns.char = U.mergeDefaults({}, charDefaults())
  ns.char.charKey = self:GetCharKey()
  _G.FarmSenseDB, _G.FarmSenseCharDB = ns.db, ns.char
  ns.db.meta.created = U.now()
  ns.db.meta.lastRun = U.now()
  ns.db.meta.version = ns.version
  if ns.CurrentRates then ns.CurrentRates:Reset(); ns.CurrentRates:Start() end
  ns:Emit("DATA_RESET")
  ns:Emit("SETTINGS_CHANGED")
end
