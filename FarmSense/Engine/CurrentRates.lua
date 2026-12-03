-- FarmSense: hidden always-on session.
--
-- This tracks the player's live cash/XP between explicit farm sessions. It is
-- deliberately NOT added to history or character "%s farmed" totals: it only
-- supplies the HUD's current GPH/EPH while no route/session/recording is active.
-- Starting a farm session or recording ends the hidden session; stopping it
-- starts a fresh one.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local R = { active = false, startedAt = 0, cashStart = 0, xpStart = 0, cash = 0, lootItems = {}, xp = 0, lastXP = 0, lastMax = 0, lastLevel = 1 }
ns.CurrentRates = R

local function now() return U.now() end

function R:Reset()
  self.active = false
  self.startedAt = 0
  self.cashStart = C.GetMoney()
  self.lastMoney = self.cashStart
  self.xpStart = C.GetXP()
  self.cash, self.lootItems, self.xp = 0, {}, 0
  self.lastXP, self.lastMax, self.lastLevel = C.GetXP(), C.GetXPMax(), C.GetLevel()
end

function R:Init()
  self:Reset()
  -- Value every item actually looted, not only a known route's target. This is
  -- what makes current GPH move when you loot/skin outside a farm session.
  ns:On("LOOT_RECORDED", function(snap)
    if not snap or not snap.acquiredItems then return end
    -- If the hidden session was somehow not armed yet, start it on the first
    -- loot event rather than dropping that first item.
    if not R.active and not (ns.Session and ns.Session:GetActive())
      and not (ns.Navigation and (ns.Navigation:IsRecording() or ns.Navigation:IsActive())) then
      R:Start()
    end
    if not R.active then return end
    for id, count in pairs(snap.acquiredItems) do
      id = tonumber(id)
      count = tonumber(count) or 0
      if id and count > 0 then R.lootItems[id] = (R.lootItems[id] or 0) + count end
    end
  end)
end

function R:Start()
  if self.active then return end
  self.active = true
  self.startedAt = now()
  self.cashStart = C.GetMoney()
  self.lastMoney = self.cashStart
  self.xpStart = C.GetXP()
  self.lastXP, self.lastMax, self.lastLevel = C.GetXP(), C.GetXPMax(), C.GetLevel()
  self.cash, self.lootItems, self.xp = 0, {}, 0
end

function R:Stop()
  self.active = false
end

function R:OnMoneyChanged()
  if not self.active then return end
  local money = C.GetMoney() or self.lastMoney or self.cashStart or 0
  local delta = money - (self.lastMoney or money)
  self.lastMoney = money
  -- Mailbox collections are logged as Actual sales and must not inflate the
  -- live current GPH. Shift the cash baseline by the mail delta instead.
  if ns.Session and ns.Session.mailOpen then
    self.cashStart = (self.cashStart or 0) + delta
  end
  self.cash = money - (self.cashStart or 0)
end

function R:OnXPChanged()
  if not self.active then return end
  local xp, maxXP, level = C.GetXP(), C.GetXPMax(), C.GetLevel()
  local delta = 0
  if self.lastLevel and level > self.lastLevel then
    delta = math.max(0, (self.lastMax or 0) - (self.lastXP or 0)) + xp
  elseif xp >= (self.lastXP or 0) then
    delta = xp - (self.lastXP or 0)
  end
  self.xp = (self.xp or 0) + delta
  self.lastXP, self.lastMax, self.lastLevel = xp, maxXP, level
end

function R:Get()
  if not self.active or not self.startedAt or self.startedAt <= 0 then
    return { active = false, seconds = 0, cash = 0, xp = 0, goldPerHour = 0, xpPerHour = 0, samples = 0 }
  end
  local seconds = math.max(0, now() - self.startedAt)
  local hours = seconds / 3600
  -- Revalue accumulated items on every read. This picks up late item data and
  -- refreshed Auctionator prices without baking a one-time value into the HUD.
  local valued = ns.Valuation and ns.Valuation:ValueItems(self.lootItems) or nil
  local lootValue = valued and (valued.best or valued.vendor or 0) or 0
  local earned = math.max(0, self.cash or 0) + math.max(0, lootValue)
  return {
    active = true,
    seconds = seconds,
    cash = math.max(0, self.cash or 0),
    loot = math.max(0, lootValue),
    xp = math.max(0, self.xp or 0),
    goldPerHour = hours > 0 and earned / hours or 0,
    xpPerHour = hours > 0 and math.max(0, self.xp or 0) / hours or 0,
    samples = (earned ~= 0 or (self.xp or 0) ~= 0) and 1 or 0,
  }
end
