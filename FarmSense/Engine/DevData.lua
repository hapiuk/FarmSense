-- FarmSense: optional, local-only developer data collection.
-- Nothing is uploaded. Players can inspect/copy the SavedVariables or the
-- summary when they choose to share data with the project.
local ADDON, ns = ...
local C = ns.Compat
local U = ns.Util

local D = {}
ns.DevData = D

local CAP = 600

function D:Init()
  ns.db.dev = ns.db.dev or { paths = {}, transit = {}, pois = {} }
  ns.db.dev.paths = ns.db.dev.paths or {}
  ns.db.dev.transit = ns.db.dev.transit or {}
  ns.db.dev.pois = ns.db.dev.pois or {}
  local E = ns.Events
  if not E then return end
  local function add(kind, rec)
    local bucket = ns.db.dev[kind]
    if not bucket then return end
    table.insert(bucket, 1, rec)
    while #bucket > CAP do table.remove(bucket) end
  end
  local function playerPoint()
    local p = ns:GetPlayer()
    local x, y = C.GetPlayerMapPosition(p.mapID)
    return { map = p.mapID, zone = p.zone, x = x, y = y, at = U.now() }
  end
  E:Register("PLAYER_STOPPED_MOVING", function()
    if not ns.db.settings.shareGameplayData then return end
    local pt = playerPoint()
    if pt.map and pt.x and pt.y then add("paths", pt) end
  end)
  E:Register("ZONE_CHANGED_NEW_AREA", function()
    if not ns.db.settings.shareGameplayData then return end
    local pt = playerPoint()
    if pt.map and pt.x and pt.y then add("paths", pt) end
  end)
  E:Register("TAXIMAP_OPENED", function()
    if not ns.db.settings.shareGameplayData then return end
    local pt = playerPoint()
    pt.kind = "taxi"; pt.name = UnitName and UnitName("npc") or nil
    add("transit", pt)
  end)
  E:Register("GOSSIP_SHOW", function()
    if not ns.db.settings.shareGameplayData then return end
    local pt = playerPoint()
    local guid = UnitGUID and UnitGUID("npc")
    pt.kind = "gossip"; pt.npcID = type(guid) == "string" and tonumber(guid:match("-(%d+)$")) or nil
    pt.name = UnitName and UnitName("npc") or nil
    add("pois", pt)
  end)
  E:Register("UNIT_ENTERED_VEHICLE", function(_, unit)
    if not ns.db.settings.shareGameplayData then return end
    local pt = playerPoint()
    pt.kind = "vehicle"; pt.name = UnitName and UnitName(unit) or nil
    add("transit", pt)
  end)
  E:Register("UNIT_EXITED_VEHICLE", function(_, unit)
    if not ns.db.settings.shareGameplayData then return end
    local pt = playerPoint()
    pt.kind = "vehicle-exit"; pt.name = UnitName and UnitName(unit) or nil
    add("transit", pt)
  end)
end

function D:Status()
  local dev = ns.db.dev or {}
  return {
    paths = #(dev.paths or {}), transit = #(dev.transit or {}), pois = #(dev.pois or {}),
    enabled = ns.db.settings.shareGameplayData == true,
  }
end

function D:Clear()
  ns.db.dev = { paths = {}, transit = {}, pois = {} }
  ns:Emit("SETTINGS_CHANGED")
end

function D:Summary()
  local s = self:Status()
  return ("Player-contributed data (local only): paths=%d transit=%d POIs=%d; collection=%s"):format(
    s.paths, s.transit, s.pois, s.enabled and "enabled" or "disabled")
end
