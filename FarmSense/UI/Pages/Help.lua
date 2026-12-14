local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Main = ns.Main

local P = {
  label = "Help",
  order = 9,
  filters = false,
  subtitle = "How FarmSense works, from your first login to sharing routes.",
}

local SECTIONS = {
  {
    "Getting started",
    "FarmSense tracks everything automatically from the moment you log in: loot, coin, kills and XP. The HUD shows live gold per hour and XP per hour. Open the window from the minimap icon or type /fs.",
    "You do not need to switch anything on before you start playing.",
  },
  {
    "The HUD",
    "The HUD has five states: IDLE, LIVE, FARMING, RECORDING and PAUSED. The loot log shows your latest pickups whether or not you are farming. Right-click the HUD for lock, compact and reset options. By default, numbers value items at the better of the vendor price and the Auctionator price after the auction house cut.",
  },
  {
    "Idle reset and automatic sessions",
    "After the idle time passes with no gains, live rates reset to zero. If the run was long enough, it is saved as an automatic session. Explicit farming sessions pause instead of resetting.",
  },
  {
    "Farming sessions and routes",
    "Press Start to begin a session, optionally on a saved farm. The loop is drawn on the minimap and the world map, and the arrow points to the next waypoint. Loops are counted as you go. Routes clear when you stop.",
    "The arrow can be FarmSense's own (drag to move, right-click to lock) or, if you have them, Polestar's or Journey's. Choose in Settings > Navigation arrow. They only get waypoints while you follow a farm, and the waypoint is taken back when you stop. Journey can't take waypoints while one of its guides is running; FarmSense then uses its own arrow.",
    "FarmSense comes with one example farm, Example: Boar Farm in Durotar (levels 6-11), as a template to try. Delete it if you don't want it; it won't come back.",
    "Saved farms remember their route, waypoints and measured results. Preview opens a panel beside the window with the zone map and the route.",
  },
  {
    "Price alerts and the scan reminder",
    "On the Market page, pick an item and set Buy at or below and/or Sell at or above (type 1g 20s, 45s or 1.5 for gold). When Auctionator's price crosses a target after a scan, FarmSense tells you once on the HUD, in chat and with a sound, then waits until the price crosses back. The Alerts tab lists every target, and Buy-target list makes an Auctionator shopping list of your buy targets.",
    "Scan reminder: when your Auctionator prices are older than 12 hours (adjustable), the HUD shows a line and plays a sound once. Being logged out never queues extra reminders. Click the line to dismiss it; a new scan clears it.",
    "Syncing with Auctionator is automatic: as soon as an Auctionator scan refreshes prices at the auction house (checked every 20 seconds), when you close it, after login and every 30 minutes. It copies the prices into FarmSense's own daily history for trends. Price alerts read Auctionator's live price, so they fire right after the scan. Sync now on the Market page is only a manual extra.",
  },
  {
    "Updates and privacy",
    "Addons can't go online, so FarmSense learns about new versions from other FarmSense users: it sends only its version number to your guild and group and listens for theirs. If someone has a newer one, you get one notice and the Updates page shows it, with the download link to copy. Turn it off in Settings > Updates.",
    "Everything else stays in your saved variables on your computer.",
  },
  {
    "Suggested routes",
    "Farms & Routes suggests up to five loops, each labelled with the strategy that found it. Heatmap joins the most valuable 40-yard spots (at today's prices) into a loop of about the length set in Settings. Replay turns your best 10-20 minute stretches of real play into a loop along the path you walked. Respawn picks one target and times the loop to how fast it respawns.",
    "They are built from where you kill, gather and pickpocket, and from a light trail of where you walk (kept 30 days). Long legs follow paths you have walked when there is one. A strategy without enough data says what it still needs. The Goal picker aims every strategy at any value, one kind of loot or a single item.",
    "Click a suggestion to preview it, then Start farming or Save as farm. Estimates are only as good as the data behind them: check the confidence.",
  },
  {
    "Recording a route",
    "Press Record, walk your loop, then press Stop near the start. The path is drawn on the minimap as you walk. It is saved as a farm, and its performance is the session you just ran.",
  },
  {
    "Pickpocketing",
    "Pick Pocket is counted only when you actually cast it. Attempts, success rate, coin, items and lockboxes are tracked separately from mob loot. Lockbox contents are counted as Lockboxes.",
    "Pick pocket a humanoid and it shows up on the Pickpocket page.",
  },
  {
    "Market and what to farm",
    "Worth farming ranks the reagents and items you can get by what farming their best source would pay per hour, from your own kill, pickpocket and gathering rates (an item needs 3+ drops from 10+ kills to be ranked, and a steady 14-day price is used so one spiky scan doesn't count). Regular pickups lists what you loot on 3+ of the last 30 days. Gear has its own tab.",
    "When to sell weighs the price against its 30-day average, how many are listed against usual, the weekday it usually sells highest, and when your own auctions sell (from sale mail times). Each item shows a verdict (Sell now, OK, Wait), the best day and hours, and the reasons. It gets better the more you scan with Auctionator and sell.",
    "Gear (weapons and armour of green quality or better, recipes, blue items) is a lucky find: it is left out of gold/hour, route rankings and suggestions and shown on its own. Mark any item the other way from its Market detail, or count gear again in Settings > Prices.",
  },
  {
    "Finance",
    "Every gold change is classified: loot, pickpocket, quest, vendor, auction, mail, repairs, flights and training. Auction sales and expiries come from your mailbox invoices.",
  },
  {
    "Sharing routes",
    "Export produces text you can send to a friend. Import pastes it back in. Updates never apply silently. Your author name is Anonymous unless you set an alias in settings.",
  },
  {
    "Data and privacy",
    "All data stays in your SavedVariables. Nothing is sent anywhere. Data from 3.x was converted and a backup is kept for 60 days.",
  },
  {
    "Commands",
    "/fs opens the window; /fs hud toggles the HUD; /fs start and /fs stop control a farming session; /fs record records a route; /fs pause pauses; /fs reset resets live rates; /fs config opens settings.",
  },
}

function P:Build(parent)
  local sf = W.Scroll(parent, Main.CW, Main.CH)
  sf:SetPoint("TOPLEFT", 0, 0)
  local content = sf.content
  local width = Main.CW - 40

  local tour = W.Button(content, "Take the tour again", 150, 22, function() ns.Tutorial:Show(1) end, "primary")
  tour:SetPoint("TOPLEFT", 0, 0)
  local tourNote = W.Label(content, "A four-step walkthrough of FarmSense and its main settings (also /fs tour).", 11, W.C.muted)
  tourNote:SetPoint("LEFT", tour, "RIGHT", 10, 0)
  local y = 36
  for _, section in ipairs(SECTIONS) do
    local heading = W.Heading(content, section[1])
    heading:SetPoint("TOPLEFT", 0, -y)
    heading:SetWidth(width)
    local headingHeight = heading:GetHeight() or 0
    if headingHeight <= 0 then headingHeight = 20 end
    y = y + headingHeight + 6
    -- First paragraph in full text colour, any further ones dimmer.
    for i = 2, #section do
      local para = W.Label(content, section[i], i == 2 and 12 or 11, i == 2 and W.C.text or W.C.dim)
      para:SetPoint("TOPLEFT", 0, -y)
      para:SetWidth(width)
      para:SetWordWrap(true)
      para:SetJustifyH("LEFT")
      y = y + (para:GetStringHeight() or 0) + 14
    end
  end

  sf:SetContentHeight(math.max(y, Main.CH))
end

function P:Refresh()
end

Main:Register("help", P)