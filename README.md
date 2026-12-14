# FarmSense

**Farming helper, gold tracker and market-trend advisor for World of Warcraft: Forever.**

Know what you're earning right now, where your gold really comes from, and what's worth farming today, all measured from your own play.

`WoW Forever` · `Interface 16001` · `v4.5.1` · `GPL-3.0` · by [HapiTech](https://hapitech.dev)

> **Testing status:** FarmSense 4 is a ground-up rebuild. So far it has been tested in game on **Horde only**, on one account. Alliance should work but hasn't been tried yet. The newest features (suggested routes, price alerts, the scan reminder, the welcome tour) have had the least testing. Bug reports are very welcome.

---

## Why FarmSense

Most farming guides and databases tell you what *someone else* saw, often on another server, in another era of the game. FarmSense tells you what **you** get:

- **Your true drop rates.** Every loot window is counted, so the drop chance it shows for a mob is the one you actually get, at your level, on your server.
- **Your real gold/hour.** Rates come from your own kill speed, your route, your gear and your class, not an ideal-world estimate. Lucky gear drops are shown on their own, so one green doesn't make a route look better than it is.
- **Your own market.** Prices come from your own Auctionator scans of your realm's auction house. FarmSense keeps the history and tells you what's worth farming and when to sell it.
- **Better every session.** The more you play, the sharper the numbers and route suggestions get. Nothing is guessed: when FarmSense doesn't know something yet, it says so.

---

## Features

### Live farm HUD
- Big **gold/hour** and **XP/hour** for what you're doing right now, with a faint live graph behind them. Gold/hour counts coin and farmable items; gear drops are shown on their own line.
- An always-on **loot log** of your last pickups, tagged by source (pickpocket, lockbox, skinning, node, fishing).
- **Idle reset:** after 3 minutes with no gains the rates drop to zero, so they reflect now, not an hour ago.
- Translucent, resizable (drag the corner), lockable, with a compact one-line mode. Controls appear on hover.
- One line for reminders and alerts: old Auctionator prices, price alerts and update notices.

### Statistics for every session
- Every run is saved, including automatic ones while you just play. Filter by today, 7, 30 or 90 days, or all time, and by one character or all of them.
- Dashboard with earnings by day, where your money came from, top items and recent sessions.
- **Loot & Mobs:** per-item quantities and values; per-mob kills, measured drop rates, value and XP per kill; gathering nodes.
- **Pickpocketing as its own stat:** attempts, success rate, coin, items, lockboxes and best targets, kept apart from mob loot.

### Farms, routes and navigation
- **Record a route** by walking it; the path is drawn live on your minimap.
- **Farm a route:** it's drawn on the minimap and world map, an **on-screen arrow** points to the next waypoint, and loops are counted.
- Optional: hand the waypoints to **Polestar**'s or **Journey**'s arrow instead (Settings › Navigation arrow). They only get waypoints while you follow a farm.
- **Route preview panel** beside the window, with the zone map, the route and the spots that pay.
- **Share routes** with friends as copy-and-paste text.
- Comes with **Example: Boar Farm** (Durotar, levels 6-11) as a template. Delete it any time; it won't come back.

### Suggested routes
Up to five loops built from where you've actually farmed, each labelled with the strategy that found it:
- **Heatmap:** joins your most valuable spots (at today's prices) into a loop of about the length you choose.
- **Replay:** turns your best 10-20 minute stretches of real play into a loop along the path you walked.
- **Respawn:** picks one target and times the loop to how fast it respawns, measured from your own kills.

A Goal picker aims them at any value, mob loot, pickpocketing, gathering or a single item. A strategy without enough data tells you what it still needs.

### Market, price alerts and Auctionator
- **Worth farming:** the reagents and items you can get, ranked by what farming their best source pays per hour, from your own kill, pickpocket and gathering rates. Gear drops are kept out of gold/hour and listed on their own.
- **Regular pickups** and **When to sell:** what you loot day after day, and a Sell now / OK / Wait verdict for each item with the best day and hours, from prices, listings and when your own auctions sell.
- Price history from your Auctionator scans: 90-day charts, trends, Farm / Sell / Hold signals, and where you get each item.
- **Price alerts:** set *buy at or below* and *sell at or above* for any item. When a scan crosses a target you're told once, on the HUD, in chat and with a sound. The Alerts tab lists every target and can make an Auctionator shopping list of your buys.
- **Scan reminder:** when your Auctionator prices are over 12 hours old (adjustable), you get one reminder. No pile-up after being logged out.
- **Syncs automatically** as soon as an Auctionator scan refreshes prices. There's nothing to press.

### Finance and characters
- Every gold change sorted: loot, pickpocket, quests, vendor, auction house, mail, repairs, flights, training, trade.
- Auction sales, purchases and expiries from your mailbox, with real sale prices and sell-through.
- Every character's gold, bags, bank and net worth in one place.
- Item tooltips show your looted count, value, trend, best source and holdings.

### Welcome tour
A four-step tour the first time you open FarmSense: what it tracks, routes and the arrow, the market, and your data. It sets up the main options as you go, including **which navigation arrow to use**. Reopen it from Help or with `/fs tour`.

### Updates page
Your version, what's new, the download link to copy, and a notice when a guild or group member has a newer FarmSense.

---

## Screenshots

### Welcome tour
| | |
|---|---|
| ![Tour: welcome](screenshots/10-tour-welcome.png) | ![Tour: routes and the arrow](screenshots/11-tour-routes.png) |
| **Welcome**: the HUD and what's tracked | **Routes and the arrow**: pick FarmSense, Polestar or Journey |
| ![Tour: market](screenshots/12-tour-market.png) | ![Tour: your data](screenshots/13-tour-data.png) |
| **Market and Auctionator** | **Your numbers, your data** |

### The addon
| | |
|---|---|
| ![Farm HUD](screenshots/01-hud.png) | ![Dashboard](screenshots/02-dashboard.png) |
| **Farm HUD**: live rates, loot log, graph | **Dashboard**: earnings, sources, top items |
| ![Farms & Routes](screenshots/04-farms.png) | ![Market](screenshots/05-market.png) |
| **Farms & Routes** | **Market**: what's worth farming, when to sell |
| ![Loot & Mobs](screenshots/06-loot.png) | ![Pickpocketing](screenshots/07-pickpocket.png) |
| **Loot & Mobs**: your measured drops | **Pickpocketing**, tracked on its own |
| ![Finance](screenshots/08-finance.png) | ![Characters](screenshots/09-characters.png) |
| **Finance**: income and spending | **Characters**: every alt in one place |

![Sessions](screenshots/03-sessions.png)

---

## Installation

**Requirements:** World of Warcraft: **Forever** (`_forever_` folder, Interface 16001).

### Manual install
1. Download the newest **`FarmSense-x.y.z.zip`** from [Releases](../../releases).
2. **Close the game completely.**
3. Unzip it and copy the **`FarmSense`** folder into:
   ```text
   World of Warcraft/_forever_/Interface/AddOns/
   ```
   so that you have `.../AddOns/FarmSense/FarmSense.toc`.
4. Start the game and type **`/fs`**, or click the minimap icon. A short tour walks you through the main settings.

### Updating
- Close the game, delete the old `FarmSense` folder, copy in the new one. Your data is kept: it lives in your `WTF` folder, not the addon folder.
- A `/reload` is **not** enough when an update adds new files. Restart the game.
- Coming from 3.x: your data is converted automatically on first login and the old data is kept for 60 days.

### Optional addons
| Addon | What it adds |
|---|---|
| **Auctionator** | Auction prices, market trends, price alerts, shopping lists. Without it FarmSense uses vendor prices. |
| **OpenMap** | Routes drawn on its stitched world map. |
| **Polestar** / **Journey** | Use their arrow instead of FarmSense's while following a farm. |

---

## Getting started

1. **Take the tour** when FarmSense first opens (or `/fs tour`); it sets up the HUD, your arrow and alerts.
2. **Just play.** FarmSense starts tracking with your first kill or pickup. Watch the HUD.
3. **Scan with Auctionator** at the auction house now and then, so items are valued at real prices and the market history builds up.
4. **Record a route:** hover the HUD, press *Rec* and walk your loop; press it again to save.
5. **Farm it:** pick the farm on *Farms & Routes* and press *Start farming*. Follow the arrow.
6. **Check the suggestions** on *Farms & Routes* after a few sessions, and set **price alerts** on items you buy or sell.

### Commands
| Command | What it does |
|---|---|
| `/fs` | Open or close the window |
| `/fs hud` | Show or hide the HUD |
| `/fs start` / `/fs stop` | Start or stop a farming session |
| `/fs pause` | Pause or resume |
| `/fs record` | Start or stop recording a route |
| `/fs reset` | Reset the live rates |
| `/fs config` | Open Settings |
| `/fs tour` | Show the welcome tour again |

---

## Built on your data, honestly

FarmSense ships **no drop database**. That's deliberate, and it's what makes the numbers trustworthy:

- **Drop rates are your real ones.** Public databases mix data from many servers and old versions of the game. FarmSense shows exactly what *you* have looted, with how many kills it's based on.
- **Gold/hour is yours.** It includes your travel, your kill speed, your skinning and your pickpocketing. Gear drops (weapons and armour of green or better, recipes, blues) are counted apart because they're luck, not a rate; turn that off in *Settings › Prices* if you prefer.
- **Sell timing is yours too.** It comes from your realm's prices and listings and from when your own auctions actually sell.
- **Prices are your realm's.** Your Auctionator scans, your auction house, today.
- **Suggestions only use places you've been.** No route sends you somewhere you've never been.

The trade-off:

- **New data takes a little play.** A mob killed three times shows a rough drop rate; after fifty it's solid. Each number shows how much data is behind it.
- **Market trends need scans.** One Auctionator scan a day is enough to build a useful history; scanning at different times of day sharpens the "best hours" advice. Weekday patterns need about two weeks of prices.
- **Respawn times are measured, not known.** They come from your kill gaps, and other players farming the same mobs can make them look faster.
- **The client doesn't expose** respawn timers or guaranteed drop rates, so FarmSense never pretends to. Listed quantities come from Auctionator's scan history, not live.

---

## Privacy

- Everything is stored locally in `FarmSenseDB` / `FarmSenseCharDB` in your `WTF` folder.
- With Auctionator installed, FarmSense also **reads** (never changes) Auctionator's own price history and posting log on your machine, to fill in price trends, listed quantities and how fast your auctions sell.
- No server, no telemetry, no internet access (addons can't have any).
- The only thing FarmSense sends is its **version number** to other FarmSense users in your guild or group, so you can hear about updates. Turn it off in *Settings › Updates*.
- It does **not** automate movement, combat, looting, the auction house, mail or chat.

---

## FAQ

**Does it work without Auctionator?**
Yes. Items are valued at vendor price and the market pages stay empty until Auctionator is installed.

**Why doesn't the minimap icon show?**
It uses LibDBIcon, so it works with square and reskinned minimaps and button collectors. Check *Settings › Map & routes › Show minimap icon*.

**My gold/hour dropped to zero.**
That's the idle reset: after 3 minutes with no gains the live rates reset so they stay honest. Change it in *Settings › Tracking*.

**Why did my gold/hour drop after 4.5?**
Gear drops no longer count toward gold/hour (they're still in Earned and shown as "gear" on the HUD). Turn *Settings › Prices › Count gear in gold/hour* on to get the old figure back.

**An item is counted as gear but it isn't (or the other way round).**
Pick it in the Market and press *Farmable* / *Is gear*.

**Will it update itself?**
Addons can't. The *Updates* page tells you when a newer version is around and gives you the link to copy.

**Alliance?**
It should work; it just hasn't been tested yet. Please report anything odd.

---

## Feedback and support

- **Bugs and ideas:** [open an issue](../../issues). If you see a Lua error, type `/console scriptErrors 1`, reproduce it, and paste the error text.
- **Like FarmSense?** It's free and always will be. If you'd like to say thanks:
  **[☕ Buy me a coffee (PayPal)](https://www.paypal.com/donate/?business=aaron%40hapitech.dev&no_recurring=0&item_name=Buy+me+a+coffee+%28FarmSense%29&currency_code=GBP)**

---

## Credits and licence

- FarmSense by **HapiTech**. Licensed **GPL-3.0-only** ([LICENSE](LICENSE)).
- Fonts: Geist and Geist Mono (SIL Open Font License). Libraries: LibStub, CallbackHandler, LibDataBroker, LibDBIcon. See [NOTICE.md](FarmSense/NOTICE.md).
- Not affiliated with or endorsed by Blizzard Entertainment.
- Full history: [CHANGELOG.md](CHANGELOG.md).
