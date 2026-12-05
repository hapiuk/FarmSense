# FarmSense

**Farming helper, gold tracker and market-trend advisor for World of Warcraft: Forever.**

*In-game testing so far: Horde only, on one account. 4.0 is a
ground-up rebuild, so expect some rough edges. Alliance has not been tested
in-game yet.*

FarmSense watches what you loot, kill, gather and spend, and answers three
questions:

1. **What am I earning right now?** Live gold/hour and XP/hour on the HUD, with
   a loot log of your latest pickups.
2. **Where does my gold come from, and where does it go?** Every session, item,
   mob, node, pickpocket and gold change, for one character or all of them.
3. **What should I farm, and when should I sell?** Your own measured farms and
   mobs, ranked at today's auction prices, with price trends and signals.

It does **not** automate movement, combat, looting or the auction house, and it
has **no server or network connection**.

Auctionator is optional and adds auction prices and market trends. OpenMap is
optional and adds stitched-map route drawing. Polestar and Journey are optional
and can show the way with their own arrows. Without them FarmSense uses vendor
prices, the Blizzard map and its own arrow.

`Interface 16001` · `Lua 5.1` · `v4.2.1` · `GPL-3.0`

---

## Install

1. Download the latest **`FarmSense-4.2.1.zip`** from [Releases](../../releases).
2. Close World of Warcraft.
3. Unzip the download.
4. Copy the **`FarmSense`** folder into:

   ```text
   World of Warcraft/_forever_/Interface/AddOns/FarmSense
   ```

   `FarmSense.toc` must be directly inside that folder.
5. Start the client and type **`/fs`**.

**Upgrading from 3.x:** your data is converted automatically on first login
(sessions, farms, mobs, gathering nodes, price history, gold history and
characters). The old data is kept inside the saved file for 60 days and can be
deleted from Settings. Replace the whole folder; 3.x files are not used any more.

If you get a Lua error, run `/console scriptErrors 1` and send the error text.

---

## What's new in 4.2

- **Suggested routes.** Farms & Routes suggests up to five loops, each
  labelled with the strategy that found it:
  - **Heatmap** joins the most valuable spots you've farmed (mobs, nodes,
    pickpockets, at today's prices) into a loop of about the length you set.
  - **Replay** turns your best 10–20 minute stretches of real play into a loop
    along the path you actually walked.
  - **Respawn** picks one target and times the loop to how fast it respawns,
    measured from your own kills.

  A Goal picker aims them at any value, mob loot, pickpocketing, gathering or
  a single item. They're built only from what you've done, so a strategy
  without enough data says what it still needs instead of guessing. *New and
  barely tested in game: estimates will be rough until you've played on it
  for a few days.*
- **An example farm to start with.** *Example: Boar Farm* (Durotar, levels
  6–11, Horde side) comes with the addon as a template, clearly marked as an
  example. Farm it, rename it or delete it; once deleted it won't come back.
  It starts with no runs, so every number on it is yours.
- **Route preview.** A panel slides out beside the window with the zone map,
  the route, its start, the valuable spots and where you are, for suggestions
  and saved farms alike.
- **Navigation arrow (4.1).** An on-screen arrow to the next waypoint while you
  follow a farm. Or, in Settings, hand the waypoints to **Polestar**'s or
  **Journey**'s arrow instead; they only get them while you follow a farm.

## What's new in 4.0

- **A HUD that feels like a HUD.** Big gold/hour and XP/hour, a faint live
  graph of your rate behind the text, a loot log that is always on, and
  controls that only appear on hover. Drag the corner to resize it.
- **Idle reset.** After 3 minutes with no loot, coin, XP or kills, the live
  rates drop to zero and the run is saved as an automatic session. Your
  numbers reflect what you are doing now, not an hour ago.
- **Pickpocketing has its own stats.** Attempts, success rate, coin, items,
  lockboxes and best targets, kept apart from mob loot.
- **A minimap icon you can actually see.** It now uses LibDBIcon, so it shows
  on square and reskinned minimaps and in button collectors.
- **Routes drawn live.** Recording draws your path on the minimap as you walk.
  Farming a saved route draws it on the minimap and world map, and it clears
  when you stop.
- **Market trends.** One Auctionator price per item per scan day builds a
  history: risers, fallers, and Farm / Sell / Hold signals.
- **A finance ledger.** Every gold change is sorted: loot, pickpocket, quests,
  vendor, auction house, mail, repairs, flights, training and trade. Auction
  sales, purchases and expiries come from mailbox invoices.
- **Every character in one place.** Gold, bags, bank and net worth for each
  character, and every page can show one character or all of them.

---

## A look around

### Farm HUD

Gold/hour (coin and items valued at today's prices), XP/hour, session timer and
the last few things you picked up, tagged by source (pickpocket, lockbox,
skinning, node, fishing). The faint line behind it is your gold/hour over the
last 10 minutes. Hover for Start, Record, Pause and Open; right-click for
options.

![Farm HUD](screenshots/01-hud.png)

### Dashboard

What you earned, gold/hour, XP/hour, time tracked, kills and net gold change for
the chosen period, earnings by day, where the money came from, your best farm
right now, top items and recent sessions.

![Dashboard](screenshots/02-dashboard.png)

### Sessions

Every run, including the automatic ones recorded while you just play. Select a
session to see its loot, kills and pickpocketing.

![Sessions](screenshots/03-sessions.png)

### Farms & Routes

Your recorded and imported routes, ranked by gold/hour at today's prices, with
runs, XP/hour, loop time and loot per hour. Start farming, preview it on the
map, export it to a friend or make an Auctionator shopping list. Below, mobs
you've killed are ranked by estimated gold/hour so you can see what's worth a
route.

![Farms & Routes](screenshots/04-farms.png)

*The screenshot is from 4.0; in 4.2 the lower list is the suggested routes.*

### Market

Price history from your Auctionator scans. Signals, rising, falling, what's in
your bags and bank, what you can farm and your watchlist. Pick an item for its
chart and where you get it.

![Market](screenshots/05-market.png)

### Loot & Mobs

Items with quantity, per hour, unit price and price source. Mob drop rates,
value and XP per kill. Pickpocketing and gathering on their own tabs.

![Loot & Mobs](screenshots/06-loot.png)

![Pickpocketing](screenshots/07-pickpocket.png)

### Finance

Income and spending by category, auction sales after the cut, and gold held
across characters, with income by day.

![Finance](screenshots/08-finance.png)

### Characters

Every character on the account: gold, net worth, professions, time farmed,
earnings and most valuable items.

![Characters](screenshots/09-characters.png)

Settings and Help are in the window too: every option, and how each number is
worked out.

---

## How it works

FarmSense uses only what you see in game. There is no bundled database:
suggestions and rates come from what **you** have looted, killed and scanned.

- **Loot** is confirmed by the client's own loot chat lines, with the loot window
  supplying the source (mob, pickpocket, skinning, gathering, fishing, lockbox
  or other). Quest rewards and purchases are not counted as farming. Nothing is
  counted twice.
- **Kills and XP** come from the target dying, the "dies, you gain experience"
  line, or looting a corpse, matched so one kill counts once.
- **Pickpocketing** counts only when you actually cast Pick Pocket.
- **Prices:** vendor prices from the client; auction prices from Auctionator's
  public API, net of the auction cut. An item is valued at whichever is better
  while the auction price is fresh (you can change this in Settings).
- **Gold changes** are classified by what was open at the time (merchant, mail,
  auction house, trainer, flight master, trade) and by the loot you just picked
  up.

### Sessions

- **Live** (automatic): starts with your first gain and resets after 3 minutes
  idle (configurable).
- **Farming:** press Start, optionally on a saved route. The HUD points to the
  next waypoint and counts loops. Idle time pauses the session instead of
  ending it.
- **Recording:** press Record and walk your loop. Stopping saves it as a farm
  whose stats are the session you just ran.

### Honest limits

- Market trends are only as good as your scans. Scan with Auctionator now and
  then; one scan a day is enough to build a history.
- Gold/hour on a farm is what **you** measured there. A farm you ran once for
  two minutes will show a rough number.
- The client gives no respawn timers, guaranteed drop rates or live auction
  quantities, so FarmSense doesn't show them.

---

## Sharing routes

**Farms > Export** gives a text block (`FARMSENSE-ROUTE 2`) to paste to a
friend; **Import** reads it (3.x `FARMSENSE-ROUTE 1` text works too). The text is
treated as data only, and updates to a route you already have are never applied
without asking. The author shows as Anonymous unless you set an alias in
Settings.

---

## Commands

| Command | What it does |
|---|---|
| `/fs` | Open or close FarmSense |
| `/fs hud` | Show or hide the HUD |
| `/fs start` / `/fs stop` | Start or stop a farming session |
| `/fs pause` | Pause or resume |
| `/fs record` | Start or stop recording a route |
| `/fs reset` | Reset the live rates |
| `/fs config` | Open Settings |
| `/fs debug` | Toggle debug messages |

---

## Good to know

- Built for **WoW Forever** (`camelot`), Interface **16001**. It is not an
  official Blizzard addon.
- Everything is saved locally in `FarmSenseDB` and `FarmSenseCharDB` in your
  `WTF` folder. No data leaves your computer.
- Fonts: Geist and Geist Mono (SIL Open Font License). See
  [NOTICE.md](FarmSense/NOTICE.md).
- Licence: **GPL-3.0-only**. See [LICENSE](LICENSE).
- Changes: [CHANGELOG.md](CHANGELOG.md).
