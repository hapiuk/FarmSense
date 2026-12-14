-- FarmSense page: Updates (version, what's new, where to get it, support).
local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = { label = "Updates", order = 10, filters = false,
            subtitle = "Your version, what's new, and where to get the latest." }

-- Short "what's new" per version, newest first. Full notes: CHANGELOG.md.
P.CHANGES = {
  { "4.5.1", "14 Dec 2026", {
    "Fixed items showing twice in Market (once as a green box with no price) for data carried over from FarmSense 3.",
    "The 30-day change now compares with the usual (median) price, so one silly listing no longer skews it.",
  } },
  { "4.5.0", "14 Dec 2026", {
    "Gold/hour now counts coin and farmable items only: gear drops are shown apart so one lucky drop no longer inflates a route.",
    "Market reworked: Worth farming, Regular pickups, When to sell and Gear tabs.",
    "When to sell: a verdict per item with the best day and hours, from prices, listings and when your auctions actually sell.",
    "Logs more: real sale times, Auctionator posts and price history, and what you pick up each day.",
  } },
  { "4.4.2", "6 Dec 2026", {
    "Patch notes on this page now open and close per version: click a version to see what changed. The newest is open.",
    "New setting: Settings > Prices > Show FarmSense info on item tooltips. Turn it off to keep tooltips clean.",
    "The Installed card shows the right release date.",
  } },
  { "4.4.1", "6 Dec 2026", {
    "Auction sales: stack sizes, the AH cut and item links are now recorded correctly, and the Market page shows what each item last sold for.",
    "Gold mailed between your own characters no longer counts as income or spending.",
    "Scan reminder also reads Auctionator's own scan time, so a scan is never missed.",
  } },
  { "4.4.0", "5 Dec 2026", {
    "A quick four-step tour on first open: what FarmSense does, routes and the arrow, the market, and your data, with the main settings to choose as you go (including which navigation arrow to use).",
    "Reopen it any time from Help or with /fs tour.",
  } },
  { "4.3.0", "5 Dec 2026", {
    "Price alerts: set buy and sell targets per item on the Market page; FarmSense tells you once when a scan crosses one.",
    "Auctionator scan reminder on the HUD when prices are over 12 hours old (adjustable), once, never a backlog after logging out.",
    "Automatic sync with Auctionator as soon as a scan refreshes prices.",
    "This Updates page, and update notices from other FarmSense users in your guild or group.",
  } },
  { "4.2.1", "5 Dec 2026", {
    "Example: Boar Farm (Durotar, levels 6-11) included as a starting template you can delete.",
  } },
  { "4.2.0", "5 Dec 2026", {
    "Suggested routes: Heatmap, Replay and Respawn strategies build loops from where you actually farm.",
    "Route preview panel with the zone map beside the window.",
    "Market opens on the All tab.",
  } },
  { "4.1.0", "5 Dec 2026", {
    "On-screen navigation arrow while following a farm, or use Polestar's or Journey's arrow instead.",
  } },
  { "4.0.0", "5 Dec 2026", {
    "Ground-up rebuild: new HUD, idle reset, pickpocket stats, market trends, finance ledger, all characters. 3.x data is converted.",
  } },
}

-- A read-only text box whose text is selected on click, ready for Ctrl+C.
local function copyBox(parent, w, text)
  local box = W.Input(parent, w, 22, "")
  box:SetText(text)
  local e = box.edit
  e:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
  e:HookScript("OnTextChanged", function(self, user) if user then self:SetText(text); self:HighlightText() end end)
  e:HookScript("OnMouseUp", function(self) self:HighlightText() end)
  return box
end

function P:Build(parent)
  local cw, ch = Main.CW, Main.CH
  local cardW = math.floor((cw - 2 * 8) / 3)
  self.cVer = W.Card(parent, cardW, 64, "Installed", W.C.accent)
  self.cVer:SetPoint("TOPLEFT", 0, 0)
  self.cNew = W.Card(parent, cardW, 64, "Newest seen", W.C.green)
  self.cNew:SetPoint("LEFT", self.cVer, "RIGHT", 8, 0)
  self.cCheck = W.Card(parent, cardW, 64, "Update check", W.C.violet)
  self.cCheck:SetPoint("LEFT", self.cNew, "RIGHT", 8, 0)

  local leftW = math.floor(cw * 0.58)
  local rightW = cw - leftW - 8

  -- What's new.
  local h = W.Heading(parent, "WHAT'S NEW")
  h:SetWidth(leftW)
  h:SetPoint("TOPLEFT", 0, -78)
  local sf = W.Scroll(parent, leftW, ch - 104)
  sf:SetPoint("TOPLEFT", 0, -102)
  self.notes = sf
  self:BuildNotes(sf.content, leftW - 12)

  -- Get the latest.
  local x = leftW + 8
  local g = W.Heading(parent, "GET THE LATEST")
  g:SetWidth(rightW)
  g:SetPoint("TOPLEFT", x, -78)
  local gt = W.Label(parent, "Addons can't update themselves. Copy this link into your browser (click it, then Ctrl+C), download the newest zip and replace the FarmSense folder with the game closed.", 11, W.C.dim)
  gt:SetPoint("TOPLEFT", x, -102)
  gt:SetWidth(rightW)
  gt:SetWordWrap(true)
  gt:SetJustifyH("LEFT")
  self.releases = copyBox(parent, rightW, ns.LINKS.releases)
  self.releases:SetPoint("TOPLEFT", x, -160)
  local it = W.Label(parent, "Bugs and ideas: open an issue on GitHub.", 11, W.C.muted)
  it:SetPoint("TOPLEFT", x, -190)
  it:SetWidth(rightW)
  self.issues = copyBox(parent, rightW, ns.LINKS.issues)
  self.issues:SetPoint("TOPLEFT", x, -208)

  -- Support.
  local s = W.Heading(parent, "SUPPORT FARMSENSE")
  s:SetWidth(rightW)
  s:SetPoint("TOPLEFT", x, -250)
  local st = W.Label(parent, "FarmSense is free and always will be. If it saves you time or gold and you'd like to say thanks, you can buy me a coffee through PayPal. Entirely optional.", 11, W.C.dim)
  st:SetPoint("TOPLEFT", x, -274)
  st:SetWidth(rightW)
  st:SetWordWrap(true)
  st:SetJustifyH("LEFT")
  self.coffee = copyBox(parent, rightW, ns.LINKS.coffee)
  self.coffee:SetPoint("TOPLEFT", x, -332)
  local by = W.Label(parent, "by |cff8eb0ffHapiTech|r  ·  hapitech.dev", 11, W.C.muted)
  by:SetPoint("TOPLEFT", x, -362)
end

-- Patch notes as an accordion: one header per version, click to open or
-- close it. The newest version starts open.
function P:BuildNotes(c, w)
  self.sections, self.open = {}, { [1] = true }
  for i, ver in ipairs(self.CHANGES) do
    local head = CreateFrame("Button", nil, c)
    head:SetSize(w, 24)
    W.Box(head, { 1, 1, 1, 0.03 }, W.C.border)
    head.label = W.Label(head, "", 13, W.C.text, "title")
    head.label:SetPoint("LEFT", 8, 0)
    head.date = W.Label(head, ver[2], 11, W.C.muted)
    head.date:SetPoint("RIGHT", -8, 0)
    head:SetScript("OnClick", function() P:Toggle(i) end)
    local lines = {}
    for _, text in ipairs(ver[3]) do
      local l = W.Label(c, "·  " .. text, 11, W.C.dim)
      l:SetWidth(w - 20)
      l:SetWordWrap(true)
      l:SetJustifyH("LEFT")
      lines[#lines + 1] = l
    end
    self.sections[i] = { head = head, lines = lines, ver = ver[1] }
  end
  self.more = W.Label(c, "Full notes: CHANGELOG.md on GitHub.", 11, W.C.muted)
  self:LayoutNotes()
end

function P:Toggle(i)
  self.open[i] = not self.open[i] or nil
  self:LayoutNotes()
end

function P:LayoutNotes()
  local y = 2
  for i, sec in ipairs(self.sections) do
    local isOpen = self.open[i]
    sec.head.label:SetText(("%s  |cff8eb0ff%s|r"):format(isOpen and "-" or "+", sec.ver))
    sec.head:ClearAllPoints()
    sec.head:SetPoint("TOPLEFT", 2, -y)
    y = y + 28
    for _, l in ipairs(sec.lines) do
      l:SetShown(isOpen and true or false)
      if isOpen then
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 12, -y)
        y = y + math.max(16, (l:GetStringHeight() or 14) + 4)
      end
    end
    if isOpen then y = y + 6 end
  end
  self.more:ClearAllPoints()
  self.more:SetPoint("TOPLEFT", 6, -(y + 4))
  self.notes:SetContentHeight(y + 28)
end

function P:Refresh()
  self.cVer:Set("v" .. ns.version, "released " .. (ns.released or "?"))
  local newer = ns.Version:Newer()
  if newer then
    self.cNew:Set("v" .. newer, "newer version available")
  else
    self.cNew:Set("v" .. ns.version, "you're up to date as far as we know")
  end
  if ns.db.settings.versionCheck then
    self.cCheck:Set("On", "asks guild and group FarmSense users")
  else
    self.cCheck:Set("Off", "turn on in Settings > Updates")
  end
end

Main:Register("updates", P)
