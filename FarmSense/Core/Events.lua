-- FarmSense: one game-event frame plus a tiny internal message bus.
-- Handlers are pcall-guarded so one broken callback cannot stop the addon.
local ADDON, ns = ...

local E = { handlers = {}, internal = {}, frame = nil, unavailable = {} }
ns.Events = E

function E:Init()
  if self.frame then return end
  local f = CreateFrame("Frame")
  f:SetScript("OnEvent", function(_, event, ...)
    E:Dispatch(event, ...)
  end)
  self.frame = f
  for event in pairs(self.handlers) do self:RegisterEvent(event) end
end

function E:RegisterEvent(event)
  if not self.frame or type(event) ~= "string" then return false end
  if self.unavailable[event] then return false end
  local ok = pcall(self.frame.RegisterEvent, self.frame, event)
  if not ok then self.unavailable[event] = true; return false end
  return true
end

function E:Register(event, fn)
  if type(event) ~= "string" or type(fn) ~= "function" then return end
  local list = self.handlers[event]
  if not list then list = {}; self.handlers[event] = list end
  for _, existing in ipairs(list) do if existing == fn then return end end
  list[#list + 1] = fn
  if self.frame then self:RegisterEvent(event) end
end

function E:Unregister(event, fn)
  local list = self.handlers[event]
  if not list then return end
  for i = #list, 1, -1 do if list[i] == fn then table.remove(list, i) end end
  if #list == 0 then
    self.handlers[event] = nil
    if self.frame and not self.unavailable[event] then
      pcall(self.frame.UnregisterEvent, self.frame, event)
    end
  end
end

function E:Dispatch(event, ...)
  local list = self.handlers[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], event, ...)
    if not ok and ns.Debug then ns:Debug(("event %s handler error: %s"):format(tostring(event), tostring(err))) end
  end
end

-- Test/debug helper: fire a handler list directly without the client frame.
function E:Fire(event, ...)
  self:Dispatch(event, ...)
end

function E:Available(event)
  if not self.frame then return true end
  if self.unavailable[event] then return false end
  return self:RegisterEvent(event) and true or false
end

function ns:On(event, fn)
  local list = self.Events.internal[event]
  if not list then list = {}; self.Events.internal[event] = list end
  list[#list + 1] = fn
  return fn
end

function ns:Off(event, fn)
  local list = self.Events.internal[event]
  if not list then return end
  for i = #list, 1, -1 do if list[i] == fn then table.remove(list, i) end end
end

function ns:Emit(event, ...)
  local list = self.Events.internal[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], ...)
    if not ok and self.Debug then self:Debug(("message %s handler error: %s"):format(tostring(event), tostring(err))) end
  end
end
