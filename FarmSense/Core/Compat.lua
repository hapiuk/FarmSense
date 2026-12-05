-- FarmSense: defensive layer over the WoW Forever client API.
-- Every client call is feature-detected and pcall-wrapped, and secret values
-- (12.x restricted values) are treated as "unknown" instead of erroring.
local ADDON, ns = ...
local C = ns:Module("Compat")

local type, pcall, tonumber, tostring = type, pcall, tonumber, tostring

function C.Safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f = pcall(fn, ...)
  if ok then return a, b, c, d, e, f end
  return nil
end

function C.IsSecret(v)
  if v == nil or not issecretvalue then return false end
  local ok, s = pcall(issecretvalue, v)
  return ok and s == true
end

-- v when it is a readable value of the wanted Lua type, else nil.
function C.Plain(v, kind)
  if v == nil or C.IsSecret(v) then return nil end
  if kind and type(v) ~= kind then return nil end
  return v
end

function C.Num(v)
  if type(v) ~= "number" or C.IsSecret(v) then return nil end
  return v
end

-- ------------------------------------------------------------- addons ----
function C.IsAddOnLoaded(name)
  local v
  if C_AddOns and C_AddOns.IsAddOnLoaded then v = C.Safe(C_AddOns.IsAddOnLoaded, name) end
  if v == nil and IsAddOnLoaded then v = C.Safe(IsAddOnLoaded, name) end
  return v == true or v == 1
end

-- ------------------------------------------------------------- player ----
function C.InCombat()
  if InCombatLockdown and C.Safe(InCombatLockdown) then return true end
  return false
end

function C.Level() return C.Num(C.Safe(UnitLevel, "player")) or 1 end
function C.MaxLevel()
  local v = C.Num(C.Safe(GetMaxPlayerLevel)) or C.Num(_G.MAX_PLAYER_LEVEL)
  return v or 60
end
function C.XP() return C.Num(C.Safe(UnitXP, "player")) or 0 end
function C.XPMax() return C.Num(C.Safe(UnitXPMax, "player")) or 0 end
function C.RestedXP() return C.Num(C.Safe(GetXPExhaustion)) or 0 end
function C.Money() return C.Num(C.Safe(GetMoney)) or 0 end

function C.ClassToken()
  local _, token = C.Safe(UnitClass, "player")
  return C.Plain(token, "string") or "WARRIOR"
end
function C.ClassName()
  local name = C.Safe(UnitClass, "player")
  return C.Plain(name, "string") or "Unknown"
end
function C.Race()
  local name = C.Safe(UnitRace, "player")
  return C.Plain(name, "string") or ""
end
function C.Faction()
  local f = C.Safe(UnitFactionGroup, "player")
  return C.Plain(f, "string") or "Neutral"
end
function C.PlayerName()
  local n = C.Safe(UnitName, "player")
  return C.Plain(n, "string") or "Unknown"
end

-- Forever has returned an empty realm from GetRealmName on some builds, so
-- fall back through the normalized realm and finally a fixed label. The key
-- just has to be stable per character.
function C.Realm()
  local r = C.Plain(C.Safe(GetRealmName), "string")
  if not r or r == "" then r = C.Plain(C.Safe(GetNormalizedRealmName), "string") end
  if not r or r == "" then r = "Forever" end
  return r
end

function C.UnitGUID(unit)
  return C.Plain(C.Safe(UnitGUID, unit), "string")
end
function C.UnitName(unit)
  return C.Plain(C.Safe(UnitName, unit), "string")
end
function C.UnitLevel(unit) return C.Num(C.Safe(UnitLevel, unit)) end

-- Creature-<0>-<server>-<instance>-<zone>-<npcID>-<spawn>
function C.NpcIDFromGUID(guid)
  if type(guid) ~= "string" then return nil end
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind == "Creature" or kind == "Vehicle" or kind == "Pet" then return tonumber(id), kind end
  if kind == "GameObject" then return tonumber(id), kind end
  return nil, guid:match("^(%a+)")
end

function C.GUIDType(guid)
  if type(guid) ~= "string" then return nil end
  return guid:match("^(%a+)")
end

-- Professions: { { name, rank, max } } from the skill line list.
function C.Professions()
  local out = {}
  local n = C.Num(C.Safe(GetNumSkillLines)) or 0
  local section
  for i = 1, n do
    local name, header, _, rank, _, _, maxRank = C.Safe(GetSkillLineInfo, i)
    name = C.Plain(name, "string")
    if header then section = name
    elseif name and rank then
      local s = section and section:lower() or ""
      if s:find("profession") or s:find("secondary") then
        out[#out + 1] = { name = name, rank = C.Num(rank) or 0, max = C.Num(maxRank) or 0 }
      end
    end
  end
  return out
end

-- -------------------------------------------------------------- items ----
local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstantFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

function C.ItemInfo(item)
  if item == nil or type(GetItemInfoFn) ~= "function" then return nil end
  local ok, name, link, quality, ilvl, req, typ, sub, stack, equip, icon, sell, classID, subID, bind =
    pcall(GetItemInfoFn, item)
  if not ok or C.Plain(name, "string") == nil then return nil end
  return {
    name = name, link = link, quality = C.Num(quality) or 1, ilvl = C.Num(ilvl), reqLevel = C.Num(req),
    type = typ, subType = sub, stack = C.Num(stack) or 1, equip = equip, icon = icon,
    sell = C.Num(sell) or 0, classID = C.Num(classID), subclassID = C.Num(subID), bind = C.Num(bind),
  }
end

-- id, icon, classID, subclassID without needing the item cache. Accepts an
-- item name for items in the player's possession or cache.
function C.ItemInstant(item)
  if item == nil or type(GetItemInfoInstantFn) ~= "function" then return nil end
  local ok, id, _, _, _, icon, classID, subID = pcall(GetItemInfoInstantFn, item)
  if not ok then return nil end
  return C.Num(id), icon, C.Num(classID), C.Num(subID)
end

function C.RequestItem(id)
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

function C.ItemIDFromLink(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

-- ---------------------------------------------------------- containers ---
function C.NumSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C.Num(C.Safe(C_Container.GetContainerNumSlots, bag)) or 0 end
  return C.Num(C.Safe(GetContainerNumSlots, bag)) or 0
end

-- itemID, count for a bag slot
function C.SlotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C.Safe(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) == "table" then
      return C.Num(info.itemID), C.Num(info.stackCount) or 1, C.Plain(info.hyperlink, "string")
    end
    return nil
  end
  if GetContainerItemInfo then
    local _, count, _, _, _, _, link, _, _, id = C.Safe(GetContainerItemInfo, bag, slot)
    return C.Num(id) or C.ItemIDFromLink(link), C.Num(count) or 1, link
  end
  return nil
end

-- ---------------------------------------------------------------- maps ---
function C.MapID()
  if C_Map and C_Map.GetBestMapForUnit then return C.Num(C.Safe(C_Map.GetBestMapForUnit, "player")) end
  return nil
end

function C.MapInfo(mapID)
  if not (mapID and C_Map and C_Map.GetMapInfo) then return nil end
  return C.Safe(C_Map.GetMapInfo, mapID)
end

function C.MapName(mapID)
  local info = C.MapInfo(mapID)
  if type(info) == "table" and C.Plain(info.name, "string") then return info.name end
  return mapID and ("Map " .. tostring(mapID)) or "Unknown"
end

function C.ZoneText() return C.Plain(C.Safe(GetZoneText), "string") or "" end
function C.SubZoneText() return C.Plain(C.Safe(GetSubZoneText), "string") or "" end

-- Player position on a map as 0..1 fractions.
function C.PlayerPos(mapID)
  mapID = mapID or C.MapID()
  if not (mapID and C_Map and C_Map.GetPlayerMapPosition) then return nil end
  local pos = C.Safe(C_Map.GetPlayerMapPosition, mapID, "player")
  if not (pos and pos.GetXY) then return nil end
  local ok, x, y = pcall(pos.GetXY, pos)
  x, y = C.Num(x), C.Num(y)
  if ok and x and y and (x ~= 0 or y ~= 0) and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return x, y, mapID end
  return nil
end

C._world = {}
-- continentID, worldX, worldY for a 0..1 map position.
function C.WorldPos(mapID, x, y)
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D and mapID) then return nil end
  local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
  if not (ok and cont and pos and pos.GetXY) then return nil end
  local ok2, wx, wy = pcall(pos.GetXY, pos)
  wx, wy = C.Num(wx), C.Num(wy)
  if not (ok2 and wx and wy) then return nil end
  return C.Num(cont), wx, wy
end

-- Map size in yards (cached).
C._size = {}
function C.MapSize(mapID)
  if not mapID then return nil end
  local c = C._size[mapID]
  if c then return c[1], c[2] end
  local w, h
  if C_Map and C_Map.GetMapWorldSize then
    w, h = C.Safe(C_Map.GetMapWorldSize, mapID)
    w, h = C.Num(w), C.Num(h)
  end
  if not (w and h and w > 0 and h > 0) then
    local c0, x0, y0 = C.WorldPos(mapID, 0, 0)
    local c1, x1, y1 = C.WorldPos(mapID, 1, 1)
    if c0 and c1 and c0 == c1 then w, h = math.abs(y1 - y0), math.abs(x1 - x0) end
  end
  if w and h and w > 0 and h > 0 then C._size[mapID] = { w, h }; return w, h end
  return nil
end

-- ------------------------------------------------------------- minimap ---
local ZOOM = {
  indoor = { [0] = 300, 240, 180, 120, 80, 50 },
  outdoor = { [0] = 466.667, 400, 333.333, 266.667, 200, 133.333 },
}
-- Radius in yards the minimap currently shows.
function C.MinimapRadius()
  if C_Minimap and C_Minimap.GetViewRadius then
    local r = C.Num(C.Safe(C_Minimap.GetViewRadius))
    if r and r > 0 then return r end
  end
  if not (Minimap and Minimap.GetZoom) then return nil end
  local z = C.Num(C.Safe(Minimap.GetZoom, Minimap)) or 0
  z = math.max(0, math.min(5, math.floor(z + 0.5)))
  local indoors = IsIndoors and C.Safe(IsIndoors)
  return (indoors and ZOOM.indoor or ZOOM.outdoor)[z] / 2
end

function C.MinimapShape()
  if type(GetMinimapShape) == "function" then
    local s = C.Safe(GetMinimapShape)
    if type(s) == "string" then return s end
  end
  return "ROUND"
end

function C.MinimapRotates()
  return C.Safe(GetCVar, "rotateMinimap") == "1"
end

function C.PlayerFacing()
  return C.Num(C.Safe(GetPlayerFacing)) or 0
end

function C.OpenWorldMap(mapID)
  if C.InCombat() then return false end
  if C_Map and C_Map.OpenWorldMap and mapID then
    if pcall(C_Map.OpenWorldMap, mapID) then return true end
  end
  if ToggleWorldMap then pcall(ToggleWorldMap); return true end
  return false
end

-- --------------------------------------------------------------- spells --
function C.SpellName(id)
  if C_Spell and C_Spell.GetSpellName then
    local n = C.Safe(C_Spell.GetSpellName, id)
    if C.Plain(n, "string") then return n end
  end
  if GetSpellInfo then
    local n = C.Safe(GetSpellInfo, id)
    if C.Plain(n, "string") then return n end
  end
  return nil
end

-- ----------------------------------------------------------------- misc --
function C.Timer(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, function() pcall(fn) end); return true end
  return false
end

function C.Ticker(sec, fn)
  if C_Timer and C_Timer.NewTicker then return C_Timer.NewTicker(sec, function() pcall(fn) end) end
  return nil
end

function C.GetTime() return C.Num(C.Safe(GetTime)) or 0 end
