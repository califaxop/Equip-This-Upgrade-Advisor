# Equip This! 6.0: architecture audit and design (Milestone 1)

Status: **audit and proposal only. No code changes are part of this milestone.** Written against
branch `release-6.0.0`, cut from `release-5.7.1` (5.7.1-test8, not shipped yet), 2026-12-15.

How each statement was checked:

- **Verified (code)**: read in this repository.
- **Verified (data)**: seen in data already pulled or generated.
- **Verified (game)**: confirmed in the Forever client, here or by one of our other addons' probes.
- **Unverified**: an assumption or a hypothesis. It is marked as one, with how to check it.

---

## 1. Source management (0.1)

| Question | Finding | How checked |
|---|---|---|
| Authoritative source | `EquipThisNext/` (engine) and the root `*.lua` (front end: Bridge, Display, ModelBreakdown, Settings, Options, Presets, Welcome, Suite). | Verified (code) |
| Generated files | `Engine/**` is a copy of `EquipThisNext/` made by `tools/next/bundle.py`. It changes the namespace (`ns = ns.Engine`), renames the saved data (`EquipThisNextDB` to `EquipThisEngineDB`) and the slash command, and writes the file list into `EquipThis.toc` between `# Engine` markers. Each file is headed "bundled from EquipThisNext: edit it there". | Verified (code) |
| Generated data | `Data/Generated.lua` (`tools/next/build_data.py`, wago DB2 tables), `Data/Rotations.lua` (`tools/wcl/build_rotations.py`), `Data/Builds.lua` (`tools/wcl/build_forever.py`), `Data/Benchmarks.lua` (`tools/wcl/build.py`), `Data/MeasuredProcs.lua` (`tools/procs/build.py`), `Tests/FixtureSpecs.lua`. | Verified (code) |
| Build and test | `python3 tools/next/bundle.py .`, then `python3 tools/run_next_tests.py` (Lua 5.1 through lupa; the test list is in `Tests/run.lua`). Today: **279 passing test cases, 0 failing**. Release zips are made by a scratchpad script; the GitHub Release workflow tags `vX.Y.Z`. | Verified (code) |
| **Gap: the Warcraft Logs pull scripts aren't in the repository** | `forever_pull.py`, `rot_pull.py`, `procs_forever.py` and the raw pulls (43 MB, with player names) live only in this session's scratchpad. The repository has only the builders that turn a pull into Lua. A new session can't rerun a pull. | Verified |
| Fix for the gap (in M5) | Move the pull scripts into `tools/wcl/`, with the token read from the environment and never committed. Raw pulls stay out of the repository (they hold names); only aggregates ship. | Proposal |

Rule kept throughout: edit `EquipThisNext/` and the root front end only, never `Engine/`.

---

## 2. Current architecture (0.2)

```
 Game events ──► Core/Events (one frame, debounce) ──► Scanner/* ──► CharacterProfile (ns.profile)
   PLAYER_EQUIPMENT_CHANGED, UNIT_AURA, talents,        Stat, Equipment, Talent, Buff, Spell,
   BAG_UPDATE, level, SPELLS_CHANGED ...                Ability, Calc, Bag  (nothing in combat)
                                                                 │
 Settings (EquipThisDB) ─► Bridge.Sync ─► engine db ─────────────┤
                                                                 ▼
                     Evaluator.Context(profile, settings)  ◄── Ev.Rotation: personal (db.rotation)
                       StatEngine + TalentInterpreter            else last /eqt measure
                       + AbilityInterpreter                      else Warcraft Logs (Data/Rotations)
                       Models: Melee, Spells, Ranged,            else assumed
                       Threat, Survival  ─► ctx.base (DPS/HPS/TPS/EHP)
                                                                 │
             ┌───────────────────────────────┬───────────────────┼──────────────────────┐
             ▼                               ▼                   ▼                      ▼
   Tooltip.Evaluate(link)          ModelInspector.Get      WhatIf (own copies)   Diagnostics (/eqt)
   Ev.Compare + EnchantOptions     (read-only snapshot)
   cache "evaluation" (300)                │
             ▼                             ▼
   Bridge.Compare (mix, kind,       ModelBreakdown.lua (8 sections,
   parts, enchants, hit cap)        character-panel tab)
             ▼
   Display.Lines / DetailLines (tooltip), quest reward glow

 Fight learning:  PLAYER_REGEN_DISABLED/ENABLED + UNIT_COMBAT (nameplates) + C_DamageMeter
                  ─► FightRecorder.Add ─► db.fightLog[class:tree] ─► Ev.LearnRotation
                  ─► db.rotation[class:tree] (auto) ─► context rebuilt
```

### What each part does today

| Area | Today | Notes |
|---|---|---|
| Character reading | Event-driven scanners build a new profile on change (debounced 0.5 s). Nothing is read in combat: it's marked and read after. | Verified (code) |
| Evaluation | `Ev.Context` builds the character's state and baseline performance. `Ev.Compare` tries the item in each slot it fits (both rings, weapon pairs from bags) and works out each stat's effect on its own (`opt.parts`). Since 5.7.1 enchants are evaluated three ways (as is, with yours, bare). | Verified (code) |
| Score | `Ev.Score`: the main metric (DPS, HPS or threat) mixed with EHP by the build's slider (`ctx.mix`). | Verified (code) |
| Personal learning | `FightRecorder`: after each combat, the meter session's damage per spell becomes **casts a second inferred from damage ÷ the model's damage per cast**, time-weighted per spec, halving after 60 fights. It's learned after 10 accepted fights, then every 3. Fights are left out if they had more than one enemy (meter count, plus nameplates since test 8) or too little auto-attacking. A respec starts the log over. | Verified (code) |
| Reference data | `Data/Rotations.lua` (27 specs, shares and casts/min from 206 Forever raid kills), `Data/Builds.lua` (common talents, enchant per slot), `MeasuredProcs.lua`, `RaidData.lua` (magic share). Used only when no personal rotation exists (`Ev.Rotation`), and for Overview's "your build next to other raiders'". | Verified (code) |
| Provenance | `ModelInspector.SOURCES`: Measured, Learned, Game data, Inferred, Assumed, Unavailable. Each Model Breakdown number has a state (ok, na, unknown, incomplete). | Verified (code). A good base for 1.5. |
| Model Breakdown | Eight sections (Overview, DPS, Healing, Survivability, Stat Weights, Recommended Stats, What-If, Methodology). `MB.Refresh` returns at once when the tab is closed. The snapshot is cached per evaluation context. | Verified (code) |
| What-If | Scenarios in their own store, evaluated on copies. Existing tests check it changes nothing of yours. | Verified (code, tests "5.5.0 M9") |
| Caching | `Core/Cache`: stores per kind (item 400, evaluation 300, then the store starts over), with fingerprints. `ns.evalContext` is held until the next rescan. | Verified (code) |

### SavedVariables today

- `EquipThisDB` (front end): build and mix per spec, tooltip and UI settings, presets, What-If store.
- `EquipThisEngineDB` (engine): `fightLog` (aggregates per spec, version 3 since test 8), `rotation` (learned or measured, per spec), `measurements` (last 5), `shared` (opt-in records, at most 200, cleared each login), `snapshots` (`/eqt dump`, per character, unbounded but on request only), `confirmed`, settings copies.

Each part has a cap except `snapshots`, which is only written on request. Sizes on a real account are unknown; see §8.

---

## 3. Problems the audit found

Ranked by the priority order: accuracy, reliability, explainability, performance.

| # | Problem | Evidence | Kind |
|---|---|---|---|
| A1 | **The learned "casts a minute" aren't observed.** They're damage ÷ the model's damage per cast. Anything the model gets wrong per cast (target armor, resists, pulses such as Magma Totem's) shows up as wrong usage. The share of damage is right; the frequency often isn't. | Code (`Ev.LearnRotation`); your screenshot (Magma Totem 32.3 "casts" a minute, Fire Nova 14.6) | Accuracy |
| A2 | **Fights against a pack were learned as single target.** Fixed in test 8 with nameplate counts. The cause (the meter listing a pack as one enemy) is still a hypothesis. | Your report; `/eqt model` with 125 left out but Fire Nova learned | Accuracy, now fixed pending in-game proof |
| A3 | **Personal data is stored already transformed.** Only rates (casts × active seconds) are kept, not the observed damage per ability. A model change can't reinterpret old fights; it can only throw them away. | Code (`fightLog`) | Reliability |
| A4 | **Multi-target fights are thrown away**: 75% of your fights in the `/eqt model` output you sent. | Your `/eqt model` | Coverage |
| A5 | **One source wins wholesale.** `Ev.Rotation` uses the personal rotation, else Warcraft Logs, else assumed, with no per-ability blending and no record of why. | Code | Explainability |
| A6 | **Warcraft Logs stats are incomplete.** Combatant info gives Strength, Agility, Stamina, Intellect, Spirit and item level. Crit, Haste, Mastery and the like come back 0 (retail fields Forever doesn't fill). Hit, crit, attack power and spell power can't be read; they'd have to be worked out from gear. | Data (206 pulled fights) | Reference limits |
| A7 | **Every rescan empties the whole evaluation cache**, even when nothing an evaluation uses changed. `UNIT_AURA` (any buff on you) marks buffs and stats for a rescan, and `Refresh` always invalidates. In questing and combat that may mean the cache rarely hits. Not measured in game yet. | Code (`CharacterScanner.Refresh`) | Performance (to measure) |
| A8 | Cache hits and misses are counted but `/eqt` doesn't show them. | Code | Diagnostics |
| A9 | Pull scripts not in the repository (§1). | Verified | Reliability |

---

## 4. API feasibility (2.2, 2.3, 4.1)

### In the game (WoW: Forever 1.60.1.71346)

| API | What it gives | Status |
|---|---|---|
| `C_DamageMeter` sessions, `GetCombatSessionSourceFromID` (DamageDone, HealingDone) | Your damage and healing per spell ID per finished session. Values are hidden in combat; read after. | Verified (game, in use since 5.0) |
| `C_DamageMeter` EnemyDamageTaken sources | A list of enemies per session, with `sourceCreatureID`. **Whether a pack of the same creature is one entry or several is unverified.** That's the A2 hypothesis; test 8's `/eqt model` line ("meter / nameplates") will show it. | Partly verified |
| `DamageMeterCombatSpell.combatSpellDetails` (unitName, amount) | Documented in Blizzard's API files. What it holds for your own DamageDone (per target?) is unknown. **Not to be relied on until probed.** | Unverified |
| Combat log (`COMBAT_LOG_EVENT_UNFILTERED`) | Closed to addons (ADDON_ACTION_FORBIDDEN). | Verified (game, Siobi Combat Text probe) |
| `UNIT_COMBAT` on `nameplateN`, `target`, `player` | Event and flag readable (`WOUND`, `MISS`...); amount hidden; no source. | Verified (game, Siobi Combat Text probe) |
| `NAME_PLATE_UNIT_ADDED` / tokens reused | Yes; a token passes to the next unit. | Verified (game, Holdfast and Siobi Combat Text) |
| `UnitThreatSituation("player", unit)` | Readable (hidden for threat values in a party, not for the state). | Verified (game, Holdfast) |
| `UnitGUID(nameplateN)` | **Unknown whether hidden.** Test 8 works either way: it falls back to a per-plate id. | Unverified |
| `UNIT_SPELLCAST_SUCCEEDED` (player) | Your casts with spell ID (the ID can be hidden; then skip it). This gives **observed casts a minute** and fixes A1. | Verified (game, Proc This! uses it) |
| `debugprofilestop`, `GetAddOnMemoryUsage` | Timing and memory for `/eqt bench`. | In the code; an in-game result isn't on record |

Not available, so it won't be built: damage per target for your own spells (no combat log); other players' casts; exact enemy counts when nameplates are off (the count is then "unknown", never 1).

### Warcraft Logs (forever.warcraftlogs.com, API v2)

| Data | Status |
|---|---|
| Per player per fight: damage, healing, damage taken per ability; casts per ability; active time; fight length; boss, size, difficulty | Verified (data: 206 kills pulled) |
| Combatant info: class, spec, role; Str, Agi, Sta, Int, Spi, item level; gear (item, slot, ilvl, permanent and temporary enchant, set); talents (node, entry, rank) | Verified (data). Secondary stats come back 0 (A6). |
| Zones: Onyxia, Hyjal Summit (13 bosses), Barrow Deeps (8), **Dungeons (34 encounters)**, and "Complete Raid" zones; some zones appear twice with different ids | Verified (API, `worldData`) |
| `ReportFight.enemyNPCs { gameID, instanceCount, groupCount }`, `dungeonPulls`, `Encounter.characterRankings` / `fightRankings` | The fields exist (schema read). **What Forever's logs put in them hasn't been checked.** Trash fights in reports would give multi-target reference data. | Partly verified |
| Buffs and consumables per player | Not checked yet (needs an aura table or events query: costly). | Unverified |
| Rate limit | 1000 points an hour on this key (the API reports it). | Verified |

---

## 5. Proposed three-layer architecture (Phase 1)

Three layers, each with its own data and a narrow interface. Together they're about two new modules plus a resolver. The existing engine is the evaluation layer.

```
 ┌──────────────────────── PERSONAL MODEL (what you do) ─────────────────────────┐
 │ Personal.lua (new; FightRecorder becomes its writer)                          │
 │  owns: EquipThisEngineDB.personal  (observations, never overwritten by data)  │
 │  in:   meter damage/healing per ability, observed casts (UNIT_SPELLCAST_      │
 │        SUCCEEDED), enemy count + confidence, durations, talent/gear fingerprints│
 │  out:  Personal.Profile(key, context) -> read-only copy with confidence       │
 └───────────────────────────────────────┬───────────────────────────────────────┘
                                         │ observed facts
 ┌──────────── REFERENCE MODEL (what others do) ─────────────┐  │
 │ Reference.lua (new, reads Data/Rotations, Builds, ...)   │  │
 │  owns: generated Lua data (read-only, versioned)         │  │
 │  out:  Reference.Rotation(class, tree, context)          │  │
 │        Reference.Build(...), Reference.Distribution(...) │  │
 │        Reference.Meta() (sample size, date, coverage)    │  │
 └──────────────────────────────┬───────────────────────────┘  │
                                │ benchmarks                   │
                                ▼                              ▼
              ┌──────── ModelInputs.lua (new: the only place sources are chosen) ─┐
              │ Inputs.Rotation(ctx, context) -> rotation + provenance trail:     │
              │   per ability: value, source (observed / learned / benchmarked /  │
              │   assumed), confidence, why (e.g. "personal: 4 fights, too few")  │
              └───────────────────────────────┬───────────────────────────────────┘
                                              ▼
 ┌──────────────────── EVALUATION MODEL (what your character could do) ─────────────┐
 │ existing: CharacterProfile, StatEngine, Talent/AbilityInterpreter, Models/*,      │
 │ Evaluator, WhatIf; ModelInspector stays the read-only view                         │
 │ deterministic: same profile + same inputs (with their versions) = same numbers    │
 └───────────────────────────────────────────────────────────────────────────────────┘
                          Comparison (new, small): Personal vs Reference
                          ability by ability, with a "meaningful?" test
```

### Responsibilities and rules

| Rule | How it's enforced |
|---|---|
| Personal data is only written by the recorder | `Personal` hands out copies; tests check nothing else writes `db.personal`. |
| Reference never overwrites personal | `Reference` has no write path into saved data; `ModelInputs` only reads both. |
| The source is chosen in one place | `Ev.Rotation`'s chain moves into `ModelInputs.Rotation`, which returns its choice and the reasons. Order (2.6): personal for this context with enough confidence; then personal from another context (named as such); then Warcraft Logs for the spec and context; then the model's default; else unknown. |
| The evaluation is deterministic | The context's fingerprint includes the inputs' versions (personal sample count, reference dataset version). Golden tests pin today's DPS/HPS/TPS/EHP for the 27 spec fixtures; a change must be deliberate. |
| Different isn't wrong | The comparison reports a difference with its size and confidence, and whether talents and gear support the ability. It never labels a rotation "incorrect". |

### Provenance (1.5)

`ModelInspector.SOURCES` gets a "Benchmarked" (Warcraft Logs) and "Observed" (seen in your fights, not transformed) value. "Learned" stays for values worked out from observations. Every rotation entry carries `{ source, confidence, why }`. Model Breakdown shows it; `/eqt model` prints it.

---

## 6. Context-aware learning design (Phase 2)

### Profiles

`single` (1 enemy), `small` (2-3), `large` (4+). The thresholds are constants in `FightRecorder`, not settings.

| Enemy count | Source | Confidence |
|---|---|---|
| meter and nameplates agree | both | high |
| nameplates more than meter | nameplates (larger) | medium |
| meter only (nameplates off) | meter | low: a pack may read as 1, so a 1 isn't trusted for "single" |
| neither | none | unknown: the fight isn't learned into any profile |

"Low" exists because of A2: a fight the meter alone calls single-target counts as single only if nothing contradicts it. Whether to accept it is decided by the in-game result of test 8's diagnostic line.

### What one fight stores

The ability aggregates are **observed**, kept untransformed:

```
personal = { schema = 1, specs = { ["SHAMAN:Enhancement"] = {
  talents = "<rank fingerprint>",           -- respec: only this spec's data, and only if a used ability's talents changed
  profiles = { single = P, small = P, large = P } } } }

P = { fights, seconds, active,              -- decayed sums (weight x 0.97 a fight: about the last 30-60 count)
      abilities = { [name] = { damage, healing, casts, castsSeen } },   -- observed
      gear = { fp, damagePerCast = {...} }, -- tied to the gear fingerprint it was seen with
      recent = { ring of 20: { t, seconds, dps, enemies, conf, shares } } }  -- for variance and outliers
```

- **Usage (rotation)** = observed casts ÷ active time. It doesn't depend on gear, so a gear change keeps it.
- **Damage per cast** belongs to the gear it was seen with. The model's per-cast damage stays the evaluation's; the observed value is shown next to it.
- **Outliers**: a fight whose damage-share vector is far from the profile's (more than 3 robust deviations, from the ring) is kept in the ring but weighted down. It isn't dropped silently: `/eqt model` lists it.
- **Confidence states**: from the effective sample size and the standard error of the top abilities' shares (from the ring), not fight counts alone.
  - Insufficient: under 3 fights.
  - Learning: SE over 10 points.
  - Developing: SE over 5.
  - Established: SE over 2.5.
  - High confidence: otherwise.
  The exact cut-offs are to be tuned on real data in M3 and written down.

### Migration

- Version 3 `fightLog` (test 8: single-target only) becomes the `single` profile's totals, marked "learned (inferred casts)" until observed casts arrive.
- `db.rotation` entries from `/eqt measure` (not auto) are kept as they are.
- Auto entries become a derived cache, rebuilt from `personal`.
- The old tables are left in place for one version (rollback), then removed.
- Each step is a numbered migration, tested on saved-data fixtures.

### Which profile the evaluation uses

Gear verdicts use `single` by default; this was agreed earlier. A later setting, "Judge gear for: Single target / Small groups / Large groups / Mixed (by your time in each)", may change that. Model Breakdown always says which profile it shows and why if it fell back. It never shows a universal DPS made of mixed profiles.

---

## 7. UX plan (Phases 3 and 5), in short

Built on what 5.7.1 already started (the tooltip answers first, details on Shift):

- **Level 1 (default)**: the verdict, the counted numbers with their top 2 stats (5.7.1), and confidence when it's not high.
- **Level 2 (Shift / expanded)**: abilities that gain or lose, enchants, the mix.
- **Level 3 (Model Breakdown, Methodology)**: formulas, coefficients, inputs, sources.

**Model Breakdown DPS**:
- a profile switch (Single / Small / Large);
- modelled vs observed per ability, with provenance tags;
- a "You vs Forever's raiders" block from the comparison module;
- bars instead of wide tables.

**Model health** (5.3) and **recommendation confidence** (5.4) join the Overview. They reuse `Evaluator.Assumptions`, `ModelInspector`'s states and `Reference.Meta()`.

**Build comparison** (3.8): extends 5.7.0's "your build next to other raiders'" with gear and weapon setup once M5 has that data. Popularity and performance stay apart.

---

## 8. Performance baseline (6.1)

Offline numbers: Lua 5.1 through lupa on the build machine, so not game timings. Runs vary by ±50% (first run 0.83 ms, then 0.50-0.53 ms), so take the median of 3.

| Measure | 5.6.x bench (committed report) | Now (5.7.1-test8, median of 3) |
|---|---|---|
| Addon data loaded (Lua memory, before the login prune) | 1,418 KB | **1,669 KB** (+251 KB: Rotations, Builds, ItemText, enchant data) |
| `Generated.lua` | 729 KB (spells 615) | 729 KB |
| Freed by pruning to one class at login | 512 KB | 510 KB |
| Context build per spec | 0.07-0.12 ms | 0.10-0.13 ms |
| Ring comparison (2 slots), slowest spec | 0.55 ms | **0.52 ms** |
| Two-hander comparison | 0.12-0.16 ms | 0.11-0.15 ms |
| Model calls per ring comparison | 12 | 12 |
| Model Breakdown: all 8 sections from scratch, worst spec | 21 ms (PRIEST Shadow) | (same test, unchanged) |
| Test suite | 279 pass | 279 pass |

**Not yet measured (needs the game):**
- rescans per hour;
- evaluation cache hit rate (A7);
- `UNIT_COMBAT` handler cost in big pulls;
- `EquipThisEngineDB` size on your account;
- `/eqt bench` in game.

M6 starts with these: an `/eqt perf` line with scans, cache hits and misses per kind, recorder time and saved-data size, played for an hour.

### Optimization opportunities, to be measured before they're built

1. **A7: invalidate only on change.** An evaluation fingerprint (profile fingerprint + unbuffed stats + settings + inputs' versions) would replace the unconditional `Cache.Invalidate("evaluation")`. Expected to matter most while questing.
2. Cache `Bridge.Compare`'s mixed result per link and generation (today every hover re-mixes the parts and enchant options; cheap, but repeated).
3. Reference data: prune to the player's class at login, like `Generated.lua`; bigger datasets load per class.
4. Recorder: bounded rings, no per-fight string building except the 10 diagnostic counts.
5. Model Breakdown: already lazy and gated. Keep rows and frames reused, and refresh only the section shown.

---

## 9. Testing strategy (Phase 7)

- Keep the 279 test cases green after every milestone; run them before and after.
- **Golden values** (new, M2): DPS, HPS, TPS, EHP and a fixed set of comparisons for the 27 spec fixtures, saved to a file. Any change fails until it's explained and the file is updated on purpose.
- **Combat learning** (M3), from mock meter sessions, nameplate events and casts:
  - classification;
  - duplicates and reused plates;
  - unknown counts;
  - respec scoping;
  - gear change keeping usage;
  - confidence states;
  - outliers;
  - migrations from version 2 and 3 saved data.
- **Isolation**: no writes to `personal` except from the recorder; reference read-only; What-If changes nothing (existing tests extended).
- **UI**: the existing Model Breakdown render tests per spec; new ones for the profile switch, missing data and confidence labels.
- **Performance**: the bench, plus a large-history test (1,000 fights) checking saved size and recorder time stay bounded.
- In-game checks are listed separately for each test build. An automated pass is never reported as an in-game result.

---

## 10. Risks (regression and compatibility)

| Risk | Impact | Mitigation |
|---|---|---|
| Golden values drift while code moves into `ModelInputs` | Verdicts change silently | Golden tests first (M2), before any move |
| Meter's enemy count meaning differs from the hypothesis | Wrong profile assignment | Confidence levels; the test 8 diagnostic decides the rule before M3 ships |
| `UNIT_SPELLCAST_SUCCEEDED` IDs hidden for some spells | Missing casts | Count unknown casts; fall back to inferred usage per ability, labelled |
| Saved data migration fails partway | Lost learning | Numbered migrations, old tables kept one version, tests on fixtures |
| Bigger reference data costs memory | Slower login | Per-class pruning; size budget checked in the bench |
| More tooltip lines | Clutter (what 5.7.1 just fixed) | New detail goes to Shift or Model Breakdown, not the default |
| WCL pulls are slow (1000 points/hour) | M5 takes days of pulling | Incremental, resumable pulls (already how `forever_pull.py` works) |
| Personal privacy | Names in raw pulls | Raw pulls never committed; generated data holds averages only |

---

## 11. Roadmap

Each milestone ends with tests, a test build, the in-game checks to do, and a report.

| Milestone | Content | Depends on |
|---|---|---|
| **0. Ship 5.7.1** (recommended first) | Test 8 is in your hands. The meter / nameplates line from `/eqt model` answers A2, which M3 needs. | - |
| **M2: layers and golden tests** | Golden values. `Reference.lua` (wraps Rotations, Builds, MeasuredProcs, RaidData + `Meta()`). `ModelInputs.Rotation` (today's chain, unchanged results, with a provenance trail). `Personal.lua` reading today's `fightLog`. New source tags. No visible change but provenance in `/eqt model`. | 0 |
| **M3: context-aware learning** | Observed casts, the three profiles, enemy-count confidence, the new `personal` store, decay, outliers, confidence states, migrations, respec scoping. Model Breakdown shows profile and confidence (minimal UI). | M2 |
| **M4: Model Breakdown and tooltips** | DPS section redesign (profile switch, observed vs modelled, bars), You vs reference, stat weights (absolute and %, confidence), What-If (absolute DPS and reasons), model health, recommendation confidence. | M3 |
| **M5: Warcraft Logs expansion** | Pull scripts into `tools/wcl/`. Dungeon and trash fights (enemy counts), performance distributions (P25-P90 with sample sizes), gear and weapon setups, enchants per slot with performance kept apart, dataset metadata. Per-class pruning. | M2 (can run alongside M3/M4) |
| **M6: performance** | `/eqt perf`, in-game baseline, A7 fingerprint, Bridge cache, recorder and UI checks, re-measured. | Baseline from the game |
| **M7: release validation** | Full regression, migrations on real saved data, docs (README, MODEL_BREAKDOWN.md, this file), 6.0.0. | All |

M5 can move earlier or run in parallel, since it's outside the addon. M6's A7 fix could also move earlier if the in-game counts show a low hit rate; it's small and independent.

## 12. Progress

### M2: layers and golden tests (done, 2026-12-15)

- **Golden values:** `Tests/GoldenTests.lua` + `Tests/Golden.lua` (27 specs: base DPS/HPS/TPS/EHP,
  rotation source, a ring's and a two-hander's comparison). Written before any code moved; every
  M2 change passes them unchanged. Regenerate only on purpose (`run_next_tests.py golden`).
- **Reference layer:** `Engine/Reference.lua`: `Rotation` (with the borrowed-spec fallback that was
  `Evaluator.LogsFor`), `Overheal`, `Build`, `ProcRate`, `Meta` (27 specs, 3,260 players, December
  2026). `Evaluator.LogsFor/Overheal` and `ItemEffects.Rate` now go through it.
- **Personal layer (read side):** `Engine/Personal.lua`: `Rotation`, `LastMeasurement`, `FightLog`
  (a copy). The model inspector, `/eqt model` and `Bridge.Learning` read through it. The fight
  recorder and `/eqt measure` stay the only writers.
- **ModelInputs:** `Engine/ModelInputs.lua`: `Rotation` is today's chain (yours, your last
  measurement, Warcraft Logs, default) and returns a trail (`ctx.rotationTrail`: chosen layer, why,
  each layer tried). `Evaluator.Rotation` delegates to it. The trail is in the inspector's snapshot
  and in `/eqt model` ("where from, in order tried: ...").
- **Source tags:** new "Warcraft Logs" and "Observed" (Observed is used from M3). The logged
  rotation, overhealing, a raid's magic share and proc rates measured on Warcraft Logs were tagged
  "Assumed"; they're now "Warcraft Logs" (A5's provenance half).
- **Isolation tests:** `Tests/IsolationTests.lua` (Reference data and saved data unchanged by
  evaluating every spec; yours before Warcraft Logs; trails; tags; Meta).
- **Performance:** the bench's slowest comparison, 5 runs each: M1 0.54-0.99 ms (median 0.58), M2
  0.50-0.60 ms (median 0.55). Same within noise: the comparison path doesn't touch the moved code.
- **Left for later:** the raid magic share (`RaidData.lua`) belongs to the released addon, not the
  engine, so `Reference` doesn't wrap it yet (M5, with the dataset metadata). No overhealing ships in
  `Data/Rotations.lua` yet: `Overheal` returns nothing until M5 pulls it.

### M3: context-aware learning (done, 2026-12-15)

- **Personal store:** `db.personal = { schema = 1, specs = { [spec] = { profiles = { single, small,
  large }, skipped, counts, readings, talents, restarts } } }` (`FightRecorder.Spec`). Each profile
  keeps faded sums (rates, strikes, physical, per-ability damage/healing/casts), the active seconds
  its casts were counted over and a ring of the last 20 fights (shares, weight, enemies, confidence).
- **Profiles:** single (1 enemy), small (2-3), large (4+). Only single-target fights make the
  rotation gear is judged on (learned at 10, then every 3, as before). Pack fights are kept for M4's
  profile switch; the chat line says so.
- **Enemy count:** meter and nameplates agree: high; differ: the larger, medium; nameplates only:
  medium; meter only: low (counts half); neither: not learned ("enemies couldn't be counted").
- **Observed casts (A1):** `UNIT_SPELLCAST_SUCCEEDED` for the player between combat start and end,
  by spell name. A hidden or secret spell ID makes that fight's count unusable (its damage is still
  learned). Where casts were counted they replace damage / the model's damage a cast; the rotation
  says so ("your casts counted"). Casts before combat starts (a pull) aren't counted.
- **Damage scale (test12 fix):** counted casts alone put each ability at the model's damage a cast,
  so spells that hit harder on Forever than Blizzard's data says lost their share (Lightning Bolt
  946 seen vs 557 modelled, Flame Shock 1759 vs 629). The rotation now also keeps
  `scale[name]` = the damage-based rate / the counted rate, applied to that ability's damage (not to
  its mana or its hits for procs). Damage and shares, so verdicts, are what 5.7.1 gave; casts a
  minute and mana are the counted ones. Physical abilities' scale carries the target's armor, as the
  auto-attack reading does. Migration 2 rebuilds rotations test12 learned without it.
- **Casts a minute (test13 fix):** the counted line showed casts per minute of auto-attacking as
  measured (the target's armor shortens it), so Stormstrike read 26.7 a minute against an 8 s
  cooldown. Profiles now keep the fight seconds casts were counted over (`observedDuration`; test13
  profiles estimate it from the auto-attacking seconds) and the line is a minute of fighting. (A flag
  for counts above an ability's cooldown was dropped: Forever's Improved Stormstrike resets it on a
  dodge or parry, 1223031, and set bonuses shorten it; test14 read 9.7 a minute against 7.5.) The model's rates stay per
  auto-attacking second (that is what keeps shares right against the armorless auto attack).
- **Fade:** every profile's sums x0.97 a fight (about half after 23 fights), so a changed rotation
  shows within a few sessions. Replaces 5.3's halving after 60 fights.
- **Unusual fights:** the L1 distance between a fight's damage split and the ring's median split;
  unusual above max(0.3, median + 3 x 1.4826 x MAD), once at least 10 usual fights are in the ring
  (test12: with 5 and 0.15, 4 of the next 5 leveling fights were flagged). They count x0.25 and are
  listed in `/eqt model` with their distance and the limit, for tuning (unverified).
- **Confidence:** the standard error (points) of the top ability's share over the ring, weighted:
  under 3 fights insufficient; migrated with no ring unrated; above 10 learning, above 5
  developing, above 2.5 established, else high.
- **Migrations:** `Database.MIGRATIONS` numbered, run once at load (`db.migrated`), a failure stops
  the rest and is reported. Migration 1 moves a 5.7.1 (v3) fight log into the single-target profile
  (inferred, unrated); version 2 logs relearn as in 5.7.1; the old `fightLog` stays one version.
- **Read side:** `Personal.FightLog` (profiles, confidence, unusual fights; falls back to an old log),
  `Personal.Observed` (share, casts a minute, damage a cast). `/eqt model`, the inspector and Model
  Breakdown's learning text use them.
- **Determinism and golden values:** no personal data in the fixtures, so the golden values are
  unchanged; the same fights give the same saved data (test).
- **Performance:** the slowest comparison 0.57 ms (M2 0.55-0.58). Recording a fight adds the ring
  and shares at combat end only; a cast is one table increment. Lua memory after load +29 KB
  (1682 -> 1711 KB in the bench).

### M4: Model Breakdown and UX (done, 2026-12-15)

- **Insights layer:** `Engine/Insights.lua`, read only: `Profiles` (each profile's fights, length,
  enemies, the DPS seen in your fights, the model's DPS with that profile's rotation, worked out on a
  proxy over the context so nothing in it changes), `Abilities` (the model next to your fights, per
  ability: share, casts a minute, damage a cast vs Blizzard's data), `VsReference`, `Confidence`,
  `ForComparison`, `Health`.
- **DPS section:** "Your fights" (open): which profile gear is judged on and why, a switch between
  single target, small and large packs, the profile's summary and a table (share in the model, share
  seen, casts a minute, damage a cast seen, Blizzard's), each row opening on what it means. The
  calculations table ("Abilities") is closed at first (technical level). "You and Warcraft Logs
  raiders": casts a minute next to raiders'. Gear is still judged on single target only; packs are
  never mixed into one DPS.
- **You vs reference:** verdicts few / missing / context / similar / more / less. "Less" ("possible
  opportunity") needs: level 60 and your own spec logged (otherwise "different setting"), a
  developing-or-better profile, 25% or more fewer casts, more than twice your counts' own noise
  (Poisson on the faded casts), 10+ casts and 5%+ of raiders' damage. Never "mistake" or "wrong"
  (test).
- **One confidence:** the lowest of Source (yours high; Warcraft Logs medium, borrowed low; spells not
  counted low), Sample (your profile's confidence), Freshness (Warcraft Logs over 6 months old; your
  fights 3+ levels below you), Completeness (items loading, stale stats, unconfirmed numbers; low with
  Resurrection Sickness) and Agreement (while Warcraft Logs is used: your first 3+ fights' split vs
  its, L1 over 0.6 medium). Kept on the context (`ctx.confidence`, ~0.01 ms). A comparison lowers it
  for uncounted effects or set bonuses (low) and close calls (under 0.4 points: medium). Before, any
  melee comparison read "medium" because a fixed note was always there.
- **Tooltip:** Shift's line is "Confidence: medium (why)" with only what lowers it; the full notes stay
  in Methodology. "rough" on the verdict line for low, as before.
- **Overview:** "How sure Equip This! is" under your numbers; "Model health" (character, talents,
  equipment, your fights, Warcraft Logs, what's judged with, confidence).
- **Stat Weights:** "How sure" above the table; each stat's detail says which abilities it helps most.
- **What-If:** already had before/after, absolute and %, and ability-by-ability reasons; unchanged.
- **`/eqt model`:** a "confidence:" line with the factors that lower it.
- **Performance:** confidence 0.01 ms a context, 0.002 ms a comparison (measured); the bench's
  comparison 0.56-0.96 ms against M3's 0.56-0.77 in the same runs (noise on this machine). Model
  Breakdown's DPS page works out up to 2 extra rotations (packs) when it refreshes, only while open.
- **Left for later:** dungeon/trash reference data for the pack profiles (M5), build comparison
  beyond talents and enchants (M5's gear and weapon data), equipment opportunities (missing enchants
  are in "Your build next to other raiders'" already).

### Windfury Totem (2026-12-15)

- Forever's client data: Windfury Totem 8512/10613/10614 applies 8515/10609/10612, a proc trigger
  (20%, 100 ms ProcCategoryRecovery) for 8516/10608/10610: one extra attack with +95/179/246 attack
  power. An aura, not a weapon enchant, so it stacks with the imbue (Forever's Windfury Weapon: 20%,
  1.5 s, 2 attacks).
- `Melee.lua`: a proc part on landed main-hand hits (swings and Stormstrike), times
  `rotation.totems["Windfury Totem"]`, the time it's up (0-1). Rank: the highest known, else rank 1
  (marked assumed).
- Learned: `LearnRotation` divides its damage by the model's with it up all of the time, on the
  rotation just learned; capped at 1. `FightRecorder` keeps it per profile like the other sums
  (fading, weights). Never a physical part (Warcraft Logs tags it Physical: counted twice before) and
  never matched to the imbue (`PartMatches`).
- test20 (from test19 in game: "not in the model"): fights recorded before test17 had its damage but
  no learned uptime. `RotationFrom` now also carries its damage a second of attacking
  (`rotation.totemDps`) when no uptime was learned, and `Melee.lua` works the uptime out from it
  (same ratio); migration 3 remakes saved learned rotations so it shows at once.
- Rotations.lua's `players` counted player-fights (Enhancement 181); now distinct players (96), as
  the benchmarks count them. Pack profiles' "the model, playing as you did" is per second of
  attacking; MB adds the share of the fight you were attacking and the number over the whole fight
  (large packs, test19: 1,249 attacking ~20% of the time, ~250 over the fight vs 254 seen).
- test21 (from test20 in game: Windfury Totem 2% modelled vs 7% seen in single-target fights):
  its seen damage was ~4x the model's with it always up, and the uptime was capped at 1. Now the
  ratio is kept (to 10): up to 1 it's the uptime; above it, procs as if always up and each proc
  counts for that much more (`calc.boost`), as spells keep the damage a cast fights show. Why
  Forever's totem does that much more isn't known (unverified). Builds.lua counts a player once
  across reports (Enhancement 114 -> 101: talents read; the benchmarks' 96 also need 70% active).
  Fights tables: "A min"/"A cast"/"Model" -> "Casts/min"/"Dmg/cast"/"Expected" (user's call).
  Item names not cached are requested and the page refreshes when they arrive.
- test22 (from test21 in game): item names still read "item N": MB.ItemName called the global
  GetItemInfo, which Forever's client doesn't have; now C_Item.GetItemInfo (as ItemAPI). Windfury
  Totem still 2% vs 7%: the per-fight uptimes test17-20 saved were capped at 1, and RotationFrom used
  them first. Now the fights' own totem damage always gives `totemDps` (the model works out the
  uptime and any boost); migration 4 remakes saved rotations. The Fights table's Expected column is
  gone (user's call): the model uses Dmg/cast; the comparison with Blizzard's data stays in the row.
- Golden: Enhancement's base DPS 181.96 -> 186.30 (the logs' Windfury Totem, ~3.5% of auto attack
  damage, wasn't counted at all before in this fixture). Raiders' learned
  up time is ~20%: unverified why that low (totem not in every group, or the model's extra attack
  worth more than Forever's).

### M5: Warcraft Logs expansion (2026-12-15)

- **Audit (what existed):** raid-only pulls by scratch scripts outside the repository (raid kills of
  The Barrow Deeps, Hyjal Summit, Onyxia: damage, casts, healing, damage taken, player details);
  `tools/next/build_forever.py` and `build_rotations.py` made RaidData.lua, Data/Builds.lua (talents,
  enchants) and Data/Rotations.lua. No metadata beyond a date in comments; no dungeon or trash data;
  no enemy counts; no distributions; gear read but only enchants kept. **Found:** the 5.7.0 data
  commit had dropped the healers' overheal shares from Rotations.lua (5.7.0's changelog says they're
  shown); regenerating from the same pull restores them (no number changes: all healing counts).
- **Pipeline (`tools/wcl/`, README there):** `wcl.py` (token from `WCL_TOKEN_FILE`, never printed;
  points budget; 429 waits), `pull.py` (raid kills; dungeon pulls with enemy counts
  from each fight's enemy NPC instance counts; resumable; raw pulls only in `WCL_OUT`, outside the
  repository), `build.py` (runs build_forever.py, then Data/Benchmarks.lua; prints a quality
  report). build_forever/build_rotations moved from tools/next.
- **API facts (verified):** fights have `enemyNPCs { gameID instanceCount petOwner }` and
  `friendlyPlayers`; tables give per-player active time and item level; player details give spec,
  stats, gear (slot, item, enchant, set) and talents. No player level and no buffs in tables (buffs
  would need events: not pulled). Forever's dungeons are zone 3000 whose "encounters" are whole runs;
  the pulls are separate fights outside the runs' time.
- **Data/Benchmarks.lua:** `REFERENCE_META` (version, built, source, game, and for raids and packs:
  pulled, window in days, reports, fights, players); `BENCHMARKS[spec][raid|single|small|large]`
  (damage a second, healers' effective healing a second: n, fights, P25/P50/P75 with 10+ players, P90
  with 20+); `PACK_ROTATIONS` (damage split in pulls of 2-3 and 4+); `SETUPS` (weapon setups, up to 3
  common items per slot, set bonuses of 2+ pieces: popularity, and apart, with 10+ players, the median
  damage of those players against the spec's median). Setups and pack rotations are compact strings
  (`Reference.DecodeSetup/DecodePack`, decoded per spec on first use): 40 KB of Lua memory instead of
  360 KB as tables.
- **Dungeons only for packs (user's call):** raid trash mixes many more players' abilities and
  shorter, less controlled pulls; AoE builds are about clearing dungeons. `RAID_TRASH=1` keeps the
  option in pull.py.
- **Windows (user's call):** raids are new, so the reference is their first clears (RAID_DAYS=21
  reaches back past release); dungeons the last 30 days (PACK_DAYS=30), and build.py drops pulls
  older than that. The meta records the window and the dates the data covers (`from`/`to`), which
  model health and `/eqt model` show. Dec 15 data: kills Dec 9-14, dungeon pulls Dec 12-15 (the
  newest-first search filled its quota inside four days).
- **Quality rules:** a player counts once per spec and context (median of their fights); fights
  under 30 s (raids) / 20 s (pulls) out; players active under 70% out; tanks out of benchmarks; role
  mismatches out; over 5x the spec's median out; dungeon players under item level 50 out (no level in
  the logs: unverified cut). Only averages and counts are written.
- **Runtime:** `Reference.Meta/AgeDays/Benchmark/PackRotation/Setup/Prune`. Every reference table is
  cut to your class at login (712 KB freed in the bench, 512 before). `Insights.Benchmark` (where your
  DPS sits: a band only at 60, damage dealers, 3+ fights of that kind; else why not),
  `Insights.VsReference(ctx, profile)` (packs: players in pulls of that size), freshness from the
  data's date (over 180 days: medium, said in Model health). `ModelInspector.Build` adds weapon setup,
  common items in slots where you wear none of them, set bonuses.
- **UI:** DPS's "You and Warcraft Logs raiders" follows the fights switch (single target: raid
  bosses; packs: level 55-60 dungeon pulls) with the P25-P90 line and your band; Overview's build part
  lists weapons, items and sets, "a correlation, not a cause". `/eqt model`: a "reference:" line and
  raiders' spread.
- **Left out (not available or not reliable):** buffs and consumables (events only), player level,
  encounter difficulty (Forever logs one difficulty), gear progression cohorts (too few players per
  spec), stat distributions (combatant stats are in the raid pull; not shown yet).

### M6: performance (2026-12-15)

Measured first (Tests/Bench6.lua, report in Tests/bench6_report.txt), then fixed only what the numbers showed.

| What | Before | After |
|---|---|---|
| Hover, cold / cached | 0.226 / 0.020 ms an item | same |
| 20 buff changes + hovering 7 items | 45.1 ms, 140 Compares, 460 Performance calls, 0 cache hits | ~13-14 ms, 0 Compares, 140 hits |
| One rescan | ~0.50 ms | ~0.50-0.65 ms (noise; the compare costs ~0) |
| Fight recorder | 0.139 ms avg, 1.38 ms max | 0.10-0.14 ms avg, 0.26-2.0 ms max (relearn fights; noise) |
| Model Breakdown, Your fights single / small / large | 6 / 4 / 7 Performance calls | 3 / 0 / 0 |
| Model health | 3 Performance calls | 0 |
| MI.Get cold / cached | 0.63 / 0.037 ms | same |
| ns.db after 500 fights | ~15.4 KB (ring of 20 recent fights a profile) | same |

Changes:
- CharacterScanner.Refresh throws away evaluations (Cache "evaluation", ns.evalContext) only when a re-read part differs
  (CharacterScanner.SamePart: deep compare, numbers within 1e-9, buffs' duration/expirationTime left out). A forced
  refresh always throws them away. A fingerprint string was tried first and made rescans slower (0.50 -> 0.84 ms).
- I.ProfilePerformance memoizes a pack profile's model per ctx (weak table) with stamp fights|weight|active, so
  Profiles, Abilities, Health and Benchmark share one computation until the next fight.
- Tests/PerfTests.lua: timer-only buff change keeps, new buff / stat change / forced rescan throw away, result equals
  a fresh evaluation; memo reused within a refresh, made again after FR.Add, equal to PerformanceWith directly.

Not changed (measured fine): tooltip cold path, fight recorder (bounded ring; the slow fights are relearns that need a
new Context), Model Breakdown frames (already built once and reused), memory (~1.7 MB Lua total in the bench).
Limitation: a buff's stack count (Lightning Shield charges) still counts as a change, because the models may read it.

### M7: integration and release validation (2026-12-15)

- **All tests:** 355 passed, 0 failed (5.7.0 had 270 test cases; every one still runs, edited only
  where a requested behaviour changed: the tooltip layout, Sidegrade at 0.2%, pack fights kept as
  pack profiles, the 5.7.1 nameplate count).
- **Regression against 5.7.0:** `GoldenTests.lua` run on 5.7.0's own code (`main`, 8fc7b3b) gives the
  same base DPS/HPS/TPS/EHP and comparisons for 26 of 27 specs, to a millionth. Enhancement shaman
  differs by Windfury Totem only (base DPS 181.96 -> 186.30, +2.4%; the user asked for it and test22
  showed 7% vs 7% in game). `class_report.txt` differs on that line only.
- **Forever APIs:** every game function the shipped code calls (83 names) was checked against Forever's
  generated API docs and UI code for client 1.60.1.71346: 72 documented, 7 called by Forever's own UI
  (`CreateFrame`, `GetInventoryItemLink/ID`, `GetNumQuestChoices`, `GetQuestItemLink`, `PlaySound`,
  `GetMouseFocus`), `InCombatLockdown` documented under RestrictedActions, `InterfaceOptions_AddCategory`
  guarded (absent: the Settings API is used). Found: the global `GetInventorySlotInfo` is missing on
  Forever (in-game `/eqt diagnostics`, 2026-11-27, every slot "missing"); the slot check now uses
  `C_PaperDollInfo.GetInventorySlotInfo` (verified in game, test26: "all 17 match", no errors). A test keeps every `Compat` call listed in `Compat.KNOWN`.
- **Generated files:** rebuilt from their sources and compared byte for byte: `Data/Generated.lua` from
  Forever's 71346 client tables (wago.tools); `Data/Benchmarks.lua`, `Data/Builds.lua`,
  `Data/Rotations.lua` and `RaidData.lua` from the M5 pulls. All identical. `Engine/` is the bundled
  `EquipThisNext/` (CI checks it too).
- **Migrations:** run twice change nothing; an upgrade from saved data written by 5.7.0's own code
  (`Tests/Fixture570DB.lua`) keeps settings and records and learns the version 2 log again, once.
  Found: damaged saved data (`personal` not a table) broke the recorder; `Database.Load` now resets a
  table setting that isn't one and runs shape checks (`Database.CHECKS`) before the migrations, and
  says so at login.
- **Layers:** a source test keeps Reference away from saved data, Personal away from Warcraft Logs
  data, and everything below the UI away from it.
- **Performance against 5.7.0** (same bench, same machine): tooltip comparisons 0.36-0.55 ms (5.7.0:
  0.38-0.55 ms), cached 0.021 ms; memory after login and pruning ~1,120 KB (5.7.0: ~906 KB; +214 KB is
  the reference data kept for your class: distributions, builds, pack rotations). M6's numbers stand
  (20 buff renewals with tooltips: 45 -> 13 ms).
- **Not verifiable offline:** anything only the game shows (rendering, taint in a real UI, other
  addons). In-game checks are listed in DEVELOPMENT.md and in each test build's notes.
- **Version:** 6.0.0 (5.7.1 was never released; its changes are in 6.0.0).

### 6.0.1: data integrity, learning accuracy, benchmark reliability (2026-12-15)

The personal store (`db.personal.specs[key].profiles[name]`, `Scanner/FightRecorder.lua`) changed shape;
everything below is additive, and 6.0.0's saved fights keep working (migrations 5 and 6).

- **Damage and healing apart.** `FR.Shares(t)` splits one table; a fight keeps `ds` (damage split) and
  `hs` (healing split), and each is checked for unusual fights on its own (`outD`, `outH`). The fight's
  weight follows the profile's primary metric (`FR.Primary`: healing when it outweighs damage).
- **All of it over all the time.** `FR.Totals(P)`: damage over `duration`, healing over `healSeconds`
  (the seconds healing was read in; `nil` healing never adds to them). Decayed with the profile.
- **Ring entry (v = 2):** `n, seconds, dps, hps, enemies, conf, outlier, outD, outH, w, ds, hs, level,
  tf/tp` (talent fingerprint and points), `gf/gw` (gear fingerprint and weapons), `cx/boss` (place),
  `c` (counted casts), `d/limit/dH` (how unusual).
- **Builds.** `FR.TalentBuild` hashes every "nodeID:entryID" with rank > 0 (djb2, `FR.Hash`);
  `FR.BuildChange` tells a respec (a point taken away or moved) from leveling (points only added). A
  respec archives the old build's profiles and rotation in `spec.archive` (2 kept) and restores a
  matching one; leveling only marks fights (Insights.History). `FR.GearBuild` hashes slot, item and enchant.
- **Places.** `FR.Where()` (GetInstanceInfo's instance type) at PLAYER_REGEN_DISABLED, a boss when
  ENCOUNTER_START is on: `P.contexts[world|dungeon|raid|boss|pvp|unknown] = { seconds, damage, healing,
  healSeconds, fights }`, decayed like the rest; `FR.ContextTotals(P, kinds)`.
- **Openers.** Casts out of combat are kept 2.5 s (`FR.Prepull`) and merged into the fight's counts
  only for spells in its damage or healing (`FR.MergePrepull`), and only casts after the last fight ended
  (casts in a fight are counted in it; chain pulling keeps its opener).
- **Confidence.** `FR.Confidence` is capped by fight count (`FR.CONFIDENCE_CAP`). Insights rates
  rotation, damage, healing (`I.RotationSureness`, `I.OutputSureness`: standard error of the mean),
  placement and reference (`I.Benchmark().dims`), thresholds as commented constants.
- **Reference.** `ns.TANK_BENCHMARKS["CLASS:Tree:tank"]` (tools/wcl/build.py `tank_numbers`, from the
  raid pull's tanks), `Reference.TankBenchmark`; `Insights.Benchmark` places a tank among tanks only,
  a healer by healing a second, and anyone only on fights like the reference's (`match`: direct,
  contextual, approximate; the band only when direct).
- **Migrations.** 5: `healSeconds` = `duration` on old profiles. 6: `contexts.unknown` holds old
  profiles' totals, so they're never taken for raid bosses. `CheckStore` checks `contexts` and `archive`.

Known limits: a druid's bear and cat fights share one fight log and one Warcraft Logs rotation
("DRUID:Feral Combat"); shamans have no tank numbers (no raid or dungeon log shows one tanking; MODEL_ASSUMPTIONS.md).
