-- FarmSense: recent observation journal used by the Observations tab.
-- This is a human-readable confirmation log, not a second source of truth.
local ADDON, ns = ...
local U = ns.Util

local J = { events = {} }
ns.Journal = J

function J:Init()
  ns.db.journal = ns.db.journal or {}
  self.events = ns.db.journal
end

function J:Add(kind, text, data)
  if not ns.db then return end
  ns.db.journal = ns.db.journal or {}
  local rec = {
    at = U.now(), kind = kind or "event", text = tostring(text or ""),
    map = data and data.map or (ns:GetPlayer() and ns:GetPlayer().mapID),
    zone = data and data.zone or (ns:GetPlayer() and ns:GetPlayer().zone),
    itemID = data and data.itemID, npcID = data and data.npcID,
    name = data and data.name, nodeKind = data and data.nodeKind,
    count = data and data.count, seed = data and data.seed,
  }
  table.insert(ns.db.journal, 1, rec)
  while #ns.db.journal > 300 do table.remove(ns.db.journal) end
  self.events = ns.db.journal
  ns:Emit("JOURNAL_UPDATED", rec)
end

function J:Get(limit, kind)
  local out = {}
  for i = 1, #ns.db.journal do
    local rec = ns.db.journal[i]
    if not kind or rec.kind == kind then
      out[#out + 1] = rec
      if #out >= (limit or 30) then break end
    end
  end
  return out
end

function J:Clear()
  ns.db.journal = {}
  self.events = ns.db.journal
  ns:Emit("JOURNAL_UPDATED")
end

function J:Counts()
  local c = { kill = 0, loot = 0, node = 0, skin = 0, fish = 0, session = 0, seed = 0 }
  for _, rec in ipairs(ns.db.journal or {}) do
    c[rec.kind] = (c[rec.kind] or 0) + 1
    if rec.seed then c.seed = c.seed + 1 end
  end
  return c
end
