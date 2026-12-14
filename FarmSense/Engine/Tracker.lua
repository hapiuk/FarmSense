-- FarmSense: the session tracker.
--
-- Exactly one segment is active at a time:
--   live    always-on tracking when you have not pressed Start. It starts on
--           your first gain, and after `idleMinutes` with no loot, coin, XP or
--           kills it is saved (if long enough) and the HUD rates reset to zero.
--   farm    an explicit farming session (optionally following a saved route).
--           Idle time is paused out automatically instead of ending it.
--   record  a farm session that also records the path you walk.
-- Every finished segment worth keeping is saved to FarmSenseDB.sessions, so
-- statistics cover all play, not just sessions you remembered to start.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local T = ns:Module("Tracker")

T.MIN_RATE_SECONDS = 60

local function newSeg(kind, opts)
  opts = opts or {}
  local map = C.MapID()
  return {
    kind = kind, id = U.id(), char = ns.DB.key,
    start = (kind ~= "live") and U.now() or nil, lastActive = U.now(),
    pausedTotal = 0, pausedAt = nil, autoPaused = false,
    farm = opts.farm or nil, name = opts.name, map = map, zone = C.ZoneText(),
    coin = { loot = 0, pickpocket = 0, box = 0 },
    items = {}, src = {}, value = 0,
    kills = 0, mobs = {}, xp = 0, xpKill = 0, levels = 0,
    ppA = 0, ppS = 0, nodes = {}, loots = 0, loops = 0,
    level = C.Level(),
  }
end

function T:Init()
  ns.Events:On("PLAYER_LOGOUT", function() T:Persist() end)
  ns.Events:Listen("CHAR_SWITCH", function() T:OnCharSwitch() end)
end

function T:OnLogin()
  local saved = ns.char.seg
  if type(saved) == "table" and saved.kind and saved.char == ns.DB.key then
    local gap = U.now() - (saved.lastActive or 0)
    local idle = (ns.db.settings.idleMinutes or 3) * 60
    if saved.kind ~= "live" then
      -- Resume an explicit session after /reload or relog; the offline gap is
      -- paused out.
      if not saved.pausedAt then saved.pausedTotal = (saved.pausedTotal or 0) + math.max(0, gap) end
      self.seg = saved
      ns:Print("Resumed %s session (%s offline excluded).", saved.kind == "record" and "recording" or "farming", U.duration(gap))
    elseif gap < idle then
      self.seg = saved
    else
      self.seg = saved
      self:Save(saved)
      self.seg = newSeg("live")
    end
  else
    self.seg = newSeg("live")
  end
  ns.char.seg = self.seg
  C.Ticker(5, function() T:CheckIdle() end)
  ns.Events:Emit("TRACK_STATE")
end

function T:Persist() ns.char.seg = self.seg end

-- New character without a reload: close the old character's run.
function T:OnCharSwitch()
  local s = self.seg
  if s and s.start then
    if s.pausedAt then s.pausedTotal = s.pausedTotal + (U.now() - s.pausedAt); s.pausedAt = nil end
    s.stop = s.lastActive or U.now()
    self:Save(s, s.kind ~= "live")
  end
  self.seg = newSeg("live")
  ns.char.seg = self.seg
  ns.Events:Emit("TRACK_STATE")
end

function T:Seg() return self.seg end
function T:Kind() return self.seg and self.seg.kind or "live" end
function T:IsFarming() return self.seg and self.seg.kind ~= "live" end
function T:IsRecording() return self.seg and self.seg.kind == "record" end

-- Seconds of active time in a segment.
function T:Elapsed(seg)
  seg = seg or self.seg
  if not seg or not seg.start then return 0 end
  local stop = seg.stop or seg.pausedAt or U.now()
  return math.max(0, stop - seg.start - (seg.pausedTotal or 0))
end

-- What the HUD shows: "idle", "live", "farm", "record", "paused".
function T:State()
  local s = self.seg
  if not s then return "idle" end
  if s.pausedAt then return "paused" end
  if s.kind == "live" then return s.start and "live" or "idle" end
  return s.kind
end

-- ------------------------------------------------------------ activity --
-- Every gain calls this. It starts a waiting live segment and resumes an
-- idle-paused farm session.
function T:Touch()
  local s = self.seg
  if not s then return end
  local now = U.now()
  if s.kind == "live" and not s.start then s.start = now end
  if s.pausedAt and s.autoPaused then
    s.pausedTotal = (s.pausedTotal or 0) + (now - s.pausedAt)
    s.pausedAt, s.autoPaused = nil, false
  end
  s.lastActive = now
  ns.Events:EmitSoon("TRACK_UPDATE")
end

function T:AddItem(id, n, src, valueEach)
  local s = self.seg
  if not s then return end
  self:Touch()
  s.items[id] = (s.items[id] or 0) + n
  if src and src ~= "mob" then
    local t = s.src[src]
    if not t then t = {}; s.src[src] = t end
    t[id] = (t[id] or 0) + n
  end
  s.value = s.value + (valueEach or 0) * n
end

function T:AddCoin(copper, src)
  local s = self.seg
  if not s or copper <= 0 then return end
  self:Touch()
  local k = (src == "pickpocket" or src == "box") and src or "loot"
  s.coin[k] = (s.coin[k] or 0) + copper
end

function T:AddKill(key)
  local s = self.seg
  if not s then return end
  self:Touch()
  s.kills = s.kills + 1
  if key then s.mobs[key] = (s.mobs[key] or 0) + 1 end
end

function T:AddXP(n, fromKill)
  local s = self.seg
  if not s or n <= 0 then return end
  self:Touch()
  s.xp = s.xp + n
  if fromKill then s.xpKill = s.xpKill + n end
end

function T:AddLevel() if self.seg then self.seg.levels = self.seg.levels + 1 end end
function T:AddLootWindow() if self.seg then self.seg.loots = self.seg.loots + 1 end end
function T:AddPickAttempt() if self.seg then self.seg.ppA = self.seg.ppA + 1; self:Touch() end end
function T:AddPickSuccess() if self.seg then self.seg.ppS = self.seg.ppS + 1 end end
function T:AddNode(kind)
  local s = self.seg
  if not s then return end
  self:Touch()
  s.nodes[kind] = (s.nodes[kind] or 0) + 1
end
function T:AddLoop() if self.seg then self.seg.loops = self.seg.loops + 1; ns.Events:EmitSoon("TRACK_UPDATE") end end

-- ---------------------------------------------------------------- idle --
function T:CheckIdle()
  local s = self.seg
  if not s or not s.start or s.pausedAt then return end
  local idle = (tonumber(ns.db.settings.idleMinutes) or 3) * 60
  if idle <= 0 or U.now() - (s.lastActive or 0) < idle then return end
  if s.kind == "live" then
    -- Close the live segment at its last activity so idle time never dilutes
    -- the saved rate, then wait for the next gain.
    s.stop = s.lastActive
    self:Save(s)
    self.seg = newSeg("live")
    ns.char.seg = self.seg
    ns.Events:Emit("TRACK_STATE")
  elseif ns.db.settings.pauseOnIdle then
    s.pausedAt, s.autoPaused = s.lastActive, true
    ns.Events:Emit("TRACK_STATE")
  end
end

-- ------------------------------------------------------------ control ---
function T:Start(kind, opts)
  kind = kind or "farm"
  local cur = self.seg
  if cur and cur.kind ~= "live" then self:Stop(true) end
  cur = self.seg
  if cur and cur.kind == "live" and cur.start then
    cur.stop = U.now()
    self:Save(cur)
  end
  self.seg = newSeg(kind, opts)
  ns.char.seg = self.seg
  ns.Events:Emit("TRACK_STATE")
  ns.Events:Emit("SESSION_STARTED", self.seg)
  return self.seg
end

function T:Stop(silent)
  local s = self.seg
  if not s or s.kind == "live" then return nil end
  if s.pausedAt then s.pausedTotal = s.pausedTotal + (U.now() - s.pausedAt); s.pausedAt = nil end
  s.stop = U.now()
  local rec = self:Save(s, true)
  self.seg = newSeg("live")
  ns.char.seg = self.seg
  ns.Events:Emit("SESSION_STOPPED", rec, s)
  ns.Events:Emit("TRACK_STATE")
  if not silent and rec then
    ns:Print("Session saved: %s, %s/h, %s XP/h.", U.duration(rec.sec), U.money(T:RatesOf(rec).gph, true), U.number(T:RatesOf(rec).xph))
  end
  return rec, s
end

function T:Pause()
  local s = self.seg
  if not s or s.kind == "live" or s.pausedAt then return end
  s.pausedAt, s.autoPaused = U.now(), false
  ns.Events:Emit("TRACK_STATE")
end

function T:Resume()
  local s = self.seg
  if not s or not s.pausedAt then return end
  s.pausedTotal = s.pausedTotal + (U.now() - s.pausedAt)
  s.pausedAt, s.autoPaused = nil, false
  s.lastActive = U.now()
  ns.Events:Emit("TRACK_STATE")
end

-- Reset the live rates by hand (HUD right-click).
function T:ResetLive()
  local s = self.seg
  if not s or s.kind ~= "live" then return end
  if s.start then s.stop = U.now(); self:Save(s) end
  self.seg = newSeg("live")
  ns.char.seg = self.seg
  ns.Events:Emit("TRACK_STATE")
end

-- ---------------------------------------------------------------- save --
local function gained(s)
  return s.kills > 0 or s.xp > 0 or next(s.items) ~= nil or (s.coin.loot + s.coin.pickpocket + s.coin.box) > 0
end

-- Turn a segment into a compact session record and store it.
function T:Save(s, force)
  if not s.start then return nil end
  local sec = self:Elapsed(s)
  local minSec = (tonumber(ns.db.settings.saveMinMinutes) or 2) * 60
  if not gained(s) or (not force and sec < minSec) or sec <= 0 then return nil end
  local total, vendor, auction, gear = ns.Prices:ValueItems(s.items)
  local rec = {
    id = s.id, kind = s.kind, char = s.char, farm = s.farm, name = s.name,
    map = s.map, zone = s.zone, start = s.start, stop = s.stop or U.now(), sec = sec,
    cLoot = s.coin.loot, cPP = s.coin.pickpocket, cBox = s.coin.box,
    items = U.copy(s.items), src = U.copy(s.src),
    value = total, vVendor = vendor, vAH = auction, vLoot = s.value, vGear = gear,
    kills = s.kills, mobs = U.copy(s.mobs), xp = s.xp, xpKill = s.xpKill, levels = s.levels,
    ppA = s.ppA, ppS = s.ppS, nodes = U.copy(s.nodes), loots = s.loots, loops = s.loops, level = s.level,
  }
  table.insert(ns.db.sessions, rec)
  local max = tonumber(ns.db.settings.maxSessions) or 3000
  if #ns.db.sessions > max then U.trimList(ns.db.sessions, max) end
  ns.Events:Emit("SESSION_SAVED", rec)
  return rec
end

-- ---------------------------------------------------------------- rates --
-- Earned copper for a segment or record using current prices: everything
-- (coin + all items), coin, farmable items, gear.
function T:Earned(s)
  local coin = s.coin and (s.coin.loot + s.coin.pickpocket + s.coin.box) or ((s.cLoot or 0) + (s.cPP or 0) + (s.cBox or 0))
  local farm, gear, total = ns.Prices:FarmValue(s.items)
  return coin + total, coin, farm, gear
end

-- gph is the steady rate (coin + farmable items); gear is reported on its
-- own as gearph because one lucky drop would swamp it.
function T:RatesOf(s)
  local sec = s.sec or self:Elapsed(s)
  local hours = math.max(sec, self.MIN_RATE_SECONDS) / 3600
  local earned, coin, items, gear = self:Earned(s)
  local counted = coin + items
  return {
    sec = sec, earned = earned, counted = counted, coin = coin, items = items, gear = gear,
    gph = counted / hours, xph = (s.xp or 0) / hours, kph = (s.kills or 0) / hours,
    coinph = coin / hours, itemsph = items / hours, gearph = gear / hours,
  }
end

-- Live numbers for the HUD (cached for a second; valuation calls Auctionator).
function T:Rates()
  local now = C.GetTime()
  if self._rates and self._ratesAt and now - self._ratesAt < 1 and self._ratesSeg == self.seg then return self._rates end
  local s = self.seg
  local r
  if not s or not s.start then
    r = { sec = 0, earned = 0, counted = 0, coin = 0, items = 0, gear = 0, gph = 0, xph = 0, kph = 0, coinph = 0, itemsph = 0, gearph = 0 }
  else
    r = self:RatesOf(s)
  end
  self._rates, self._ratesAt, self._ratesSeg = r, now, self.seg
  return r
end

function T:Invalidate() self._ratesAt = nil end
