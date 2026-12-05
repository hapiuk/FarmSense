-- FarmSense: account-wide character snapshots (level, gold, professions,
-- bags and bank) so every view can show one character or all of them.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local CH = ns:Module("Characters")

function CH:Init()
  local E = ns.Events
  E:On("PLAYER_MONEY", function() CH:Update() end)
  E:On("PLAYER_LEVEL_UP", function() C.Timer(1, function() CH:Update() end) end)
  E:On("SKILL_LINES_CHANGED", function() CH:Update(true) end)
  E:On("ZONE_CHANGED_NEW_AREA", function() CH:Update() end)
  E:On("BAG_UPDATE_DELAYED", function() CH:QueueBags() end)
  E:On("BANKFRAME_OPENED", function() CH.bankOpen = true; CH:ScanBank() end)
  E:On("BANKFRAME_CLOSED", function() CH.bankOpen = false end)
  E:On("PLAYERBANKSLOTS_CHANGED", function() if CH.bankOpen then CH:ScanBank() end end)
  -- No snapshot at logout: the client can report an empty purse and bags
  -- while the world is torn down.
  ns.Events:Listen("CHAR_SWITCH", function() CH:OnLogin() end)
end

function CH:OnLogin()
  self:Update(true)
  C.Timer(3, function() CH:ScanBags() end)
end

function CH:Update(full)
  local c = ns.DB:Char()
  c.name, c.realm = C.PlayerName(), C.Realm()
  c.class, c.className = C.ClassToken(), C.ClassName()
  c.race, c.faction = C.Race(), C.Faction()
  c.level, c.xp, c.xpMax, c.rested = C.Level(), C.XP(), C.XPMax(), C.RestedXP()
  c.gold = C.Money()
  c.zone = C.ZoneText()
  c.lastSeen = U.now()
  if full then
    local profs = C.Professions()
    if #profs > 0 then c.professions = profs end
  end
  ns.Events:EmitSoon("CHARS")
end

function CH:QueueBags()
  if self.bagTimer then return end
  self.bagTimer = true
  if not C.Timer(2, function() CH.bagTimer = nil; CH:ScanBags() end) then self.bagTimer = nil; self:ScanBags() end
end

local function scan(bags)
  local out = {}
  for _, bag in ipairs(bags) do
    for slot = 1, C.NumSlots(bag) do
      local id, n = C.SlotItem(bag, slot)
      if id then out[id] = (out[id] or 0) + (n or 1) end
    end
  end
  return out
end

function CH:BagIDs()
  local last = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
  local t = {}
  for i = 0, last do t[#t + 1] = i end
  return t
end

function CH:BankIDs()
  local first = (_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4) + 1
  local t = { _G.BANK_CONTAINER or -1 }
  for i = first, first + (_G.NUM_BANKBAGSLOTS or 7) - 1 do t[#t + 1] = i end
  return t
end

function CH:ScanBags()
  local c = ns.DB:Char()
  c.bags = scan(self:BagIDs())
  c.bagsAt = U.now()
  ns.Events:EmitSoon("CHARS")
end

function CH:ScanBank()
  local c = ns.DB:Char()
  c.bank = scan(self:BankIDs())
  c.bankAt = U.now()
  ns.Events:EmitSoon("CHARS")
end

-- Keys of the characters a statistics scope covers: "all", "current" or a
-- specific key. Returns a set or nil for "all".
function CH:Scope(scope)
  scope = scope or ns.db.settings.scope
  if scope == "all" or not scope then return nil end
  if scope == "current" then return { [ns.DB.key] = true } end
  return { [scope] = true }
end

function CH:List()
  local out = {}
  for key, c in pairs(ns.db.chars) do if c.name then out[#out + 1] = c end end
  table.sort(out, function(a, b) return (a.lastSeen or 0) > (b.lastSeen or 0) end)
  return out
end

-- Gold + bags + bank valued at current prices.
function CH:Worth(c)
  local bags = ns.Prices:ValueItems(c.bags)
  local bank = ns.Prices:ValueItems(c.bank)
  return (c.gold or 0) + bags + bank, bags, bank
end

-- Total held of an item across characters: total, { [key] = n }.
function CH:Holdings(id)
  local total, per = 0, {}
  for key, c in pairs(ns.db.chars) do
    local n = ((c.bags or {})[id] or 0) + ((c.bank or {})[id] or 0)
    if n > 0 then per[key] = n; total = total + n end
  end
  return total, per
end

function CH:Display(c)
  return "|cff" .. U.classHex(c.class) .. (c.name or "?") .. "|r"
end

function CH:Remove(key)
  if key == ns.DB.key then return false end
  ns.db.chars[key] = nil
  ns.db.ledger[key] = nil
  ns.db.gold[key] = nil
  ns.Events:Emit("CHARS")
  return true
end
