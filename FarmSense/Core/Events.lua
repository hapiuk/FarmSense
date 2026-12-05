-- FarmSense: one frame for game events plus an internal message bus.
-- Handlers are pcall-guarded so one broken callback cannot stop the others.
local ADDON, ns = ...
local E = ns:Module("Events")

E.game, E.bus, E.unavailable, E.pending = {}, {}, {}, {}

local frame = CreateFrame("Frame")
E.frame = frame
frame:SetScript("OnEvent", function(_, event, ...)
  local list = E.game[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], ...)
    if not ok then ns:Debug("%s handler: %s", event, tostring(err)) end
  end
end)

-- Register a game event handler: fn(...) receives the event payload.
function E:On(event, fn)
  local list = self.game[event]
  if not list then
    list = {}
    self.game[event] = list
    if not pcall(frame.RegisterEvent, frame, event) then self.unavailable[event] = true end
  end
  list[#list + 1] = fn
end

-- Internal messages.
function E:Listen(msg, fn)
  local list = self.bus[msg]
  if not list then list = {}; self.bus[msg] = list end
  list[#list + 1] = fn
  return fn
end

function E:Emit(msg, ...)
  local list = self.bus[msg]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], ...)
    if not ok then ns:Debug("%s listener: %s", msg, tostring(err)) end
  end
end

-- Coalesce bursts (a loot window can fire a dozen updates) into one message
-- on the next frame.
function E:EmitSoon(msg)
  if self.pending[msg] then return end
  self.pending[msg] = true
  local fire = function() E.pending[msg] = nil; E:Emit(msg) end
  if not ns.Compat.Timer(0.05, fire) then fire() end
end

-- Test hook: dispatch a game event without the client.
function E:Fire(event, ...)
  local h = frame:GetScript("OnEvent")
  if h then h(frame, event, ...) end
end
