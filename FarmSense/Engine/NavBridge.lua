-- FarmSense: hands the next farm waypoint to Polestar's or Journey's arrow.
-- Only while a farm is being followed (Navigation active); nothing is sent
-- otherwise, and the waypoint is taken back when the session stops.
--
--   Polestar: its versioned public Nav API (Polestar.Nav.API, version 1):
--             Navigate(owner, map, x, y, title) and Cancel(owner).
--   Journey:  its waypoint command, "/journey way <mapID> <x> <y>" and
--             "/journey way clear", called through SlashCmdList. Journey
--             prints a chat line for every waypoint; those lines are kept
--             out of chat while FarmSense sends one.
--
-- If the chosen addon is missing or refuses (Journey will not take a
-- waypoint while one of its guides is running), the FarmSense arrow is used.
local ADDON, ns = ...
local B = ns:Module("NavBridge")

local OWNER = "FarmSense"
B.NAMES = { polestar = "Polestar", journey = "Journey" }

function B:Init()
  local E = ns.Events
  E:Listen("NAV", function() B:Sync() end)
  E:Listen("SETTING", function(k)
    if k == "navArrow" then B.refused = {}; B:Clear(); B:Sync(); E:Emit("NAV_PROVIDER") end
  end)
  self.refused = {}
end

-- ------------------------------------------------------------ providers --
function B:PolestarAPI()
  local ps = rawget(_G, "Polestar")
  local api = type(ps) == "table" and type(ps.Nav) == "table" and ps.Nav.API
  if type(api) == "table" and api.version == 1 and type(api.Navigate) == "function" then return api end
  return nil
end

function B:JourneyCommand()
  local list = rawget(_G, "SlashCmdList")
  local fn = type(list) == "table" and list.JOURNEY
  return type(fn) == "function" and fn or nil
end

function B:Installed(key)
  if key == "polestar" then return self:PolestarAPI() ~= nil end
  if key == "journey" then return self:JourneyCommand() ~= nil end
  return true
end

-- The external arrow in use right now, or nil for FarmSense's own.
function B:Provider()
  local want = ns.db and ns.db.settings.navArrow
  if (want == "polestar" or want == "journey") and not self.refused[want] and self:Installed(want) then return want end
  return nil
end

-- What the HUD and Settings show: "Polestar" / "Journey" while one guides.
function B:Using()
  local p = ns.Navigation:Active() and self:Provider()
  return p and self.NAMES[p] or nil
end

-- Run a Journey command with its chat lines held back; returns them.
local function quietly(fn)
  local frame = rawget(_G, "DEFAULT_CHAT_FRAME")
  local lines = {}
  if type(frame) ~= "table" then pcall(fn); return lines end
  local had = rawget(frame, "AddMessage")
  frame.AddMessage = function(_, msg) lines[#lines + 1] = tostring(msg or "") end
  local ok = pcall(fn)
  frame.AddMessage = had
  if not ok then lines[#lines + 1] = "error" end
  return lines
end

local function refusedBy(lines)
  for _, l in ipairs(lines) do
    local s = l:lower()
    if s:find("cannot be used while a guide", 1, true) then return "guide" end
    if s:find("invalid", 1, true) or s == "error" then return "invalid" end
  end
  return nil
end

function B:Send(provider, p, title)
  if provider == "polestar" then
    local api = self:PolestarAPI()
    local ok, res = pcall(api.Navigate, OWNER, p.map, p.x, p.y, title)
    return ok and res ~= false, "refused"
  elseif provider == "journey" then
    local cmd = self:JourneyCommand()
    local why = refusedBy(quietly(function()
      cmd(("way %d %.2f %.2f"):format(p.map, p.x * 100, p.y * 100))
    end))
    return why == nil, why
  end
  return false
end

function B:Clear()
  if self.sent == "polestar" then
    local api = self:PolestarAPI()
    if api and type(api.Cancel) == "function" then pcall(api.Cancel, OWNER) end
  elseif self.sent == "journey" then
    local cmd = self:JourneyCommand()
    if cmd then quietly(function() cmd("way clear") end) end
  end
  self.sent, self.key = nil, nil
end

-- Called on every NAV update; only talks to the other addon when the
-- target point actually changes.
function B:Sync()
  local N = ns.Navigation
  local provider = N:Active() and self:Provider() or nil
  local pts, i = N:Points(), N:Index()
  local p = provider and pts and i and pts[i]
  if not (p and p.map and p.x and p.y) then
    if self.sent then self:Clear() end
    if not N:Active() then self.refused = {} end -- the next session tries again
    return
  end
  local key = ("%s:%s:%d"):format(provider, tostring(N:FarmID()), i)
  if key == self.key then return end
  if self.sent and self.sent ~= provider then self:Clear() end
  local title = ("%s %d/%d"):format(N:Farm().name or "Farm", i, #pts)
  local ok, why = self:Send(provider, p, title)
  if ok then
    self.sent, self.key = provider, key
  else
    self.refused[provider] = true
    self.sent, self.key = nil, nil
    if why == "guide" then
      ns:Print("Journey is running a guide, so it can't take farm waypoints. Using the FarmSense arrow for this session.")
    else
      ns:Print("%s didn't accept the waypoint. Using the FarmSense arrow for this session.", self.NAMES[provider])
    end
    ns.Events:Emit("NAV_PROVIDER")
  end
end
