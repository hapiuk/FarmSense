-- FarmSense: slash commands. No protected actions and no automation.
local ADDON, ns = ...
local U = ns.Util

local C = {}
ns.Commands = C

local function findFarm(query)
  if not query or query == "" then return nil end
  query = U.lower(query)
  local exact = ns.Farms:Get(query)
  if exact then return exact end
  local matches = {}
  for _, farm in ipairs(ns.Farms:All()) do
    local name = U.lower(farm.name or "")
    if farm.id and U.lower(farm.id) == query then return farm end
    if name:find(query, 1, true) or U.lower(farm.zone or ""):find(query, 1, true) then matches[#matches + 1] = farm end
  end
  if #matches == 1 then return matches[1] end
  if #matches > 1 then
    ns:Print(("%d farms match '%s'; use the exact id:"):format(#matches, query))
    for i = 1, math.min(8, #matches) do ns:Print("  " .. matches[i].id .. " — " .. matches[i].name) end
    return nil
  end
  return nil
end

function C:Init()
  SLASH_FARMSENSE1 = "/fs"
  SLASH_FARMSENSE2 = "/farmsense"
  SlashCmdList["FARMSENSE"] = function(msg) C:Dispatch(msg) end
end

function C:Help()
  ns:Print("/fs — toggle the window")
  ns:Print("/fs show | hide")
  ns:Print("/fs nav <farm id or name> — navigate")
  ns:Print("/fs start [farm id or name] — start a session")
  ns:Print("/fs stop — stop the session")
  ns:Print("/fs stopnav — stop navigation")
  ns:Print("/fs status — print status")
  ns:Print("/fs forget <mob name or id> — remove one observed mob/kill record")
  ns:Print("/fs debug — toggle debug messages")
  ns:Print("/fs help — this list")
end

function C:Status()
  local p = ns:GetPlayer()
  ns:Print(("Level %d %s · %s · %s (%d)"):format(p.level or 0, p.className or "?", p.faction or "?", p.zone or "?", p.mapID or 0))
  local s = ns.Session:GetStats()
  if s then
    ns:Print(("Session: %s · %s · %d kills · %s XP · %s cash · %d items"):format(
      s.data.farmName or "farm", U.fmtDuration(s.seconds), s.kills, U.fmtNumber(s.xp), U.fmtMoney(s.cash), s.itemCount or 0))
  else
    ns:Print("Session: none")
  end
  ns:Print("Navigation: " .. ns.Navigation:GetStatusText())
  local g = ns.Graph:Stats()
  local m = ns.Mapping:GetStatus()
  ns:Print(("Map: %s (%s) · graph: %d maps, %d nodes, %d edges · minimap projection: %s"):format(
    tostring(m.mapName), tostring(m.map), g.maps, g.nodes, g.edges, m.canProject and "available" or "fallback"))
  local ah = ns.Auctionator:GetStatus()
  ns:Print(("Auctionator: %s (%s) · QuestieDB: %s · Forever data: %s"):format(
    ah.available and "detected" or "absent", ah.reason or "?",
    ns.Questie.available and "detected" or "absent", ns.ForeverData.available and "detected" or "absent"))
  if #ns.initErrors > 0 then
    ns:Print(("%d init warning(s):"):format(#ns.initErrors))
    for i = 1, math.min(8, #ns.initErrors) do ns:Print("  " .. ns.initErrors[i]) end
  end
end

function C:StartFarm(farm)
  if not farm then
    ns:Print("Farm not found. Use /fs nav <id or name>.")
    return
  end
  ns.UI.selectedFarmID = farm.id
  ns.Session:Start(farm.id)
  if ns.db.settings.autoNavigateOnStart ~= false then
    local ok, err = ns.Navigation:StartFarm(farm)
    if not ok then ns:Print("Session started; navigation unavailable: " .. tostring(err)) end
  end
  ns.UI:RefreshStatus()
end

function C:Dispatch(msg)
  msg = U.trim(msg or "")
  local cmd, rest = msg:match("^(%S*)%s*(.*)$")
  cmd = U.lower(cmd or "")
  rest = U.trim(rest or "")
  if cmd == "" then ns.UI:Toggle()
  elseif cmd == "show" then ns.UI:Show()
  elseif cmd == "hide" then ns.UI:Hide()
  elseif cmd == "nav" then
    local farm = findFarm(rest)
    if not farm then ns:Print("Farm not found or ambiguous."); return end
    local ok, err = ns.Navigation:StartFarm(farm)
    if ok then
      ns.UI.selectedFarmID = farm.id
      ns.MapOverlay:SetFarm(farm)
      ns:Print("Navigating: " .. farm.name)
    else
      ns:Print("Cannot navigate: " .. tostring(err))
    end
  elseif cmd == "start" then
    local farm = rest ~= "" and findFarm(rest) or (ns.db.settings.lastFarmID and ns.Farms:Get(ns.db.settings.lastFarmID))
    self:StartFarm(farm)
  elseif cmd == "stop" then
    if ns.Session:GetActive() then ns.Session:Stop() else ns:Print("No active session.") end
  elseif cmd == "stopnav" then
    if ns.Navigation:IsActive() then ns.Navigation:Stop() else ns:Print("No active navigation.") end
  elseif cmd == "status" then self:Status()
  elseif cmd == "forget" then
    local result, matches = ns.Observed:ForgetMob(rest)
    if result == nil then ns:Print("No observed mob matched '" .. rest .. "'.")
    elseif result == false then
      ns:Print(("%d observed mobs match; use an exact name/id:"):format(#matches))
      for i = 1, math.min(8, #matches) do ns:Print("  " .. tostring(matches[i].id) .. " — " .. tostring(matches[i].mob.name)) end
    else
      ns:Print("Removed observed mob: " .. tostring(result))
      if ns.Discovery then ns.Discovery:Invalidate() end
    end
  elseif cmd == "debug" then
    ns.db.settings.debug = not ns.db.settings.debug
    ns:Print("Debug " .. (ns.db.settings.debug and "on" or "off") .. ".")
  elseif cmd == "reset" then
    ns:Print("Reset requires confirmation in Settings → Data retention → Reset FarmSense data.")
  else
    self:Help()
  end
end
