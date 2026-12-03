-- FarmSense: account-wide character snapshots and per-character farm history.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local Ch = { currentKey = nil }
ns.Characters = Ch

local function snapshotProfessions(profs)
  local out = {}
  for _, p in ipairs(profs or {}) do
    out[#out + 1] = { name = p.name, rank = p.rank, maxRank = p.maxRank }
  end
  return out
end

local function topFarms(stats, limit)
  local list = {}
  for id, st in pairs(stats or {}) do
    list[#list + 1] = {
      id = id, name = st.farmName or id, sessions = st.sessions or 0,
      seconds = st.seconds or 0, kills = st.kills or 0, xp = st.xp or 0,
      cash = st.cash or 0, vendor = st.vendor or 0, lastAt = st.lastAt,
    }
  end
  table.sort(list, function(a, b)
    if (a.cash or 0) ~= (b.cash or 0) then return (a.cash or 0) > (b.cash or 0) end
    return (a.xp or 0) > (b.xp or 0)
  end)
  local out = {}
  for i = 1, math.min(limit or 5, #list) do out[i] = list[i] end
  return out
end

function Ch:Init()
  self.purseKey = nil
  self.purse = nil
  self.moneyConfirmed = false
  self.currentKey = ns.DB:GetCharKey()
  self:UpdateCurrent()
  -- Clean up snapshots written by older builds under both "Name - " and
  -- "Name-Realm" keys so the Characters tab cannot show a split 0c/old purse.
  self:MergeDuplicates()
  -- Capture the last-known purse periodically, not only at logout. The value
  -- is kept in the saved-variable table immediately; WoW still writes it to
  -- disk at logout/reload, but a later crash/alt-switch keeps the latest
  -- snapshot for the Characters tab.
  if not self.ticker and C_Timer and C_Timer.NewTicker then
    self.ticker = C_Timer.NewTicker(30, function()
      if ns.db and ns.player then
        Ch:UpdateCurrent()
        if ns.Finance then ns.Finance:SamplePurse() end
        if ns.DB then ns.DB:Save() end
      end
    end)
  end
end

-- Called from PLAYER_LOGIN / PLAYER_MONEY, where the client purse is
-- trustworthy. It binds the confirmed value to the character currently logged
-- in and confirms a zero, so an offline snapshot can legitimately drop to 0c
-- after the player spends everything.
function Ch:OnMoneyChanged()
  local raw = ns.Compat.Num(ns.Compat.Safe(GetMoney))
  if raw ~= nil then
    self.purseKey = ns.DB:GetCharKey()
    self.purse = raw
    self.moneyConfirmed = true
  end
end

-- GetMoney() is collapsed to 0 by Compat when the client cannot return a
-- usable value, including the moment the world is torn down at logout/relog.
-- 0 is also a legitimate purse, so keep the last confirmed value and never let
-- a teardown read erase a real snapshot. The next confirmed read (PLAYER_MONEY,
-- login, zone change or the 30 s ticker) replaces it normally.
function Ch:ReadPurse(snap)
  local key = ns.DB:GetCharKey()
  local p = ns:GetPlayer() or {}
  local cached = ns.Compat.Num(p.money)
  local raw = ns.Compat.Num(ns.Compat.Safe(GetMoney))
  local known = (self.purseKey == key) and self.purse or nil
  local confirmedZero = self.moneyConfirmed and known == 0
  local live
  if raw ~= nil and raw > 0 then
    live = raw
  elseif raw == 0 and confirmedZero then
    live = 0
  elseif known ~= nil then
    live = known
  elseif cached ~= nil then
    live = cached
  else
    live = raw or 0
  end
  if live == 0 and (tonumber(snap and snap.gold) or 0) > 0 and not confirmedZero then
    -- An unconfirmed zero (logout/relog teardown) must not erase the purse.
    return tonumber(snap.gold) or 0
  end
  self.purseKey = key
  self.purse = live
  return live
end

function Ch:UpdateCurrent()
  if not ns.db or not ns.player then return end
  local key = ns.DB:GetCharKey()
  if self.purseKey ~= key then
    -- Never carry the previous character's purse across a switch.
    self.purseKey = key
    self.purse = nil
    self.moneyConfirmed = false
  end
  self.currentKey = key
  if ns.char then ns.char.charKey = key end
  local db = ns.db.characters
  local snap = db[key]
  if type(snap) ~= "table" then snap = {}; db[key] = snap end
  local p = ns:GetPlayer()
  local totals = ns.char.totals or {}
  snap.key = key
  snap.name = p.name
  snap.realm = p.realm
  snap.level = p.level
  snap.className = p.className
  snap.classToken = p.classToken
  snap.faction = p.faction
  snap.zone = p.zone
  snap.map = p.mapID
  snap.gold = self:ReadPurse(snap)
  snap.professions = snapshotProfessions(p.professions)
  snap.firstSeen = snap.firstSeen or U.now()
  snap.lastSeen = U.now()
  snap.sessions = totals.sessions or 0
  snap.seconds = totals.seconds or 0
  snap.kills = totals.kills or 0
  snap.xp = totals.xp or 0
  snap.cash = totals.cash or 0
  snap.vendor = totals.vendor or 0
  snap.market = totals.market or 0
  snap.topFarms = topFarms(ns.char.stats, 5)
  for k, other in pairs(db) do
    if type(other) == "table" then other.current = (k == key) end
  end
end

-- Older builds could store the same character under both "Name - " and
-- "Name-Realm" keys. Merge duplicate snapshots rather than silently dropping the
-- older purse/stats; the current/newest row stays the base so live data wins.
local function mergeSnapshot(base, other)
  if not base or not other then return base or other end
  -- A current snapshot's purse is live, so never replace a real zero with an
  -- old duplicate's historical gold. For non-current duplicate snapshots,
  -- keep the older non-zero purse instead of losing it.
  if not base.current and (base.gold or 0) == 0 and (other.gold or 0) > 0 then base.gold = other.gold end
  for _, key in ipairs({ "sessions", "seconds", "kills", "xp", "cash", "vendor", "market" }) do
    if (tonumber(base[key]) or 0) == 0 and (tonumber(other[key]) or 0) ~= 0 then base[key] = other[key] end
  end
  if (not base.level or base.level == 0) and other.level then base.level = other.level end
  if #(base.topFarms or {}) == 0 and #(other.topFarms or {}) > 0 then base.topFarms = other.topFarms end
  if (base.lastSeen or 0) < (other.lastSeen or 0) then base.lastSeen = other.lastSeen end
  return base
end

-- Collapse older duplicate keys for the same name/realm in the saved table.
-- GetDisplay already merges them, but leaving both on disk means an offline
-- character can keep showing a stale or 0c purse from the wrong key.
function Ch:MergeDuplicates()
  local chars = ns.db and ns.db.characters
  if type(chars) ~= "table" then return 0 end
  local liveKey = ns.DB and ns.DB:GetCharKey() or nil

  -- Pre-3.6 keys could be written before the realm was known ("Name - "), so
  -- their snapshots have an empty realm. When a name has exactly one known
  -- realm, treat those legacy snapshots as belonging to it so their historical
  -- purse is not hidden behind a second "Name" row.
  local realmsByName = {}
  for _, snap in pairs(chars) do
    if type(snap) == "table" and snap.name then
      local realm = U.lower(snap.realm or "")
      if realm ~= "" and realm ~= "unknown" then
        local name = U.lower(snap.name)
        realmsByName[name] = realmsByName[name] or {}
        realmsByName[name][realm] = true
      end
    end
  end
  local function soleRealm(name)
    local only
    for realm in pairs(realmsByName[name] or {}) do
      if only then return nil end
      only = realm
    end
    return only
  end

  local groups, order = {}, {}
  for key, snap in pairs(chars) do
    if type(snap) == "table" and (snap.name or snap.realm) then
      local name = U.lower(snap.name or "?")
      local realm = U.lower(snap.realm or "")
      if realm == "" or realm == "unknown" then
        realm = soleRealm(name) or realm
      end
      local id = name .. "|" .. realm
      local g = groups[id]
      if not g then g = { keys = {} }; groups[id] = g; order[#order + 1] = g end
      g.keys[#g.keys + 1] = key
    end
  end
  local removed = 0
  for _, g in ipairs(order) do
    if #g.keys > 1 then
      local baseKey
      for _, key in ipairs(g.keys) do if key == liveKey then baseKey = key; break end end
      if not baseKey then
        for _, key in ipairs(g.keys) do
          if not baseKey or (tonumber(chars[key].lastSeen) or 0) > (tonumber(chars[baseKey].lastSeen) or 0) then
            baseKey = key
          end
        end
      end
      local base = chars[baseKey]
      base.key = baseKey
      local isLive = (baseKey == liveKey)
      local confirmedZero = self.moneyConfirmed and self.purseKey == liveKey and self.purse == 0
      -- Let an older duplicate's purse heal a current row that the old logout
      -- bug wiped to 0c, unless the live purse is confirmed as zero.
      base.current = isLive and not ((base.gold or 0) == 0 and not confirmedZero)
      for _, key in ipairs(g.keys) do
        if key ~= baseKey then
          mergeSnapshot(base, chars[key])
          chars[key] = nil
          removed = removed + 1
        end
      end
      base.current = isLive
    end
  end
  return removed
end

function Ch:GetAll()
  local out = {}
  local seen = {}
  local liveKey = ns.DB and ns.DB:GetCharKey() or nil
  for key, snap in pairs(ns.db.characters or {}) do
    if type(snap) == "table" then
      local row = U.copy(snap)
      row.key = key
      -- Never trust a stale saved "current" flag when deciding whose live
      -- purse to show. The logged-in key is authoritative.
      local isCurrent = liveKey and (key == liveKey) or (not liveKey and snap.current)
      row.current = isCurrent
      if row.current then
        row.gold = self:ReadPurse(snap)
        -- Keep the saved snapshot in step with the card even between events.
        snap.gold = row.gold
      end
      local identity = U.lower((snap.name or "?") .. "|" .. (snap.realm or ""))
      local prev = seen[identity]
      if not prev then
        seen[identity] = row
        out[#out + 1] = row
      else
        local replace = (isCurrent and not prev.current)
          or (isCurrent == prev.current and (snap.lastSeen or 0) > (prev.lastSeen or 0))
        if replace then
          mergeSnapshot(row, prev)
          for i, r in ipairs(out) do if r == prev then table.remove(out, i); break end end
          seen[identity] = row
          out[#out + 1] = row
        else
          mergeSnapshot(prev, row)
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return (a.lastSeen or 0) > (b.lastSeen or 0)
  end)
  return out
end

-- Remove an offline character snapshot and their account-wide session history.
-- The logged-in character is protected: the live session would otherwise keep
-- writing into a row the user just deleted.
function Ch:Remove(key)
  key = key or self:GetCurrentKey()
  if not key then return false, "No character selected." end
  if key == ns.DB:GetCharKey() then
    return false, "You cannot remove the character you are logged in as."
  end
  local db = ns.db
  if type(db.characters) ~= "table" or type(db.characters[key]) ~= "table" then
    return false, "That character has no saved snapshot."
  end
  db.characters[key] = nil
  if type(db.history) == "table" then
    for i = #db.history, 1, -1 do
      local s = db.history[i]
      if type(s) ~= "table" or s.charKey == key then table.remove(db.history, i) end
    end
  end
  if ns.DB and ns.DB.Save then ns.DB:Save() end
  ns:Emit("CHARACTERS_UPDATED", key)
  return true
end

function Ch:Get(key)
  key = key or self.currentKey
  return ns.db.characters[key]
end

function Ch:GetCurrentKey() return self.currentKey or ns.DB:GetCharKey() end

-- Live purse for the logged-in character, using the same teardown-safe rules
-- as the snapshot writer so finance sampling cannot capture a false 0c.
function Ch:GetCurrentPurse()
  local snap = self:Get(self:GetCurrentKey())
  return self:ReadPurse(snap)
end

function Ch:GetCurrent()
  return self:Get(self:GetCurrentKey())
end

function Ch:GetTopFarms(key, limit)
  key = key or self:GetCurrentKey()
  local map = {}
  for _, s in ipairs(ns.db.history or {}) do
    if s.charKey == key then
      local id = s.farmID or s.farmName or "free"
      local f = map[id]
      if not f then f = { id = id, name = s.farmName or id, sessions = 0, seconds = 0, xp = 0, kills = 0, cash = 0, vendor = 0 }; map[id] = f end
      f.sessions = f.sessions + 1; f.seconds = f.seconds + (s.seconds or 0)
      f.xp = f.xp + (s.xp or 0); f.kills = f.kills + (s.kills or 0)
      f.cash = f.cash + (s.cash or 0); f.vendor = f.vendor + (s.vendor or 0)
    end
  end
  local list = {}
  for _, f in pairs(map) do list[#list + 1] = f end
  table.sort(list, function(a, b)
    if (a.cash or 0) ~= (b.cash or 0) then return (a.cash or 0) > (b.cash or 0) end
    return (a.xp or 0) > (b.xp or 0)
  end)
  local out = {}
  for i = 1, math.min(limit or 5, #list) do out[i] = list[i] end
  return out
end

function Ch:GetHistory(key)
  key = key or self:GetCurrentKey()
  local out = {}
  for _, s in ipairs(ns.db.history or {}) do
    if s.charKey == key then out[#out + 1] = s end
  end
  return out
end

function Ch:GetCurrentSessions()
  return ns.char.sessions or {}
end

function Ch:GetProfessionText(key)
  local snap = self:Get(key)
  if not snap or not snap.professions or #snap.professions == 0 then return "No professions recorded" end
  local parts = {}
  for _, p in ipairs(snap.professions) do
    parts[#parts + 1] = ("%s %d"):format(p.name or "?", p.rank or p.skill or 0)
  end
  return table.concat(parts, " · ")
end

function Ch:GetSummary()
  local all = self:GetAll()
  local current = self:GetCurrent()
  return { count = #all, current = current, all = all }
end
