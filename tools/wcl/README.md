# Warcraft Logs pipeline (6.0 M5)

Offline scripts that turn WoW: Forever's public logs (forever.warcraftlogs.com, Warcraft Logs' v2
GraphQL API) into Equip This!'s reference data. Nothing here ships with the addon, and the addon
never touches the network.

| Script | What it does |
|---|---|
| `wcl.py` | The API client: reads the access token from the file named by `WCL_TOKEN_FILE` (never printed or written elsewhere), keeps under a points budget an hour (`BUDGET`, default 900 of Warcraft Logs' 1000), waits out 429s. |
| `pull.py` | Pulls raw fights into `WCL_OUT` (a folder **outside** the repository: raw pulls have player names). Resumable. |
| `build.py` | Runs `build_forever.py`, then writes `EquipThisNext/Data/Benchmarks.lua`. Prints a quality report. |
| `build_forever.py` | `RaidData.lua` (raid damage mixes, boss swings), `Data/Builds.lua` (common talents and enchants), and through `build_rotations.py`, `Data/Rotations.lua` (default rotations, healers' overheal). |

## Run

```bash
export WCL_TOKEN_FILE=/path/to/token.json WCL_OUT=/path/outside/the/repo
python3 tools/wcl/pull.py find-raids     # recent boss kills (RAID_DAYS=21: the first clears of the new raids; PER_BOSS=6)
python3 tools/wcl/pull.py pull-raids     # tables + player details per kill  -> raids.json
python3 tools/wcl/pull.py find-packs     # level 55-60 dungeon pulls of the last 30 days (PACK_DAYS=30) with enemy counts (RAID_TRASH=1 adds raid trash)
python3 tools/wcl/pull.py pull-packs     # damage and casts per pull (PER_KIND=60 per context and enemy count) -> packs.json
python3 tools/wcl/build.py "$WCL_OUT" <client csv folder>   # the meta records the windows and the dates the data covers
python3 tools/next/bundle.py . && python3 tools/run_next_tests.py
```

The client csv folder holds Forever's client tables from wago.tools (same build as the game):
SpellName, SkillLineAbility, Item, ItemSparse, TraitNode, TraitNodeEntry, TraitDefinition,
TraitNodeXTraitNodeEntry.

## What's available (audited against the API, December 2026)

- Reports by zone and start time; per fight: encounter, kill, duration, friendly players, and enemy
  NPCs with their instance counts (how many of each took part: the enemy count of a pull).
- Tables (damage done, casts, healing, damage taken) per player and ability, with active time and
  item level; player details with spec, stats, gear (item, slot, item level, enchant, set) and
  talents. Not available: a player's level, buffs at the time (only in events, not pulled), consumables.
- Forever's dungeons are one zone (3000) whose "encounters" are whole runs named after the dungeon;
  the pulls are separate fights outside the runs' time. A pull is kept from reports with a level
  55-60 run (Blackrock Depths, Lower/Upper Blackrock Spire, Scholomance, Stratholme, Dire Maul),
  and a player in it only with item level 50+ (no level in the logs: an unverified cut).

## Quality rules (build.py)

- A player counts once per spec and context: the median of their fights (no duplicates weighing more).
- Left out: fights under 30 s (raids) or 20 s (pulls); players active under 70% of the fight; tanks
  (from benchmarks); a healer logged as a damage dealer or the other way round; a player over 5x the
  spec's median (a mislogged fight).
- Spreads: P25-P75 need 10 players, P90 needs 20. Below that only the sample size is written.
- Popularity (share of players) and performance (the median damage of those players against the
  spec's median, with how many) are kept apart; performance only with 10+ players. It's a
  correlation: better-geared players use the best items.
- Only averages and counts are written. No player, guild or report names.
