# FarmSense notices

FarmSense code and documentation are licensed under GPL-3.0-only. See `LICENSE`.

## Bundled reference data

`Data/Reference.lua` and `Data/LegacyFarms.lua` contain static facts derived from
data installed on the target client at build time:

- **QuestieDB 1.1.3 (Forever)** — NPC names, levels, ranks, hostility/faction
  masks and NPC spawn points. QuestieDB is distributed by the Questie project;
  see its own `LICENSE.md`. FarmSense does not modify or redistribute the
  QuestieDB addon.
- **WoWForeverLibs / LibForeverData 2026.11.2** — item names, NPC drop chances,
  object names and object spawn points. The database is GPL-3.0; the library's
  own quest-step/note layer is CC BY 4.0. FarmSense does not modify or
  redistribute the library addon.
- **WoW Forever client** — zone names and map ids, read from the installed
  client/data build. Not redistributed.
- **Supplied profession workbook** — `WoW_Forever_Profession_Materials-1.xlsx`
  (provided 2026-12-02). FarmSense stores its material names, guide route
  quantities, skill notes and rare/cooldown notes as a research index. The
  workbook itself says it is a research starter, not a verified procurement
  plan; FarmSense labels the data `RESEARCH` and does not treat guide quantities
  as live market demand.

The generated reference file records its sources and build date. Camp grouping,
hub selection, route order and density are deterministic derived values, not
claimed client facts. Respawn time, live yield, live auction quantity and
prices are not present in the bundled data.

## Optional third-party addons

**Auctionator** is optional and is queried only through its public API v1. It is
not modified or redistributed. With Auctionator absent or disabled, FarmSense
uses vendor-sell prices only.

**Questie / QuestieDB** is optional and is used only for NPC/item name and level
enrichment when present. FarmSense works without it.

**Forever data library (LibForeverData / WoWForeverLibs)** is optional and is
used only for NPC/object name enrichment when present. FarmSense works without
it.

No third-party addon is a hard dependency. There is no server, telemetry, AI
service or network access in FarmSense.

## Protected actions

FarmSense does not automate movement, casting, combat, looting, quest
acceptance/turn-in, taxi travel, vendor interaction, mail or chat. It does not
use secure/protected frames or protected Blizzard waypoint tracking. See
`docs/PROTECTED_ACTION_AUDIT.md`.
