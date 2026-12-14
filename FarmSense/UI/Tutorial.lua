-- FarmSense: a four-step welcome tour, shown the first time the window is
-- opened (once per account). Each step explains one area and offers the few
-- settings worth choosing up front. Reopen it from Help or with /fs tour.
local ADDON, ns = ...
local C, U, W = ns.Compat, ns.Util, ns.Widgets
local T = ns:Module("Tutorial")

local TW, TH = 580, 470
local PAGES = {
  {
    title = "Welcome to FarmSense",
    icon = "Interface\\Icons\\INV_Misc_Bag_10_Green",
    text = {
      "FarmSense tracks everything by itself from your first kill: loot, coin, XP, kills, pickpockets, nodes and every gold change, for all your characters. There's nothing to start.",
      "The |cff8eb0ffHUD|r shows what you're earning right now: gold/hour and XP/hour, a faint graph of your rate, and your last few pickups. After a few minutes with no gains the rates reset to zero, so they always describe what you're doing now.",
      "Hover the HUD for its buttons, drag it to move it, and drag its corner to resize it.",
    },
  },
  {
    title = "Farms, routes and the arrow",
    icon = "Interface\\Icons\\INV_Misc_Map_01",
    text = {
      "|cff8eb0ffRecord|r a route by walking your loop (Rec on the HUD). |cff8eb0ffStart farming|r it and it's drawn on your minimap and world map, an arrow points to the next waypoint, and your loops are counted.",
      "|cff8eb0ffSuggested routes|r on Farms & Routes are built from where you actually kill, gather and pickpocket. Click one to preview it on the zone map. An example Boar Farm is included to try.",
    },
  },
  {
    title = "Market and Auctionator",
    icon = "Interface\\Icons\\INV_Misc_Coin_01",
    text = {
      "Scan with |cff8eb0ffAuctionator|r at the auction house now and then. FarmSense syncs by itself, values your loot at your realm's real prices and builds a price history. The Market shows what's |cff8eb0ffworth farming|r, what you pick up regularly and |cff8eb0ffwhen to sell|r it. Gear drops are lucky finds: they are listed on their own and kept out of gold/hour.",
      "Set |cff8eb0ffprice alerts|r on the Market page (buy at or below, sell at or above) and you're told once when a scan crosses them. A reminder tells you when your prices are getting old.",
    },
  },
  {
    title = "Your numbers, your data",
    icon = "Interface\\Icons\\INV_Misc_Note_01",
    text = {
      "|cff8eb0ffDashboard|r and |cff8eb0ffSessions|r show what you earned and where it came from. |cff8eb0ffLoot & Mobs|r shows your true drop rates, measured from your own kills, plus pickpocketing and gathering. |cff8eb0ffFinance|r sorts every gold change. |cff8eb0ffCharacters|r shows all your alts.",
      "Everything stays on your computer. The more you play, the sharper it gets. You can reopen this tour from Help.",
    },
  },
}

function T:Init()
  ns.Events:Listen("SETTING", function(k)
    if T.frame and T.frame:IsShown() and (k == "navArrow" or k == "hudShow") then T:Render() end
  end)
end

function T:OnLogin()
  if not ns.db.meta.tutorialDone then
    C.Timer(12, function()
      if not ns.db.meta.tutorialDone then ns:Print("Type |cffffffff/fs|r for a quick tour of FarmSense.") end
    end)
  end
end

-- Called whenever the main window opens.
function T:MaybeShow()
  if not ns.db.meta.tutorialDone then self:Show(1) end
end

function T:Finish()
  ns.db.meta.tutorialDone = U.now()
  if self.frame then self.frame:Hide() end
end

-- --------------------------------------------------------------- build ----
function T:Create()
  if self.frame then return self.frame end
  -- DIALOG strata (from W.Dialog): above the main window, below dropdown
  -- menus (FULLSCREEN_DIALOG) and their click-catcher (FULLSCREEN).
  local f = W.Dialog("FarmSenseTutorial", "", TW, TH)
  f.close:SetScript("OnClick", function() T:Finish() end)
  f:SetScript("OnHide", function() ns.db.meta.tutorialDone = ns.db.meta.tutorialDone or U.now() end)
  self.frame = f

  self.icon = f:CreateTexture(nil, "ARTWORK")
  self.icon:SetSize(40, 40)
  self.icon:SetPoint("TOPLEFT", 16, -16)
  self.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  self.title = W.Label(f, "", 18, W.C.text, "title")
  self.title:SetPoint("TOPLEFT", self.icon, "TOPRIGHT", 12, -2)
  self.step = W.Label(f, "", 11, W.C.muted)
  self.step:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -4)

  self.body = W.Label(f, "", 12, W.C.dim)
  self.body:SetPoint("TOPLEFT", 16, -72)
  self.body:SetWidth(TW - 32)
  self.body:SetJustifyH("LEFT")
  self.body:SetWordWrap(true)
  if self.body.SetSpacing then self.body:SetSpacing(3) end

  -- "Set up" area: each page fills it with its own controls.
  self.setupHead = W.Heading(f, "SET UP")
  self.setupHead:SetWidth(TW - 32)
  self.setup = CreateFrame("Frame", nil, f)
  self.setup:SetSize(TW - 32, 150)
  self.pages = {}

  -- Footer.
  self.dots = {}
  for i = 1, #PAGES do
    local d = f:CreateTexture(nil, "ARTWORK")
    d:SetTexture(W.WHITE)
    d:SetSize(8, 8)
    d:SetPoint("BOTTOMLEFT", 16 + (i - 1) * 14, 22)
    self.dots[i] = d
  end
  self.skip = W.Button(f, "Skip tour", 80, 24, function() T:Finish() end, "ghost")
  self.skip:SetPoint("BOTTOMLEFT", 16 + #PAGES * 14 + 10, 14)
  self.next = W.Button(f, "Next", 110, 26, function()
    if T.page < #PAGES then T:Show(T.page + 1) else T:Finish() end
  end, "primary")
  self.next:SetPoint("BOTTOMRIGHT", -16, 14)
  self.back = W.Button(f, "Back", 80, 26, function() T:Show(T.page - 1) end)
  self.back:SetPoint("RIGHT", self.next, "LEFT", -6, 0)
  return f
end

-- Controls for each page, built once.
function T:BuildPage(i)
  if self.pages[i] then return self.pages[i] end
  local p = CreateFrame("Frame", nil, self.setup)
  p:SetAllPoints(self.setup)
  p.controls = {}
  local half = (TW - 32) / 2 - 10
  local function add(ctl, x, y) ctl:SetPoint("TOPLEFT", x, -y); p.controls[#p.controls + 1] = ctl; return ctl end
  local function toggle(key, label, x, y, set)
    return add(W.Toggle(p, label, function() return ns.db.settings[key] end,
      set or function(v) ns.DB:Set(key, v) end), x, y)
  end
  local function slider(key, label, lo, hi, step, fmt, x, y)
    return add(W.Slider(p, label, lo, hi, step, function() return ns.db.settings[key] end,
      function(v) ns.DB:Set(key, v) end, fmt, half), x, y)
  end

  if i == 1 then
    toggle("hudShow", "Show the HUD", 0, 0)
    toggle("hudGraph", "Live gold/hour graph behind the HUD", 0, 26)
    toggle("hudCompact", "Compact one-line HUD", 0, 52)
    slider("hudFeedLines", "Loot log lines on the HUD", 0, 6, 1, function(v) return ("%d"):format(v) end, half + 20, 0)
    slider("idleMinutes", "Reset live rates after idle minutes", 1, 15, 1, function(v) return ("%d"):format(v) end, half + 20, 44)
  elseif i == 2 then
    local q = W.Label(p, "Which arrow should guide you round a farm?", 12, W.C.text, "body")
    q:SetPoint("TOPLEFT", 0, 0)
    p.arrows = {}
    local bw = math.floor((TW - 32 - 2 * 8) / 3)
    for j, opt in ipairs({ { "farmsense", "FarmSense arrow" }, { "polestar", "Polestar" }, { "journey", "Journey" } }) do
      local b = W.Button(p, opt[2], bw, 30, function()
        if ns.NavBridge:Installed(opt[1]) then ns.DB:Set("navArrow", opt[1]) end
      end)
      b:SetPoint("TOPLEFT", (j - 1) * (bw + 8), -20)
      b.key, b.name = opt[1], opt[2]
      p.arrows[j] = b
    end
    p.arrowNote = W.Label(p, "", 11, W.C.muted)
    p.arrowNote:SetPoint("TOPLEFT", 0, -58)
    p.arrowNote:SetWidth(TW - 32)
    p.arrowNote:SetWordWrap(true)
    toggle("minimapRoute", "Draw routes on the minimap", 0, 92)
    toggle("worldMapRoute", "Draw routes on the world map", half + 20, 92)
  elseif i == 3 then
    p.ahNote = W.Label(p, "", 11, W.C.muted)
    p.ahNote:SetPoint("TOPLEFT", 0, 0)
    p.ahNote:SetWidth(TW - 32)
    p.ahNote:SetWordWrap(true)
    local l = W.Label(p, "Value items at", 12, W.C.text)
    l:SetPoint("TOPLEFT", 0, -26)
    add(W.Dropdown(p, half, {
      { "best", "Best of vendor and auction" }, { "vendor", "Vendor only" }, { "auction", "Auction (Auctionator)" },
    }, function() return ns.db.settings.valueMode end, function(v) ns.DB:Set("valueMode", v) end), 0, 44)
    toggle("ahRemind", "Remind me when prices are old", half + 20, 26)
    toggle("alertsOn", "Price alerts", half + 20, 52)
    toggle("ahRemindSound", "Play sounds for reminders and alerts", half + 20, 78, function(v)
      ns.DB:Set("ahRemindSound", v); ns.DB:Set("alertSound", v)
    end)
  elseif i == 4 then
    add(W.Toggle(p, "Show the minimap icon",
      function() local m = ns.db.settings.minimap; return not (m and m.hide) end,
      function(v)
        ns.db.settings.minimap = ns.db.settings.minimap or {}
        ns.db.settings.minimap.hide = not v
        if ns.MinimapIcon then ns.MinimapIcon:Refresh() end
      end), 0, 0)
    toggle("versionCheck", "Tell me when a newer FarmSense is around", 0, 26)
    local n = W.Label(p, "(shares only your FarmSense version number with guild and group members' FarmSense)", 10, W.C.muted)
    n:SetPoint("TOPLEFT", 22, -46)
    n:SetWidth(TW - 60)
    local t = W.Label(p, "Everything else is in Settings, and Help explains how each number is worked out.", 11, W.C.dim)
    t:SetPoint("TOPLEFT", 0, -76)
    t:SetWidth(TW - 32)
    t:SetWordWrap(true)
  end
  self.pages[i] = p
  return p
end

function T:Show(i)
  if not ns.db then return end
  self:Create()
  self.page = U.clamp(i or 1, 1, #PAGES)
  self.frame:Show()
  self:Render()
end

function T:Render()
  local i = self.page
  local pg = PAGES[i]
  self.icon:SetTexture(pg.icon)
  self.title:SetText(pg.title)
  self.step:SetText(("Step %d of %d"):format(i, #PAGES))
  self.body:SetText(table.concat(pg.text, "\n\n"))
  local h = self.body:GetStringHeight() or 120
  if h <= 0 then h = 120 end
  self.setupHead:ClearAllPoints()
  self.setupHead:SetPoint("TOPLEFT", 16, -72 - h - 18)
  self.setup:ClearAllPoints()
  self.setup:SetPoint("TOPLEFT", 16, -72 - h - 44)
  for j = 1, #PAGES do
    local p = self:BuildPage(j)
    p:SetShown(j == i)
    local c = j == i and W.C.accent or W.C.borderHi
    self.dots[j]:SetVertexColor(c[1], c[2], c[3], 1)
  end
  local p = self.pages[i]
  for _, ctl in ipairs(p.controls) do if ctl.Refresh then ctl:Refresh() end end
  if p.arrows then
    local want = ns.db.settings.navArrow
    for _, b in ipairs(p.arrows) do
      local inst = ns.NavBridge:Installed(b.key)
      b:SetEnabled(inst)
      b:SetText(inst and b.name or (b.name .. " (not installed)"))
      b:SetActive(b.key == want)
    end
    local name = ns.NavBridge.NAMES[want]
    p.arrowNote:SetText(name
      and ("%s's arrow gets the next waypoint only while you follow a farm. If it can't take it, FarmSense uses its own arrow."):format(name)
      or "FarmSense's own arrow: drag to move it, right-click to lock it. Polestar or Journey can be used instead if you have them.")
  end
  if p.ahNote then
    p.ahNote:SetText(ns.Prices:HasAuctionator() and "|cff4ade80Auctionator detected.|r Auction prices will be used."
      or "|cffffcc4dAuctionator isn't installed.|r FarmSense will use vendor prices until it is.")
  end
  self.back:SetShown(i > 1)
  self.next:SetText(i < #PAGES and "Next" or "Start farming")
  self.skip:SetShown(i < #PAGES)
end
