-- FarmSense: slash commands.
local ADDON, ns = ...

SLASH_FARMSENSE1 = "/fs"
SLASH_FARMSENSE2 = "/farmsense"

local HELP = {
  "/fs - open or close the window",
  "/fs hud - show or hide the HUD",
  "/fs start | stop | pause - control a farming session",
  "/fs record - start or stop recording a route",
  "/fs reset - reset the live rates",
  "/fs config - settings",
  "/fs tour - the quick tour",
}

SlashCmdList.FARMSENSE = function(msg)
  if not ns.loggedIn then return end
  local cmd = (msg or ""):lower():match("^%s*(%S*)")
  local T = ns.Tracker
  if cmd == "" then ns.Main:Toggle()
  elseif cmd == "hud" then ns.HUD:Toggle()
  elseif cmd == "start" then if not T:IsFarming() then T:Start("farm", { farm = ns.db.settings.lastFarm or nil }) end
  elseif cmd == "stop" then T:Stop()
  elseif cmd == "pause" then ns.HUD:TogglePause()
  elseif cmd == "record" then ns.HUD:ToggleRecord()
  elseif cmd == "reset" then T:ResetLive(); ns:Print("Live rates reset.")
  elseif cmd == "config" or cmd == "settings" then ns.Main:Open("settings")
  elseif cmd == "tour" or cmd == "tutorial" then ns.Tutorial:Show(1)
  elseif cmd == "debug" then ns.DB:Set("debug", not ns.db.settings.debug); ns:Print("Debug %s.", ns.db.settings.debug and "on" or "off")
  else for _, l in ipairs(HELP) do ns:Print(l) end end
end
