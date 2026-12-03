-- FarmSense: observed gathering nodes, skinning and fishing.
--
-- A node is identified by kind + map + rounded position. Repeated visits
-- increment one record. Revisit intervals are stored only when the same node
-- is observed again after a plausible gap; they are labelled as observed
-- revisit intervals, never as a verified respawn timer.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local G = { revision = 0 }
ns.Gathering = G

local function db()
  ns.db.gathering = ns.db.gathering or { nodes = {}, skins = {}, fish = {}, revision = 0 }
  local g = ns.db.gathering
  g.nodes = g.nodes or {}
  g.skins = g.skins or {}
  g.fish = g.fish or {}
  g.revision = tonumber(g.revision) or 0
  return g
end

local function bump()
  local g = db()
  g.revision = (g.revision or 0) + 1
  G.revision = g.revision
  ns:Emit("GATHERING_UPDATED", g.revision)
end

function G:Init()
  db()
  self.revision = db().revision
end

function G:Revision() return db().revision end

local function nodeKey(kind, map, x, y)
  return ("%s:%d:%d:%d"):format(kind or "?", tonumber(map) or 0,
    math.floor((x or 0) * 10 + 0.5), math.floor((y or 0) * 10 + 0.5))
end

function G:ClassifyItem(itemID)
  local info = C.GetItemInfo(itemID)
  local name = info and info.name or C.GetItemName(itemID)
  local lower = tostring(name or ""):lower()
  if info then
    local cid, sid = info.classID, info.subclassID
    if cid == 7 then
      if sid == 7 then return "ore", name end
      if sid == 9 then return "herb", name end
      if sid == 6 then return "leather", name end
      if sid == 8 then return "fish", name end
      if sid == 5 then return "cloth", name end
    end
    if cid == 12 then return "quest", name end
  end
  if lower:find("vein", 1, true) or lower:find("deposit", 1, true) or lower:find("ore", 1, true) then return "ore", name end
  if lower:find("herb", 1, true) or lower:find("leaf", 1, true) or lower:find("bloom", 1, true)
    or lower:find("root", 1, true) or lower:find("weed", 1, true) or lower:find("lotus", 1, true)
    or lower:find("mushroom", 1, true) or lower:find("peacebloom", 1, true) or lower:find("silverleaf", 1, true)
    or lower:find("earthroot", 1, true) or lower:find("mageroyal", 1, true) or lower:find("briarthorn", 1, true)
    or lower:find("stranglekelp", 1, true) or lower:find("bruiseweed", 1, true) or lower:find("steelbloom", 1, true)
    or lower:find("kingsblood", 1, true) or lower:find("liferoot", 1, true) or lower:find("fadeleaf", 1, true)
    or lower:find("goldthorn", 1, true) or lower:find("wintersbite", 1, true) or lower:find("firebloom", 1, true)
    or lower:find("sungrass", 1, true) or lower:find("blindweed", 1, true) or lower:find("gromsblood", 1, true)
    or lower:find("sansam", 1, true) or lower:find("dreamfoil", 1, true) or lower:find("silversage", 1, true)
    or lower:find("plaguebloom", 1, true) or lower:find("icecap", 1, true) or lower:find("black lotus", 1, true) then
    return "herb", name
  end
  if lower:find("raw ", 1, true) or lower:find("fish", 1, true) or lower:find("trout", 1, true)
    or lower:find("salmon", 1, true) or lower:find("cod", 1, true) or lower:find("herring", 1, true)
    or lower:find("mackerel", 1, true) or lower:find("snapper", 1, true) or lower:find("eel", 1, true)
    or lower:find("clam", 1, true) or lower:find("squid", 1, true) then
    return "fish", name
  end
  if lower:find("leather", 1, true) or lower:find("hide", 1, true) or lower:find("scale", 1, true) then return "leather", name end
  if lower:find("cloth", 1, true) or lower:find("linen", 1, true) or lower:find("wool", 1, true)
    or lower:find("silk", 1, true) or lower:find("mageweave", 1, true) or lower:find("runecloth", 1, true) then
    return "cloth", name
  end
  return nil, name
end

function G:ClassifyLoot(items)
  local counts = {}
  local first = {}
  for id, n in pairs(items or {}) do
    local kind, name = self:ClassifyItem(tonumber(id))
    if kind and kind ~= "quest" then
      counts[kind] = (counts[kind] or 0) + (U.safeNum(n) or 1)
      first[kind] = first[kind] or { id = tonumber(id), name = name }
    end
  end
  local bestKind, bestN
  for kind, n in pairs(counts) do
    if not bestN or n > bestN then bestKind, bestN = kind, n end
  end
  return bestKind, first[bestKind], counts
end

function G:AddNode(kind, map, x, y, name, itemID, count, items, source)
  if not (kind and map and x and y) then return end
  local g = db()
  local key = nodeKey(kind, map, x, y)
  local now = U.now()
  local rec = g.nodes[key]
  if not rec then
    rec = {
      kind = kind, map = map, x = U.round(x, 2), y = U.round(y, 2),
      name = name or kind, count = 0, visits = 0, items = {},
      firstAt = now, lastAt = 0, revisitSamples = {}, source = source or "observed",
    }
    g.nodes[key] = rec
  end
  rec.items = rec.items or {}
  -- A while loop is unnecessary; clamp obviously bad data.
  count = U.safeNum(count) or 1
  if count <= 0 then count = 1 end
  rec.revisitSamples = rec.revisitSamples or {}
  local gap = rec.lastAt and (now - rec.lastAt) or nil
  if gap and gap >= 30 and gap <= 7200 then
    rec.revisitSamples[#rec.revisitSamples + 1] = gap
    while #rec.revisitSamples > 20 do table.remove(rec.revisitSamples, 1) end
    rec.revisitMedian = U.median(rec.revisitSamples)
  end
  rec.count = (rec.count or 0) + count
  rec.visits = (rec.visits or 0) + 1
  rec.lastAt = now
  rec.name = rec.name or name
  if itemID then rec.items[tostring(itemID)] = (rec.items[tostring(itemID)] or 0) + count end
  for id, n in pairs(items or {}) do
    id = tostring(id)
    rec.items[id] = (rec.items[id] or 0) + (U.safeNum(n) or 0)
  end
  bump()
  if ns.Journal and not rec.seed then ns.Journal:Add("node", ("Gathered %s"):format(rec.name or kind), { map = map, itemID = itemID, count = count, nodeKind = kind }) end
  if ns.Navigation and ns.Navigation.RecordObservation and not rec.seed then ns.Navigation:RecordObservation("node", { name = rec.name or kind, kind = kind, count = count, map = map }) end
  return rec
end

function G:AddSkin(npcID, name, map, x, y, items)
  local g = db()
  local key = tostring(npcID or name or "unknown")
  local rec = g.skins[key]
  if not rec then rec = { npcID = npcID, name = name or "Beast", count = 0, items = {}, firstAt = U.now() }; g.skins[key] = rec end
  rec.count = (rec.count or 0) + 1
  rec.items = rec.items or {}
  rec.lastAt = U.now()
  rec.map, rec.x, rec.y = map, U.round(x or 0, 2), U.round(y or 0, 2)
  for id, n in pairs(items or {}) do rec.items[tostring(id)] = (rec.items[tostring(id)] or 0) + (U.safeNum(n) or 0) end
  bump()
  if ns.Journal then ns.Journal:Add("skin", "Skinned " .. tostring(name or "beast"), { npcID = npcID, name = name, map = map, count = 1 }) end
  if ns.Navigation and ns.Navigation.RecordObservation then ns.Navigation:RecordObservation("skin", { npcID = npcID, name = name, map = map }) end
  return rec
end

function G:AddFish(map, x, y, items)
  local g = db()
  local key = tostring(map or 0)
  local rec = g.fish[key]
  if not rec then rec = { map = map, catches = 0, items = {}, firstAt = U.now() }; g.fish[key] = rec end
  rec.catches = (rec.catches or 0) + 1
  rec.items = rec.items or {}
  rec.lastAt = U.now()
  rec.x, rec.y = U.round(x or 0, 2), U.round(y or 0, 2)
  for id, n in pairs(items or {}) do rec.items[tostring(id)] = (rec.items[tostring(id)] or 0) + (U.safeNum(n) or 0) end
  bump()
  if ns.Journal then ns.Journal:Add("fish", "Fishing catch", { map = map, count = 1 }) end
  if ns.Navigation and ns.Navigation.RecordObservation then ns.Navigation:RecordObservation("fish", { map = map }) end
  return rec
end

function G:RecordGameObjectLoot(map, x, y, items)
  local kind, first, counts = self:ClassifyLoot(items)
  if not kind then return false end
  if kind == "ore" or kind == "herb" then
    self:AddNode(kind, map, x, y, first and first.name or kind, first and first.id, 1, items, "observed")
    return true, kind
  elseif kind == "fish" then
    self:AddFish(map, x, y, items)
    return true, "fish"
  end
  return false
end

function G:GetNodes(kind)
  local out = {}
  for _, rec in pairs(db().nodes) do
    if not kind or rec.kind == kind then out[#out + 1] = rec end
  end
  table.sort(out, function(a, b) return (a.lastAt or 0) > (b.lastAt or 0) end)
  return out
end

function G:NodesNear(map, x, y, radius, limit)
  local out, r2 = {}, (radius or 0.08) ^ 2
  for _, rec in pairs(db().nodes) do
    if rec.map == map and rec.x and rec.y then
      local d = U.distance2(rec.x, rec.y, x, y)
      if d <= r2 then out[#out + 1] = { rec = rec, d = d } end
    end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  local result = {}
  for i = 1, math.min(limit or 10, #out) do
    local r = out[i].rec
    result[#result + 1] = {
      id = nodeKey(r.kind, r.map, r.x, r.y), kind = r.kind, name = r.name,
      map = r.map, x = r.x, y = r.y, visits = r.visits, count = r.count,
      revisitMedian = r.revisitMedian, revisitSamples = #(r.revisitSamples or {}),
      items = r.items, observed = true,
    }
  end
  return result
end

function G:GetSkins()
  local out = {}
  for _, rec in pairs(db().skins) do out[#out + 1] = rec end
  table.sort(out, function(a, b) return (a.lastAt or 0) > (b.lastAt or 0) end)
  return out
end

function G:GetFish()
  local out = {}
  for _, rec in pairs(db().fish) do out[#out + 1] = rec end
  table.sort(out, function(a, b) return (a.lastAt or 0) > (b.lastAt or 0) end)
  return out
end

local function areaLabel(zone, x, y)
  local ew = x < 33 and "west" or x > 66 and "east" or "centre"
  local nsd = y < 33 and "north" or y > 66 and "south" or "mid"
  return ("%s — %s-%s"):format(zone or "Unknown", nsd, ew)
end

-- Coarse, stable groups used by Observations and route building.
function G:GetGroups(kind)
  local groups, seen = {}, {}
  local function add(kindKey, map, x, y, rec, name)
    local cell = 12
    local key = ("%s:%d:%d:%d"):format(kindKey, map or 0, math.floor(x / cell), math.floor(y / cell))
    local g = seen[key]
    if not g then
      local zone = C.GetMapName(map)
      g = { kind = kindKey, map = map, x = 0, y = 0, weight = 0, nodes = {}, count = 0, items = {},
        zone = zone, label = areaLabel(zone, x, y), name = name or zone }
      seen[key] = g; groups[#groups + 1] = g
    end
    local w = (rec.count or 1)
    g.x = (g.x * g.weight + x * w) / (g.weight + w)
    g.y = (g.y * g.weight + y * w) / (g.weight + w)
    g.weight = g.weight + w
    g.count = g.count + w
    g.nodes[#g.nodes + 1] = rec
    for id, n in pairs(rec.items or {}) do g.items[id] = (g.items[id] or 0) + n end
    if rec.revisitMedian and rec.revisitMedian > 0 then
      g.revisitSamples = (g.revisitSamples or 0) + #(rec.revisitSamples or {})
      g.revisitSum = (g.revisitSum or 0) + rec.revisitMedian
      g.revisitCount = (g.revisitCount or 0) + 1
    end
  end
  if kind == "skin" then
    for _, rec in ipairs(self:GetSkins()) do
      if rec.map then add("skin", rec.map, rec.x or 0, rec.y or 0, rec, rec.name) end
    end
  elseif kind == "fish" then
    for _, rec in ipairs(self:GetFish()) do
      if rec.map then add("fish", rec.map, rec.x or 0, rec.y or 0, rec, "Fishing") end
    end
  else
    for _, rec in ipairs(self:GetNodes(kind)) do
      if rec.map then add(rec.kind, rec.map, rec.x, rec.y, rec, rec.name) end
    end
  end
  for _, g in ipairs(groups) do
    if g.revisitCount and g.revisitCount > 0 then g.revisitMedian = g.revisitSum / g.revisitCount end
    g.revisitSum, g.revisitCount = nil, nil
  end
  table.sort(groups, function(a, b)
    if a.map ~= b.map then return (a.map or 0) < (b.map or 0) end
    return (a.count or 0) > (b.count or 0)
  end)
  return groups
end

function G:GetSummary()
  local nodes, skins, fish = 0, 0, 0
  for _, rec in pairs(db().nodes) do nodes = nodes + 1 end
  for _, rec in pairs(db().skins) do skins = skins + 1 end
  for _, rec in pairs(db().fish) do fish = fish + 1 end
  return { nodes = nodes, skins = skins, fish = fish }
end
