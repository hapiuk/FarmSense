-- FarmSense: learn about newer versions from other FarmSense users.
--
-- Addons can't go online, so the only way to hear about an update is from
-- other players. When you log in or join a group, FarmSense sends its version
-- number (only "V:4.3.0", nothing else) on its own addon channel to your
-- guild and group. Other FarmSense users with an older version answer with
-- theirs only when theirs is newer. If anyone has a newer version, the
-- Updates page says so and you get one notice per new version.
-- Settings > Updates turns this off.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local V = ns:Module("Version")

V.PREFIX = "FarmSense"
local THROTTLE = 300 -- seconds per channel

-- "4.10.2" > "4.9.0".
function V.Compare(a, b)
  local function parts(v)
    local out = {}
    for n in tostring(v or ""):gmatch("%d+") do out[#out + 1] = tonumber(n) end
    return out
  end
  local pa, pb = parts(a), parts(b)
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then return x > y and 1 or -1 end
  end
  return 0
end

function V:Init()
  self.sent = {}
  local E = ns.Events
  E:On("CHAT_MSG_ADDON", function(prefix, msg, channel, sender) V:OnMessage(prefix, msg, channel, sender) end)
  E:On("GROUP_ROSTER_UPDATE", function() V:Announce("group") end)
  E:Listen("SETTING", function(k) if k == "versionCheck" then V:Announce("all") end end)
end

function V:OnLogin()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, self.PREFIX) end
  -- A newer version seen earlier stays known until you install it.
  local nv = ns.db.meta.newerVersion
  if nv and V.Compare(nv, ns.version) <= 0 then ns.db.meta.newerVersion = nil end
  C.Timer(15, function() V:Announce("all") end)
  C.Timer(20, function() V:Notify() end)
end

local function send(channel)
  if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false end
  return pcall(C_ChatInfo.SendAddonMessage, V.PREFIX, "V:" .. ns.version, channel)
end

function V:Send(channel)
  if not ns.db.settings.versionCheck then return end
  local now = U.now()
  if self.sent[channel] and now - self.sent[channel] < THROTTLE then return end
  self.sent[channel] = now
  send(channel)
end

function V:Announce(which)
  if not (ns.db and ns.db.settings.versionCheck) then return end
  if (which == "all") and C.Safe(IsInGuild) then self:Send("GUILD") end
  if C.Safe(IsInRaid) then self:Send("RAID")
  elseif C.Safe(IsInGroup) then self:Send("PARTY") end
end

function V:OnMessage(prefix, msg, channel, sender)
  if not ns.db.settings.versionCheck then return end
  prefix, msg, channel = C.Plain(prefix, "string"), C.Plain(msg, "string"), C.Plain(channel, "string")
  if prefix ~= self.PREFIX or not msg then return end
  local v = msg:match("^V:([%d%.]+)$")
  if not v then return end
  local cmp = V.Compare(v, ns.version)
  if cmp > 0 then
    local known = ns.db.meta.newerVersion
    if not known or V.Compare(v, known) > 0 then
      ns.db.meta.newerVersion = v
      ns.db.meta.newerSeenAt = U.now()
      self:Notify()
    end
  elseif cmp < 0 and channel and (channel == "GUILD" or channel == "PARTY" or channel == "RAID") then
    -- They are behind: answer once in a while so they hear about ours.
    self:Send(channel)
  end
end

function V:Newer() return ns.db.meta.newerVersion end

-- One chat line and HUD notice per newer version.
function V:Notify()
  local v = self:Newer()
  if not v or V.Compare(v, ns.version) <= 0 then return end
  if ns.db.meta.notifiedVersion ~= v then
    ns.db.meta.notifiedVersion = v
    ns:Print("FarmSense %s is available (you have %s). See the Updates page for the download link.", v, ns.version)
    if ns.HUD and ns.HUD.SetNotice then
      ns.HUD:SetNotice("update", ("FarmSense %s is available · see Updates"):format(v), function() ns.Main:Open("updates") end,
        { "Update available", { ("Another FarmSense user has version %s; you have %s."):format(v, ns.version),
          "Click to open the Updates page with the download link." } })
    end
  end
  if ns.Main and ns.Main.pages.updates then ns.Main.pages.updates.label = "Updates  |cff22c55enew|r" end
  if ns.Main and ns.Main.navButtons then
    for _, b in ipairs(ns.Main.navButtons) do
      if b.page and b.page.key == "updates" then b.label:SetText("Updates  |cff22c55enew|r") end
    end
  end
end
