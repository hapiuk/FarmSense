-- FarmSense: Help tab. Kept in sync with the implemented systems.
local ADDON, ns = ...
local W = ns.Widgets

local H = { sections = {} }
ns.UI.Help = H

local TEXT = {
  {
    title = "What FarmSense records and where it comes from",
    body = "FarmSense combines two kinds of data:\n" ..
      "1. Bundled reference data. Farm spawn clusters are derived from QuestieDB 1.1.3 (Forever) NPC spawn points; drop chances and object spawn points come from the installed Forever data library (WoWForeverLibs / LibForeverData 2026.11.2). Levels, spawn points and drop chances are imported facts. Camp grouping, hub/route order and density are derived by a documented algorithm.\n" ..
      "2. Your own observations. Loot windows, creature loot sources, UNIT_DIED, XP and money events build observed mobs, drops, nodes and sessions. These are stored locally in FarmSenseDB / FarmSenseCharDB.\n" ..
      "Reference data is labelled REFERENCE. Your data is labelled OBSERVED. Modelled values are labelled ESTIMATE/CALCULATED. A market value is never described as a sale.",
  },
  {
    title = "Farm HUD and route previews",
    body = "The Farm HUD always shows the current or most recent farming rates: gold per hour (cash plus loot value) in gold/silver/copper, XP per hour, total gold carried and the last run's summary. An XP bar at the bottom shows current XP/max and an approximate time-to-level based on the current or last-run XP/hour. Navigation is separate: stopping navigation or finishing a session does not blank the last rates.\n" ..
      "Routes has a Preview map action and selecting a route previews it on the world map and minimap. While navigating, the minimap projects the active route and the arrow points at the next target. The HUD collapse button next to Close keeps only the timer, GPH, XP/hour and a clean XP bar.",
  },
  {
    title = "Navigation: what it does and does not do",
    body = "FarmSense draws its own arrow, minimap rim marker, minimap route points and world-map polyline. It never moves the character, casts, interacts, clicks a secure button or calls protected Blizzard waypoint-tracking APIs.\n" ..
      "Approach routes use a local graph recorded from your own movement. Where no recorded path exists, the leg is drawn and labelled as a straight explore segment. There is no road/nav-mesh API on this client, so FarmSense does not claim road-perfect routing.\n" ..
      "When you reach the farm hub, navigation switches to the farm loop. It advances targets automatically after arrival and a short dwell. Leaving the farm area pauses the loop and points you back. Cross-zone travel is guidance only: use your own flight path, boat, portal or hearthstone.",
  },
  {
    title = "Observations, collected data and routes",
    body = "The Observations tab is the confirmation screen. Kill, loot, gather, skin and fish normally; each event appears in the journal with the zone and item/mob icon, and the cards show totals. The tracking buttons there are the same settings used by the collector.\n" ..
      "The addon ships with a small seed dataset built only from the player's own installed SavedVariables: GatherLite records where predefined == false (never GatherLite's built-in node database), plus the player's own FarmSense mob/fish/skinning observations. The seed is deduplicated and marked; it is not live market data.\n" ..
      "Routes → area → Mobs/Reagents/Nodes → search/select target builds a farm and loop from collected points and immediately adds both to Farms and Routes. My Farms also shows up to three evidence-gated suggested routes after enough local kills/gathers; they are proposals only until clicked. Nothing is duplicated under the same stable cluster id.\n" ..
      "No route is generated from a single point, and no point is invented. Static reference farms remain separately labelled REFERENCE.",
  },
  {
    title = "Routes: Mobs, Reagents, Nodes and recording",
    body = "Choose an area first, then one of the three simple types—Mobs, Reagents or Nodes—and use the target search. Selecting targets across types is intentional: for example Boar Meat plus Copper Vein. Generate combines every selected target's collected points, de-duplicates identical locations, clusters nearby points into area waypoints (7% map grid, capped at 10), starts at the point nearest the player and optimises the loop as a closed tour with nearest-neighbour plus 2-opt/Or-opt and a turn penalty. The result is a route through the farming area rather than a stop at every node, and the world-map polyline joins its segments into one continuous path. The generated farm and loop are saved into Farms and Routes immediately, with stable ids so repeating the selection updates rather than duplicates. A route needs at least two combined points (or two collected points in one dense camp).\n" ..
      "The Record button replaces Record walk and Current spot. While recording, FarmSense captures a route snapshot every 60 seconds by default (Settings → Route recording snapshot interval) and records kills, loot/items, nodes, fishing and skinning. Press Record again to review the route overview, then Save to Farms or Discard. Recorded farms display the same overview in Farms.\n" ..
      "Farms only receives a farm when you record it or explicitly generate it in Routes. Old auto-created farms/routes are cleaned once; Settings also has Clear auto suggestions. Waypoint detection defaults to 90 yards.",
  },
  {
    title = "Tracking and privacy",
    body = "FarmSense reads only: loot-window APIs, UNIT_DIED and nameplate/target identity, UnitXP/UnitXPMax/UnitLevel, PLAYER_MONEY, mailbox open/closed flags (to classify mail gold, not mail text), profession APIs, C_Map read-only APIs and your own movement samples. It does not parse the combat log or chat, does not send data anywhere, and has no server or telemetry.\n" ..
      "Settings lets you turn off tracking, configure navigation, choose map/minimap drawing, and control the three local sharing permissions (performance samples, export inclusion and optional character attribution). Nothing is transmitted; sharing is manual copy/paste from My Farms. The observation journal is local and capped at 300 rows.",
  },
  {
    title = "Finance and gold tracking",
    body = "Statistics has six views: Overview, Gold, Routes, Prices, Projected and Actual. Gold samples your carried purse on money changes, login/logout and a configurable heartbeat, then charts change/high/low and lists each character's last snapshot. Routes reprices each saved farm's recorded loot with live Auctionator prices (vendor fallback) and ranks it by current gold/hour beside its historical gold/hour; Farms also has Sort: Current and a Current estimate line. Prices stores a bounded history of Auctionator price reads per item; every item you pick up is sampled automatically (no capture button) and the list is searchable by item name or ID. Click a row to chart it. Projected sales are automatic: every item looted is valued at the Auctionator price at that moment (net of AH cut, vendor fallback) and shown by item/time; this is not cash and does not mean the item sold. Actual sales are real cash from two sources: mailbox gold, logged automatically when money arrives while the mailbox is open, and vendor sales, logged when a merchant pays you. Both are shown together and by source. Mailbox gold is removed from session cash and current GPH because it may be auction proceeds, a player gift or a COD refund, and a listed stack is not assumed sold in bulk. Vendor sales remain part of the loot-to-gold farming rate.\n" ..
      "Price history, purse history, projected sales, mailbox gold and vendor sales are local only and can be cleared from Settings → Data & Maintenance. Price sampling, its interval, gold sampling and price retention are under Settings → Pricing. Auctionator remains optional: without it, prices fall back to vendor values and the Prices/Projected views use vendor values or stay empty.",
  },
  {
    title = "Optional integrations",
    body = "None are required.\n" ..
      "Auctionator (public API v1): market price, age and exactness. With it absent, disabled or stale, valuation falls back to vendor-sell prices.\n" ..
      "QuestieDB: optional NPC name/level/rank enrichment for observations that are not in the bundled reference data. It never creates farms or prices.\n" ..
      "Forever data library (LibForeverData / WoWForeverLibs): optional NPC/object name enrichment for unknown ids. The bundled data already contains the static facts FarmSense needs.",
  },
  {
    title = "Commands",
    body = "/fs — open or close FarmSense\n" ..
      "/fs show, /fs hide — show or hide the window\n" ..
      "/fs nav <farm id or name> — start navigation to a farm\n" ..
      "/fs start [farm id or name] — start a session (and navigation if enabled)\n" ..
      "/fs stop — stop the session\n" ..
      "/fs stopnav — stop navigation\n" ..
      "/fs status — print session and navigation status\n" ..
      "/fs forget <mob name or id> — remove a false/single observed mob record\n" ..
      "/fs debug — toggle debug messages\n" ..
      "/fs help — print this command list\n" ..
      "/fs reset — requires the in-app Settings confirmation; the slash command only explains it",
  },
  {
    title = "In-game checklist",
    body = "1. Install into Interface/AddOns/FarmSense and restart the client (not only /reload).\n" ..
      "2. /fs opens the window. Farms lists your saved/recorded/generated farms; Observations is the live collection confirmation screen.\n" ..
      "3. Save a farm; it appears under Farms with mobs, drops, nodes and stats.\n" ..
      "4. Press Route. The arrow should point at the next target; the minimap rim marker and world-map line should agree.\n" ..
      "5. Walk into the farm area. The approach should switch to Loop and advance after arrival + dwell.\n" ..
      "6. Leave the area: it should pause and point back. Return: it should resume. Stop nav ends it.\n" ..
      "7. Kill and loot a few mobs; the HUD should show GPH and XP/hour immediately, plus the XP bar/time-to-level. Stop navigation only and confirm those rates remain. Gather a node; it should appear in Observations and farm nodes.\n" ..
      "8. Open Observations and confirm a LIVE row for each action; there is no seed data.\n" ..
      "9. Open Routes, choose Durotar, then Mobs/Reagents/Nodes, search and select Copper Vein and Boar Meat, press Generate. Confirm one route contains both, appears in Farms/Routes, and previews on the map/minimap. Record a short walk and confirm the overview and Save to Farms.\n" ..
      "10. Confirm auto suggestions are off by default while Discover is parked; use Settings if you later re-enable that experimental path.\n" ..
      "11. Open Statistics for today/7/30 days; verify the overview cards, gold/XP/kill trends, farm table, completed-loop route efficiency, material breakdown and recent sessions all match the recorded data, and that estimates are labelled separately from cash. Then check the Gold, Routes, Prices, Projected and Actual tabs: earn/spend gold for a Gold sample, run a farm loop for a current route value, read an Auctionator price for a price sample, loot an item for a projected sale, and collect mail gold for an actual sale; none of the finance views should error when empty.\n" ..
      "12. Disable Auctionator and reload: loot values fall back to vendor. No errors should appear.",
  },
  {
    title = "Known client limitations",
    body = "• No public road polygon or nav-mesh API; routing is a recorded graph plus honest explore legs.\n" ..
      "• Cross-zone path planning is not exposed; FarmSense tells you the destination zone instead of drawing a fake road across continents.\n" ..
      "• World-map overlay requires WorldMapFrame:GetCanvas or ScrollContainer.Child. If unavailable, the minimap marker and arrow remain.\n" ..
      "• Minimap projection depends on C_Minimap.GetViewRadius or the classic zoom table. On an unusual minimap addon, the rim marker is the fallback.\n" ..
      "• Secret values in combat can hide map/XP numbers; FarmSense shows 'position unavailable' rather than comparing secret values.\n" ..
      "• No live respawn timer, live auction quantity, or guaranteed drop rate exists in the client; FarmSense reports what it observed and says when it does not know.\n" ..
      "• This client exposes no arbitrary-NPC portrait/icon lookup and QuestieDB does not store per-NPC icons. FarmSense uses a creature-family icon selected from the recorded mob name (boar, wolf, bear, spider, raptor and similar) with a neutral creature icon fallback. Class icons use the client's CLASS_ICON_TCOORDS glue-screen atlas when available, then individual ClassIcon textures, then a question-mark fallback.",
  },
}

local function estimateHeight(label, fallback)
  if label and label.GetStringHeight then
    local ok, h = pcall(label.GetStringHeight, label)
    if ok and h and h > 0 then return h end
  end
  return fallback or 100
end

function H:Init(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints(parent)
  self.frame = f
  self.title = W.CreateLabel(f, "Help and data provenance", 14, W.COLORS.accent)
  self.title:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  self.sub = W.CreateLabel(f, ("FarmSense %s · local-only · no automation"):format(tostring(ns.version)), 9, W.COLORS.dim)
  self.sub:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -2)

  local scroll, content = W.CreateScroll(f, 900, 410)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -30)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  self.scroll, self.content = scroll, content

  for i, sec in ipairs(TEXT) do
    local header = W.CreateButton(content, sec.title, 860, 24)
    header:SetPoint("TOPLEFT", content, "TOPLEFT", 4, 0)
    header.title = sec.title
    header.expanded = (i <= 2)
    local body = W.CreateLabel(content, sec.body, 9, W.COLORS.dim)
    body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 8, -4)
    body:SetWidth(844)
    body:SetJustifyH("LEFT")
    body:SetWordWrap(true)
    header:SetScript("OnClick", function(self)
      self.expanded = not self.expanded
      H:Layout()
    end)
    self.sections[i] = { header = header, body = body, expanded = header.expanded }
  end
  self:Layout()
end

function H:Layout()
  local y = 4
  for _, sec in ipairs(self.sections) do
    sec.header:ClearAllPoints()
    sec.header:SetPoint("TOPLEFT", self.content, "TOPLEFT", 4, -y)
    sec.header:SetWidth(860)
    y = y + 28
    if sec.header.expanded then
      sec.body:Show()
      sec.body:ClearAllPoints()
      sec.body:SetPoint("TOPLEFT", self.content, "TOPLEFT", 8, -y)
      local h = estimateHeight(sec.body, 100)
      y = y + h + 12
    else
      sec.body:Hide()
    end
    sec.header:SetText((sec.header.expanded and "v  " or ">  ") .. (sec.header.title or ""))
  end
  self.content:SetHeight(y + 20)
end

function H:Refresh()
  if self.frame then self:Layout() end
end
