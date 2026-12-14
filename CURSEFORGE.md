# CurseForge listing kit

Copy these into the CurseForge project form. The long description is the
README with a few changes for CurseForge, as noted below.

## Project name
FarmSense

## Summary (short description)
Farming helper, gold tracker and market advisor for WoW Forever: live gold/hour HUD, your true drop rates, suggested routes, what's worth farming, when to sell, price alerts and Auctionator trends.

## Game / version
World of Warcraft: Forever · Interface 16001

## Suggested categories
Main: **Auction & Economy**. Also: **Map & Minimap**, **Data Broker**, **Professions** (gathering), **Combat** (kill tracking).

## Licence
GNU General Public License v3.0 (GPL-3.0-only)

## Source / issues links
- Source: https://github.com/hapiuk/FarmSense
- Issues: https://github.com/hapiuk/FarmSense/issues
- Donation (PayPal): https://www.paypal.com/donate/?business=aaron%40hapitech.dev&no_recurring=0&item_name=Buy+me+a+coffee+%28FarmSense%29&currency_code=GBP

## Optional dependencies (relations)
Auctionator, OpenMap, Polestar, Journey. All are optional; mark them as **Optional Dependency**.

## Description
Paste [README.md](README.md) from "Why FarmSense" down to the end, with these changes:

1. **Screenshots:** CurseForge doesn't load images from GitHub reliably. Upload the files in `screenshots/` to the project's Images tab, then either drop the Screenshots table or swap in the CurseForge image URLs.
2. **Links:** change `../../releases` and `../../issues` to the full GitHub URLs above.
3. **Installation:** add this at the top of the Installation section:
   > **CurseForge app:** search for FarmSense and click Install, or download the file from the Files tab and follow the manual steps below.

## File upload notes (per release)
- **File:** `FarmSense-x.y.z.zip` from GitHub Releases (contains just the `FarmSense` folder).
- **Display name:** `FarmSense x.y.z`
- **Release type:** *Release* for versions marked Latest on GitHub (4.5.1), *Beta* for test builds.
- **Changelog:** paste that version's section from [CHANGELOG.md](CHANGELOG.md).

## Before the first upload
- [ ] Add `## X-Curse-Project-ID: <id>` to `FarmSense.toc` once CurseForge gives the project an ID.
- [x] Welcome tour screenshots (`screenshots/10-13`).
- [ ] Screenshots still wanted: Market Worth farming / When to sell tabs and an item's sell advice (replace `05-market.png`), suggested routes list, route preview panel, navigation arrow, Market Alerts tab with an item's targets, HUD with a notice line, Updates page.
- [ ] Check that the in-game Updates page link still points to where people should download.
