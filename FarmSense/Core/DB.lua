-- FarmSense: SavedVariables layout (schema 5) and accessors.
--
-- FarmSenseDB (account-wide, shared by every character):
--   settings      user options
--   chars         [charKey] = character snapshot (level, gold, bags, bank, ...)
--   sessions      list of finished sessions, oldest first (all characters)
--   mobs          [npcID] = kills, loot windows, drops, coin, xp, places
--   nodes         [nodeName] = gathering node yields and places
--   items         [itemID] = lifetime looted totals by source
--   prices        [itemID] = { d = { [day] = copper }, last, lastDay }
--   watch         [itemID] = true  (manual market watch list)
--   kinds         [itemID] = "gear"|"farm"  (player's override of Items:Kind)
--   picks         [itemID] = { [day] = count }  farming pickups per day (120 days)
--   ledger        [charKey] = { [day] = { [category] = copper } }
--   gold          [charKey] = { {t, copper}, ... }  carried-gold samples
--   auctions      { sales = {}, buys = {}, expired = {}, seen = {}, posts = {} }
--                 sales[i].at = when the sale mail arrived (≈ when it sold)
--   farms         [farmID] = saved / recorded / imported farm routes
--   feed          recent pickups, newest last (shared by HUD and Dashboard)
--   v1            backup of 3.x data kept after migration
-- FarmSenseCharDB (per character): the live segment for /reload recovery.
local ADDON, ns = ...
local U = ns.Util
local DB = ns:Module("DB")

DB.SCHEMA = 5

DB.DEFAULTS = {
  -- HUD
  hudShow = true, hudLocked = false, hudScale = 1.0, hudAlpha = 1.0, hudBg = 0.55, hudCompact = false,
  hudWidth = 256, hudGraph = true,
  hudFeedLines = 2, hudFeedFade = 25, hudFeedMinQuality = 0, hudFeedCoin = true,
  hudPos = false,
  -- Tracking
  idleMinutes = 3, saveMinMinutes = 2, pauseOnIdle = true,
  recordSpacing = 25, arrivalYards = 45,
  -- Prices
  valueMode = "best", ahCut = 5, staleDays = 10, priceSampling = true, gearInGph = false,
  itemTooltips = true,
  -- Auctionator scan reminder: after ahStaleHours; repeat every
  -- ahRemindEvery hours while still old (0 = once).
  versionCheck = true,
  alertsOn = true, alertSound = true, alertSoundKind = "coin",
  ahRemind = true, ahStaleHours = 12, ahRemindEvery = 0, ahRemindSound = true, ahRemindSoundKind = "toast",
  -- Map
  minimapRoute = true, worldMapRoute = true, showGatherPins = false,
  -- Navigation arrow: "farmsense", "polestar" or "journey" (falls back to
  -- the FarmSense arrow when that addon is missing or refuses).
  -- Suggested routes: goal ("all", "mobs", "pickpocket", "gather" or
  -- "item:<id>") and the loop length the heatmap aims for.
  suggestGoal = "all", suggestLoopMin = 8,
  navArrow = "farmsense", arrowShow = true, arrowLocked = false, arrowScale = 1.0, arrowPos = false,
  -- Sharing
  shareAlias = "",
  -- Data
  retentionDays = 365, maxSessions = 3000,
  -- Window
  lastFarm = false,
  mainPos = false, mainScale = 1.0, lastPage = "dashboard", period = "7d", scope = "all",
  minimap = { hide = false, minimapPos = 200 },
  debug = false,
}

local function fresh()
  return {
    schema = DB.SCHEMA,
    settings = {},
    chars = {}, sessions = {}, mobs = {}, nodes = {}, items = {},
    prices = {}, watch = {}, ledger = {}, gold = {},
    auctions = { sales = {}, buys = {}, expired = {}, seen = {}, posts = {} },
    farms = {}, feed = {}, kinds = {}, picks = {},
    spots = {}, trail = { pts = {}, earned = 0 }, alerts = {},
    meta = { created = U.now() },
  }
end
DB.Fresh = fresh

local function ensure(db)
  local f = fresh()
  for k, v in pairs(f) do
    if type(db[k]) ~= type(v) then db[k] = v end
  end
  for k, v in pairs(f.auctions) do if type(db.auctions[k]) ~= "table" then db.auctions[k] = v end end
  -- Settings: fill defaults, drop unknown keys from older builds.
  local s = db.settings
  for k in pairs(s) do if DB.DEFAULTS[k] == nil then s[k] = nil end end
  for k, v in pairs(DB.DEFAULTS) do
    if s[k] == nil or (type(v) ~= "boolean" and v ~= false and type(s[k]) ~= type(v)) then s[k] = U.copy(v) end
  end
  return db
end

function DB:Load()
  local saved = _G.FarmSenseDB
  if type(saved) ~= "table" then saved = {} end
  if (tonumber(saved.schema) or 0) < self.SCHEMA and next(saved) ~= nil then
    saved = ns.Migrate:FromV1(saved)
  end
  saved.schema = self.SCHEMA
  self.db = ensure(saved)
  _G.FarmSenseDB = self.db
  if type(_G.FarmSenseCharDB) ~= "table" or (tonumber(_G.FarmSenseCharDB.schema) or 0) < self.SCHEMA then
    _G.FarmSenseCharDB = { schema = self.SCHEMA }
  end
  self.char = _G.FarmSenseCharDB
  ns.db, ns.char = self.db, self.char
  self.db.meta.version = ns.version
  self.db.meta.lastRun = U.now()
  self.key = self:CharKey()
  self:FixItemKeys()
  self:Prune()
end

-- Item ids must be numbers. Data migrated from 3.x stored some as text
-- ("2447"), which split one item into two rows (the text one with no icon
-- or price). Merge any text keys into their number keys.
function DB:FixItemKeys()
  local db = self.db
  local function mergeDrop(a, b)
    if type(a) == "number" or type(b) == "number" then return (tonumber(a) or 0) + (tonumber(b) or 0) end
    a.n, a.w = (a.n or 0) + (b.n or 0), (a.w or 0) + (b.w or 0)
    return a
  end
  local function fix(t, merge)
    if type(t) ~= "table" then return 0 end
    local moved = {}
    for k in pairs(t) do if type(k) == "string" and tonumber(k) then moved[#moved + 1] = k end end
    for _, k in ipairs(moved) do
      local id, v = tonumber(k), t[k]
      t[k] = nil
      if t[id] == nil then t[id] = v else t[id] = merge(t[id], v) end
    end
    return #moved
  end
  local fixed = 0
  for _, m in pairs(db.mobs) do
    if type(m) == "table" then
      fixed = fixed + fix(m.drops, mergeDrop)
      if m.pp then fixed = fixed + fix(m.pp.drops, mergeDrop) end
      if m.skin then fixed = fixed + fix(m.skin.drops, mergeDrop) end
    end
  end
  for _, nd in pairs(db.nodes) do if type(nd) == "table" then fixed = fixed + fix(nd.drops, mergeDrop) end end
  fixed = fixed + fix(db.items, function(a, b)
    a.n = (a.n or 0) + (b.n or 0)
    a.src = a.src or {}
    for k, v in pairs(b.src or {}) do a.src[k] = (a.src[k] or 0) + v end
    a.first = math.min(a.first or b.first or 0, b.first or a.first or 0)
    a.last = math.max(a.last or 0, b.last or 0)
    a.name, a.q = a.name or b.name, a.q or b.q
    return a
  end)
  local function keep(a) return a end
  for _, k in ipairs({ "prices", "watch", "alerts", "kinds", "picks" }) do fixed = fixed + fix(db[k], keep) end
  for _, r in ipairs(db.sessions) do
    if type(r) == "table" then
      fixed = fixed + fix(r.items, mergeDrop)
      for _, t in pairs(r.src or {}) do fixed = fixed + fix(t, mergeDrop) end
    end
  end
  for _, c in pairs(db.chars) do
    if type(c) == "table" then fixed = fixed + fix(c.bags, mergeDrop) + fix(c.bank, mergeDrop) end
  end
  return fixed
end

-- Character switch without a UI reload: adopt the new per-character table.
function DB:Rebind()
  self.key = self:CharKey()
  local incoming = _G.FarmSenseCharDB
  if type(incoming) ~= "table" or incoming == self.char or (tonumber(incoming.schema) or 0) < self.SCHEMA then
    incoming = { schema = self.SCHEMA }
  end
  self.char = incoming
  _G.FarmSenseCharDB = incoming
  ns.char = incoming
end

function DB:CharKey()
  return ns.Compat.PlayerName() .. "-" .. ns.Compat.Realm()
end

function DB:Get(k) return self.db.settings[k] end
function DB:Set(k, v)
  self.db.settings[k] = v
  ns.Events:Emit("SETTING", k, v)
end

function DB:Char(key)
  key = key or self.key
  local c = self.db.chars[key]
  if not c then
    c = { key = key, firstSeen = U.now(), bags = {}, bank = {}, professions = {} }
    self.db.chars[key] = c
  end
  return c
end

-- Keep the saved file bounded.
function DB:Prune()
  local db, s = self.db, self.db.settings
  local now = U.now()
  local days = tonumber(s.retentionDays) or 365
  if days > 0 then
    local cutoff = now - days * 86400
    local keep = {}
    for _, r in ipairs(db.sessions) do if (r.stop or 0) >= cutoff then keep[#keep + 1] = r end end
    db.sessions = keep
  end
  U.trimList(db.sessions, tonumber(s.maxSessions) or 3000)
  U.trimList(db.feed, 200)
  for _, list in pairs({ db.auctions.sales, db.auctions.buys, db.auctions.expired, db.auctions.posts }) do U.trimList(list, 3000) end
  local pickCut = U.day(now) - 120
  for id, days in pairs(db.picks) do
    if type(days) ~= "table" then db.picks[id] = nil
    else
      for d in pairs(days) do if d < pickCut then days[d] = nil end end
      if next(days) == nil then db.picks[id] = nil end
    end
  end
  local seenCut = now - 40 * 86400
  for k, t in pairs(db.auctions.seen) do if t < seenCut then db.auctions.seen[k] = nil end end
  for key, list in pairs(db.gold) do U.trimList(list, 2000) end
  -- Price history: keep 400 days per item.
  local oldest = U.day(now) - 400
  for id, p in pairs(db.prices) do
    if type(p) ~= "table" or type(p.d) ~= "table" then db.prices[id] = nil
    else for d in pairs(p.d) do if d < oldest then p.d[d] = nil end end end
  end
  -- The 3.x backup is dropped after 60 days.
  if db.v1 and (tonumber(db.v1.migratedAt) or now) < now - 60 * 86400 then db.v1 = nil end
end

function DB:Reset(keepSettings)
  local settings = keepSettings and self.db.settings or nil
  local fresh = fresh()
  for k in pairs(self.db) do self.db[k] = nil end
  for k, v in pairs(fresh) do self.db[k] = v end
  if settings then self.db.settings = settings end
  ensure(self.db)
  for k in pairs(self.char) do if k ~= "schema" then self.char[k] = nil end end
  ns.Events:Emit("DATA_RESET")
end
