-- FarmSense: optional Forever data-library adapter.
--
-- Detects a WoWForeverLibs-style data table at runtime. The bundled reference
-- data already contains the static facts FarmSense needs; this adapter only
-- enriches unknown NPC/object ids observed in play. It is optional and every
-- call is optional-chained.
local ADDON, ns = ...
local F = { available = false, reason = "not detected" }
ns.ForeverData = F

local function library()
  local lib = _G.LibForeverData or _G.WoWForeverLibs
  if type(lib) == "table" and type(lib.Get) == "function" then return lib end
  return nil
end

function F:Init() self:Refresh() end

function F:Refresh()
  self.lib = library()
  self.available = self.lib ~= nil
  self.reason = self.available and "Forever data library detected" or "Forever data library not installed"
  return self.available
end

function F:Get(kind, id)
  if not self.lib or type(id) ~= "number" then return nil end
  local ok, rec = pcall(self.lib.Get, kind, id)
  if ok and type(rec) == "table" then return rec end
  return nil
end

function F:GetNPC(id)
  local rec = self:Get("npc", id)
  if not rec or type(rec.name) ~= "string" then return nil end
  return {
    id = id, name = rec.name,
    min = tonumber(rec.minLevel),
    max = tonumber(rec.maxLevel),
    rank = tonumber(rec.rank),
    source = "ForeverData",
  }
end

function F:GetObject(id)
  local rec = self:Get("object", id)
  if not rec or type(rec.name) ~= "string" then return nil end
  return { id = id, name = rec.name, type = rec.type, source = "ForeverData" }
end

function F:GetStatus()
  return { available = self.available, reason = self.reason }
end
