-- FarmSense: compact farming HUD with gold/hour, XP/hour and an XP-to-level bar.
local ADDON, ns = ...
local W = ns.Widgets
local U = ns.Util
local C = ns.Compat

local H = { frame = nil }
ns.HUD = H

function H:Init()
  self:Create()
  ns:On("SESSION_UPDATED", function() self:Refresh() end)
  ns:On("SESSION_LOOT", function() self:Refresh() end)
  ns:On("SESSION_STARTED", function() self:Refresh() end)
  ns:On("SESSION_ENDED", function() self:Refresh() end)
  ns:On("NAV_UPDATED", function() self:Refresh() end)
  ns:On("NAV_STARTED", function() self:Refresh() end)
  ns:On("NAV_STOPPED", function() self:Refresh() end)
  ns:On("RECORDING_STARTED", function() self:Refresh() end)
  ns:On("RECORDING_UPDATED", function() self:Refresh() end)
  ns:On("RECORDING_STOPPED", function() self:Refresh() end)
  ns:On("PLAYER_XP_UPDATE", function() self:Refresh() end)
  ns:On("SETTINGS_CHANGED", function() self:Refresh() end)
  -- Rates are always shown, so keep the denominators (elapsed time) fresh even
  -- when no loot/kill event has arrived for a while.
  if C_Timer and C_Timer.NewTicker then
    self.refreshTicker = C_Timer.NewTicker(2, function()
      if H.frame and H.frame:IsShown() then
        H:Refresh()
        if ns.Characters then ns.Characters:UpdateCurrent() end
      end
    end)
  end
  self:Refresh()
end

function H:Create()
  if self.frame then return self.frame end
  W.SyncTheme()
  local f = W.CreatePanel(UIParent, nil)
  self.frame = f
  f:SetSize(330, 226)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    ns.db.settings.hudPos = { point = point, x = x, y = y }
  end)
  local pos = ns.db.settings.hudPos
  if pos and pos.point then f:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
  else f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -30, -160) end

  self.title = W.CreateLabel(f, "FarmSense", 11, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -7)
  self.state = W.CreateLabel(f, "IDLE", 8, W.COLORS.muted)
  self.state:SetPoint("LEFT", self.title, "RIGHT", 6, 0)
  self.close = W.CreateButton(f, "X", 18, 18)
  self.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -5)
  self.close:SetScript("OnClick", function()
    ns.db.settings.showHUD = false
    ns:Emit("SETTINGS_CHANGED", "showHUD", false)
    H:Refresh()
  end)
  self.collapse = W.CreateButton(f, "-", 18, 18)
  self.collapse:SetPoint("TOPRIGHT", f, "TOPRIGHT", -27, -5)
  self.collapse:SetScript("OnClick", function()
    H:SetCollapsed(not (ns.db.settings.hudCollapsed == true))
  end)

  -- GPH and EPH live at the top of the HUD and always show the current rate:
  -- current session, current recording, or a rolling live money/XP window.
  self.gph = W.CreateLabel(f, "0c/h", 18, W.COLORS.accent)
  self.gph:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -26)
  self.gph:SetWidth(145)
  self.gph:SetJustifyH("LEFT")
  self.gphName = W.CreateLabel(f, "GOLD / HOUR", 8, W.COLORS.muted)
  self.gphName:SetPoint("TOPLEFT", self.gph, "BOTTOMLEFT", 0, 0)

  self.xph = W.CreateLabel(f, "0 XP/h", 18, W.COLORS.teal)
  self.xph:SetPoint("TOPLEFT", f, "TOPLEFT", 165, -26)
  self.xph:SetWidth(155)
  self.xph:SetJustifyH("LEFT")
  self.xphName = W.CreateLabel(f, "EXPERIENCE / HOUR", 8, W.COLORS.muted)
  self.xphName:SetPoint("TOPLEFT", self.xph, "BOTTOMLEFT", 0, 0)

  self.farm = W.CreateLabel(f, "No farm selected", 10, W.COLORS.text)
  self.farm:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -58)
  self.farm:SetWidth(306)
  self.farm:SetJustifyH("LEFT")

  self.timer = W.CreateLabel(f, "", 9, W.COLORS.dim)
  self.timer:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -26)
  self.timer:SetWidth(200)
  self.timer:SetJustifyH("LEFT")
  self.stats = W.CreateLabel(f, "", 9, W.COLORS.dim)
  self.stats:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -74)
  self.stats:SetWidth(306)
  self.stats:SetJustifyH("LEFT")

  self.value = W.CreateLabel(f, "", 9, W.COLORS.dim)
  self.value:SetPoint("TOPLEFT", self.stats, "BOTTOMLEFT", 0, -2)
  self.value:SetWidth(306)
  self.value:SetJustifyH("LEFT")

  self.nav = W.CreateLabel(f, "", 9, W.COLORS.teal)
  self.nav:SetPoint("TOPLEFT", self.value, "BOTTOMLEFT", 0, -3)
  self.nav:SetWidth(306)
  self.nav:SetJustifyH("LEFT")

  self.loot = W.CreateLabel(f, "", 8, W.COLORS.dim)
  self.loot:SetPoint("TOPLEFT", self.nav, "BOTTOMLEFT", 0, -2)
  self.loot:SetWidth(306)
  self.loot:SetJustifyH("LEFT")
  self.loot:SetWordWrap(true)

  self.recordingDot = f:CreateTexture(nil, "ARTWORK")
  self.recordingDot:SetTexture("Interface\\Buttons\\WHITE8x8")
  self.recordingDot:SetSize(8, 8)
  self.recordingDot:SetPoint("TOPRIGHT", f, "TOPRIGHT", -48, -12)
  self.recordingDot:SetVertexColor(1, 0.22, 0.22, 1)
  self.recordingDot:Hide()

  self.xpBar = W.CreateBar(f, 308, 7)
  self.xpBar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 34)
  self.xpLabel = W.CreateLabel(f, "", 8, W.COLORS.dim)
  self.xpLabel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 20)
  self.xpLabel:SetWidth(210)
  self.xpLabel:SetJustifyH("LEFT")
  self.eta = W.CreateLabel(f, "", 8, W.COLORS.muted)
  self.eta:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 20)
  self.eta:SetJustifyH("RIGHT")

  self.startStop = W.CreateButton(f, "Start", 100, 18)
  self.startStop:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 50)
  self.startStop:SetScript("OnClick", function() ns.UI:ToggleSession(); H:Refresh() end)
  self.open = W.CreateButton(f, "Open", 100, 18)
  self.open:SetPoint("LEFT", self.startStop, "RIGHT", 4, 0)
  self.open:SetScript("OnClick", function() ns.UI:Show() end)
  self.recordBtn = W.CreateButton(f, "Record", 100, 18)
  self.recordBtn:SetPoint("LEFT", self.open, "RIGHT", 4, 0)
  self.recordBtn:SetScript("OnClick", function() H:ToggleRecording() end)
  self.recordBtnDot = self.recordBtn:CreateTexture(nil, "ARTWORK")
  self.recordBtnDot:SetTexture("Interface\\Buttons\\WHITE8x8")
  self.recordBtnDot:SetSize(8, 8)
  self.recordBtnDot:SetPoint("LEFT", self.recordBtn, "LEFT", 6, 0)
  self.recordBtnDot:SetVertexColor(1, 0.22, 0.22, 1)
  self.recordBtnDot:Hide()
  if self.recordBtn.label then
    -- Keep the red dot at the left edge but centre the Record/Stop caption in
    -- the button itself.
    self.recordBtn.label:ClearAllPoints()
    self.recordBtn.label:SetPoint("CENTER", self.recordBtn, "CENTER", 0, 0)
    self.recordBtn.label:SetWidth(80)
    self.recordBtn.label:SetJustifyH("CENTER")
  end
  f:Hide()
  return f
end

function H:SetCollapsed(v)
  ns.db.settings.hudCollapsed = v == true
  self:Layout()
  self:Refresh()
end

function H:Layout()
  if not self.frame then return end
  local collapsed = ns.db.settings.hudCollapsed == true
  self.collapsed = collapsed
  if collapsed then
    self.frame:SetSize(270, 128)
    self.gph:ClearAllPoints(); self.gph:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 10, -26)
    self.gph:SetWidth(120)
    self.xph:ClearAllPoints(); self.xph:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -10, -26)
    self.xph:SetWidth(130); self.xph:SetJustifyH("RIGHT")
    self.gphName:Hide(); self.xphName:Hide()
    for _, w in ipairs({ self.farm, self.stats, self.value, self.nav, self.loot, self.xpLabel, self.eta }) do if w then w:Hide() end end
    self.timer:Show()
    self.timer:ClearAllPoints(); self.timer:SetPoint("TOPLEFT", self.gph, "BOTTOMLEFT", 0, -2)
    self.xpBar:ClearAllPoints(); self.xpBar:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 10, 10); self.xpBar:SetWidth(248)
    self.startStop:Show(); self.open:Show(); self.recordBtn:Show()
    self.startStop:SetWidth(80); self.open:SetWidth(80); self.recordBtn:SetWidth(80)
    self.startStop:ClearAllPoints(); self.startStop:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 10, 24)
    self.open:ClearAllPoints(); self.open:SetPoint("LEFT", self.startStop, "RIGHT", 4, 0)
    self.recordBtn:ClearAllPoints(); self.recordBtn:SetPoint("LEFT", self.open, "RIGHT", 4, 0)
    self.collapse:SetText("+")
    self.collapse:ClearAllPoints(); self.collapse:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -27, -5)
    self.close:ClearAllPoints(); self.close:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -5, -5)
  else
    self.frame:SetSize(330, 226)
    self.gph:ClearAllPoints(); self.gph:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 10, -26); self.gph:SetWidth(145)
    self.xph:ClearAllPoints(); self.xph:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 165, -26); self.xph:SetWidth(155); self.xph:SetJustifyH("LEFT")
    self.gphName:Show(); self.xphName:Show()
    self.farm:Show(); self.stats:Show(); self.value:Show(); self.nav:Show(); self.loot:Show(); self.xpLabel:Show(); self.eta:Show(); self.startStop:Show(); self.open:Show(); self.recordBtn:Show()
    self.timer:Hide()
    self.xpBar:ClearAllPoints(); self.xpBar:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 10, 34); self.xpBar:SetWidth(308)
    self.startStop:SetWidth(100); self.open:SetWidth(100); self.recordBtn:SetWidth(100)
    self.startStop:ClearAllPoints(); self.startStop:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 10, 50)
    self.open:ClearAllPoints(); self.open:SetPoint("LEFT", self.startStop, "RIGHT", 4, 0)
    self.recordBtn:ClearAllPoints(); self.recordBtn:SetPoint("LEFT", self.open, "RIGHT", 4, 0)
    self.collapse:SetText("-")
  end
end

function H:Reset()
  if self.frame then self.frame:Hide(); self.frame:SetParent(nil); self.frame = nil end
  self:Create()
  self:Refresh()
end

function H:RateText(gold, xp)
  -- U.fmtMoney would produce "123g 45s 67c/h", which is too wide for the
  -- HUD's rate columns. The compact rate formatter keeps the value inside its
  -- panel at every amount.
  return gold > 0 and (U.fmtMoneyRate(gold)) or "0c/h", xp > 0 and (U.fmtNumber(xp) .. " XP/h") or "0 XP/h"
end

function H:ToggleRecording()
  if ns.Navigation:IsRecording() then
    local draft, err = ns.Navigation:StopRecording("HUD recording", { defer = true, loop = true })
    if not draft then ns:Print("Recording not saved: " .. tostring(err)); return end
    ns.UI:Show()
    ns.UI:SelectTab("routes")
    ns.UI.Routes:ShowRecordingOverview(draft)
  else
    local farmID = ns.UI.selectedFarmID or ns.db.settings.lastFarmID
    ns.Navigation:StartRecording("HUD recording", farmID)
  end
  self:Refresh()
end

function H:Refresh()
  if not self.frame then return end
  if ns.db.settings.showHUD == false then self.frame:Hide(); return end
  self.frame:Show()
  self:Layout()
  local s = ns.Session
  local active = s:GetActive()
  local stats = active and s:GetStats() or nil
  local d = stats and stats.data
  local recording = ns.Navigation and ns.Navigation:IsRecording()
  local recRates = recording and ns.Navigation:GetRecordingRates() or nil
  local current = ns.CurrentRates and ns.CurrentRates:Get() or { goldPerHour = 0, xpPerHour = 0, seconds = 0, samples = 0 }
  local source, gph, xph, seconds

  -- HUD shows the live/current rate, never an all-time historical average.
  -- With no farm or recording, a rolling money/XP window still answers "what
  -- am I earning right now?" and decays to zero while idle.
  if recRates then
    source, gph, xph, seconds = "recording", recRates.goldPerHour or 0, recRates.xpPerHour or 0, recRates.seconds or 0
  elseif active and stats then
    source, gph, xph, seconds = "farming", stats.goldPerHour or 0, stats.xpPerHour or 0, stats.seconds or 0
  else
    source, gph, xph, seconds = "current", current.goldPerHour or 0, current.xpPerHour or 0, current.seconds or 0
  end
  local goldText, xpText = self:RateText(gph, xph)
  self.gph:SetText(goldText)
  self.xph:SetText(xpText)
  local label = source == "recording" and "RECORDING" or source == "farming" and (s.paused and "PAUSED" or "FARMING") or "CURRENT"
  self.state:SetText(label)
  if recording then
    self.state:SetTextColor(1, 0.3, 0.3)
  else
    self.state:SetTextColor(W.COLORS.muted[1], W.COLORS.muted[2], W.COLORS.muted[3])
  end
  self.recordingDot:SetShown(recording)
  self.recordBtnDot:SetShown(recording)
  self.recordBtn:SetText(recording and "Stop" or "Record")
  self.gphName:SetText(source == "recording" and "RECORDING GOLD / HOUR" or source == "farming" and "FARMING GOLD / HOUR" or "CURRENT GOLD / HOUR")
  self.xphName:SetText(source == "recording" and "RECORDING EXPERIENCE / HOUR" or source == "farming" and "FARMING EXPERIENCE / HOUR" or "CURRENT EXPERIENCE / HOUR")

  if recording then
    self.farm:SetText("Recording route")
    self.stats:SetText(("%s · %d kills · %s XP"):format(U.fmtDuration(seconds), recRates.kills or 0, U.fmtNumber(recRates.xp or 0)))
    self.value:SetText("Gold/hour includes recorded loot value; press Stop to review the route.")
    self.startStop:SetText("Start")
  elseif active and d then
    self.farm:SetText(d.farmName or "Farm")
    self.stats:SetText(("%s · %d kills · %s XP · %s cash"):format(
      U.fmtDuration(stats.seconds or 0), stats.kills or 0, U.fmtNumber(stats.xp or 0), U.fmtMoney(stats.cash or 0)))
    if stats.useAuctionator then
      self.value:SetText(("Loot value: %s (Auctionator) · vendor %s"):format(U.fmtMoney(stats.displayValue or 0), U.fmtMoney(stats.vendor or 0)))
    else
      self.value:SetText(("Loot value: vendor %s"):format(U.fmtMoney(stats.vendor or 0)))
    end
    self.startStop:SetText(s.paused and "Resume" or "Stop")
  else
    self.farm:SetText("Current activity")
    if (current.samples or 0) > 0 then
      self.stats:SetText(("Hidden session %s · %s cash · %s loot · %s XP"):format(
        U.fmtDuration(seconds), U.fmtMoney(current.cash or 0), U.fmtMoney(current.loot or 0), U.fmtNumber(current.xp or 0)))
    else
      self.stats:SetText("No gold, loot or XP since the last action.")
    end
    self.value:SetText("Current rate includes all looted items (vendor/Auctionator estimate).")
    self.startStop:SetText("Start")
  end

  self.timer:SetText(recording and ("Recording " .. U.fmtDuration(seconds))
    or (active and ("Timer " .. U.fmtDuration(seconds)) or ("Current " .. U.fmtDuration(seconds))))
  self.nav:SetText(ns.Navigation:GetStatusText())
  local loot = {}
  for i = 1, math.min(2, #(d and d.recentLoot or {})) do
    local l = d.recentLoot[i]
    if l then
      if l.coin then loot[#loot + 1] = U.fmtMoney(l.coin)
      else loot[#loot + 1] = ("%s x%d"):format(l.name or ("Item " .. tostring(l.id)), l.count or 1) end
    end
  end
  self.loot:SetText(#loot > 0 and ("Recent: " .. table.concat(loot, " · ")) or "")

  local xp, maxXP = C.GetXP(), C.GetXPMax()
  local pct = (maxXP and maxXP > 0) and math.min(1, (xp or 0) / maxXP) or 0
  self.xpBar:SetValue(pct)
  self.xpLabel:SetText(("XP %s / %s"):format(U.fmtNumber(xp or 0), maxXP and U.fmtNumber(maxXP) or "?"))
  local useXP = xph
  if useXP and useXP > 0 and maxXP and maxXP > xp then
    local eta = (maxXP - xp) * 3600 / useXP
    self.eta:SetText("~" .. U.fmtDuration(eta) .. " to level")
  else
    self.eta:SetText("ETA -")
  end
end
