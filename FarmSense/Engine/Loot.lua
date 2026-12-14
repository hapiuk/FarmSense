-- FarmSense: what you picked up and where it came from.
--
-- Pickups are confirmed by the client's own loot chat lines (matched against
-- its localized format strings), so auto-loot, quest items and plain-name
-- Forever lines all count once. The open loot window supplies the context:
-- which mob, node, pickpocket target or lockbox it came from. When chat is
-- unavailable (secret values in restricted content) the loot window's slots
-- are committed instead, so nothing is lost or double counted.
--
-- Sources: mob, pickpocket, skin, gather (mining/herbs/objects), fish, box
-- (lockbox/junkbox contents), other (quest rewards, purchases, mail pushes).
local ADDON, ns = ...
local C, U, I = ns.Compat, ns.Util, ns.Items
local L = ns:Module("Loot")

L.SOURCES = {
  mob = "Mobs", pickpocket = "Pickpocket", skin = "Skinning", gather = "Gathering",
  fish = "Fishing", box = "Lockboxes", other = "Other",
}

-- ------------------------------------------------------ chat matching ----
local compiled = {}
local function compile(fmt, anchored)
  local parts, i, first = {}, 1, nil
  while true do
    local s, e, pos, kind = fmt:find("%%(%d?)%$?([sd])", i)
    parts[#parts + 1] = (fmt:sub(i, s and s - 1):gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0"))
    if not s then break end
    first = first or tonumber(pos)
    parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
    i = e + 1
  end
  local p = table.concat(parts)
  return { pat = anchored and ("^" .. p .. "$") or p, swap = first == 2 }
end

local function match(key, text, loose)
  local c = compiled[key]
  if c == nil then
    local fmt = _G[key]
    c = (type(fmt) == "string" and fmt ~= "") and compile(fmt, not loose) or false
    compiled[key] = c
  end
  if not c then return nil end
  local a, b = text:match(c.pat)
  if c.swap then return b, a end
  return a, b
end
L.match = match

-- gain = counts toward farming; pushed lines only count inside a loot context.
local ITEM_KEYS = {
  { "LOOT_ITEM_SELF_MULTIPLE", "loot" }, { "LOOT_ITEM_SELF", "loot" },
  { "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "pushed" }, { "LOOT_ITEM_PUSHED_SELF", "pushed" },
  { "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE", "loot" }, { "LOOT_ITEM_BONUS_ROLL_SELF", "loot" },
  { "LOOT_ITEM_CREATED_SELF_MULTIPLE", "created" }, { "LOOT_ITEM_CREATED_SELF", "created" },
}
local COIN_KEYS = { GOLD_AMOUNT = 10000, SILVER_AMOUNT = 100, COPPER_AMOUNT = 1 }

function L.ParseCoin(text)
  local copper = 0
  for key, mult in pairs(COIN_KEYS) do
    local n = match(key, text, true)
    if n then copper = copper + (tonumber(n) or 0) * mult end
  end
  if copper == 0 then
    -- English fallback for clients without the global strings.
    local g = tonumber(text:match("(%d+)%s+[Gg]old")) or 0
    local s = tonumber(text:match("(%d+)%s+[Ss]ilver")) or 0
    local c = tonumber(text:match("(%d+)%s+[Cc]opper")) or 0
    copper = g * 10000 + s * 100 + c
  end
  return copper
end

-- -------------------------------------------------------- spell context --
-- Spell id lists cover Classic ranks; names are matched too so Forever's own
-- ids still work.
local SPELLS = {
  pickpocket = { 921 }, skin = { 8613, 8617, 8618, 10768 }, fish = { 7620, 7731, 7732, 18248 },
  mining = { 2575, 2576, 3564, 10248 }, herb = { 2366, 2368, 3570, 11993 }, open = { 3365, 6247, 6477, 21651 },
}
local FALLBACK = { pickpocket = "pick pocket", skin = "skinning", fish = "fishing", mining = "mining", herb = "herb", open = "opening" }

function L:SpellKind(spellID)
  spellID = C.Num(spellID)
  if not spellID then return nil end
  if not self.spellNames then
    self.spellIDs, self.spellNames = {}, {}
    for kind, ids in pairs(SPELLS) do
      for _, id in ipairs(ids) do
        self.spellIDs[id] = kind
        local n = C.SpellName(id)
        if n then self.spellNames[n:lower()] = kind end
      end
    end
  end
  if self.spellIDs[spellID] then return self.spellIDs[spellID] end
  local name = C.SpellName(spellID)
  if not name then return nil end
  name = name:lower()
  if self.spellNames[name] then return self.spellNames[name] end
  for kind, frag in pairs(FALLBACK) do if name:find(frag, 1, true) then return kind end end
  return nil
end

L.casts = {} -- [kind] = { at, target }

function L:Init()
  local E = ns.Events
  E:On("UNIT_SPELLCAST_SENT", function(unit, target, _, spellID)
    if unit ~= "player" then return end
    local kind = L:SpellKind(spellID)
    if kind then L.sent = { kind = kind, target = C.Plain(target, "string"), at = C.GetTime() } end
  end)
  E:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit ~= "player" then return end
    local kind = L:SpellKind(spellID)
    if not kind then return end
    local target = (L.sent and L.sent.kind == kind and C.GetTime() - L.sent.at < 10) and L.sent.target or nil
    L.casts[kind] = { at = C.GetTime(), target = target, guid = C.UnitGUID("target") }
    if kind == "pickpocket" then
      ns.Tracker:AddPickAttempt()
      L:PickAttempt(C.NpcIDFromGUID(C.UnitGUID("target")), C.UnitName("target"))
    end
  end)
  E:On("LOOT_OPENED", function() L:OnOpen() end)
  E:On("LOOT_READY", function() L:OnOpen() end)
  E:On("LOOT_SLOT_CLEARED", function(slot) L:OnSlotCleared(slot) end)
  E:On("LOOT_CLOSED", function() L:OnClose() end)
  E:On("CHAT_MSG_LOOT", function(text) L:OnChatLoot(C.Plain(text, "string")) end)
  E:On("CHAT_MSG_MONEY", function(text) L:OnChatMoney(C.Plain(text, "string")) end)
end

local function recent(kind, within)
  local c = L.casts[kind]
  return c and (C.GetTime() - c.at) <= (within or 5) and c or nil
end

-- ------------------------------------------------------------ windows ----
function L:OnOpen()
  local now = C.GetTime()
  if self.ctx and not self.ctx.closed and now - self.ctx.openedAt < 1 then return end
  local n = C.Num(C.Safe(GetNumLootItems)) or 0
  local guid = C.Plain(C.Safe(GetLootSourceInfo, 1), "string")
  local gtype = C.GUIDType(guid)
  local npcID = C.NpcIDFromGUID(guid)
  local ctx = { openedAt = now, guid = guid, slots = {}, cleared = {}, got = {}, coin = 0, chat = 0 }

  local pp, skin, fish = recent("pickpocket", 3), recent("skin", 6), recent("fish", 30)
  local mine, herb, open = recent("mining", 8), recent("herb", 8), recent("open", 8)
  if pp then
    ctx.src, ctx.npc = "pickpocket", npcID or C.NpcIDFromGUID(pp.guid)
    ctx.name = C.UnitName("target")
    L.casts.pickpocket = nil
  elseif gtype == "Item" then
    ctx.src = "box"
  elseif gtype == "Creature" or gtype == "Vehicle" then
    if skin and (not skin.guid or skin.guid == guid) then ctx.src, ctx.npc = "skin", npcID; L.casts.skin = nil
    else ctx.src, ctx.npc = "mob", npcID end
    ctx.name = (C.UnitGUID("target") == guid) and C.UnitName("target") or nil
  elseif fish and (gtype == "GameObject" or not guid) then
    ctx.src, ctx.node, ctx.nodeKind = "fish", "Fishing", "fish"
  elseif gtype == "GameObject" then
    local c = mine or herb or open
    ctx.src = "gather"
    ctx.nodeKind = (mine and "mining") or (herb and "herb") or "object"
    ctx.node = c and c.target or ("Object " .. tostring(npcID or "?"))
  elseif fish then
    ctx.src, ctx.node, ctx.nodeKind = "fish", "Fishing", "fish"
  else
    ctx.src = "mob"
  end

  for slot = 1, n do
    local _, name, qty, _, quality = C.Safe(GetLootSlotInfo, slot)
    local link = C.Plain(C.Safe(GetLootSlotLink, slot), "string")
    local stype = C.Num(C.Safe(GetLootSlotType, slot))
    local id = C.ItemIDFromLink(link)
    if id then
      ctx.slots[slot] = { id = id, n = C.Num(qty) or 1 }
    elseif stype == 2 or (not id and C.Plain(name, "string") and L.ParseCoin(name) > 0) then
      ctx.slots[slot] = { coin = L.ParseCoin(C.Plain(name, "string") or "") }
    end
  end
  ctx.pos = ns.Mapping:Player()
  self.ctx = ctx
  ns.Tracker:AddLootWindow()
  if ctx.src == "pickpocket" and next(ctx.slots) then ns.Tracker:AddPickSuccess() end
  -- A corpse we never saw die (target lost, AoE) still counts as a kill.
  if ctx.src == "mob" and guid then ns.Combat:KillFromLoot(guid, ctx.npc, ctx.name, ctx.pos) end
end

function L:OnSlotCleared(slot)
  local ctx = self.ctx
  slot = C.Num(slot)
  if ctx and not ctx.closed and slot then ctx.cleared[slot] = true end
end

function L:OnClose()
  local ctx = self.ctx
  if not ctx or ctx.closed then return end
  ctx.closed, ctx.closedAt = true, C.GetTime()
  -- Chat lines can trail the window by a moment; settle after 1.5s.
  if not C.Timer(1.5, function() L:Finalize(ctx) end) then self:Finalize(ctx) end
end

-- The loot context a chat line belongs to (open window, or one that just
-- closed), else nil.
function L:Context()
  local ctx = self.ctx
  if not ctx or ctx.done then return nil end
  if not ctx.closed then return ctx end
  if C.GetTime() - ctx.closedAt <= 1.5 then return ctx end
  return nil
end

function L:Finalize(ctx)
  if ctx.done then return end
  ctx.done = true
  -- Commit slots chat did not confirm. With no LOOT_SLOT_CLEARED events
  -- (auto loot on some builds) every slot is taken to be looted.
  local anyCleared = next(ctx.cleared) ~= nil
  if ctx.chat == 0 or not self.chatWorks then
    for slot, s in pairs(ctx.slots) do
      if not anyCleared or ctx.cleared[slot] then
        if s.id then
          local missing = s.n - (ctx.got[s.id] or 0)
          if missing > 0 then self:Gain(s.id, missing, ctx.src, ctx, true) end
        elseif s.coin and s.coin > 0 and not self.coinChatWorks and ctx.coin == 0 then
          self:GainCoin(s.coin, ctx.src, ctx)
        end
      end
    end
  end
  self:RecordContext(ctx)
end

-- ------------------------------------------------------------- chat -----
function L:OnChatLoot(text)
  if not text then return end
  for _, k in ipairs(ITEM_KEYS) do
    local item, count = match(k[1], text)
    if item then
      local id = I:FromChat(item)
      if not id then return end
      local n = tonumber(count) or 1
      local ctx = self:Context()
      if k[2] == "created" then return end
      if k[2] == "pushed" and not ctx then
        self:Feed({ id = id, n = n, src = "other" })
        self:CountItem(id, n, "other")
        return
      end
      self.chatWorks = true
      if ctx then ctx.chat = ctx.chat + 1 end
      self:Gain(id, n, ctx and ctx.src or "mob", ctx)
      return
    end
  end
end

function L:OnChatMoney(text)
  if not text then return end
  local copper = L.ParseCoin(text)
  if copper <= 0 then return end
  self.coinChatWorks = true
  local ctx = self:Context()
  self:GainCoin(copper, ctx and ctx.src or "mob", ctx)
end

-- ------------------------------------------------------------- record ----
function L:Gain(id, n, src, ctx)
  if ctx then ctx.got[id] = (ctx.got[id] or 0) + n end
  local value = ns.Prices:Unit(id)
  ns.Tracker:AddItem(id, n, src, value)
  if src ~= "other" then ns.Spots:Earn(ns.Prices:RateUnit(id) * n) end
  self:CountItem(id, n, src)
  self:Feed({ id = id, n = n, src = src, value = value * n })
  ns.Prices:Sample(id)
end

function L:GainCoin(copper, src, ctx)
  if ctx then ctx.coin = ctx.coin + copper end
  local kind = (src == "pickpocket" or src == "box") and src or "loot"
  ns.Ledger:ExpectCoin(copper, kind)
  ns.Tracker:AddCoin(copper, kind)
  if src ~= "other" then ns.Spots:Earn(copper) end
  if ns.db.settings.hudFeedCoin then self:Feed({ coin = copper, src = src }) end
end

function L:CountItem(id, n, src)
  local r = ns.db.items[id]
  if not r then r = { n = 0, src = {}, first = U.now() }; ns.db.items[id] = r end
  r.n = r.n + n
  r.src[src] = (r.src[src] or 0) + n
  r.last = U.now()
  I:Remember(id)
  -- Daily pickup log (farming sources only): what you pick up regularly.
  if src ~= "other" then
    local days = ns.db.picks[id]
    if not days then days = {}; ns.db.picks[id] = days end
    local d = U.day()
    days[d] = (days[d] or 0) + n
  end
end

function L:Feed(entry)
  entry.t = U.now()
  local feed = ns.db.feed
  feed[#feed + 1] = entry
  if #feed > 250 then U.trimList(feed, 200) end
  ns.Events:Emit("FEED", entry)
end

local function addPlace(places, pos, cap)
  if not pos then return end
  local p = places[pos.map]
  if not p then p = { n = 0, pts = {} }; places[pos.map] = p end
  p.n = p.n + 1
  local pts = p.pts
  if #pts < (cap or 40) then pts[#pts + 1] = { U.round(pos.x, 4), U.round(pos.y, 4) }
  else pts[(p.n % (cap or 40)) + 1] = { U.round(pos.x, 4), U.round(pos.y, 4) } end
end
L.addPlace = addPlace

-- Per-window aggregates: drop rates per mob, yields per node.
function L:RecordContext(ctx)
  local db = ns.db
  if (ctx.src == "mob" or ctx.src == "pickpocket" or ctx.src == "skin") and ctx.npc then
    local m = ns.Combat:Mob(ctx.npc, ctx.name)
    local bucket
    if ctx.src == "mob" then
      m.loots = (m.loots or 0) + 1
      m.coin = (m.coin or 0) + ctx.coin
      bucket = m.drops
    elseif ctx.src == "pickpocket" then
      m.pp = m.pp or { n = 0, coin = 0, drops = {} }
      m.pp.n = m.pp.n + (next(ctx.slots) and 1 or 0)
      m.pp.coin = m.pp.coin + ctx.coin
      bucket = m.pp.drops
    else
      m.skin = m.skin or { n = 0, drops = {} }
      m.skin.n = m.skin.n + 1
      bucket = m.skin.drops
    end
    for id, n in pairs(ctx.got) do
      local d = bucket[id]
      if not d then d = { n = 0, w = 0 }; bucket[id] = d end
      d.n, d.w = d.n + n, d.w + 1
    end
    m.last = U.now()
  elseif (ctx.src == "gather" or ctx.src == "fish") and ctx.node then
    local key = ctx.src == "fish" and ("Fishing - " .. C.ZoneText()) or ctx.node
    local node = db.nodes[key]
    if not node then node = { kind = ctx.nodeKind, n = 0, drops = {}, places = {} }; db.nodes[key] = node end
    node.n = node.n + 1
    node.last = U.now()
    for id, n in pairs(ctx.got) do node.drops[id] = (node.drops[id] or 0) + n end
    addPlace(node.places, ctx.pos, 60)
    ns.Spots:Gather(key, ctx.pos)
    ns.Tracker:AddNode(ctx.nodeKind or "object")
    ns.Events:Emit("NODE", key, ctx)
  end
  ns.Events:Emit("LOOT_DONE", ctx)
end

-- Pickpocket attempts are counted per cast, successes per window.
function L:PickAttempt(npcID, name)
  if not npcID then return end
  local m = ns.Combat:Mob(npcID, name)
  m.pp = m.pp or { n = 0, coin = 0, drops = {} }
  m.pp.a = (m.pp.a or 0) + 1
  ns.Spots:Pick(npcID, ns.Mapping:Player())
end

-- Recent feed entries, newest first.
function L:Recent(n)
  local out, feed = {}, ns.db.feed
  for i = #feed, math.max(1, #feed - (n or 10) + 1), -1 do out[#out + 1] = feed[i] end
  return out
end
