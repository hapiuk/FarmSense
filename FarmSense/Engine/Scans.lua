-- FarmSense: reminds you when your Auctionator prices are getting old.
--
-- Auctionator's public API has no "scan finished" event or scan time, so
-- FarmSense notes it itself: when you open the auction house it remembers
-- the Auctionator price and age of up to 300 items you track, checks them
-- every 20 seconds while the AH is open and once more when you close it.
-- Any refreshed price means a scan (full or partial) happened: that time is
-- saved as the last scan. Auctionator's own saved scan times (full and
-- replicate scans) are read too, so a scan is never missed. With no scan seen yet, the freshest Auctionator
-- data is used instead (an item scanned today counts as fresh).
--
-- Reminder: once the data is older than the limit (12 hours by default) it
-- notifies once: a line on the HUD (click to dismiss), a sound, and a chat
-- line if the HUD is hidden. Time logged out never queues up extra
-- reminders: at most one when you log in. Optionally it repeats every N
-- hours while the prices stay old. A new scan clears it.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local S = ns:Module("Scans")

S.SOUNDS = {
  { "toast", "Toast", 18019 },
  { "bell", "Bell", 12867 },
  { "raid", "Raid warning", 8959 },
  { "coin", "Coins", 120 },
}

function S:Init()
  local E = ns.Events
  E:On("AUCTION_HOUSE_SHOW", function() S:OnOpen() end)
  E:On("AUCTION_HOUSE_CLOSED", function() S:OnClose() end)
  E:Listen("SETTING", function(k)
    if type(k) == "string" and k:find("^ahRemind") or k == "ahStaleHours" then S:Check(true) end
  end)
end

function S:OnLogin()
  -- Auctionator loads its data after login; check a little later, then
  -- once a minute.
  C.Timer(25, function() S:Check() end)
  if not self.ticker then self.ticker = C.Ticker(60, function() S:Check() end) end
end

-- ---------------------------------------------------------- detection ----
function S:Sample()
  local snap, n = {}, 0
  local P = ns.Prices
  for id in pairs(P:Watchlist()) do
    local price, age = P:Auction(id)
    if price then
      snap[id] = { price, age }
      n = n + 1
      if n >= 300 then break end
    end
  end
  return snap
end

function S:OnOpen()
  if not ns.Prices:HasAuctionator() then return end
  self.snap = self:Sample()
  if self.watch then self.watch:Cancel() end
  self.watch = C.Ticker(20, function() S:Compare() end)
end

function S:OnClose()
  if self.watch then self.watch:Cancel(); self.watch = nil end
  C.Timer(2, function() S:Compare(); S.snap = nil end)
end

-- Refreshed prices since the AH opened mean a scan happened.
function S:Compare()
  local snap = self.snap
  if not snap then return false end
  local P = ns.Prices
  for id, old in pairs(snap) do
    local price, age = P:Auction(id)
    if price and (price ~= old[1] or (age and old[2] and age < old[2])) then
      self:Scanned()
      self.snap = self:Sample()
      return true
    end
  end
  return false
end

function S:Scanned()
  local meta = ns.db.meta
  meta.ahLastScan = U.now()
  meta.ahRemindedAt, meta.ahDismissed = nil, nil
  self:Check(true)
  -- Copy the new prices into FarmSense's history straight away (alerts
  -- read Auctionator's live price and are checked on AH_SCANNED too).
  ns.Prices:SampleAll(U.now())
  ns.Events:Emit("AH_SCANNED")
end

-- Newest full scan Auctionator has recorded itself (its saved variables;
-- not part of its public API, so read defensively).
function S:AuctionatorTime()
  local st = _G.AUCTIONATOR_SAVEDVARS
  if type(st) ~= "table" then
    local a = _G.Auctionator
    st = type(a) == "table" and a.SavedState or nil
  end
  if type(st) ~= "table" then return nil end
  local best
  for _, k in ipairs({ "TimeOfLastBrowseScan", "TimeOfLastReplicateScan", "TimeOfLastGetAllScan" }) do
    local v = C.Num(st[k])
    if v and v <= U.now() + 60 and (not best or v > best) then best = v end
  end
  return best
end

-- Age of your Auctionator data in seconds, and how it is known:
-- "scan" (seen by FarmSense), "today" (Auctionator data from today, time
-- unknown), "days" (freshest data is n days old), or nil without Auctionator.
function S:Age()
  if not ns.Prices:HasAuctionator() then return nil end
  local meta = ns.db.meta
  local ator = self:AuctionatorTime()
  if ator and ator > (meta.ahLastScan or 0) then
    meta.ahLastScan = ator
    meta.ahRemindedAt, meta.ahDismissed = nil, nil
  end
  local last = meta.ahLastScan
  if last then return U.now() - last, "scan" end
  local best
  for id in pairs(ns.Prices:Watchlist()) do
    local _, age = ns.Prices:Auction(id)
    if age and (not best or age < best) then best = age; if best == 0 then break end end
  end
  if best == 0 then return 0, "today" end
  if best then return best * 86400, "days" end
  return math.huge, "never"
end

function S:IsStale()
  local age, how = self:Age()
  if not age then return false end
  local limit = (tonumber(ns.db.settings.ahStaleHours) or 12) * 3600
  return age >= limit, age, how
end

-- -------------------------------------------------------------- notify ----
function S:Text()
  local stale, age, how = self:IsStale()
  if not stale then return nil end
  if how == "never" then return "No Auctionator scan yet · scan at the auction house" end
  local h = math.floor(age / 3600)
  local ageText = h >= 48 and ("%dd"):format(math.floor(h / 24)) or ("%dh"):format(h)
  return ("AH prices %s old · scan with Auctionator"):format(ageText)
end

function S:Check(quiet)
  local s, meta = ns.db.settings, ns.db.meta
  local stale = self:IsStale()
  if not stale then meta.ahRemindedAt, meta.ahDismissed = nil, nil end
  if not (stale and s.ahRemind) then self:Show(nil); return end
  local now = U.now()
  local every = (tonumber(s.ahRemindEvery) or 0) * 3600
  local due = not meta.ahRemindedAt or (every > 0 and now - meta.ahRemindedAt >= every)
  if due and not quiet then
    meta.ahRemindedAt = now
    meta.ahDismissed = nil
    self:Notify()
  end
  self:Show(not meta.ahDismissed and self:Text() or nil)
end

function S:Notify()
  local text = self:Text()
  if not text then return end
  if ns.db.settings.ahRemindSound then self:PlaySound() end
  if not (ns.HUD and ns.HUD.frame and ns.HUD.frame:IsShown()) then ns:Print(text .. ".") end
end

function S:PlaySound(key)
  key = key or ns.db.settings.ahRemindSoundKind
  local id = 18019
  for _, snd in ipairs(self.SOUNDS) do if snd[1] == key then id = snd[3] end end
  if PlaySound then pcall(PlaySound, id, "Master") end
end

function S:Dismiss()
  ns.db.meta.ahDismissed = true
  self:Show(nil)
end

local TIP = { "Auctionator prices are old", {
  "FarmSense values loot with Auctionator's prices. Open the auction house and run an Auctionator scan to refresh them.",
  "Click to dismiss. Change or turn off this reminder in Settings > Scan reminder.",
} }

function S:Show(text)
  self.text = text
  if ns.HUD and ns.HUD.SetNotice then
    ns.HUD:SetNotice("scan", text, function() ns.db.meta.ahDismissed = true; S.text = nil end, TIP)
  end
end
