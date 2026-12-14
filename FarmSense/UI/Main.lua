-- FarmSense: main window (sidebar navigation + page host).
--
-- Pages register with Main:Register(key, page). A page table provides:
--   label, order, filters (bool: show period/character filters),
--   Build(page, parent)  -- called once, parent is the content frame
--   Refresh(page)        -- called on open and when data changes
local ADDON, ns = ...
local C, U, W = ns.Compat, ns.Util, ns.Widgets
local Main = ns:Module("Main")

Main.W, Main.H, Main.SIDE = 960, 610, 156
Main.CW = Main.W - Main.SIDE - 20   -- content width (784)
Main.CH = Main.H - 76               -- content height below the filter bar (534)
Main.pages, Main.list = {}, {}

function Main:Register(key, page)
  page.key = key
  self.pages[key] = page
  table.insert(self.list, page)
  table.sort(self.list, function(a, b) return (a.order or 99) < (b.order or 99) end)
end

function Main:Init()
  local E = ns.Events
  local function soon() Main:QueueRefresh() end
  for _, m in ipairs({ "SESSION_SAVED", "PRICES_UPDATED", "CHARS", "FARMS", "ITEMS_LOADED", "AUCTION_SALE", "DATA_RESET", "TRACK_STATE", "SUGGESTIONS", "ALERTS", "ITEM_KIND" }) do
    E:Listen(m, soon)
  end
  E:Listen("SETTING", function(k) if k == "period" or k == "scope" or k == "valueMode" or k == "ahCut" or k == "navArrow" or k == "suggestGoal" then soon() end end)
end

function Main:OnLogin()
  -- Live numbers on open pages refresh every few seconds.
  C.Ticker(5, function()
    if Main.frame and Main.frame:IsShown() and Main.current and Main.current.live then Main:QueueRefresh() end
  end)
end

function Main:QueueRefresh()
  if not (self.frame and self.frame:IsShown()) or self.queued then return end
  self.queued = true
  C.Timer(0.2, function() Main.queued = false; Main:RefreshPage() end)
end

function Main:Create()
  if self.frame then return end
  local f = CreateFrame("Frame", "FarmSenseMain", UIParent)
  self.frame = f
  f:SetSize(self.W, self.H)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    ns.db.settings.mainPos = { point = point, x = x, y = y }
  end)
  local pos = ns.db.settings.mainPos
  if type(pos) == "table" and pos.point then f:SetPoint(pos.point, UIParent, pos.point, pos.x, pos.y) else f:SetPoint("CENTER") end
  f:SetScale(tonumber(ns.db.settings.mainScale) or 1)
  W.Box(f, W.C.bg, W.C.borderHi)
  if _G.UISpecialFrames then table.insert(_G.UISpecialFrames, "FarmSenseMain") end
  f:SetScript("OnShow", function() Main:RefreshPage() end)

  -- Sidebar.
  local side = W.Panel(f, self.SIDE, self.H - 2, W.C.panel, nil)
  side:SetPoint("TOPLEFT", 1, -1)
  local logo = side:CreateTexture(nil, "ARTWORK")
  logo:SetTexture("Interface\\Icons\\INV_Misc_Bag_10_Green")
  logo:SetSize(22, 22)
  logo:SetPoint("TOPLEFT", 12, -12)
  logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local title = W.Label(side, "FarmSense", 15, W.C.text, "title")
  title:SetPoint("LEFT", logo, "RIGHT", 8, 1)
  local ver = W.Label(side, "by |cff8eb0ffHapiTech|r  ·  v" .. ns.version, 10, W.C.muted)
  ver:SetPoint("TOPLEFT", logo, "BOTTOMLEFT", 0, -4)
  self.navButtons = {}
  local y = -64
  for _, page in ipairs(self.list) do
    local b = CreateFrame("Button", nil, side)
    b:SetSize(self.SIDE - 12, 28)
    b:SetPoint("TOPLEFT", 6, y)
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT")
    b.bar:SetWidth(3)
    W.Solid(b.bar, W.C.accent)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.label = W.Label(b, page.label, 13, W.C.dim, "body")
    b.label:SetPoint("LEFT", 14, 0)
    b:SetScript("OnClick", function() Main:Open(page.key) end)
    b:SetScript("OnEnter", function(self) if Main.current ~= page then W.Solid(self.bg, W.C.hover) end end)
    b:SetScript("OnLeave", function(self) Main:PaintNav() end)
    b.page = page
    self.navButtons[#self.navButtons + 1] = b
    y = y - 30
    if page.separatorAfter then y = y - 10 end
  end
  -- Session controls at the bottom of the sidebar.
  self.sideStatus = W.Label(side, "", 11, W.C.dim)
  self.sideStatus:SetPoint("BOTTOMLEFT", 12, 40)
  self.sideStatus:SetWidth(self.SIDE - 24)
  self.sideStatus:SetWordWrap(true)
  local hudBtn = W.Button(side, "Toggle HUD", self.SIDE - 24, 22, function() ns.HUD:Toggle() end)
  hudBtn:SetPoint("BOTTOMLEFT", 12, 10)

  -- Header and filters.
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", self.SIDE + 10, -8)
  head:SetPoint("TOPRIGHT", -8, -8)
  head:SetHeight(52)
  self.pageTitle = W.Label(head, "", 18, W.C.text, "title")
  self.pageTitle:SetPoint("TOPLEFT", 2, -4)
  self.pageSub = W.Label(head, "", 11, W.C.muted)
  self.pageSub:SetPoint("TOPLEFT", self.pageTitle, "BOTTOMLEFT", 0, -4)
  local close = W.Button(head, "x", 22, 22, function() f:Hide() end, "ghost")
  close:SetPoint("TOPRIGHT", 0, 0)
  self.filters = CreateFrame("Frame", nil, head)
  self.filters:SetPoint("TOPRIGHT", close, "TOPLEFT", -8, 0)
  self.filters:SetSize(470, 22)
  local periods = {}
  for _, p in ipairs(U.PERIODS) do periods[#periods + 1] = { key = p.key, label = p.label } end
  self.periodSeg = W.Segments(self.filters, periods, function(k) ns.DB:Set("period", k) end, 22)
  self.periodSeg:SetPoint("RIGHT", 0, 0)
  self.scopeDrop = W.Dropdown(self.filters, 150, function() return Main:ScopeItems() end,
    function() return ns.db.settings.scope end, function(v) ns.DB:Set("scope", v) end)
  self.scopeDrop:SetPoint("RIGHT", self.periodSeg, "LEFT", -8, 0)

  self.content = CreateFrame("Frame", nil, f)
  self.content:SetPoint("TOPLEFT", self.SIDE + 10, -66)
  self.content:SetSize(self.CW, self.CH)
  f:Hide()
end

function Main:ScopeItems()
  local items = { { "all", "All characters" }, { "current", "This character" } }
  for _, c in ipairs(ns.Characters:List()) do
    items[#items + 1] = { c.key, ns.Characters:Display(c) .. (c.level and (" |cff8a8f99" .. c.level .. "|r") or "") }
  end
  return items
end

function Main:PaintNav()
  for _, b in ipairs(self.navButtons or {}) do
    local on = b.page == self.current
    b.bar:SetShown(on)
    if on then W.Solid(b.bg, W.C.raised) else W.Solid(b.bg, { 0, 0, 0, 0 }) end
    local c = on and W.C.text or W.C.dim
    b.label:SetTextColor(c[1], c[2], c[3])
  end
end

function Main:Open(key)
  self:Create()
  local page = self.pages[key or ns.db.settings.lastPage] or self.list[1]
  -- A page is "opened" when you switch to it or reopen the window on it.
  local opened = self.current ~= page or not self.frame:IsShown()
  if self.current and self.current ~= page and self.current.frame then self.current.frame:Hide() end
  self.current = page
  ns.db.settings.lastPage = page.key
  if not page.frame then
    page.frame = CreateFrame("Frame", nil, self.content)
    page.frame:SetAllPoints(self.content)
    local ok, err = pcall(page.Build, page, page.frame)
    if not ok then
      local msg = W.Label(page.frame, "This page failed to load: " .. tostring(err), 12, W.C.red)
      msg:SetPoint("TOPLEFT", 0, 0); msg:SetWidth(self.CW); msg:SetWordWrap(true)
      ns:Print("|cffff5555%s page error:|r %s", page.label, tostring(err))
    end
  end
  if opened and page.OnOpen then pcall(page.OnOpen, page) end
  page.frame:Show()
  self.frame:Show()
  self:PaintNav()
  self:RefreshPage()
  if ns.Tutorial then ns.Tutorial:MaybeShow() end
end

function Main:RefreshPage()
  local page = self.current
  if not (page and page.frame and self.frame:IsShown()) then return end
  self.pageTitle:SetText(page.title or page.label)
  self.pageSub:SetText(page.subtitle or "")
  self.filters:SetShown(page.filters == true)
  self.periodSeg:Select(ns.db.settings.period)
  self.scopeDrop:Refresh()
  local T = ns.Tracker
  local r = T:Rates()
  self.sideStatus:SetText(("|cff%s%s|r\n%s/h  ·  %s XP/h"):format(
    T:State() == "idle" and "8a8f99" or "4ade80", T:State():upper(), U.money(r.gph, true), U.number(r.xph)))
  if page.Refresh then
    local ok, err = pcall(page.Refresh, page)
    if not ok then ns:Print("|cffff5555%s refresh error:|r %s", page.label, tostring(err)) end
  end
end

function Main:Toggle()
  self:Create()
  if self.frame:IsShown() then self.frame:Hide() else self:Open() end
end

-- Shared helpers for pages ------------------------------------------------

-- Current filter options.
function Main:Filter(extra)
  local o = { period = ns.db.settings.period, scope = ns.db.settings.scope }
  for k, v in pairs(extra or {}) do o[k] = v end
  return o
end

-- "Name" for a character key, class coloured.
function Main:CharName(key)
  local c = ns.db.chars[key]
  if c and c.name then return ns.Characters:Display(c) end
  return tostring(key or "?"):match("^[^-]+") or "?"
end

-- Text for a session kind.
Main.KIND = { live = "|cff4ade80Auto|r", farm = "|cff8eb0ffFarm|r", record = "|cfff87171Recorded|r" }
