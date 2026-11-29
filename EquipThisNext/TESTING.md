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

Passing tests only mean the code does what the mock and the fixtures describe. Whether they match
Forever is what the in-game checks are for (DEVELOPMENT.md, and below).

## Fixtures

| Fixture | What |
|---|---|
| `FixtureShaman42.lua` | A real level 42 Enhancement Shaman, from `/eqn dump` (Forever build 71091) |
| `FixtureClass.lua`, `FixtureSpecs.lua` | Every class and spec at level 60 (27 specs), from Warcraft Logs stat profiles |
| `FixtureTalents.lua` | Talent trees |
| `Phase1Tests.lua`'s `tank()` | A level 60 tank vs a level 63 boss: defense 320 (20 over the cap), dodge 10 %, parry 12 %, block 15 % with a shield, 0.4 defense skill per Defense Rating point |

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
| earlier levels | 5 fights with a weaker character, 6 with a stronger one, played the same: the learned rates are the ones played |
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
