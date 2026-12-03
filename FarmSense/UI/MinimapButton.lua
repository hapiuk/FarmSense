-- FarmSense: minimap launcher icon.
local ADDON, ns = ...
local M = { frame = nil }
ns.MinimapButton = M

function M:Init()
  if not Minimap then return end
  self:Create()
  self:Refresh()
end

function M:Create()
  if self.frame or not Minimap then return end
  local b = CreateFrame("Button", "FarmSenseMinimapButton", Minimap)
  b:SetSize(32, 32)
  b:SetFrameStrata("MEDIUM")
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(30, 30)
  bg:SetPoint("CENTER", b, "CENTER", 0, 0)

  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
  icon:SetSize(22, 22)
  icon:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.icon = icon

  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(52, 52)
  border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
  b.border = border

  if b.SetHighlightTexture then b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight") end
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      ns.UI:Show()
      ns.UI:SelectTab("settings")
    else
      ns.UI:Toggle()
    end
  end)
  b:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("FarmSense", 1, 0.82, 0.4)
      GameTooltip:AddLine("Left-click: open FarmSense", 0.9, 0.9, 0.9, true)
      GameTooltip:AddLine("Right-click: Settings", 0.9, 0.9, 0.9, true)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  self.frame = b
  self:Position()
end

function M:Position()
  if not (self.frame and Minimap) then return end
  local angle = math.rad(tonumber(ns.db.settings.minimapPos) or 45)
  local width = (Minimap.GetWidth and Minimap:GetWidth()) or 140
  if not width or width < 20 then width = 140 end
  local radius = width / 2 + 8
  self.frame:ClearAllPoints()
  self.frame:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function M:Refresh()
  if not self.frame then return end
  if ns.db.settings.minimapButton == false then self.frame:Hide() else self.frame:Show(); self:Position() end
end
