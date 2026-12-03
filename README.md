# FarmSense

**Farming, gathering and gold companion for World of Warcraft: Forever.**

*In-game testing so far: Horde only. Alliance data and faction filtering are
present, but Alliance has not been tested in-game yet.*

FarmSense is a standalone addon that records what the client already exposes and
turns it into useful farming information: saved farms, generated routes, live
gold/XP rates, observations, character snapshots and a local finance tracker.

It does **not** automate movement, combat, looting or the auction house, and it
has **no server or network connection**.

Auctionator is optional and adds live market prices. QuestieDB/Questie and
LibForeverData/WoWForeverLibs add optional NPC/object enrichment, and OpenMap
adds stitched-map projection for route previews. None of them are required:
FarmSense uses its bundled reference data and vendor prices without them.

`Interface 16001` · `Lua 5.1` · `v3.7.0` · `GPL-3.0`

---

## Install

1. Download the latest **`FarmSense-3.7.0.zip`** from [Releases](../../releases).
2. Close World of Warcraft.
3. Unzip the download.
4. Copy the **`FarmSense`** folder into:

   ```text
   World of Warcraft/_forever_/Interface/AddOns/FarmSense
   ```

   `FarmSense.toc` must be directly inside that folder.
5. Start the client and type **`/fs`**.

Auctionator is optional. If it is installed, FarmSense uses its live market prices; otherwise it falls back to vendor prices.

If you get a Lua error, run `/console scriptErrors 1` and send the error text.

---

## What it does

- **Farms** — keep the farms you save, record or generate, with difficulty, gold/hour, XP/hour, materials and recent runs.
- **Routes** — build a route from an area, choose Mobs / Reagents / Nodes, generate a loop, preview it on the map and minimap, record your own walk.
- **Observations** — confirm what is being tracked: kills, loot, nodes, skinning, fishing and area totals.
- **Characters** — per-character sessions and gold snapshots that stay separate when you switch characters.
- **Statistics** — a farming dashboard plus **Gold**, **Routes**, **Prices**, **Projected** and **Actual** finance tabs.
- **Farm HUD** — current gold/hour, XP/hour, gold carried, XP bar and Start / Open / Record.
- **Sharing** — optional local, copy/paste route and performance export. Nothing is uploaded automatically.

---

## A look around

### Farm HUD

Current gold/hour, XP/hour, gold carried and an XP-to-level bar. It shows the **current** rate, not a stale all-time average, and keeps the last run visible when navigation is off. Farm and Recorded routs also provde useful gold/hour, xp/hour projections.

![FarmSense HUD](screenshots/01-hud.png)

### Farms

Your saved, recorded and generated farms. The detail shows difficulty, full-loop averages, a current Auctionator-priced estimate, top materials and recent runs. Sort by Recent, Profit, **Current**, Duration or Difficulty.

![Farms tab](screenshots/02-farms.png)

### Routes

Choose an area, then a type and target. FarmSense generates one farm and loop containing all selected targets. The point list can be edited, previewed on the world map and minimap, and re-added to Farms.

![Routes tab](screenshots/03-routes.png)

### Observations

The tracking confirmation screen: kills, loot windows, nodes, fishing, skinning, areas and recent activity. The toggles here are the same settings used by the collector.

![Observations tab](screenshots/04-observations.png)

### Statistics — Gold, Routes, Prices, Projected and Actual

The farming dashboard is the **Overview**. The finance tabs are:

- **Gold** — carried gold over time, change/high/low and per-character snapshots.
- **Routes** — saved farms ranked by current Auctionator-priced GPH vs historical GPH.
- **Prices** — searchable item price history captured automatically as you pick items up.
- **Projected** — the Auctionator value of each item when it was looted, with by-item and recently-picked-up lists.
- **Actual** — real cash received from the mailbox and vendors, with source tags.

![Statistics — Prices](screenshots/05-statistics-prices.png)

### Settings

Tracking toggles, navigation, display, Sharing & Privacy, Auctionator pricing, price-history intervals/retention and data maintenance. Everything is local.

![Settings tab](screenshots/07-settings.png)

### Help

Every screen has an in-game explanation: data provenance, what the addon reads, navigation limits, finance definitions, commands and a test checklist.

![Help tab](screenshots/06-help.png)

---

## How it works

FarmSense combines two kinds of data:

1. **Bundled reference data** — farm spawn clusters, NPC levels and drop chances imported from QuestieDB 1.1.3 (Forever) and WoWForeverLibs / LibForeverData 2026.11.2. Static facts are labelled `REFERENCE`.
2. **Your own observations** — loot windows, `UNIT_DIED`, target/nameplate identity, XP and money events, profession APIs, read-only map data and your own movement samples. Your data is labelled `OBSERVED`.

The addon reads only what the client exposes. It does **not** parse the combat log or chat, does **not** send data anywhere, and has **no server or telemetry**. Saved data stays in `FarmSenseDB` and `FarmSenseCharDB` in your `WTF` folder.

Navigation is FarmSense's own arrow, minimap marker/route and world-map line. It never moves the character, casts, interacts or uses Blizzard's protected waypoint APIs.

### Finance, in plain terms

- **Projected sales** are automatic: each item you loot is valued at the Auctionator price at that moment (net of the auction cut, vendor fallback). This is an estimate, not cash and not proof of a sale.
- **Actual sales** are real cash: mailbox gold (auction proceeds, player gifts, COD) and vendor sales. Mailbox gold is kept out of farming GPH because it cannot be tied to a specific item or quantity; vendor sales remain part of the farming rate.
- A listed stack is **not** assumed sold in bulk. Only collected actual gold counts.
- Auctionator is optional. Without it, values fall back to vendor prices and the price/estimate views stay empty or vendor-based.

---

## Commands

| Command | What it does |
|---|---|
| `/fs` | Open or close FarmSense |
| `/fs show` / `/fs hide` | Show or hide the window |
| `/fs nav <farm id or name>` | Start navigation to a farm |
| `/fs start [farm id or name]` | Start a session |
| `/fs stop` | Stop the session |
| `/fs stopnav` | Stop navigation |
| `/fs status` | Print session/navigation status |
| `/fs forget <mob name or id>` | Remove a false observed mob |
| `/fs debug` | Toggle debug messages |
| `/fs help` | Command list |

---

## Good to know

- Built for **WoW Forever** (`wowf` / `camelot`), Interface **16001**. It is not an official Blizzard addon.
- No live respawn timers, guaranteed drop rates or live auction quantities exist in the client. FarmSense reports what it observed and says when it does not know.
- Optional integrations: **Auctionator** (market prices), **QuestieDB** (NPC enrichment), **LibForeverData / WoWForeverLibs** (name enrichment), **OpenMap** (stitched map projection).
- Licence: **GPL-3.0-only**. See [LICENSE](LICENSE).
- Changes: [CHANGELOG.md](CHANGELOG.md).
