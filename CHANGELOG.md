# Changelog

## 4.5.1 — duplicate items and price outliers
- **Duplicate items in Market:** data carried over from FarmSense 3 stored some item ids as text, so Worth farming listed items such as Mageroyal, Peacebloom and Light Leather twice: once properly and once as a solid green box with no price. These ids are merged into the right item automatically on load (mob, skinning, pickpocket and node drops, looted items and everything else keyed by item), and the 3.x import no longer creates them. Tables also cope with a text id if one ever turns up.
- **30-day change:** the "usual" price is now the median of the window rather than the average, so a day where the only listing was 100x the norm (common on thin markets, and now that Auctionator's history is imported) no longer drags the comparison or the Sell/Farm/Hold signals.
- Tests: 336 checks.

## 4.5.0 — what's worth farming, and when to sell
- **Gear out of gold/hour:** weapons and armour of green quality or better, recipes and blue items are lucky drops. They no longer count toward gold/hour on the HUD, Dashboard, Sessions, Farms & Routes, mob rankings or suggested routes, which one lucky drop used to inflate. They still count in Earned, the HUD shows them as **gear**, and a route's Gold/hour card shows "+x/h gear, not counted". Settings > Prices > **Count gear in gold/hour** puts them back. Any item can be marked gear or farmable from its Market detail.
- **Market reworked** into tabs:
  - **Worth farming** (opens first): every farmable reagent and item you can get, ranked by what farming its best source pays per hour, from your own kill, pickpocket and gathering rates. An item needs 3+ drops from 10+ kills (or picks, or 3+ nodes) to be ranked, and a steady price is used (14-day median, never above today's) so one spiky scan doesn't send you farming.
  - **Regular pickups:** items you loot on 3+ of the last 30 days, with how many a day, holdings and a sell verdict.
  - **When to sell:** everything auctionable in your bags and banks with its worth and verdict.
  - **Gear:** gear you looted or sold, with price, looted count, holdings and sales.
  - **Alerts** and **Watched** as before.
- **When to sell:** each item gets a verdict (Sell now / OK / Wait), the best day and hours, and the reasons: price against its 30-day average, units listed against the usual, the weekday it usually sells highest (trend removed, needs 14+ price days), the part of the day prices run highest (from per-scan prices), and when your own auctions sell. It also shows how many of your auctions sold or expired and how long they usually take.
- **New data logged:**
  - the real time each auction sold (from the sale mail), with older sales recovered where possible;
  - your posts from Auctionator's posting history (time to sell, sell-through);
  - Auctionator's own price and listed-quantity history per item, imported read-only once a day (it isn't in Auctionator's public API, so it's guarded and skipped if Auctionator changes; FarmSense's own samples are never overwritten);
  - one price point per Auctionator scan with its time of day (last 60 per item);
  - what you pick up each day (farming sources only, 120 days), seeded from your saved sessions.
- Session records now store their gear value so a route's "at the time" rate leaves gear out too.
- Tests: 330 checks.

## 4.4.2 — patch notes in game
- **Updates page:** the What's new list is now an accordion: one row per version, click to open or close its notes. The newest version starts open.
- **Tooltip toggle:** Settings > Prices > **Show FarmSense info on item tooltips** turns off everything FarmSense adds to item tooltips (looted count, values, trend, best source, holdings, AH sales). On by default.
- The Installed card showed 4.4.1's release date as 5 Dec; it now shows the right date.
- Tests: 284 checks, including one that fails a build whose version has no patch notes.

## 4.4.1 — auction sales and transfers fixed
- **Auction sales:** the sold quantity was read from the wrong invoice field (every sale counted as 1), the AH cut showed 0 on WoW Forever (now worked out from the money received), and sold items often had no item link, so the Market page and tooltips showed "none yet". Older sales are linked up automatically by name.
- **Market:** the item detail shows **Last sold** (price each, quantity, when) next to your average sale price, to help set alert targets.
- **Open All:** several sale payments landing close together all count as Auction sales (a single slot could mislabel some as Mail).
- **Own-character transfers:** gold mailed to or from your own characters is logged as a transfer and left out of income, spending and net, so moving gold to an alt no longer looks like earnings.
- **Scan reminder:** also reads Auctionator's saved scan time, so a full scan clears the reminder even if price changes weren't spotted.
- Tests: 278 checks.

## 4.4.0 — welcome tour
- **Quick tour:** a four-step walkthrough opens the first time FarmSense's window is opened (once per account, upgraders included): what it tracks and the HUD, farms/routes and the navigation arrow, the market and Auctionator, and your stats and data. Each step offers the settings worth choosing up front: HUD on/off, graph, compact mode, loot lines and idle reset; **which arrow to use** (FarmSense, Polestar or Journey, with uninstalled ones greyed out) and route drawing; how items are valued, scan reminder, price alerts and sounds; minimap icon and update notices. Skip it any time; reopen it from Help or with `/fs tour`. A one-line chat hint points new players to `/fs`.
- **Help** now shows every paragraph of each section (some later paragraphs were hidden) and has a "Take the tour again" button.
- Tests: 267 checks.

## 4.3.0 — price alerts and the Auctionator scan reminder
- **Price alerts:** on the Market page, set Buy at or below and/or Sell at or above for any item (type 1g 20s, 45s or 1.5). When Auctionator's price crosses a target, FarmSense alerts once on the HUD, in chat and with a sound (its own sound setting), and stays quiet until the price crosses back. New **Alerts** tab lists every target with Buy!/Sell! status; **Buy-target list** makes an Auctionator shopping list. Settings > Price alerts turns them and their sound on or off.
- **Updates page:** your version, what's new in recent versions, the GitHub download link and issues link to copy, and an optional buy-me-a-coffee link.
- **Update notices:** FarmSense sends only its version number to guild and group members' FarmSense and listens for theirs; when someone has a newer version you get one chat line and HUD notice, and the Updates page shows it. Settings > Updates turns it off.
- **HUD notice line** shows the newest notice (alert or scan reminder) with a count of others; click to dismiss.
- **Scan reminder:** when your Auctionator prices are older than 12 hours (adjustable, 1-48 h), the HUD shows a line ("AH prices 14h old · scan with Auctionator") and plays a sound. It notifies once per stale spell: time logged out never queues extra reminders, and logging in shows at most one. Click the line to dismiss it; a new scan clears it. Settings > Scan reminder: on/off, hours, repeat every N hours (default once), sound on/off, sound choice and a test button.
- **Scan detection:** Auctionator's API has no scan event, so FarmSense notes refreshed prices while the auction house is open (checked every 20 s and on close) and saves that as the last scan time.
- **Automatic Auctionator sync:** as soon as a scan is spotted at the auction house, FarmSense copies the new prices into its history and checks price alerts, without waiting for you to close the auction house. "Sample now" is renamed **Sync now** and is only a manual extra; the Market status line says syncing is automatic.
- Tests: 249 checks.

## 4.2.1 — example farm
- **Example: Boar Farm** (Durotar, levels 6-11, Horde) now comes with FarmSense as a starting template, labelled Example and "(template)" in the farm list. Try it, rename it or delete it; a deleted example does not come back. Accounts that already have this route don't get a copy. It starts with no runs, so every number on it is your own.

## 4.2.0 — suggested routes, preview panel
- **Suggested routes:** Farms & Routes now suggests up to 5 loops in place of the mob list, each labelled with its strategy and version:
  - **Heatmap v1:** the most valuable 40-yard spots in a zone (mobs, gathering, pickpocketing, at today's prices) joined into a loop of about the chosen length.
  - **Replay v1:** your best 10-20 minute stretches of real play turned into a loop along the path you actually walked, with how often you have covered that ground.
  - **Respawn v1:** one target, with the loop timed to its respawn measured from your own kill gaps (assumed 5 minutes until there are 5 gaps).
  - A **Goal** picker aims them at any value, mob loot, pickpocketing, gathering or a single item. Strategies without enough data say what they still need.
  - Legs over 100 yards follow paths you have walked when one exists, so routes avoid ground you never cross.
- **New data:** a spot log (what you killed, gathered and pickpocketed in each 40-yard square, with visits and kill times) and a trail of where you walk (kept 30 days, at most 20,000 points; flights and death runs left out). Kill and gathering spots from earlier versions seed the spot log at low weight.
- **Route preview panel:** slides out beside the window with the zone's map art, the route zoomed to fit, the start, valuable spots and where you are, plus estimate cards and why the route was suggested. Works for suggestions and saved farms. "World map" draws the route on the world map too.
- **Saved suggestions** become farms of kind Suggested and keep their strategy and estimate.
- **Market** opens on the All tab, now the first tab.
- Tests: 192 checks.

## 4.1.0 — navigation arrow, Polestar and Journey
- **Navigation arrow is back:** a standalone on-screen arrow to the next waypoint while you follow a farm, with distance, point number and loop count. It turns smoothly with you, goes green as you reach a point, can be dragged, locked (right-click) and scaled, and hides when you stop.
- **Polestar and Journey arrows (optional):** Settings > Navigation arrow chooses FarmSense's arrow, Polestar's or Journey's. The chosen addon gets the next waypoint only while you follow a farm, and the waypoint is taken back when you stop. Polestar is used through its public Nav API; Journey through its `/journey way` command, with Journey's per-waypoint chat lines held back. If the addon is missing, or Journey is running a guide, the FarmSense arrow is used and you're told once.
- The HUD's navigation line names the addon that is guiding.
- Tests: 167 checks.

## 4.0.0 — rebuild
A ground-up rebuild. 3.x data is converted automatically on first login and the old data is kept for 60 days.

- **Loot tracking:** pickups are confirmed by the client's loot chat lines, with the loot window supplying the source (mob, pickpocket, skinning, gathering, fishing, lockbox, other). Quest rewards and purchases no longer count as farming. If chat is unavailable the loot window is used, and nothing is counted twice.
- **Pickpocketing** is counted only when Pick Pocket is cast, and tracked separately: attempts, success rate, coin, items, lockboxes and lockbox contents, plus best targets.
- **Idle reset:** after 3 minutes (configurable) with no gains the live rates reset to zero and the run is saved as an automatic session. Farming sessions pause instead.
- **HUD redesign:** a translucent overlay rather than a mini window. Large gold/hour and XP/hour (kills/hour at max level), a faint live gold/hour graph behind the text, an always-on loot log (0–6 lines, tagged by source, fades), navigation arrow and distance, recording state, XP bar with time to level. Controls appear on hover; drag the corner to resize (width and loot lines). Compact mode, scale/opacity/background/lock, right-click menu.
- **Minimap icon** now uses LibDBIcon, so it shows on square and reskinned minimaps (EllesmereUI) and in button collectors. It also feeds data brokers with live gold/hour.
- **Recording:** points are dropped every 25 yards walked (not every 60 seconds), the path is drawn live on the minimap, and stopping saves a farm linked to the session you ran.
- **Routes** are drawn on the minimap and world map only while farming, recording or previewing, and clear afterwards. Square and round minimaps are clipped correctly; minimap rotation is supported.
- **Suggestions:** farms ranked by gold/hour at today's prices with the price lift against the 30-day average, mobs ranked by your measured value per kill and kill rate, and one-click routes built from where you killed them.
- **Market:** one Auctionator price per item per scan day builds trends; movers, Farm/Sell/Hold signals, 90-day charts, weekday patterns, holdings across characters, AH search and shopping lists.
- **Finance:** every gold change is classified (loot, pickpocket, quest, vendor, auction, mail, repairs, flights, training, trade); auction sales, purchases and expiries are read from mailbox invoices for real sale prices and sell-through.
- **Characters:** bags and bank are recorded per character for net worth; all statistics can show one character or all of them. Character switches without a UI reload are handled.
- **New look:** HapiTech dark theme with bundled Geist and Geist Mono fonts (SIL OFL). Tables size their columns to fit beside the scrollbar; card values and button labels shrink to fit; Settings is in two columns.
- **Item tooltips** show your looted count, value, trend, best source, holdings and auction history.
- **Sharing:** new `FARMSENSE-ROUTE 2` text format; 3.x route text still imports.
- **Removed:** bundled reference data (56k lines) and generated suggestions from it, the Discover/Demand code and the road graph. Everything is now based on what you have actually seen.
- **Tested:** in game on Horde only so far. Headless suite of 147 checks, plus migration of a real 3.x saved file.

## 3.7.0 — finance tabs: gold, routes, prices, projected and actual sales
- **Statistics views:** the Statistics page now has **Overview, Gold, Routes, Prices, Projected and Actual** tabs under the existing scope/period controls. Overview is the previous farming dashboard; the other five are the gold-maker finance views.
- **Gold over time:** carried-gold snapshots are captured on `PLAYER_MONEY`, at login and logout, and on a configurable heartbeat. The **Gold** tab shows current/change/high/low, actual cash and estimated loot cards, a carried-gold chart, a per-character snapshot table and recent per-character purse changes. The all-character chart sums each character's latest known purse so a switch does not look like lost gold.
- **Item price history:** every real Auctionator price read is persisted as a bounded, timestamped sample (price, data age, exactness, source) at most once per the configured interval. Every item picked up is sampled automatically (no capture button). The **Prices** tab has a searchable item list, sample count, freshness, last scan, a per-item price chart, latest/change/min/max/samples/last-seen and last projected; rows are clickable and the selection is highlighted.
- **Projected sales:** every item looted is valued automatically at the Auctionator price at the moment it was looted (net of AH cut, vendor fallback), skipping quest and bind-on-pickup items. The **Projected** tab shows projected value, item count/coverage, a chart, and side-by-side projected-by-item and recently-picked-up lists. This is not cash and not proof of a sale; a stack may sell partially or not at all.
- **Actual sales:** mailbox gold is logged automatically from the `PLAYER_MONEY` delta while the mailbox is open. **Actual** combines mailbox gold and vendor sales: total actual, mail collected, vendor sales, mail paid, vendor paid and net, with a chart and a recent ledger tagged by source. The client cannot attribute a mail payment to a specific item or quantity, so mailbox gold is an unallocated ledger; it includes auction proceeds, player gifts and COD, and a 40-item listing is not assumed sold in bulk. Vendor sales remain part of the farming rate.
- **GPH isolation:** mailbox gold is actual cash but is excluded from session cash, farming/general GPH and the HUD's live current GPH, so collecting auction proceeds no longer spikes the farming rate. Vendor sales remain in the farming rate because they come from loot. The Gold tab still shows the carried-purse jump.
- **Statistics layout:** the content width now reserves room for the scrollbar so it no longer overlaps the rightmost table columns or text.
- **Current route value:** saved farms are repriced with live Auctionator prices (vendor fallback) from their recorded loot/session materials. **Routes** ranks them by current GPH with historical GPH, value per loop, price coverage and evidence; **Farms** gains **Sort: Current** and a **Current estimate** line in the detail. Farms with no loop evidence show `no loop data` instead of a fabricated number.
- **Settings:** new **Record projected loot sales automatically** toggle, **Record item price history locally** toggle, **Price sample at most once per**, **Gold snapshot every** and **Keep price history** cycles under Pricing, plus **Clear finance history** under Data & Maintenance. Clearing finance history keeps farms, routes, sessions and settings.
- **Data:** additive `priceHistory`, `purseHistory`, `projectedSales`, `mailGold` and `vendorGold` tables; the old manual `sales` ledger is kept only for migration and is no longer used by the UI. Bounded/retained tables, local-only: no HTTP, socket, chat or addon-message transport, and the VPS daily-price idea is not included.
- Tests: **564** behaviour checks, **32** migration checks, plus the existing sharing/privacy, difficulty, suggestion and audit suites.

## 3.6.1 — character switching and saved purses
- **Characters gold:** logging out no longer wipes a character's saved purse to `0c`. The client can report an empty/unavailable purse while the world is being torn down; the addon now keeps the last confirmed value and only accepts a zero when a `PLAYER_MONEY`, login or world-entry read confirms it.
- **Character switching:** on `PLAYER_LOGIN`/`PLAYER_ENTERING_WORLD` FarmSense re-binds `FarmSenseCharDB` and the account-wide saved table. Switching characters (including clients that do not fully reload addons) can no longer write sessions, totals or a snapshot row under the previous character.
- **Characters list:** duplicate legacy keys for one name/realm (`Name - ` and `Name-Realm`) are collapsed in the saved table, retaining the older non-zero purse/statistics. Newly seen characters appear automatically and the current character is selected after a switch.
- **Remove offline character:** the Characters detail has a confirmed **Remove** action for offline snapshots; the logged-in character is protected. Removal also drops that character's compact account-wide session history.
- **Session safety:** an in-memory session left by the previous character is cleared when the new character has no saved active session.
- Tests: **459** behaviour checks (29 new character-switch/logout/removal checks), plus the existing sharing/privacy, difficulty, suggestion, migration and audit suites.

## 3.6.0 — Shared Routes, route readability, recent activity and the statistics dashboard
- **Recent Activity:** kill rows now resolve a creature-family icon from the recorded mob name (boar, wolf, bear, spider, raptor, scorpion, crocolisk, tallstrider, cat, humanoid and similar families) and fall back to the neutral creature icon. The recycled-row bug that left a kill icon hidden after a missing item icon is fixed.
- **Area Resource Overview:** the Observations View pane now adds a **Recent events** section below the resource tables. Events are filtered to that map and shown newest first with their icon and relative time.
- **Generated routes:** nearby observations merge into area waypoints (7% grid, 10-waypoint cap); the loop is optimised as a closed tour with nearest-neighbour, 2-opt and Or-opt plus a turn penalty. The return leg is part of the optimisation, so crossings and single-point backtracks are reduced. World-map line rotation now follows the canvas slope, so the segments join into one continuous polyline instead of mirrored, disconnected dashes.
- **Navigation arrow:** rotation and distance are interpolated every frame with a short time constant and an angular-speed cap; the live bearing/distance and minimap marker/route are refreshed at about 10 Hz. The target bearing is recomputed from the current player position and facing, so turning does not wait for the next half-second navigation tick. The arrow no longer snaps between the 0.5 s navigation updates and still converges quickly on a new waypoint.
- **Characters:** class icons use the client's `CLASS_ICON_TCOORDS` glue-screen atlas when present, fall back to individual `ClassIcon_<TOKEN>` textures on later clients, resolve the token from the class name for older snapshots, and explicitly re-show the icon on every refresh.
- **Statistics:** rebuilt as a farming-performance dashboard with six overview cards, three gold/XP/kill trend charts with previous-period comparisons, earnings-basis bars that separate actual cash from vendor/Auctionator estimates, a ranked farm table, completed-loop-only route efficiency, a material breakdown with value and share, and a recent-sessions table. One collection pass feeds every section; empty states are explicit; estimated loot is never counted in gold/hour.


- **Route sharing (no tab):** the Shared Routes tab was removed; **My Farms → Import/Export** opens the local route text dialogs. The empty library, strict parser, explicit update flow and source-removal retention are unchanged.
- **Route detail:** waypoint preview (hub/node/mob colours and connecting segments), estimated gold/XP/kills/loop cards, resource/material rows, author/version/attribution, rating and version history.
- **Versioned format:** `FARMSENSE-ROUTE 1` blocks and `FARMSENSE-CATALOG 1` snapshots parsed by a strict, bounded validator. Unknown/duplicate fields, control characters, out-of-range coordinates, excessive waypoints, unsupported versions and interface mismatches reject the import. Shared text is never executed as Lua.
- **My Farms import:** `Add to My Farms` creates a normal saved farm `community:<id>` with the author, route id, version, source and attribution metadata. The imported copy survives source deletion and reference rebuilds, can be renamed locally, and never changes silently: newer versions show **UPDATE AVAILABLE** until **Update copy** is chosen. Local edits require confirmation before replacement.
- **Publishing:** `Share route` prepares route text for the player to copy to another player, gated by a default-off permission. Imported routes cannot be republished under another author.
- **Anonymous performance samples:** independent opt-ins for local collection and community contribution. Samples contain route/version/level/zone/duration/loops/kills/XP/value/materials only; no character name, realm, account id or IP. A random pseudonymous contributor id is stored locally. Export is explicit text; there is no network transport.
- **Sample-size policy:** five completed runs from at least two contributors are required before a route is labelled community-validated; below that the UI shows **Low Sample Size** and does not sort it above validated routes for rate/duration/rating.
- **Settings:** **Sharing & Privacy** now has three default-off local/export/attribution toggles, exact author-attribution preview, library/sample counts, performance export and explicit clear actions (clearing the library keeps imported My Farms routes). The stale future-VPS contribution section and the route-publish gate were removed.
- **Empty route library:** no community routes are bundled; the library starts empty and is populated only by pasted route text. The bulk **Library** button was removed; sharing is per route via My Farms **Export**. A one-time upgrade cleanup removes the example entries seeded by the earlier test build and leaves user-imported routes alone.

- **Waypoint preview:** routes now draw a thicker connected path plus a dotted trace and larger coloured markers, so the preview is not just isolated dots on a black panel.
- **Recorded-route difficulty fix:** recorded farms now persist the levels of the mobs actually killed, and difficulty uses route NPC/kill evidence before explicit ranges and nearby observations. It no longer falls back to the whole-zone maximum, which could label a low-level Durotar camp Hard. No evidence now means Unknown.
- **Routes / Farms:** **Navigate** was replaced by **Add Farm**. A recorded route whose My Farms copy was removed can be re-added under its original id, with its mob-level evidence persisted. **Add current** is hidden for saved/generated/recorded routes. Stopping a session now clears the arrow, minimap route and world-map pins/polyline.
- **Farm HUD:** GPH and EPH are at the top and show the **current** rate — recording, current farming session, or a hidden current session that tracks live money, all looted items and XP outside a farm; with no activity it decays to zero rather than showing a stale all-time average, and its duration is excluded from Characters/Statistics time farmed. Added a **Record** button and red record indicator; stopping opens the recording review. Start/Open/Record fill the same width as the XP bar in both expanded and collapsed layouts.
- **Statistics:** added separate **Farming GPH/EPH** (completed loops only, so AFK/partial sessions do not drag rates down) and **General GPH/EPH** (all tracked sessions).
- **Scrollbars:** FarmSense scroll frames now hide their bar when content fits and show it only when needed; the required bars remain mouse-wheel usable.
- **Characters:** Gold carried refreshes on `PLAYER_MONEY` and whenever the tab redraws; the current character always uses the live purse, duplicate legacy character keys are merged so an older snapshot’s gold/stats are not hidden, and the detail is capped at the top 3 farms and 3 recent sessions, with wider timer columns and no unnecessary scrollbar.
- **Settings:** reorganized into a two-column grouped layout (Tracking/Navigation/Display left; Sharing & Privacy/Pricing/Data right); destructive data actions are separated from ordinary toggles.
- **Auctionator freshness:** market reads use the public API at request time with a short in-memory cache, invalidate on auction-house show and via Refresh prices; no market values are baked into saved data. Historical session values remain labelled estimates.
- **Route pins:** previewed routes show numbered map pins matching the Routes point list; recorded farms preserve all recorded nav points when moved to My Farms.
- **Skinning:** fixed zero-skinning records by accepting all Skinning ranks, corpse-typed loot sources and source-GUID fallbacks; skinning is now independent of ordinary loot-window tracking.
- **UI fixes:** sharing text panels have an always-visible close X and a footer-safe text area; Farms' Favourite button, row insets and scrolling Characters/Farms panels no longer overlap their scrollbars.
- Docs: added [docs/SHARING.md](SHARING.md) with the format, limits, privacy model, performance fields and manual sharing workflow, [docs/TEST_CHECKLIST_3.7.0.md](TEST_CHECKLIST_3.7.0.md) for the current UI, and [docs/ROUTE_SUGGESTIONS.md](ROUTE_SUGGESTIONS.md) for the evidence-gated My Farms suggestion notes.
- Tests: 48 TOC files, 430 behaviour checks, 219 sharing/privacy/UI checks, 18 difficulty checks, 16 suggestion checks, 21 migration, 9 audit.

## 3.5.0 — testing feedback: readability, route sanity and icons

- **Statistics / Farms:** compact `g/h` rates and auto-shrinking stat-card values stop Gold/Hour from overflowing its panel. Difficulty uses inclusive tiers (2+ below = Easy, within 1 = Normal, 2+ above = Hard), judged by the highest mob in the camp with a level-range fallback. Average kills and duration now use completed loops only; all-run averages are retained separately.
- **My Farms:** the selected row gets a visible background and left accent bar; the Favourite star is aligned with the farm header and uses a real icon; the old text detail block and named-route list are replaced by a recent-runs table (date, duration, kills, route, gold, full/partial). Detail actions are exactly Favourite, Start Session, Map, Record and Remove; Navigate was removed.
- **HUD:** Gold/Hour and XP/Hour stay visible while idle, refresh on recording/session start and on a two-second timer, and use a compact rate format that cannot overflow the column.
- **Routes and map:** waypoint detection defaults to 90 yards (roughly +30) and migrates existing 60-yard settings once. Generated routes cluster resource points into a 6% grid capped at 12 waypoints instead of touching every node; saved loops collapse points within ~45 yards. World-map dots/lines and minimap dots/rim marker are smaller.
- **Observations:** area rows and the View button open a raised resource overview with summary cards, a resource-mix chart and material/node tables.
- **Icons:** fixed every texture path that Lua 5.1 silently corrupted by dropping a single backslash (the source of empty-square icons in Routes and elsewhere); item icons fall back to the question-mark icon and the favourite toggle uses a star texture.
- Tests: 44 TOC files, 328 behaviour checks, 21 migration, 9 audit.

## 3.4.0 — fresh data, streamlined settings and OpenMap

- Removed the bundled seed dataset and seed import code. A first-load purge removes seed-tagged records from older builds so the first test farm starts clean.
- Settings streamlined: removed seed/auto-suggestion/import/reference controls; added one explicit **Privacy and data contribution** opt-in (default off) with local-only path/transit/POI samples and clear/opt-out actions.
- Auto suggestions are disabled by default while Discover is parked.
- Added optional **OpenMap** integration using only its public API: route points are projected through `WorldFromMap`/`MapFromWorld` onto the stitched map, with an overlay layer above OpenMap art and a Blizzard-canvas fallback.
- Kill attribution fix retained: only the current, non-tap-denied target counts; `/fs forget <mob>` removes an old false record.
- Tests: 44 TOC files, 300 behaviour checks, 21 migration, 9 audit.


## 3.3.0 — Farms/Routes/Observations focus

- Discover and Demand tabs removed from the active UI until Farms, Routes and Observations are proven. Their engine/data files remain parked and are not loaded as tabs.
- Active tab order: Farms, Routes, Observations, Characters, Statistics, Settings, Help.
- Observations area rows now open a collected-resources pane (mobs, materials, nodes, fishing/skinning) instead of routing directly.
- Farms rebuilt around visual farm stats: average kills/run, average gold/hour, difficulty (player level vs observed mob level), average duration, top materials, favourite star/pinning, difficulty filter and profit/duration/difficulty ordering.
- Mob observations now retain multiple deduplicated kill points per mob instead of a single averaged point, fixing Boar and Boar Meat point updates.
- Waypoint detection default raised to 30 yards (configurable 12–50).
- One Record button replaces Record Walk/Current Spot: snapshots at a configurable interval (default 60s), records kills/loot/nodes/fishing/skinning, shows an overview, and saves a recorded farm with the overview.
- HUD: Start/Open above the XP bar; compact collapse button showing timer, GPH, XP/hour and the XP bar only.
- World-map route preview gets an overlay-layer fallback and refresh improvements; minimap preview retained.
- Auto suggestions disabled by default while Discover is parked; old auto-created farms/routes are cleaned once.
- Tests: 45 TOC files, 304 behaviour checks, 21 migration, 9 audit.


## 3.2.0 — farming companion interaction pass

- **Farm HUD:** GPH in gold/silver/copper and XP/hour; last-run rates persist when no farm/navigation is active; total gold carried; XP bar and approximate time-to-level; Start/Open above the bar; collapsible compact mode with timer/GPH/XP/hour/bar only.
- **Routes:** simple Mobs/Reagents/Nodes types + search, multi-select targets, combined de-duplicated route, nearest-player start, nearest-neighbour + 2-opt ordering, larger generated-farm loop area, world-map preview and minimap preview.
- **Recording:** one Record button replaces Record walk/Current spot; route snapshots at the configurable interval (default 60s); captures kills, loot/items, nodes, fishing and skinning; overview before Save to Farms; recorded farm overview.
- **Farms:** auto suggestions no longer enter Farms/Routes; only Discover/Demand saves or Routes-generated farms do. One-time cleanup of old auto data and Settings clear action.
- **Demand:** per-region source list with Route actions; Rank by guide demand, unit value or guide-route value using Auctionator/vendor data.
- **Tab order:** Farms, Discover, Demand, Routes, Observations, Characters, Statistics, Settings, Help.
- **Characters:** selected-row highlight.
- **Statistics:** earnings breakdown, 14-day value chart, top-material icons and per-farm/per-route bars.
- **Discover:** region filter and explicit no-data/import guidance.
- **Settings:** import from loaded GatherLite SavedVariables / packaged seed; optional local-only dev collection for paths, transit/POI and vehicle data.
- **Docs/tests:** 47 TOC files, 304 behaviour checks, 21 migration, 9 audit.

## 3.1.0 — observations, visual UI, seeded data and area routes

- **UI:** dark theme now has an opaque custom search field and dark scrollbar; WoW theme has an explicit opaque panel fill so the game world no longer shows through.
- **Observations tab** replaces Gathering: local journal of kills/loot/nodes/skinning/fishing/sessions, cards, zone summary and live tracking toggles.
- **Routes:** area → type → target builder over collected data (Durotar/Barrens first, then other areas); generates a farm + loop and adds both to Farms/Routes. Stable ids prevent duplicate generation. Walk recording and point editing remain.
- **Auto suggestions:** repeated observations cluster into stable Auto farms/routes shown in Farms, Discover and Routes; per-observation dedupe, dismiss support, and a Settings switch that truly hides/stops them.
- **Seeded player data:** `Data/SeededObservations.lua` built only from the player's GatherLite SavedVariables (`predefined == false`) and the player's own FarmSense mob/fish/skinning records. GatherLite's built-in database is not used. 187 nodes, 2 fishing records, 10 skinning records and 13 mob observations, provenance-tagged and idempotent.
- **HUD:** XP fix across level-ups, cash display, and loot value using Auctionator when present/enabled or vendor fallback; session route-name bug fixed.
- **Characters:** visual cards, class icons and fallback population; refreshed on player/session events.
- **Statistics:** stat cards, per-farm/per-route bars and recent-session rows instead of a wall of text.
- **Minimap:** proper launcher icon, border, highlight, left-click toggle and right-click Settings.
- **Icons:** item/node icons in Discover, Demand and Farms; current-target portrait for matching kill rows; no arbitrary NPC portrait is invented.
- Tests: 45 TOC files, 245 behaviour checks, 21 migration checks, 9 audit checks.

## 3.0.0 — full rebuild

- Fresh modular addon tree; no code from the broken/scaffold attempts.
- Removed every obsolete navigation integration, settings key, command and file.
- Native navigation: own arrow, minimap rim/route projection, world-map polyline, approach→loop state machine, pause/return, anti-thrash advancement, manual Next.
- Local movement graph + A* with explicit explore fallback; no claim of road-mesh routing.
- Account-wide reference catalogue derived from QuestieDB/WoWForeverLibs; observed farms from own data.
- Passive tracking: loot windows, kills, XP, cash, mobs, ore/herbs, skinning, fishing, node revisit intervals.
- Per-character sessions/stats and account-wide history/characters.
- Discover with level/faction/profession/resource filters, quality labels, documented estimates, vendor/market valuation.
- Farms, Routes, Gathering, Characters, Statistics, Settings, Help tabs; every control wired.
- SavedVariables schema 4 with migration from v2/v3 including legacy saved-farm ids.
- **Demand** tab from the supplied profession-material workbook: 95 research rows, 73 aggregated materials, 15 rare/cooldown notes, profession/source/routable filters, known-node/farm/fishing resolution, saved-loop creation, and guide-quantity vs live-demand labelling.
- Optional Auctionator/QuestieDB/Forever-data adapters; core works without them.
- Headless test suite, TOC load test, migration test, static protected-action audit.
