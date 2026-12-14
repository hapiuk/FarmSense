-- FarmSense: kills, experience and the per-mob knowledge base.
--
-- A kill is counted once per corpse GUID from whichever signal arrives
-- first: the target dying (UNIT_DIED), the "X dies, you gain N experience"
-- line, or looting a corpse we never saw die. Per-mob records collect kills,
-- loot windows, drops (for drop rates), coin, XP and kill locations.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local K = ns:Module("Combat")

K.seen = {}       -- [guid] = time counted
K.units = {}      -- [guid] = { npc, name, level, at, denied }
K.byName = {}     -- [name] = npcID (latest)
K.recentKills = {} -- { name, npc, at, guid } for XP-line merging

function K:Mob(npcID, name)
  local key = npcID or name
  if not key then return nil end
  local m = ns.db.mobs[key]
  if not m then
    m = { kills = 0, loots = 0, coin = 0, drops = {}, xp = 0, xpN = 0, places = {} }
    ns.db.mobs[key] = m
  end
  if name and not m.name then m.name = name end
  return m
end

function K:Init()
  local E = ns.Events
  E:On("PLAYER_TARGET_CHANGED", function() K:Remember("target") end)
  E:On("NAME_PLATE_UNIT_ADDED", function(unit) K:Remember(unit) end)
  E:On("UPDATE_MOUSEOVER_UNIT", function() K:Remember("mouseover") end)
  E:On("UNIT_DIED", function(guid) K:OnUnitDied(C.Plain(guid, "string")) end)
  E:On("CHAT_MSG_COMBAT_XP_GAIN", function(text) K:OnXPLine(C.Plain(text, "string")) end)
  E:On("PLAYER_XP_UPDATE", function(unit) if unit == nil or unit == "player" then K:OnXP() end end)
  E:On("PLAYER_LEVEL_UP", function() C.Timer(0.3, function() K:OnXP() end) end)
end

function K:OnLogin()
  self.xp, self.xpMax, self.level = C.XP(), C.XPMax(), C.Level()
  if not self.switchHooked then
    self.switchHooked = true
    ns.Events:Listen("CHAR_SWITCH", function() K.seen, K.units, K.recentKills = {}, {}, {}; K:OnLogin() end)
  end
end

function K:Remember(unit)
  local guid = C.UnitGUID(unit)
  if not guid then return end
  local npc, kind = C.NpcIDFromGUID(guid)
  if kind ~= "Creature" and kind ~= "Vehicle" then return end
  local name = C.UnitName(unit)
  local denied = C.Safe(UnitIsTapDenied, unit) == true
  local level = C.UnitLevel(unit)
  local u = self.units[guid] or {}
  u.npc, u.name, u.level, u.at, u.denied = npc, name or u.name, level or u.level, U.now(), denied
  self.units[guid] = u
  if name then self.byName[name] = npc end
  if npc and level and level > 0 then
    local m = self:Mob(npc, name)
    m.lmin = math.min(m.lmin or level, level)
    m.lmax = math.max(m.lmax or level, level)
  end
  -- Bound the cache.
  self.unitCount = (self.unitCount or 0) + 1
  if self.unitCount > 400 then
    local cut = U.now() - 120
    for g, x in pairs(self.units) do if x.at < cut then self.units[g] = nil end end
    self.unitCount = 0
  end
end

function K:Count(guid, npc, name, pos)
  if guid then
    if self.seen[guid] then return false end
    self.seen[guid] = U.now()
  end
  local m = self:Mob(npc, name)
  if m then
    m.kills = m.kills + 1
    m.last = U.now()
    local where = pos or ns.Mapping:Player()
    ns.Loot.addPlace(m.places, where, 40)
    ns.Spots:Kill(npc or name, where)
  end
  ns.Tracker:AddKill(npc or name)
  self.recentKills[#self.recentKills + 1] = { name = name, npc = npc, at = C.GetTime(), guid = guid }
  if #self.recentKills > 20 then table.remove(self.recentKills, 1) end
  ns.Events:Emit("KILL", npc, name)
  -- Keep the GUID set small.
  local n = 0
  for _ in pairs(self.seen) do n = n + 1 end
  if n > 500 then
    local cut = U.now() - 900
    for g, t in pairs(self.seen) do if t < cut then self.seen[g] = nil end end
  end
  return true
end

function K:OnUnitDied(guid)
  if not guid then return end
  local u = self.units[guid]
  -- Only our own fights: the corpse was our target recently and was not
  -- tapped by someone else.
  local target = C.UnitGUID("target")
  if target ~= guid and not (u and U.now() - u.at < 20 and C.InCombat()) then return end
  if u and u.denied then return end
  if not u then self:Remember("target"); u = self.units[guid] end
  self:Count(guid, u and u.npc, u and u.name)
end

function K:KillFromLoot(guid, npc, name, pos)
  if self.seen[guid] then return end
  local u = self.units[guid]
  npc, name = npc or (u and u.npc), name or (u and u.name)
  -- An XP line may already have counted this kill without knowing the GUID:
  -- claim it instead of counting the corpse twice.
  local now = C.GetTime()
  for i = #self.recentKills, 1, -1 do
    local k = self.recentKills[i]
    if now - k.at > 90 then break end
    if not k.guid and ((npc and k.npc == npc) or (name and k.name == name)) then
      k.guid = guid
      self.seen[guid] = U.now()
      return
    end
  end
  -- Corpse with no name we know (never targeted): claim the newest kill
  -- that only had a name, and learn its npc id.
  for i = #self.recentKills, 1, -1 do
    local k = self.recentKills[i]
    if now - k.at > 90 then break end
    if not k.guid and not k.npc then
      k.guid, k.npc = guid, npc
      self.seen[guid] = U.now()
      if npc and k.name then self.byName[k.name] = npc end
      return
    end
  end
  self:Count(guid, npc, name, pos)
end

-- "%s dies, you gain %d experience." (rested/group variants carry a suffix,
-- so the pattern is matched loosely).
function K:OnXPLine(text)
  if not text then return end
  local name, xp = ns.Loot.match("COMBATLOG_XPGAIN_FIRSTPERSON", text, true)
  xp = tonumber(xp)
  if not (name and xp) then return end
  local seg = ns.Tracker:Seg()
  if seg then seg.xpKill = (seg.xpKill or 0) + xp end
  -- Match a kill we already counted; otherwise this line is the kill.
  local now, hit = C.GetTime(), nil
  for i = #self.recentKills, 1, -1 do
    local k = self.recentKills[i]
    if now - k.at > 3 then break end
    if k.name == name and not k.xp then hit = k; break end
  end
  if not hit then
    local npc = self.byName[name]
    local guid
    for g, u in pairs(self.units) do if u.name == name and not self.seen[g] and U.now() - u.at < 30 then guid = g; npc = u.npc; break end end
    self:Count(guid, npc, name)
    hit = self.recentKills[#self.recentKills]
  end
  hit.xp = xp
  local m = self:Mob(hit.npc, name)
  if m then m.xp, m.xpN = m.xp + xp, m.xpN + 1 end
end

function K:OnXP()
  local xp, max, level = C.XP(), C.XPMax(), C.Level()
  if not self.level then self.xp, self.xpMax, self.level = xp, max, level; return end
  local delta = 0
  if level > self.level then
    delta = math.max(0, (self.xpMax or 0) - (self.xp or 0)) + xp
    ns.Tracker:AddLevel()
  elseif xp >= (self.xp or 0) then
    delta = xp - (self.xp or 0)
  end
  self.xp, self.xpMax, self.level = xp, max, level
  if delta > 0 then ns.Tracker:AddXP(delta) end
  ns.Events:EmitSoon("XP")
end

-- Derived per-mob numbers using current prices.
function K:MobStats(key)
  local m = ns.db.mobs[key]
  if not m then return nil end
  local loots = math.max(m.loots or 0, 1)
  -- valuePerKill counts farmable drops only (see Items:Kind); gear is
  -- reported as gearPerKill.
  local itemValue, gearValue, rows = 0, 0, {}
  for id, d in pairs(m.drops or {}) do
    local unit = ns.Prices:Unit(id)
    local counted = ns.Prices:RateUnit(id)
    itemValue = itemValue + counted * d.n
    if counted ~= unit then gearValue = gearValue + unit * d.n end
    rows[#rows + 1] = { id = id, n = d.n, rate = d.w / loots, perKill = d.n / loots, value = unit * d.n / loots,
                        gear = ns.Items:IsGear(id) }
  end
  table.sort(rows, function(a, b) return a.value > b.value end)
  local perLoot = (itemValue + (m.coin or 0)) / loots
  local pp
  if m.pp and (m.pp.a or 0) > 0 then
    local ppValue = 0
    for id, d in pairs(m.pp.drops or {}) do ppValue = ppValue + ns.Prices:RateUnit(id) * d.n end
    pp = { attempts = m.pp.a, success = m.pp.n, rate = m.pp.n / m.pp.a, coin = m.pp.coin,
           perAttempt = (ppValue + m.pp.coin) / m.pp.a }
  end
  return {
    key = key, name = m.name or tostring(key), kills = m.kills, loots = m.loots or 0,
    valuePerKill = perLoot, coinPerLoot = (m.coin or 0) / loots, itemPerLoot = itemValue / loots, gearPerKill = gearValue / loots,
    xpPerKill = (m.xpN or 0) > 0 and m.xp / m.xpN or nil, lmin = m.lmin, lmax = m.lmax,
    drops = rows, pp = pp, last = m.last, places = m.places,
  }
end
