# FarmSense notices

FarmSense code and documentation are licensed under GPL-3.0-only. See `LICENSE`.

## Bundled third-party files

| Files | What | Licence |
|---|---|---|
| `Media/Geist-*.ttf`, `Media/GeistMono-*.ttf` | Geist and Geist Mono fonts by Vercel, converted to TTF unmodified in design | SIL Open Font License 1.1, see `Media/OFL.txt` |
| `Libs/LibStub` | LibStub | Public domain, see its `LICENSE.txt` |
| `Libs/CallbackHandler-1.0` | CallbackHandler-1.0 (Ace3 project) | BSD-style, see its `LICENSE.txt` |
| `Libs/LibDataBroker-1.1` | LibDataBroker-1.1 | See its `README.textile` |
| `Libs/LibDBIcon-1.0` | LibDBIcon-1.0, embedded unmodified as its authors intend | See the library's project page |

No game data is bundled. FarmSense 4.0 has no reference database: everything it
shows comes from what you loot, kill, gather and scan in game.

## Optional addons

**Auctionator** is optional and is read only through its public API v1 (prices,
price age, shopping lists and searches you start yourself). It is not modified
or redistributed. Without it FarmSense uses vendor prices.

**OpenMap** is optional. When present, route lines are drawn on its stitched map
through its public API.

**Polestar** and **Journey** are optional and used only when you choose their
arrow in Settings, and only while you follow a farm. Polestar is called through
its public, versioned Nav API (`Polestar.Nav.API`). Journey is given waypoints
through its own `/journey way` command. Neither is modified or redistributed,
and no code from either is included.

No other addon is read. There is no server, telemetry or network access.

## Version check

To tell you about updates, FarmSense sends its version number (the text
`V:4.3.0` on the addon channel `FarmSense`) to your guild and group when you
log in or join a group, and listens for other FarmSense users' versions.
Nothing else is sent. Settings > Updates turns it off.

## Protected actions

FarmSense does not automate movement, casting, combat, looting, the auction
house, mail, vendors or chat. It does not use secure or protected frames or
Blizzard's protected waypoint tracking.
