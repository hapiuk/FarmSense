-- FarmSense: optional QuestieDB adapter.
--
-- Questie/QuestieDB is optional. It can enrich NPC levels/names and item names
-- for observations that are not in FarmSense's bundled reference data. It is
-- never required, never modified, and never used to invent farms or prices.
local ADDON, ns = ...
local Q = { available = false, reason = "not detected" }
ns.Questie = Q

local function npcDB()
  local db = _G.NpcDB
  if type(db) == "table" and type(db.Get) == "function" then return db end
  local questie = _G.Questie
  if type(questie) == "table" and type(questie.NpcDB) == "table" and type(questie.NpcDB.Get) == "function" then
    return questie.NpcDB
  end
  return nil
end

local function itemDB()
  local db = _G.ItemDB
  if type(db) == "table" and type(db.Get) == "function" then return db end
  local questie = _G.Questie
  if type(questie) == "table" and type(questie.ItemDB) == "table" and type(questie.ItemDB.Get) == "function" then
    return questie.ItemDB
  end
  return nil
end

function Q:Init() self:Refresh() end

function Q:Refresh()
  local npc = npcDB()
  self.npc = npc
  self.item = itemDB()
  self.available = npc ~= nil
  self.reason = self.available and "QuestieDB detected" or "QuestieDB not installed"
  return self.available
end

function Q:GetNPC(id)
  if not self.npc or type(id) ~= "number" then return nil end
  local function get(key)
    local ok, v = pcall(self.npc.Get, id, key)
    if ok then return v end
    return nil
  end
  local name = get("name")
  if type(name) ~= "string" then return nil end
  return {
    id = id, name = name,
    min = tonumber(get("minLevel")),
    max = tonumber(get("maxLevel")),
    rank = tonumber(get("rank")),
    source = "QuestieDB",
  }
end

function Q:GetItemName(id)
  if not self.item or type(id) ~= "number" then return nil end
  local ok, name = pcall(self.item.Get, id, "name")
  if ok and type(name) == "string" then return name, "QuestieDB" end
  return nil
end

function Q:GetStatus()
  return { available = self.available, reason = self.reason }
end
