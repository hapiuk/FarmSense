-- FarmSense: the on-screen arrow to the next waypoint while you follow a farm.
-- Navigation ticks twice a second; the bearing and distance here are worked
-- out again ten times a second and the rotation is eased every frame, so the
-- arrow turns with you instead of jumping.
-- Hidden when Polestar's or Journey's arrow is guiding instead (NavBridge).
local ADDON, ns = ...
local C, U, W, M = ns.Compat, ns.Util, ns.Widgets, ns.Mapping
local A = ns:Module("Arrow")

local TEX = "Interface\\AddOns\\FarmSense\\Media\\arrow"

function A:Init()
  local E = ns.Events
  E:Listen("NAV", function() A:Refresh() end)
  E:Listen("NAV_PROVIDER", function() A:Refresh() end)
  E:Listen("SETTING", function(k) if type(k) == "string" and k:find("^arrow") then A:ApplySettings() end end)
end

function A:OnLogin()
  self:Create()
  self:ApplySettings()
end

function A:Create()
  if self.frame then return self.frame end
  local f = CreateFrame("Frame", "FarmSenseArrow", UIParent)
  self.frame = f
  f:SetSize(130, 104)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) if not ns.db.settings.arrowLocked then self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    if point then ns.db.settings.arrowPos = { point = point, rel = rel, x = x, y = y } end
  end)
  f:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then
      ns.DB:Set("arrowLocked", not ns.db.settings.arrowLocked)
      ns:Print("Arrow %s.", ns.db.settings.arrowLocked and "locked" or "unlocked")
    end
  end)
  f:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("FarmSense arrow")
    GameTooltip:AddLine(ns.db.settings.arrowLocked and "Right-click to unlock" or "Drag to move · right-click to lock", 0.66, 0.68, 0.73)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f:SetScript("OnUpdate", function(_, elapsed) A:Pulse(elapsed) end)

  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetTexture(TEX)
  f.tex:SetSize(52, 52)
  f.tex:SetPoint("CENTER", 0, 14)

  f.dist = W.Label(f, "", 16, W.C.text, "numBold")
  f.dist:SetPoint("TOP", f.tex, "BOTTOM", 0, -2)
  f.dist:SetShadowOffset(1, -1)
  f.dist:SetShadowColor(0, 0, 0, 0.9)

  f.info = W.Label(f, "", 10, W.C.dim, "body")
  f.info:SetPoint("TOP", f.dist, "BOTTOM", 0, -1)
  f.info:SetWidth(170)
  f.info:SetJustifyH("CENTER")
  f.info:SetShadowOffset(1, -1)
  f.info:SetShadowColor(0, 0, 0, 0.9)

  f:Hide()
  return f
end

function A:ApplySettings()
  local f = self.frame
  if not f then return end
  local s = ns.db.settings
  f:SetScale(U.clamp(tonumber(s.arrowScale) or 1, 0.6, 1.8))
  f:ClearAllPoints()
  local pos = s.arrowPos
  if type(pos) == "table" and pos.point then
    f:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 170)
  end
  self:Refresh()
end

-- Shown only while following a farm with the FarmSense arrow chosen (or
-- as the fallback when the chosen addon can't guide).
function A:ShouldShow()
  return ns.Navigation:Active() and ns.db.settings.arrowShow ~= false and not ns.NavBridge:Provider()
end

function A:Refresh()
  local f = self.frame
  if not f then return end
  if not self:ShouldShow() then
    f:Hide()
    self.angle, self.target = nil, nil
    return
  end
  f:Show()
  self:Measure()
end

-- Bearing and distance from where the player is now.
function A:Measure()
  local f = self.frame
  local N = ns.Navigation
  local pts, i = N:Points(), N:Index()
  local target = pts and i and pts[i]
  local p = M:Player()
  local dist = target and p and M:Yards(p, target)
  local bearing = target and p and M:Bearing(p, target)
  local st = N:Status()
  if not (dist and bearing) then
    self.target = nil
    f.tex:SetAlpha(0.25)
    f.dist:SetText("—")
    f.info:SetText(st and ("%s · go to %s"):format(st.name or "Farm", (ns.Routes:Get(N:FarmID()) or {}).zone or "the farm") or "")
    return
  end
  f.tex:SetAlpha(1)
  self.target = bearing - C.PlayerFacing()
  self.distance = dist
  local arrive = tonumber(ns.db.settings.arrivalYards) or 45
  local c = dist <= arrive * 1.5 and W.C.green or W.C.accentInk
  f.tex:SetVertexColor(c[1], c[2], c[3])
  f.dist:SetText(("%d yd"):format(math.floor(dist + 0.5)))
  local loops = st and st.loops or 0
  f.info:SetText(("%s · %d/%d%s"):format(st and st.name or "Farm", i, #pts,
    loops > 0 and (" · loop %d"):format(loops + 1) or ""))
end

function A:Pulse(elapsed)
  local f = self.frame
  local dt = math.max(0, math.min(0.1, elapsed or 0))
  self.since = (self.since or 0) + dt
  if self.since >= 0.1 then self.since = 0; self:Measure() end
  if not self.target then return end
  local cur = self.angle or self.target
  local diff = (self.target - cur + math.pi) % (2 * math.pi) - math.pi
  local step = diff * (1 - math.exp(-dt / 0.08))
  local cap = 16 * dt
  if step > cap then step = cap elseif step < -cap then step = -cap end
  if math.abs(diff) < 0.002 then step = diff end
  self.angle = cur + step
  f.tex:SetRotation(self.angle)
end
