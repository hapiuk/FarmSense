-- FarmSense: item facts (name, icon, quality, vendor price, bind) with a
-- session cache that refills when the client finishes loading an item.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local I = ns:Module("Items")

I.cache = {}
I.QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Pickpocket / lockbox containers (Classic ids).
I.LOCKBOXES = {
  [16882] = "junkbox", [16883] = "junkbox", [16884] = "junkbox", [16885] = "junkbox",
  [4632] = "lockbox", [4633] = "lockbox", [4634] = "lockbox", [4636] = "lockbox",
  [4637] = "lockbox", [4638] = "lockbox", [5758] = "lockbox", [5759] = "lockbox", [5760] = "lockbox",
}

function I:Init()
  ns.Events:On("GET_ITEM_INFO_RECEIVED", function(id, ok)
    id = C.Num(id)
    if id and I.cache[id] and I.cache[id].pending then I.cache[id] = nil; ns.Events:EmitSoon("ITEMS_LOADED") end
  end)
  ns.Events:On("ITEM_DATA_LOAD_RESULT", function(id)
    id = C.Num(id)
    if id and I.cache[id] and I.cache[id].pending then I.cache[id] = nil; ns.Events:EmitSoon("ITEMS_LOADED") end
  end)
end

-- Facts for an item id. Always returns a table; .pending is set while the
-- client has not delivered the item yet (name/icon are placeholders).
function I:Get(id)
  id = tonumber(id)
  if not id then return nil end
  local f = self.cache[id]
  if f then return f end
  local info = C.ItemInfo(id)
  if info then
    f = {
      id = id, name = info.name, link = info.link, quality = info.quality, icon = info.icon or I.QUESTION,
      sell = info.sell or 0, classID = info.classID, subclassID = info.subclassID, bind = info.bind,
      stack = info.stack, type = info.type, subType = info.subType,
    }
    -- Bind on pickup / quest items cannot be auctioned.
    f.soulbound = info.bind == 1 or info.bind == 4 or info.classID == 12
  else
    local _, icon, classID = C.ItemInstant(id)
    local known = ns.db and ns.db.items[id]
    f = { id = id, name = known and known.name or ("item:" .. id), icon = icon or I.QUESTION, quality = known and known.q or 1,
          sell = 0, classID = classID, pending = true }
    C.RequestItem(id)
  end
  self.cache[id] = f
  return f
end

function I:Name(id) local f = self:Get(id); return f and f.name or "?" end
function I:Icon(id) local f = self:Get(id); return f and f.icon or I.QUESTION end

-- "|cffxxxxxx[Name]|r"
function I:Colored(id, noBrackets)
  local f = self:Get(id)
  if not f then return "?" end
  local n = noBrackets and f.name or ("[" .. f.name .. "]")
  return "|cff" .. U.qualityHex(f.quality) .. n .. "|r"
end

function I:Link(id)
  local f = self:Get(id)
  return f and f.link
end

-- Broad category used for grouping in statistics.
function I:Category(id)
  local f = self:Get(id)
  if not f then return "Other" end
  if I.LOCKBOXES[id] then return "Lockbox" end
  local c, s = f.classID, f.subclassID
  if f.quality == 0 then return "Junk" end
  if c == 12 then return "Quest" end
  if c == 7 then
    if s == 5 then return "Cloth" elseif s == 6 then return "Leather" elseif s == 7 then return "Metal & Stone"
    elseif s == 8 then return "Cooking" elseif s == 9 then return "Herb" elseif s == 12 then return "Enchanting" end
    return "Trade Goods"
  end
  if c == 2 or c == 4 then return "Gear" end
  if c == 0 then return "Consumable" end
  if c == 9 then return "Recipe" end
  if c == 15 then return "Misc" end
  return "Other"
end

-- "gear" or "farm". Gear is a lucky drop: weapons and armour of green
-- quality or better, recipes, and anything blue or better. Its value is real
-- but too rare to plan around, so gold/hour and route rankings leave it out
-- (Settings > Prices > "Count gear in gold/hour" puts it back). Everything
-- else (cloth, leather, herbs, ore, meat, junk, white items) is farmable.
-- The player can override any item from the Market page.
function I:Kind(id)
  local o = ns.db and ns.db.kinds and ns.db.kinds[id]
  if o == "gear" or o == "farm" then return o end
  local f = self:Get(id)
  if not f then return "farm" end
  if I.LOCKBOXES[id] then return "farm" end
  local c, q = f.classID, f.quality or 1
  if (c == 2 or c == 4) and q >= 2 then return "gear" end
  if c == 9 then return "gear" end
  if q >= 3 then return "gear" end
  return "farm"
end
function I:IsGear(id) return self:Kind(id) == "gear" end

-- Player override: "gear", "farm" or nil (back to automatic).
function I:SetKind(id, kind)
  ns.db.kinds[id] = kind
  ns.Prices:Invalidate()
  ns.Events:Emit("ITEM_KIND", id, kind)
end

-- Resolve an item from a chat fragment: a hyperlink or a plain "[Name]"
-- (Forever prints fishing and some crafting lines without links).
function I:FromChat(text)
  if type(text) ~= "string" then return nil end
  local id = C.ItemIDFromLink(text)
  if id then return id end
  local name = text:match("^%[(.-)%]$") or text
  return (C.ItemInstant(name))
end

-- Remember names/quality so lists render before the item cache warms up.
function I:Remember(id)
  local f = self:Get(id)
  local rec = ns.db.items[id]
  if rec and f and not f.pending then rec.name, rec.q = f.name, f.quality end
end
