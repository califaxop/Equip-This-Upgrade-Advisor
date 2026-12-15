# Equip This!: testing

## Running the tests

```
cd EquipThisNext && lua5.1 Tests/run.lua
```

Or `python3 tools/run_next_tests.py` (needs `pip install lupa`).

- The runner loads every file in `EquipThisNext.toc`'s order against `Tests/MockAPI.lua`, a stand-in
  client shaped like Forever's documented API. Then it runs the test files.
- `EQT5Tests.lua` also loads the whole released addon (`EquipThis.toc` at the repository root) on the
  same mock.
- It exits 1 on any failure.

`EquipThisNext/` is the engine's source. `tools/next/bundle.py .` copies it into `Engine/` (the
shipped copy, in the sub-namespace `ns.Engine`). Edit `EquipThisNext/`, then bundle; never edit
`Engine/` by hand.

They also run on GitHub: `.github/workflows/tests.yml` on every push and pull request, and the
release workflow runs them before building, so a failing test stops a CurseForge upload. Both also
check that `Engine/` is the bundled `EquipThisNext/`.

### Golden values and layer isolation (6.0 M2)

- `Tests/GoldenTests.lua` checks every spec's (27) base DPS, HPS, TPS and EHP, its rotation source
  and two fixed comparisons (a ring, a two-hander) against `Tests/Golden.lua`, to a millionth.
- When a result is meant to change, rewrite the file with `python3 tools/run_next_tests.py golden`
  and say why in the commit. Never rewrite it to make a failure go away.
- `Tests/IsolationTests.lua`: evaluating never changes the Reference data (Warcraft Logs) or your
  saved data; your own rotation always comes before Warcraft Logs; each rotation has a trail of the
  layers tried; Warcraft Logs numbers are tagged "Warcraft Logs", not "Assumed".

### Context-aware learning (6.0 M3)

- `Tests/LearningTests.lua`: enemy count and its confidence (meter, nameplates); counted casts
  making the rotation (and damage-based rates when a spell ID was hidden); casts counted only in
  combat; the 0.97 fade; unusual fights weighted 0.25 and listed; confidence states; pack fights
  never changing the gear rotation; a respec starting every profile over; the same fights giving
  the same saved data; migration 1 (a 5.7.1 log becomes the single-target profile, once).
- `Tests/Phase3Tests.lua` covers the recorder end to end (a real fight through the events, the
  `/eqn model` text).

### Model Breakdown and confidence (6.0 M4)

- `Tests/InsightsTests.lua`: profiles (nothing yet, single target judged on, packs apart, the context
  unchanged working them out); the model next to your fights per ability (the meter's "Attack" is auto
  attack, a totem isn't the imbue); you next to Warcraft Logs (too few fights, a different setting,
  missing, similar, a possible opportunity only when clearly less and meaningful; never "mistake");
  one confidence (source, sample, completeness; close calls and uncounted effects per item); health;
  the `/eqn model` confidence line.
- `Tests/MBTests.lua` (last test): the DPS page's fights view and profile switch, you and raiders, the
  Overview's confidence and model health, what a stat helps, the tooltip's confidence line.

### Performance (6.0 M6)

- `Tests/PerfTests.lua`: a rescan that changed nothing the evaluation reads keeps the comparisons
  (a buff's timer refreshing); a new buff, a stat change or a forced rescan throw them away; the kept
  result equals one made from scratch. Pack profiles' models are made once per refresh and again
  after the next fight, equal to the direct calculation.
- `Tests/Bench6.lua` (`run_next_tests.py bench`, report in `Tests/bench6_report.txt`): hover cost, buff
  churn, rescans, the recorder over 500 fights, Model Breakdown reads, saved data size, memory.

### Release validation (6.0 M7)

- `Tests/ReleaseTests.lua`: fights under 6 s or with nothing from the meter aren't learned; a gear
  change keeps what was learned; each profile keeps its own fights; migrations run twice change
  nothing; damaged saved data (`personal` a number, a string, damaged specs and profiles) loads,
  evaluates, starts the damaged part over and says so; the layers' boundaries in the source (Reference
  never reads saved data, Personal never reads Warcraft Logs data, nothing below the UI reaches into
  it); every `Compat` call is listed in `Compat.KNOWN`; the slot check works without the global
  `GetInventorySlotInfo` (missing on Forever).
- Upgrading from 5.7.0: `Tests/Fixture570DB.lua` is the saved data 5.7.0's own engine leaves after 12
  fights on the mock (made by running 5.7.0's code, `main` at 8fc7b3b). Loading it runs every
  migration, keeps settings and records, learns the version 2 log again (said once) and learns new fights.
- Regression against 5.7.0: `GoldenTests.lua` run on 5.7.0's code gives the same numbers for 26 of 27
  specs; Enhancement shaman differs by Windfury Totem only (ARCHITECTURE.md, M7).

Passing tests only mean the code does what the mock and the fixtures describe. Whether they match
Forever is what the in-game checks are for (DEVELOPMENT.md, and below).

### Data integrity (6.0.1, `Tests/IntegrityTests.lua` and others)

| Group | What it proves | Where |
|---|---|---|
| A | Damage and healing shares are each over their own table; healing not read is `nil`, not 0; unusual fights checked apart | IntegrityTests |
| B | Damage a second is all damage over all time; weights apply to both damage and seconds | IntegrityTests |
| C | Talent fingerprint, leveling vs respec, archive and restore, 6.0.0's by-name talents | IntegrityTests |
| D | Places (world, dungeon, raid, raid boss), encounter events, per-place totals, direct / contextual / approximate | IntegrityTests |
| E | Gear fingerprint (weapons, trinkets, set pieces), history counts | IntegrityTests |
| F | Confidence caps; rotation, damage, healing, placement and reference ratings; Model Breakdown's "How sure" | IntegrityTests, LearningTests, MBTests |
| G | Openers before a pull, healer placement, `/eqn probe heal` | IntegrityTests, MBTests |
| H | Tank numbers: shape, tanks placed among tanks only, never damage dealers; shamans told they aren't logged as tanks | ReferenceTests, MBTests |
| I | Migrations 5 and 6 (once each), `CheckStore` on the new fields | IntegrityTests |

### In-game checks (6.0.1)

1. `/eqn model` after a world fight, a dungeon fight and a raid boss: "where:" counts each. (GetInstanceInfo and ENCOUNTER_START aren't verified in game before this.)
2. Cast a damage spell, pull within 2.5 s: `/eqn model` says "last fight: 1 cast(s) from the 2.5 s before the pull counted with it". Verified 2026-12-15.
3. On a tank (Defensive Stance, Bear Form, Righteous Fury, or `/eqn role tank`): Model Breakdown's comparison says "tanks of your spec", or for a shaman that Warcraft Logs doesn't list the class as a tank.
4. A healer: `/eqn probe heal` after a fight, next to the meter window's healing and overhealing: does totalAmount leave out overhealing? (Not checked: no healer available.)
5. Model Breakdown, Your fights: lines tagged Observed, Inferred, Warcraft Logs; "How sure" lines.
6. After a respec: Shift on a tooltip says it's relearning for your new talents.
7. `/eqn model`'s "how sure (single target)": rotation, damage, placement, reference with reasons. Verified 2026-12-15 (rotation then reworked to a standard error).

## Fixtures

| Fixture | What |
|---|---|
| `FixtureShaman42.lua` | A real level 42 Enhancement Shaman, from `/eqn dump` (Forever build 71091) |
| `FixtureClass.lua`, `FixtureSpecs.lua` | Every class and spec at level 60 (27 specs), from Warcraft Logs stat profiles |
| `FixtureTalents.lua` | Talent trees |
| `Phase1Tests.lua`'s `tank()` | A level 60 tank vs a level 63 boss: defense 320 (20 over the cap), dodge 10 %, parry 12 %, block 15 % with a shield, 0.4 defense skill per Defense Rating point |

## Coverage (Phase 5)

The engine's pure modules (`Engine/`, `Models/`, `Data/`) are tested offline; the scanners and UI
through the mock client. What each area of the review's list is covered by:

| Area | Tests |
|---|---|
| Stat conversion | EngineTests "the game's own conversions, per point"; "10 attack power adds exactly 10 / 14 x speed" |
| Gear stat application | EngineTests "comparing a ring"; "the swing's flat part"; M4 "stat procs and use effects" |
| Weapon replacement | EngineTests "a one-hander for a two-hander"; "0.3.1: a weapon type you haven't trained"; Phase4 "in a form..." |
| Dual wielding | Phase2 "dual wielding", "off-hand"; Phase5 "a one-hander is offered for both hands", "an off-hand-only weapon" |
| Two-handers | EngineTests "a one-hander for a two-hander"; Phase5 "a two-hander for a one-hander and shield"; EQT5 "an off-hand with a two-hander" |
| Shields | EngineTests "with a shield in your bags"; Phase1 "defense 7, shield or not"; Phase5 "a two-hander for a one-hander and shield" |
| Rings and trinkets | Phase1 "pick", "rings", "the mix picks too"; Phase4 "a worn ring"; Phase5 "trinkets" |
| Set bonuses | EngineTests "set bonuses"; "0.3.1: an active set bonus" |
| Procs | M4 "proc rates", "a proc whose rate the game hides"; Phase2 "item procs that deal spell damage" |
| Talent conversions | EngineTests "talents: Mental Dexterity..."; "Flurry"; Phase3 "a respec" |
| Metric selection (DPS / HPS / threat / EHP) | Phase1 "metric"; EQT5 "the verdict is the engine's own score"; Phase5 every spec's main metric |
| Survival | EngineTests "survivability"; Phase1 defense 1-7 |
| Defense Rating → skill | Phase1 "defense 3" |
| Defense skill in EHP | Phase1 "defense 1", "defense 2" |
| Defense counted once | Phase1 "defense 4"; Phase2 "Increased Defense +4: read once" |
| Profile validation | ProfileTests "Validate: ..." (4 tests) |
| Comparisons | EngineTests, M3 in game (mock); Phase5 every spec with a ring, trinket, chest, two-hander, one-hander, shield, off-hand item and ranged weapon: a sensible status and no NaN or infinite numbers |

Fixtures for every class and spec: `FixtureClass.lua` / `FixtureSpecs.lua` (27 specs at level 60,
from Warcraft Logs stat profiles); a real character: `FixtureShaman42.lua`.

## Regression index (5.3.0)

Every defect confirmed in the review, and its test:

| Phase | Defect | Test |
|---|---|---|
| 1 | Defense from gear counted twice | Phase1 "defense 4" |
| 1 | The sheet's defense applied again | Phase1 "defense 1", "defense 4" |
| 1 | Parry or dodge from defense where the sheet has none | Phase1 "defense 7" |
| 1 | "+N Defense" raised dodge only | Phase1 "defense 3" |
| 1 | Unread defense counted as 0 | Phase1 "defense not on the sheet" |
| 1 | Slot and bag partner picked by damage, verdict by the mix | Phase1 "pick", "rings", "the mix picks too"; EQT5 "the verdict is the engine's own score" |
| 1 | A tank's parts had no threat | Phase1 "threat is built from the same damage parts" |
| 1 | A hunter's ranged weapon "isn't modelled" | Phase1 "a hunter's ranged weapon" |
| 2 | Level difference counted twice in melee miss and dodge | Phase2 "melee table at full skill" |
| 2 | Proc spell damage ignored spell hit | Phase2 "item procs that deal spell damage" |
| 2 | Off-hand used the main hand's hit | Phase2 "off-hand" |
| 2 | Ranged weapon skill ignored | Phase2 "ranged" |
| 2 | "Increased Defense +4" read twice | Phase2 "Increased Defense +4: read once" |
| 2 | Raw "DEFENSE_SKILL" on the tooltip | Phase2 "every stat the engine counts has a name" |
| 2 | Per-spec settings lost after a /reload | EQT5 "settings saved for your spec reach the engine" |
| 2 | Ticking I tank after a comparison kept the cached one | EQT5 "ticking I tank after a comparison" |
| 3 | Earlier levels' fights made learned rates low | Phase3 "a fight from an earlier level" |
| 3 | Multi-target fights inflated area spells | Phase3 "more than one enemy", "the enemy count" |
| 3 | Low auto-attacking fights; the limit then too strict (0.5, 0.3) | Phase3 "a fight with little auto-attacking" |
| 3 | A respec kept the old rates | Phase3 "a respec starts the averages over" |
| 3 | An empty fight log "repaired" away | Phase3 "a log from before 5.3.0" |
| 4 | Druid forms scored on weapon damage and skill | Phase4 "in a form..." (2 tests) |
| 4 | Tanking by stance only half recognized | EQT5 "tanking by stance, form or aura" |
| 4 | A worn ring compared against the other | Phase4 "a worn ring that isn't unique" |
| 4 | Rage and energy named for a shaman | Phase4 "confidence names rage and energy" |

## Phase 1 regression tests (5.3.0, `Tests/Phase1Tests.lua`)

| Test | Checks |
|---|---|
| defense 1, baseline | Miss 5.2, crit 4.8, dodge 9.4, parry 11.4, block 14.4, crushing 15 vs a level 63 boss |
| defense 2, one more point | Miss +0.04, crit −0.04, dodge, parry and block +0.04 each; crushing unchanged over the cap; EHP up |
| defense 3, Defense Rating | 25 rating × 0.4 = 10 skill gives the same outcomes and EHP as 10 skill; "+10 Defense" too |
| defense 4, applied once | Rating leaves the sheet's avoidance alone; 10 points give +0.4 % (not +0.8 %); vs your own level the answer is the sheet's value |
| defense 5, enemy crit | −0.04 % a point, once, never below 0 |
| defense 6, crushing | 15 % at and over the cap, 25 % 5 under it, none against a level 62, none in PvP |
| defense 7, shield or not | No block without a shield and no parry where the sheet has none, even with more defense |
| defense not on the sheet | 5 × level, listed as assumed |
| metric | Tank: threat; healer: healing; else damage; else survival |
| pick | Every option evaluated before choosing; a tank by threat; the slider's mix; ties keep the first |
| rings | Swapping the worn rings between slots, the same ring is replaced |
| the mix picks too | All survival keeps the Stamina ring; all damage keeps the attack power one |
| a hunter's ranged weapon | Modelled (no "isn't modelled" note); a warrior's bow says it isn't, and adds nothing to melee DPS |
| threat parts | Threat built from the same damage parts as DPS, for the option and the baseline; each stat's part has its threat % |
| `/eqn defense` | The table per attacker level and the in-game check |
| 5.3.4 (EQT5Tests) | Gear changed but not read yet (combat): "your gear changed", not a comparison with the old gear; compared again once read |
| 5.3.5 (EQT5Tests) | A metric an item moves under 1 % (`Bridge.SAME`) isn't shown; none moving 1 %: no numbers line |
| 5.3.4 (EQT5Tests) | A verdict under `Bridge.SAME` (0.2 % since 5.7.1) reads Sidegrade |
| 5.7.1 (EQT5Tests) | The tooltip leads with the verdict, then one line per number the build counts with its 2 biggest stats; the rest (every number, the mix, enchants) on Shift; each engine note once |
| 5.7.1 (Phase3Tests) | A pack the meter lists as one enemy is left out (enemies counted from nameplates: hits, threat, friendly plates, reused tokens); a version 2 log and its rotation are learned again, once |
| 5.3.3 (EQT5Tests) | Resurrection Sickness: the tooltip line, low confidence, /eqt model; gone after UNIT_AURA once it wears off |
| 5.3.2 (EQT5Tests) | While learning, each fight's chat line: "1 of 10", or why it wasn't counted; quiet once learned |
| 5.3.2 (EQT5Tests) | Retrain asks first, then forgets this spec's rotation, fight log and measurements (not other specs'); learning again shows 0 of 10 |
| 5.3.1 (EQT5Tests) | The welcome: the window once per character for new and updated installs, the chat line after "Don't show this again"; learning's progress and the one "learned" line |
| 5.3 (EQT5Tests) | The tooltip's verdict is the engine's own score: a tank's threat and EHP, mixed by the synced slider |

Run against 5.2.0's code, 12 of these 16 fail. The 4 that pass check mechanics that were already
right on their own: defense 2, 5 and 6, and the ring swap.

## Phase 2 regression tests (5.3.0, `Tests/Phase2Tests.lua`)

| Test | Checks |
|---|---|
| melee table at full skill | Miss 5.0 / 5.2 / 5.4 / 9.0 and dodge 5.0 / 5.5 / 6.0 / 6.5 vs +0..3 (Forever's tables), for auto and special attacks: the level difference counted once |
| weapon skill under or over | ±0.04 % miss and dodge a point from full skill |
| crit vs higher levels | −0.04 % a point of defense over your skill (assumed; pinned so a change is deliberate) |
| dual wielding | +19 % for auto attacks, none for special attacks |
| off-hand | Its own hit from `GetOffhandHitModifier`, moved by hit gear like the main hand's |
| item procs | Spell damage procs miss on the spell table with your spell hit, at least 1 % |
| ranged | The ranged weapon's skill moves miss and dodge; unread skill adds nothing |
| spells | 4 / 5 / 6 / 17 % less spell hit, at least 1 %; crits 150 % |
| assumptions | Shown for the character they touch (a tank's parry and threat, a healer's overhealing...), on the comparison |

Run against the code before Phase 2, 6 of these 9 fail. The 3 that pass pin formulas kept as they
were: crit vs higher levels, the dual-wield penalty, the spell table.

## Phase 3 regression tests (5.3.0, `Tests/Phase3Tests.lua`)

| Test | Checks |
|---|---|
| earlier levels | 6 fights with a weaker character, 7 with a stronger one, played the same: the learned rates are the ones played |
| more than one enemy | Left out and counted; one enemy is learned from |
| enemy count | Read from the meter; none listed or a hidden value is unknown (nil), never one; unknown fights are learned from and counted |
| low uptime | A melee fight reading 10 %, or no auto attacks, is left out; 20 % is kept; the readings are kept for `/eqn model`; a caster never is |
| respec | A talent with fewer points starts over and keeps the old rotation; a point added (leveling) or talents not read doesn't |
| old log | A log from before 5.3.0 is replaced and its rotation kept; a log with every fight left out isn't "repaired" away |
| a real fight | Through the meter and combat events; `/eqn model` shows the counts |
| target armor | Not modelled: with armor 0, 30 or 45 %, the learned rotation gives each part your fights' share of damage |

Run against the code before Phase 3, the first 7 fail. The armor test pins behaviour that was
already right.

## Phase 4 regression tests (5.3.0, `Tests/Phase4Tests.lua`, `EQT5Tests.lua`)

| Test | Checks |
|---|---|
| druid forms | Cat, Bear and Dire Bear Form are forms; Moonkin isn't; a Feral druid out of form is taken to be in one; only druids |
| weapon damage in a form | A staff with twice the damage and no stats: 0 %; with Strength: up. A shaman's weapon damage still counts |
| Feral Combat skill | Read when there; else 5 × level, said; a weapon swap keeps it |
| out of form | A Restoration druid's weapon counts as for anyone |
| not modelled, said | Pets (hunter, warlock), poisons (rogue), a paladin's missing spells (not for Holy) |
| a worn ring | Not unique, worn: Equipped; another ring is still compared |
| rage and energy | Named for warriors and rogues, not a shaman |
| tanking by stance (EQT5Tests) | Defensive Stance in any spec: a tank's mix (0.5 leveling), "(tanking)" in the label; off again without it |

Run against the code before Phase 4, 6 of these 8 fail. "Out of form" and "not modelled, said"
were checked against the new code only (the second is new behaviour).

## Phase 5 tests (5.3.0, `Tests/Phase5Tests.lua`)

| Test | Checks |
|---|---|
| dual wielding, both hands | A one-hander is offered for each hand; the main hand gains more and is chosen |
| off-hand-only weapon | Can't use without dual wielding; usable with it |
| two-hander for one-hander and shield | Both removed; EHP down (block, armor and Stamina gone), DPS up |
| trinkets | The weaker for your metric is replaced (damage vs all survival); a worn one says Equipped |
| every spec, every kind of item (27 tests) | The main metric (Protection: threat, healers: healing, else damage); 8 kinds of item each give a sensible status and finite numbers |

These cover gaps rather than defects: all pass on the code before Phase 5 too.

## In-game checks (5.3.0)

1. `/eqn defense`. The miss, crit and crushing lines should match the game's own Defense tooltip
   (character sheet, hover Defense) for each attacker level.
   **Done in 5.3.0's test:** the tooltip's crit (5.60 % vs +3), crit and crushing damage, crushing
   from +3 only, and 440 vs raid bosses all match.
2. Note the sheet's Dodge. Put on an item with Defense and no Agility or dodge, then `/eqn scan` and
   `/eqn defense`. The sheet's dodge should change by 0.04 % per Defense point. If it doesn't,
   the assumption in MODEL_ASSUMPTIONS.md ("Defense") is wrong for Forever.
   **Done in 5.3.0's test:** +4 Defense moved dodge, parry and block by +0.16 % each.
3. As a tank (or with "I tank" ticked), hover a ring. The verdict and the slot it says it replaces
   should both follow threat and the slider.
4. `/eqn target 3` then `/eqn model`: vs a +3 target at full weapon skill, miss is 9.0 % less your
   hit (4.0 % with Forever's 5 %) and dodge 6.5 %. Shift on a tooltip shows "Assumed: ..." with what
   the model assumes for you.
5. Fight a pack (two or more enemies), then a single enemy, with learning on. `/eqn model`'s
   "fights learned from" line should say 1 left out "with more than one enemy", and "enemies
   unread: 0". If unread goes up instead, Forever doesn't give the enemy count
   (API_COMPATIBILITY.md).
   **Done in 5.3.0's test:** a pack left out "with more than one enemy", a single enemy learned
   from, enemies unread 0. Of 23 fights: 13 learned from, 4 with more than one enemy, enemies
   unread 0; normal fights read 38-75 % auto-attacking, one at 13 % left out; the area spells
   (Chain Lightning, Fire Nova, Magma Totem) gone from the learned rotation.
6. (A druid) In Cat Form, `/eqn model` should say "Cat and Bear Form: a weapon's damage and speed
   don't count". Note the sheet's damage, swap to a weapon with different damage and no Strength
   or Agility, and look again in Cat Form: if the damage changes, the inferred rule is wrong for
   Forever.
7. (A warrior) In Defensive Stance with "I tank" unticked: the box shows ticked and greyed, and the
   tooltip's verdict is in threat.
8. Hover a worn ring that isn't unique: "Equipped". Another ring still compares; Shift's confidence
   line names rage or energy only for warriors, rogues and druids.
   **Done in 5.3.0's test** (Enhancement shaman): Determined Band says Equipped; Ring of Defense
   compares vs Knucklebone Ring; the confidence line reads "talents that change spells aren't
   counted". Checks 6 and 7 not done (no druid or warrior).
