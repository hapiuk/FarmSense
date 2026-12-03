-- FarmSense: thin, defensive compatibility layer over the WoW Forever client.
-- Every client call is feature-detected and pcall-wrapped. Missing APIs lower
-- confidence or hide a visual; they never abort initialization.
local ADDON, ns = ...
local C = {}
ns.Compat = C

local type, pcall, tonumber, tostring, floor = type, pcall, tonumber, tostring, math.floor

function C.Safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
  return nil
end

function C.IsSecret(v)
  if v == nil then return false end
  if issecretvalue then
    local ok, secret = pcall(issecretvalue, v)
    if ok and secret then return true end
  end
  return false
end

function C.Num(v)
  if type(v) ~= "number" then return nil end
  if C.IsSecret(v) then return nil end
  local ok, n = pcall(function() return v + 0 end)
  if ok and type(n) == "number" then return n end
  return nil
end

-- --- Addon metadata / detection -------------------------------------------

function C.GetAddOnVersion(name)
  local v
  if C_AddOns and C_AddOns.GetAddOnMetadata then
    v = C.Safe(C_AddOns.GetAddOnMetadata, name, "Version")
  end
  if not v and GetAddOnMetadata then v = C.Safe(GetAddOnMetadata, name, "Version") end
  return v
end

function C.IsAddOnLoaded(name)
  local loaded
  if C_AddOns and C_AddOns.IsAddOnLoaded then
    loaded = C.Safe(C_AddOns.IsAddOnLoaded, name)
  end
  if loaded == nil and IsAddOnLoaded then loaded = C.Safe(IsAddOnLoaded, name) end
  return loaded == true or loaded == 1
end

-- --- Time / combat ---------------------------------------------------------

function C.GetTime()
  local t = C.Safe(GetTime)
  return C.Num(t) or 0
end

function C.Epoch() return time() end

function C.IsInCombat()
  if InCombatLockdown then
    local ok, v = pcall(InCombatLockdown)
    if ok and v then return true end
  end
  if UnitAffectingCombat then
    local ok, v = pcall(UnitAffectingCombat, "player")
    if ok and v then return true end
  end
  return false
end

-- --- Player ----------------------------------------------------------------

function C.GetLevel() return C.Num(C.Safe(UnitLevel, "player")) or 1 end
function C.GetClassToken()
  local _, token = C.Safe(UnitClass, "player")
  return token or "WARRIOR"
end
function C.GetClassName()
  local name = C.Safe(UnitClass, "player")
  return name or "Unknown"
end
function C.GetFaction()
  local f = C.Safe(UnitFactionGroup, "player")
  return f == "Alliance" and "Alliance" or f == "Horde" and "Horde" or "Neutral"
end
function C.GetPlayerName() return C.Safe(UnitName, "player") or "Unknown" end
function C.GetRealm() return C.Safe(GetRealmName) or "Unknown" end
function C.GetFullName() return C.GetPlayerName() .. " - " .. C.GetRealm() end
function C.GetMoney() return C.Num(C.Safe(GetMoney)) or 0 end
function C.GetXP() return C.Num(C.Safe(UnitXP, "player")) or 0 end
function C.GetXPMax() return C.Num(C.Safe(UnitXPMax, "player")) or 0 end
function C.GetZoneText() return C.Safe(GetZoneText) or "" end
function C.GetSubZoneText() return C.Safe(GetSubZoneText) or "" end
function C.GetPlayerFacing()
  local f = C.Num(C.Safe(GetPlayerFacing))
  return f
end

function C.GetProfessions()
  local out = {}
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return out end
  local ok, p1, p2, p3, p4, p5, p6, p7 = pcall(GetProfessions)
  if not ok then return out end
  for _, idx in ipairs({ p1, p2, p3, p4, p5, p6, p7 }) do
    local i = C.Num(idx)
    if i then
      local ok2, name, icon, rank, maxRank = pcall(GetProfessionInfo, i)
      if ok2 and type(name) == "string" then
        out[#out + 1] = {
          name = name,
          icon = icon,
          rank = C.Num(rank) or 0,
          maxRank = C.Num(maxRank) or 0,
          token = name:lower():gsub("%s+", ""),
        }
      end
    end
  end
  return out
end

function C.HasProfession(token)
  if type(token) ~= "string" then return false end
  token = token:lower()
  for _, p in ipairs(C.GetProfessions()) do
    if p.token == token or p.name:lower():find(token, 1, true) then return true, p end
  end
  return false
end

-- --- Items -----------------------------------------------------------------

function C.GetItemInfo(item)
  if item == nil then return nil end
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if type(fn) ~= "function" then return nil end
  -- The API returns 15 values; call it directly so nothing is lost.
  local ok, a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p = pcall(fn, item)
  if not ok or a == nil then return nil end
  return {
    name = a, link = b, quality = c, itemLevel = d, reqLevel = e,
    itemType = f, itemSubType = g, maxStack = h, equipSlot = i, icon = j,
    vendorPrice = C.Num(k), classID = C.Num(l), subclassID = C.Num(m),
    bindType = C.Num(n), expansionID = C.Num(o),
  }
end

function C.GetItemName(id)
  local info = C.GetItemInfo(id)
  if info and info.name then return info.name end
  local d = ns.Data and ns.Data.Items and ns.Data.Items[id]
  return d or ("Item " .. tostring(id))
end

function C.GetItemIcon(id)
  local info = C.GetItemInfo(id)
  if info and info.icon then return info.icon end
  if C_Item and C_Item.GetItemIconByID then
    local icon = C.Safe(C_Item.GetItemIconByID, id)
    if icon then return icon end
  end
  if GetItemIcon then
    local icon = C.Safe(GetItemIcon, id)
    if icon then return icon end
  end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Vendor SELL price only. Auctionator's vendor cache is a merchant BUY price
-- and must never be substituted here.
function C.GetItemVendorPrice(id)
  local info = C.GetItemInfo(id)
  if not info then return nil, "unknown" end
  if info.classID == 12 then return 0, "quest" end
  local v = C.Num(info.vendorPrice)
  if v and v > 0 then return v, "client" end
  return nil, "unknown"
end

function C.RequestItemData(ids)
  if not (C_Item and C_Item.RequestLoadItemDataByID) then return false end
  local any = false
  for _, id in ipairs(ids or {}) do
    local ok = pcall(C_Item.RequestLoadItemDataByID, id)
    if ok then any = true end
  end
  return any
end

function C.GetItemCount(itemID)
  if type(GetItemCount) ~= "function" then return 0 end
  return C.Num(C.Safe(GetItemCount, itemID, false)) or 0
end

-- --- Containers ------------------------------------------------------------

function C.GetContainerNumSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then
    return C.Num(C.Safe(C_Container.GetContainerNumSlots, bag))
  end
  if GetContainerNumSlots then return C.Num(C.Safe(GetContainerNumSlots, bag)) end
  return nil
end

function C.GetContainerItemID(bag, slot)
  if C_Container and C_Container.GetContainerItemID then
    local id = C.Num(C.Safe(C_Container.GetContainerItemID, bag, slot))
    if id then return id end
  end
  if GetContainerItemID then
    local id = C.Num(C.Safe(GetContainerItemID, bag, slot))
    if id then return id end
  end
  local link
  if C_Container and C_Container.GetContainerItemLink then
    link = C.Safe(C_Container.GetContainerItemLink, bag, slot)
  end
  if not link and GetContainerItemLink then link = C.Safe(GetContainerItemLink, bag, slot) end
  return link and tonumber(tostring(link):match("item:(%d+)")) or nil
end

function C.GetContainerItemInfo(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    return C.Safe(C_Container.GetContainerItemInfo, bag, slot)
  end
  return nil
end

-- --- Maps ------------------------------------------------------------------

function C.GetMapID()
  local map
  if C_Map and C_Map.GetBestMapForUnit then map = C.Safe(C_Map.GetBestMapForUnit, "player") end
  if not map and GetCurrentMapAreaID then map = C.Safe(GetCurrentMapAreaID) end
  return C.Num(map)
end

function C.GetMapInfo(mapID)
  if not mapID then return nil end
  if C_Map and C_Map.GetMapInfo then return C.Safe(C_Map.GetMapInfo, mapID) end
  return nil
end

function C.GetMapName(mapID)
  local info = C.GetMapInfo(mapID)
  if info and info.name then return info.name end
  local d = ns.Data and ns.Data.Zones and ns.Data.Zones[mapID]
  return d and d.name or ("Map " .. tostring(mapID))
end

function C.GetContinentName(mapID)
  local d = ns.Data and ns.Data.Zones and ns.Data.Zones[mapID]
  if d and d.continent then return d.continent end
  local info = C.GetMapInfo(mapID)
  if info and info.mapType == 2 then return info.name or "Unknown" end
  return "Unknown"
end

-- Player position on a map, returned as 0-100 percent.
function C.GetPlayerMapPosition(mapID)
  if not mapID then return nil end
  if C_Map and C_Map.GetPlayerMapPosition then
    local pos = C.Safe(C_Map.GetPlayerMapPosition, mapID, "player")
    if pos and pos.GetXY then
      local ok, x, y = pcall(pos.GetXY, pos)
      x, y = C.Num(x), C.Num(y)
      if ok and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return x * 100, y * 100
      end
    end
  end
  if GetPlayerMapPosition then
    local x, y = C.Safe(GetPlayerMapPosition, "player")
    x, y = C.Num(x), C.Num(y)
    if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return x * 100, y * 100 end
  end
  return nil
end

-- Map size in world yards. Uses the client's own accessor when available;
-- otherwise derives it from two world positions (axis-agnostic distance).
C._mapSize = {}
C._continent = {}

function C.GetMapWorldSize(mapID)
  if not mapID then return nil end
  local cached = C._mapSize[mapID]
  if cached then return cached[1], cached[2] end
  if C_Map and C_Map.GetMapWorldSize then
    local ok, w, h = pcall(C_Map.GetMapWorldSize, mapID)
    w, h = C.Num(w), C.Num(h)
    if ok and w and h and w > 0 and h > 0 then C._mapSize[mapID] = { w, h }; return w, h end
  end
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local function world(x, y)
    local p = CreateVector2D(x, y)
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, p)
    if not (ok and continent and pos and pos.GetXY) then return nil end
    local okxy, wx, wy = pcall(pos.GetXY, pos)
    if not okxy then return nil end
    wx, wy = C.Num(wx), C.Num(wy)
    if not (wx and wy) then return nil end
    return continent, wx, wy
  end
  local c0, x0, y0 = world(0, 0)
  local c1, x1, y1 = world(1, 1)
  if c0 and c1 and c0 == c1 then
    local w = math.abs(x1 - x0)
    local h = math.abs(y1 - y0)
    if w > 0 and h > 0 then C._mapSize[mapID] = { w, h }; return w, h end
  end
  return nil
end

function C.GetWorldPos(mapID, x01, y01)
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local p = CreateVector2D(x01, y01)
  local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, p)
  if not (ok and continent and pos and pos.GetXY) then return nil end
  local ox, wx, wy = pcall(pos.GetXY, pos)
  if not ox then return nil end
  wx, wy = C.Num(wx), C.Num(wy)
  if not (wx and wy) then return nil end
  return C.Num(continent), wx, wy
end

function C.GetContinentID(mapID)
  if not mapID then return nil end
  if C._continent[mapID] ~= nil then return C._continent[mapID] or nil end
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local c = C.GetWorldPos(mapID, 0.5, 0.5)
  if c then C._continent[mapID] = c end
  return c
end

-- --- Minimap ---------------------------------------------------------------

local MINIMAP_SIZE = {
  indoor = { [0] = 300, [1] = 240, [2] = 180, [3] = 120, [4] = 80, [5] = 50 },
  outdoor = { [0] = 466.666, [1] = 400, [2] = 333.333, [3] = 266.666, [4] = 200, [5] = 133.333 },
}

function C.GetMinimapRadius()
  if C_Minimap and C_Minimap.GetViewRadius then
    local r = C.Num(C.Safe(C_Minimap.GetViewRadius))
    if r and r > 0 then return r, "api" end
  end
  if not Minimap or not Minimap.GetZoom then return nil, "unavailable" end
  local zoom = C.Num(C.Safe(Minimap.GetZoom, Minimap))
  if not zoom then return nil, "unavailable" end
  zoom = math.max(0, math.min(5, floor(zoom + 0.5)))
  local indoors = false
  if IsIndoors and type(IsIndoors) == "function" then
    local ok, v = pcall(IsIndoors)
    indoors = ok and v == true
  end
  -- Classic minimap tables are diameters; the projection wants a radius.
  local size = (indoors and MINIMAP_SIZE.indoor or MINIMAP_SIZE.outdoor)[zoom]
  if size then return size / 2, "zoom-table" end
  return nil, "unavailable"
end

function C.GetMinimapHalf()
  if not Minimap or not Minimap.GetWidth then return nil end
  local w = C.Num(C.Safe(Minimap.GetWidth, Minimap))
  if w and w > 0 then return w / 2 end
  return nil
end

function C.IsMinimapRotating()
  local cvar = C.Safe(GetCVar, "rotateMinimap")
  if cvar == "1" then return true end
  if Minimap and Minimap.GetRotation then
    local r = C.Num(C.Safe(Minimap.GetRotation, Minimap))
    if r and math.abs(r) > 0.001 then return true end
  end
  return false
end

-- Open the world map at a map id. Never call this in combat; never call
-- Blizzard map frames or any secure map function. C_Map.OpenWorldMap is the
-- client's own opener (Questie uses it).
function C.OpenWorldMap(mapID)
  if C.IsInCombat() then return false, "in combat" end
  if C_Map and C_Map.OpenWorldMap and mapID then
    local ok, result = pcall(C_Map.OpenWorldMap, mapID)
    if ok and result ~= false then return true end
  end
  if ToggleWorldMap then
    local ok, result = pcall(ToggleWorldMap)
    if ok and result ~= false then return true end
  end
  return false, "world map unavailable"
end

-- --- Miscellaneous ---------------------------------------------------------

function C.GetSpellName(id)
  if GetSpellInfo then return C.Safe(GetSpellInfo, id) end
  return nil
end

function C.GetCVar(name)
  if GetCVar then return C.Safe(GetCVar, name) end
  return nil
end

function C.GetBestMapForUnit(unit)
  if C_Map and C_Map.GetBestMapForUnit then
    return C.Num(C.Safe(C_Map.GetBestMapForUnit, unit or "player"))
  end
  return C.GetMapID()
end
