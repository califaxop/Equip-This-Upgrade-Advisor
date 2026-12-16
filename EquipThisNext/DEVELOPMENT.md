# Equip This! Next: development notes

The rebuild of Equip This!'s item evaluation: from fixed stat weights to modelled performance
(DPS, healing, tanking, PvP) of the character as it is. Built in milestones; each one is tested in
the WoW: Forever client before the next starts.

It's developed as a separate addon, **EquipThisNext** (own folder, own saved data, `/eqt`), so it
runs alongside the released Equip This! without touching it, on the `next-foundation` branch
(the weekly release only ships `release-*` branches).

## Status

| Milestone | State |
|---|---|
| 1. Foundation: compatibility layer, scanners, diagnostics | **done: 0.1.3 validated in game (level 42 Shaman, build 71091)** |
| 2. Basic evaluation | **done: validated in game (0.2.1; the tooltip %s look right to the tester)** |
| 3. Complete gear evaluation | **done: validated in game (0.3.0-0.3.3)** |
| 4. Simulation (DPS, healing, tanking, PvP) | **4a: melee DPS with abilities, imbues, procs: 0.4.0 read right in game; 0.4.1 measured in game (Windfury agrees); 0.4.2 fixes the meter's "Attack" and untrained worn weapons**; **4b: spells, learned rotation, HPS: 0.5.0 matched new fights in game; 0.5.1 school spell damage, spell penetration**; **4c: threat and PvP: 0.6.0 checked in game (threat on a tank still to check)** |
| 5. All classes and builds | **0.7.0: every class and spec offline (27 specs), default rotations from Warcraft Logs, hunters' ranged model: offline tests pass (106); no other-class characters to test in game** |
| 6. Optimization and validation | **0.8.0: benchmark, memory, mana model: offline tests pass (111), waiting for the in-game check** |

## Talent data (6.0.1 talent audit)

`Data/TalentMods.lua` is generated: `python3 tools/next/build_talents.py <build> [csv folder]` reads
Forever's TraitNodeEntry, TraitDefinition, TraitNode, TraitNodeXTraitNodeEntry,
TraitDefinitionEffectPoints, CurvePoint, SpellEffect, SpellClassOptions, SkillLineAbility, SpellMisc,
SpellDuration, SpellAuraOptions and SpellName (wago.tools, product wowf) and writes every passive talent's % damage, % periodic and
crit damage bonus, the spells each reaches, and its value at each rank (plus Flurry's rank values).
Run it again for a new client build; never edit the file by hand. What it means for the model:
MODEL_ASSUMPTIONS.md, "Talents: damage, healing and crit damage".
It also writes `TEMP` (6.0.1): buffs and debuffs that change spells' numbers for a while (SpellMisc
duration via SpellDuration, SpellAuraOptions charges), which the ability scanner reads around; other
classes' are dropped at login (AbilityInterpreter.PruneToClass). MODEL_ASSUMPTIONS.md, "Buffs in your
spells' tooltips".

## Layout

```
EquipThisNext/
  EquipThisNext.toc
  Core/        Bootstrap (namespace, safe calls), Events (one frame, debounce), Database (saved data), Cache (per-kind stores, fingerprints)
  API/         Compatibility (the only code that calls the game), Item, Equipment, Character, Talent, Aura, Spell
  Data/        StatDefinitions (item stat keys -> engine stats, ratings), Talents (what talents do to stats), ItemEffects (tooltip lines: stats vs effects)
  Engine/      CharacterProfile, TalentInterpreter, StatEngine, Models/Melee, Models/Survival, Evaluator (all pure Lua)
  Scanner/     Stat, Equipment, Talent, Buff, Spell, Calc scanners; CharacterScanner (builds ns.profile, event-driven)
  UI/          Tooltip (comparison on item tooltips), Diagnostics (/eqt)
  Tests/       MockAPI (a stand-in client), run.lua (runner), Cache/Compat/Profile/Scanner tests
```

Changes from the proposed structure, and why:
- `API/AuraAPI.lua` and `API/SpellAPI.lua` were added: buffs and the spellbook need API calls too, and
  all API calls live under `API/`.
- `Scanner/SpellScanner.lua` was added for learned spells and ranks.
- `Profiles/`, `Data/`, most of `Engine/` and the rest of `UI/` come with the milestones that need them,
  so there are no empty placeholder files.
- The engine is pure Lua and never calls the game. Scanners turn game data into the
  `CharacterProfile` (`Engine/CharacterProfile.lua` documents its shape), and the engine reads only that.

## Rules the code follows

- **Every game call goes through `Compat.Call`.** It looks the function up by name and calls it in
  `pcall`. Missing functions and errors come back as values, never as thrown errors.
- **Secret values never leave `Compat`.** Values the game hides are replaced by `Compat.SECRET`, so no
  other code ever holds one.
- **An item that hasn't loaded is never "zero stats".** It's recorded as `loaded = false` with
  `stats = nil`, its data is requested, and the equipment is rescanned when `ITEM_DATA_LOAD_RESULT` or
  `GET_ITEM_INFO_RECEIVED` arrives. `CharacterProfile.Validate` rejects a profile that breaks this.
- **Nothing is scanned in combat.** Changes are queued and read when combat ends. If the game hides
  stats (stats restricted), the last readable set is kept, marked `stale`, and read again as soon as
  it's allowed.
- **Talents are collected raw.** Node, entry, definition, spell, rank and max rank are kept; what
  they mean is left to the talent interpreter in milestone 2.

## API findings (Forever 1.60.1 build 71091)

Sources:
- **docs:** Blizzard's generated API documentation in the Forever UI source (`Gethe/wow-ui-source`,
  branch `forever`, commit for 1.60.1 (71091), `Blizzard_APIDocumentationGenerated`).
- **ui:** called by Blizzard's own Forever UI code (mostly `Blizzard_UIPanels_Game/Camelot`).
- **eqt:** used by the released Equip This! and working for players.

`/eqt api` shows each one's source and what happened when it was called in your client.
`Compat.KNOWN` is the full list.

### Verified, used as documented
- **Identity:** `UnitClass`, `UnitRace`, `UnitLevel`, `UnitName`, `UnitGUID`, `UnitSex`,
  `UnitEffectiveLevel`, `GetRealmName`, `GetBuildInfo`, `GetLocale`, `UnitAffectingCombat`,
  `C_SpecializationInfo.GetSpecialization`.
- **Character sheet** (all documented `SecretWhenUnitStatsRestricted`): `UnitStat`, `UnitArmor`,
  `UnitAttackPower`, `UnitRangedAttackPower`, `UnitDamage`, `UnitRangedDamage`, `UnitAttackSpeed`,
  `UnitHealthMax`, `UnitPowerType`, `UnitResistance`, `UnitDefenseSkill`, `UnitSpellHaste`,
  `GetCritChance`, `GetRangedCritChance`, `GetSpellCritChance`, `GetHitModifier`,
  `GetSpellHitModifier`, `GetRangedHitModifier`, `GetOffhandHitModifier`, `GetCombatRating`,
  `GetCombatRatingBonus`, `GetExpertise`, `GetHaste`, `GetMeleeHaste`, `GetRangedHaste`,
  `GetSpellBonusDamage(school)`, `GetSpellBonusHealing`, `GetManaRegen`, `GetSpellPenetration`,
  `GetArmorPenetration`, `GetDodgeChance`, `GetParryChance`, `GetBlockChance`, `GetShieldBlock`,
  `GetGlancingBlowChance`, `CanDualWield`.
- **The game's own stat conversions:** `GetCritChanceFromStat(stat, value)`,
  `GetSpellCritChanceFromStat`, `GetAttackPowerForStat`, `GetRangedAttackPowerForStat`,
  `GetDodgeChanceFromAttribute`, `UnitHPPerStamina`, `GetManaRegenFromSpirit`,
  `GetHealthRegenFromSpirit`. Forever's paper doll uses these to explain each stat. Milestone 2 can
  take its stat conversions (agility to crit, strength to attack power and so on) for the player's
  own class and level straight from the client instead of from tables.
- **Secrecy:** `C_Secrets.ShouldUnitStatsBeSecret`, `C_Secrets.ShouldAurasBeSecret`.
- **Items:** `C_Item.GetItemInfo` (16th return is `setID`), `GetItemInfoInstant`, `GetItemStats`,
  `IsItemDataCachedByID`, `RequestLoadItemDataByID`, `GetItemSetInfo`, `GetItemNumSockets`,
  `GetItemGem`, `GetWeaponEnchantInfo(Enum.WeaponSlot)` (returns a list of
  `{ enchantType, timeLeft, charges, enchantID, enchantIconID }`), `GetItemSpell`,
  `C_PlayerInfo.CanUseItem`.
- **Equipment (ui):** `GetInventoryItemLink`, `GetInventoryItemID`. These aren't in the generated
  docs, but Blizzard's Forever paper doll (`Camelot/PaperDollFrame.lua`) calls them. The slot check
  uses `C_PaperDollInfo.GetInventorySlotInfo` (in the docs; the paper doll calls it): the global
  `GetInventorySlotInfo` is missing on Forever (every slot "missing" in `/eqt status`, 2026-11-27).
  Verified in Forever with `C_PaperDollInfo.GetInventorySlotInfo`: "all 17 match" (test26, 2026-12-15).
- **Talents:** `C_ClassTalents.GetActiveConfigID`, `C_Traits.GetConfigInfo` (`treeIDs`),
  `GetTreeNodes(treeID)`, `GetNodeInfo` (`currentRank`, `ranksPurchased`, `maxRanks`,
  `activeEntry {entryID, rank}`, `entryIDs`, `groupIDs`), `GetEntryInfo` (`definitionID`,
  `maxRanks`), `GetDefinitionInfo` (`spellID`, `overrideName`).
- **Spells:** `C_Spell.GetSpellName`, `C_SpellBook.GetNumSpellBookSkillLines`,
  `GetSpellBookSkillLineInfo` (`itemIndexOffset`, `numSpellBookItems`, `shouldHide`),
  `GetSpellBookItemInfo(index, bank)` (`spellID`, `name`, `subName`, `isPassive`).
- **Auras:** `C_UnitAuras.GetAuraDataByIndex` (hidden while auras are restricted).
- **Weapon skill:** `C_SkillInfo.GetSkillLineInfoByID(skillLine)`, with Blizzard's weapon-subclass to
  skill-line map copied from `PaperDollFrameStats.lua`.
- **Events:** `PLAYER_LOGIN`, `PLAYER_ENTERING_WORLD`, `PLAYER_EQUIPMENT_CHANGED`,
  `ITEM_DATA_LOAD_RESULT`, `GET_ITEM_INFO_RECEIVED`, `TRAIT_CONFIG_UPDATED`,
  `ACTIVE_COMBAT_CONFIG_CHANGED`, `PLAYER_TALENT_UPDATE`, `CHARACTER_POINTS_CHANGED`,
  `PLAYER_LEVEL_UP`, `UNIT_STATS`, `UNIT_RESISTANCES`, `UNIT_ATTACK_POWER`, `UNIT_MAXHEALTH`,
  `COMBAT_RATING_UPDATE`, `PLAYER_DAMAGE_DONE_MODS`, `UNIT_AURA`, `SPELLS_CHANGED`,
  `PLAYER_REGEN_ENABLED`.

### Corrections found while verifying
- **`UnitDefense` is not a function on Forever.** It's only the name of an event (`UNIT_DEFENSE`).
  The defense skill is `UnitDefenseSkill(unit)` → `base, modifier`. The released Equip This! calls
  `UnitDefense`, so its defense silently falls back to 5 × level. It needs fixing in Equip This! too.
- **`IsPlayerSpell` is in neither the docs nor Blizzard's Forever UI.** Use
  `C_SpellBook.IsSpellKnown`.
- **The old talent API is gone:** `GetTalentTabInfo`, `GetNumTalentTabs` and `GetTalentInfo` aren't
  in the docs or used by Blizzard's Forever UI. Only the trait system above is used.
- **`InCombatLockdown`** isn't in the generated docs, but Blizzard's Forever UI calls it. The addon
  uses `UnitAffectingCombat("player")` first.

### Needs the in-game test
- **Talent trees:** `C_Traits.GetGroupDisplayInfoByTreeID(treeID)` → `{ groupID, displayName,
  orderIndex }` names the three trees. Its shape comes from the released Equip This!'s code, not from
  the docs. Whether each node's `groupIDs[1]` is its tree is assumed. Check with `/eqt talents`.
- **Power:** `UnitPowerMax` is not read: on Forever the player's mana is hidden from addons even out
  of combat (seen by Proc This!).
- **`GetSpellCritChance`:** the docs show no school argument on Forever. Check that it returns a
  value.
- **Combat rating constants:** the `CR_*` constants are read from the game's globals, and any that
  are missing are reported. `CR_ARMOR_PENETRATION` may not exist.
- **Spellbook:** `C_SpellBook.GetSpellBookItemInfo` reads the player bank via
  `Enum.SpellBookSpellBank.Player`.
- **Spec index:** what `C_SpecializationInfo.GetSpecialization()` returns on Forever (3-tree
  talents) is unknown. It's recorded only.


## Engineering review, Phase 2: model accuracy (Equip This! 5.3.0)

Every formula in the models is classified in MODEL_ASSUMPTIONS.md (verified in Forever, documented
by Forever's UI, generated, inferred, assumed).

Findings in Forever's UI code:
- Forever's client loads two definitions of some constants. The later file's wins:
  `BASE_ENEMY_DODGE_CHANCE` 5 / 5.5 / 6 / 6.5, and `ATTACK_POWER_MAGIC_NUMBER` 14.
- `Camelot/PaperDollFrame.lua` carries retail's "Task 67449" tables (no hit on items, lower miss and
  dodge for everyone). They're replaced on load and don't apply.
- Every character reads +5 % hit in all categories (a level 42 Shaman with no hit gear or talents),
  apparently Forever's own. It comes from the game's API, so it's counted.

Confirmed defects, fixed (regression tests in `Tests/Phase2Tests.lua`):
1. **The level difference counted twice in the melee table.**
   - Was: Forever's miss and dodge tables are indexed by level difference at full skill, and the
     model added 0.04 % a point of the whole gap to the target's defense on top. That's +0.6 % miss
     and +0.6 % dodge vs a +3 boss, for auto and special attacks.
   - Now: only your skill under or over full (5 × level) moves them.
2. **Item proc spell damage ignored spell hit.**
   - Was: it missed on Classic's table with no hit. Vs a +3 boss that's 17 % instead of 12 % with
     Forever's +5 %, undervaluing proc weapons.
   - Now: the spell model's miss (with hit, at least 1 %).
3. **The off-hand used the main hand's hit.** Now `GetOffhandHitModifier` (+ hit rating), read
   apart as Forever's paper doll does.
4. **The ranged table ignored the ranged weapon's skill.** Now it moves miss and dodge as in melee.

Found in the in-game test of Phase 2 (fixed, with regression tests):
5. **"Increased Defense +4" counted twice.** Forever's stat table has it as 4 Defense Rating, and
   the tooltip text reader added +4 Defense again, because its "already in the stat table" list
   had no Defense. Every Defense item counted double. Now it's read once.
6. **A raw key on the tooltip ("DEFENSE_SKILL").** Every stat the engine counts now has a name; a
   test fails if one doesn't.
7. **Settings saved for your spec were lost after a /reload.**
   - Was: "I tank" and the slider are kept per spec. At login they were pushed to the engine
     before it had read your talents, so the spec was unknown and the engine worked with "not a
     tank" and the default mix, while the tooltip's label read the real ones.
   - Now: the bridge pushes them each time the engine builds its context (`ns.BeforeContext`).

Confidence made visible:
- `Evaluator.Assumptions(ctx)` lists the assumptions that touch this character: crit vs higher
  levels, off-hand damage, a tank's parry and ability threat, normalized speeds, spell crits and
  resists, overhealing.
- They show on Shift ("Assumed: ...") and in `/eqt model`.
- Glancing blows falling back to Classic's formula now lowers confidence and says so.

Investigated, kept (each classified, and shown where it matters):
- Crit vs higher levels: Classic's 0.04 a point, against CMaNGOS's 0.2 vs NPCs; nothing documents
  Forever's.
- Special attacks: one roll.
- Off-hand at half damage.
- Normalized ability speeds.
- No partial resists.
- No overhealing.
- Modifiers multiplying.

## Engineering review, Phase 1: evaluation correctness (Equip This! 5.3.0)

Docs: MODEL_ASSUMPTIONS.md (sources and confidence; "Defense"), TESTING.md (tests and in-game
checks), API_COMPATIBILITY.md (the functions this relies on).

Confirmed defects, fixed (each with a regression test in `Tests/Phase1Tests.lua`):
1. **Defense counted twice from gear.**
   - Was: `StatEngine.Apply` added 0.04 % dodge, parry and block per point, and
     `SurvivalModel.EHP` added another 0.04 % through the defense gap.
   - Now: `StatEngine` changes only `state.defense`; the survival model applies it once.
2. **The defense already in the sheet applied again.**
   - Was: the sheet's dodge, parry and block include `(D − 5L) × 0.04` (CMaNGOS Classic), and the
     model added `(D − 5a) × 0.04` on top. A tank at 320 defense got +0.8 % of each.
   - Now: sheet + 0.04 × (defense change since the sheet) − 0.2 × level difference
     (`SurvivalModel.Avoidance`).
3. **Phantom avoidance.** Was: with no parry (sheet 0), defense over the attacker's skill gave
   parry; same for dodge. Now: 0 on the sheet stays 0.
4. **"+N Defense" raised dodge only.** Was: dodge, not parry or block, unlike Defense Rating. Now:
   both are defense skill, applied once.
5. **Defense not readable became 0.**
   - Was: every hit counted as a crit and crushing blow.
   - Now: 5 × level, listed as assumed.
6. **The best option was picked by one metric, shown by another.**
   - Was: the engine chose slots and bag partners by damage (or healing). The verdict showed threat
     for tanks, mixed with survival by the slider.
   - Now: one metric (`Evaluator.MainMetric`: tank → threat) and one score (`Evaluator.Score`, the
     slider's mix, synced by `Bridge.Sync` as `mix`) for both, through `Evaluator.PickBest`.
7. **Stat parts had no threat.** A tank's "where the numbers come from" fell back to EHP only. Now
   each part has its threat %.
8. **Hunters' ranged weapons said "isn't modelled".** It lowered confidence though the ranged model
   counts them. Now the note is for other classes only.

Checked, no defect found:
- Crushing's defense cap: Forever's paper doll caps defense at 5 × level for crushing only (miss
  and crit use all of it); the model matched.
- Miss and crit per point: they matched.
- Every option is evaluated before one is chosen: rings, trinkets, one-handers in either hand,
  two-handers, off-hands, shields, bag partners.
- Set bonuses per option.
- A non-hunter's ranged weapon adds nothing to melee DPS.
- Threat is built from the same damage parts as DPS.

Suspected, not changed (for later phases):
- A one-hander replacing a two-hander is always paired with the best bag off-hand, never compared
  with leaving the off-hand empty.
- A tank found only by a threat stance or aura gets threat as its metric but its build's non-tank
  survival share (MODEL_ASSUMPTIONS.md, exceptions).

`/eqt defense` (new) shows defense's effects per attacker level and how to check in game that the
sheet includes defense (the one inferred step).

## Milestone 6: optimization and accuracy (0.8.0)

**Benchmark** (Tests/Bench.lua: `python tools/run_next_tests.py bench`; in game `/eqt bench`):
| | per spec (9 specs, level-60 test characters) |
|---|---|
| baseline (character, rotation, models) | 0.07-0.15 ms |
| a ring compared (both ring slots, 12 model runs) | 0.31-0.58 ms |
| a two-hander compared | 0.09-0.17 ms |
| PvP numbers on top | under 0.1 ms |
Tooltips are cached per item until your gear, stats or talents change, so this is per new item.
Memory: 1.2 MB of Lua memory loaded, 727 KB of it Forever's tables (Data/Generated.lua: spells of
every class 615 KB). Now pruned to your class at login: 512 KB freed (about 0.7 MB in use).

**Mana** (accuracy: healers and casters valued Intellect, Spirit and MP5 at nothing): over a fight
(180 s by default, assumed; `/eqt fight <seconds>`), you can spend your mana pool / its length plus
your regen while casting; a rotation that costs more is cast that much less, so Intellect (15 mana
a point: MANA_PER_INTELLECT in Forever's paper doll code), Spirit (GetManaRegenFromSpirit per point,
times the share kept while casting) and MP5 (/5 a second) count when mana runs short, and a longer
fight moves value from the pool (Intellect) to regen (MP5, Spirit). Mana costs from the spell's
tooltip, else Forever's SpellPower table. Pool from UnitPowerMax (mana); regen from GetManaRegen
(per second, as Forever's paper doll treats it). Not applied to a rotation measured in your own
fights (you cast that much there, with regen and drinking between fights), nor to procs (Lightning
Shield's orbs).

In game (0.8.0, level 42 shaman, 17 items): baseline 0.82 ms, 0.24 ms a comparison, slowest 1.76
ms. Memory 4403 KB by the game's meter: far above the offline 0.7 MB. The meter counts garbage
not yet collected (the benchmark itself makes plenty), the saved data (dump snapshots, measurements)
and the caches, which had no limit (every item hovered all session). 0.8.1: caches capped (400 items,
300 comparisons); `/eqt bench` shows memory before and after a garbage collection and what the saved
data holds; `/eqt dump clear` removes snapshots.

Still not counted: talents that change spell or ability damage (measurements absorb them), Forever's
spell miss and crit multiplier (Classic's assumed), pets.

In-game check (0.8.0):
1. `/eqt bench`: comparison times and memory.
2. `/eqt model`: unchanged for your shaman (your measured rotation isn't mana-limited).
3. A healer or caster, if you ever have one: `/eqt model` shows the mana line; Intellect and MP5 on
   tooltips.

## Milestone 5: all classes (0.7.0)

Without characters of the other classes to test with, milestone 5 is done offline, against real
data, in three parts:

**Physical abilities from their share of the damage** (Evaluator.PhysicalScale, LearnRotation).
Forever's tables describe warrior, rogue, druid and hunter abilities many ways (weapon %, normalized
weapon damage, weapon damage + a bonus, attack-power scripts kept on the server: Bloodthirst,
Execute), so they aren't modelled one by one. An ability's damage share (from your `/eqt measure`,
or the logs) is its value now, and it moves with gear like a special attack: (weapon DPS + attack
power / 14) x the normalized speed (TBC's constants, which Forever's "normalized" abilities use:
2H 3.3, dagger 1.7, else 2.4, ranged 2.8) x (hit + 2 x crit). Rage, energy and combo points are in
the measured rates already (they come from real play). Abilities in Data/Generated.lua `physical`
(by name and class) are recognised; physical-school spells are kept out of the spell model (their
"coefficient 1" is the weapon / attack power, not spell power).

**Pets, totems and summons** (6.0.1): Blizzard's meter lists their damage under you with each entry's
`creatureName`; MeterAPI.MySpells keeps those apart (`summons`, by the creature's name), and
Data/Generated.lua `summons` (build_data.py: spells named "Attack" that a class spell's tooltip points
to, i.e. Searing Totem's) covers entries with no name. `/eqt probe meter` shows each entry in game.

**Hunters' ranged model** (Engine/Models/Ranged.lua): Auto Shot from the sheet's ranged damage and
speed (UnitRangedDamage), ranged attack power and crit, moved by gear and a ranged weapon change;
ranged abilities (Multi-Shot...) as physical parts scaling with the ranged weapon. Agility's ranged
crit per point is taken as melee's, and "Attack Power" gear as counting for ranged (both assumed).

**Default rotations from Warcraft Logs** (Data/Rotations.lua, tools/wcl/build_forever.py, which
calls build_rotations.py): 5.7.0 uses WoW: Forever's own raids, from forever.warcraftlogs.com's API
(The Barrow Deeps, Hyjal Summit, Onyxia's Lair; recent public kills, one per report per boss): every
player's damage and healing per ability, kept to their class's own abilities plus auto attacks /
Auto Shot, shares averaged per spec; healers' from effective healing (overhealing left out), and
each healing spec's overheal share (`overheal`) shown in the assumptions. Specs those logs don't have
yet keep the last Classic Era build (tools/wcl/data/rotations_classic.lua, marked `classic = true`,
said in game). A spec without its own logs borrows its class's logged spec of the same kind (melee /
ranged / caster / healer), taking only abilities in your spellbook; else the assumption. With an
anchor (auto attack / Auto Shot), a spell is never counted as cast more often than the logs' casts
a minute (5.7.0: Forever's Serpent Sting and an Enhancement shaman's Lightning Bolt hit 2-6x harder
than Blizzard's spell data says, which made too many casts and overvalued spell damage); seals are
left uncapped (their damage comes from hits). Your own `/eqt measure` always replaces it.

The same pull gives Raid at 60 (RaidData.lua: the magic share of the damage that hits tanks and
everyone else, its schools, and the hardest-hitting enemy's median raw swing on the tanks, from
melee events' unmitigatedAmount, the swing before armor and before any crit or crushing multiplier;
a tank's dodged, parried and missed swings counted back in) and the common builds per spec
(Data/Builds.lua: talents at least half of a spec's raiders take, the enchant most of them use per
slot; shown on Model Breakdown's Overview, changing no number). Averages only: no player, guild or
report names.

**The Warcraft Logs pipeline** (6.0 M5, tools/wcl/; see tools/wcl/README.md): `pull.py` pulls
(raid kills; dungeon pulls with enemy counts) into a folder outside the repository,
`build.py` runs build_forever.py and writes Data/Benchmarks.lua (dataset metadata, damage/healing
distributions P25-P90 with sample sizes, pack-fight rotations, weapon setups, common items, set
bonuses). Raw pulls hold player names and are never committed; the token is read from a file named by
`WCL_TOKEN_FILE` and never printed. In game, every reference table is cut to your class at login
(`Reference.Prune`).

Also: spells that share a cooldown (Forever's shocks, category 19, 6 s) are one slot in an assumed
rotation (only the best of them).

**Test characters for all 27 specs** (Tests/FixtureClass.lua, ClassTests): each spec's median
primary stats from the logged players; the rest of the sheet made up with Classic's conversions and
typical gear (test-only: the addon reads the real sheet). Checks per spec: it evaluates, DPS or HPS
> 0, a ring compares, and the stat values point the right way (warriors and rogues: Strength and AP,
no spell damage; hunters: Agility over Strength; casters: spell damage, no AP or Strength; healers:
healing). The model's split per spec is written to Tests/class_report.txt, e.g.
  WARRIOR Fury (logs): auto attack 38%, Heroic Strike 24%, Bloodthirst 16%, Execute 13%
  MAGE Frost (logs): Frostbolt 96%
  HUNTER Marksmanship (logs): Auto Shot 71%, Multi-Shot 27%, Serpent Sting 2%
  PRIEST Holy (logs): Flash Heal 41%, Heal 18%, Prayer of Healing 17%, Renew 16%

Known gaps: specs with no logged players and no same-kind sibling (Paladin Retribution and
Protection, Shaman Enhancement and Elemental, Druid Balance, Priest Shadow) use the assumed rotation
until measured; a borrowed rotation lacks the spec's own key ability (Arms borrows Fury's, without
Mortal Strike); pets aren't counted; talents that change damage aren't counted (measurements absorb
them).

## Milestone 4: performance models (in parts)

Milestone 4 is four separate models (DPS, healing, tanking, PvP). It's built and tested in game in
parts, each on a character that can check it:
- **4a (0.4.0)**: melee DPS beyond auto attacks: weapon strikes, weapon imbues, item procs, use
  effects, and a check against the game's own damage meter.
- 4b: caster DPS and healing (spell coefficients, HPS, healing per mana, HoTs, overhealing).
- 4c: tanking threat (separate from EHP) and PvP (its own assumptions: burst, sustained,
  survivability vs players).

### 4c (0.6.0): threat (tanks) and PvP

**Threat** (Engine/Models/Threat.lua), a separate number from EHP: threat per second = each DPS
part x the threat modifiers on you for its school. The modifiers are Forever's own "mod threat"
auras (Data/Generated.lua `threat`, 70+ spells), and they aren't Classic's:
- Defensive Stance Passive +80%, Bear Form (Passive2) +115%, Righteous Fury +90% Holy and +33% all,
  Battle Stance -20%, Rogue Passive -29%, Spirit Weapons (Enhancement talent) -30%, Natural Grace
  -30% spells. Several multiply together (assumed).
- Stances and forms are found through their passives by name ("Defensive Stance" -> "Defensive
  Stance Passive"); talents with a threat aura count x their rank (unconfirmed).
- Not counted: abilities' own extra threat (Sunder Armor, Heroic Strike, Rockbiter...: the server
  keeps those, not the client's tables), healing threat, taunts.
- You're a tank (threat on tooltips instead of DPS, next to EHP) with a Protection spec or a
  threat-raising stance, form or aura on you; `/eqt role auto|tank|notank` overrides.
- Not validated in game yet: needs a tank character (the threat values are secret in combat; a
  check would compare the model with UnitDetailedThreatSituation out of combat).

**PvP**: its own assumptions, never PvE's (`/eqt pvp` puts it on tooltips; `/eqt compare` always
shows it):
- target: a player of your level, armored like you (your armor's reduction vs your level, from the
  game's calculator); no glancing blows (a mob mechanic); its dodge 5% (assumed), parry not counted
  (attacked from behind, assumed); spells 4% miss, no resistances (assumed).
- sustained: DPS with your learned rotation vs that player.
- burst: damage in the first 6 seconds: abilities with a cooldown used at once (and again when
  ready), use effects at full strength, the rest at their sustained rate.
- survival: EHP vs players: half physical, half magic (assumed), attacker your level, no crushing.
- Not counted: crowd control, trinkets that break it, healing during a fight, Resilience (Forever
  has none).

In-game results (0.6.0): /eqt model: DPS 308 (auto attack 24%, Stormstrike 17%, Windfury 16%,
Flame Shock 14%, Earth Shock 14%, Lightning Shield 9%, Chain Lightning 5%, Lightning Bolt 2%);
threat 216 a second (Spirit Weapons -30%); PvP burst 3163 in 6 s, sustained 267 DPS (armor cuts
24%), survival 2614. The Flayer + Savage Boar's Guard vs Rage of the Storm: PvE DPS -12.2%, EHP
+19.0%; PvP burst -5.5%, sustained -10.7%, survival +8.8% (the shield's armor does nothing vs the
magic half). `/eqt role tank` showed threat in place of DPS. 0.6.1: "/eqt model" said "melee DPS"
for the total with spells; now "DPS".

In-game test (0.6.0):
1. `/eqt model`: the PvP line (burst, sustained, survival) and threat (with Spirit Weapons -30%).
2. `/eqt pvp`, then hover a few items: a "PvP:" line. A Stamina item should help PvP survival
   more than PvE EHP (half the damage is magic).
3. `/eqt role tank`: tooltips show threat instead of DPS. `/eqt role auto` to go back.
4. If you have a warrior, paladin or druid: Defensive Stance / Righteous Fury / Bear Form, then
   `/eqt model` (threat modifiers listed).

### 4b (0.5.0): spells, the rotation learned from your fights, healing

- **Spells** (Engine/Models/Spells.lua): every class's damage and heal spells from Forever's
  tables (Data/Generated.lua `spells`: coefficients, a DoT's per-tick coefficient and ticks, cast
  times, cooldowns, ranks' base values per level). Your highest rank of each (spellbook); its amounts
  from its description as the game shows it, else the tables; cast time, cooldown and mana from its
  tooltip. A spell that does its damage through another (Lightning Shield's bolt, 26369) uses that
  one's coefficient. Forever's coefficients are TBC-style (Lightning Bolt 0.714, Earth Shock 0.386,
  Flame Shock 0.214 + 0.1 a tick, Lightning Shield 0.267).
- Per cast: (amount + coefficient x spell damage or healing) x (1 - miss) x (1 + crit x 0.5), DoTs
  and HoTs without crits. Spell miss 4/5/6/17% vs +0-3 levels, at least 1% (Classic's, assumed).
  Not counted yet: talents that change spells (Concussion, Call of Flame, Elemental Fury...), mana.
- **How often each is cast: learned, not guessed.** `/eqt measure` turns each ability's and spell's
  damage (and healing) into casts per second of fighting: its damage / the model's damage per cast
  / the time attacking (combat time x auto-attack uptime = measured auto-attack damage / the
  model's). Kept per class and spec (`db.rotation["SHAMAN:Enhancement"]`) and used by every
  comparison; each `/eqt measure` updates it. A 0.4.x measurement is learned from at once.
  This also replaces "Stormstrike on cooldown" with how often you really press it.
- Without a measurement: a melee spec's spells aren't counted (no guess at how a hybrid mixes them;
  confidence says so); casters get DoTs kept up, cooldowns on cooldown and the best damage per
  cast time filling the rest; healers their best healing per cast time heal, all the time (both
  said to be assumed).
- **Healing**: HPS (and healing per mana) from heals, the main metric for Restoration / Holy /
  Discipline; HPS on the tooltip.

From the 0.4.2 measurement (30 fights) the model learns: Stormstrike 7.9 a minute of fighting,
Flame Shock 5.8, Earth Shock 7.2, Lightning Shield 8.2, Lightning Bolt 2.6; attacking 87% of the
combat time. Spell damage is then worth about as much per point as attack power for this shaman
(10 points: +0.68% vs +0.61% DPS).

In-game results (0.5.0): 11 fights, 272 s in combat, 45,895 damage. With the rotation learned
from the earlier 30 fights, the model's split matched the new fights within 1-4 points per part
(auto attack 30/26%, Stormstrike 17/18%, Windfury 18/15%, Flame Shock 13/15%, Earth Shock 12/15%,
Lightning Shield 6/9%, Lightning Bolt 4/2%); Chain Lightning (5%) learned from it. Auto attacks
were up 56% of the combat time (casting pauses them; longer fights with more travel): the learned
rates are per second of auto-attacking, so the split is right; the model's absolute DPS (254,
"always attacking") is above the fights' (160) and only the % changes are used.
Windweaver Staff showed "confidence low" for "+51 Arcane" spell damage and "pierce 3 Magical
Resistance": 0.5.1 reads them as stats. A school's spell damage counts for that school's spells
only (the sheet's spell damage is now kept per school); spell penetration counts as nothing (mobs
at or below your level are assumed to have no resistance to pierce).

In-game test (0.5.0):
1. `/eqt model`: "rotation: learned from your fights", and the DPS parts with your spells.
2. `/eqt abilities`: your spells' text as the game shows it.
3. Hover items with spell damage, and your Rage of the Storm vs the Flayer again.
4. `/eqt measure reset`, 15-20 fights, `/eqt measure`: the learned numbers update.
5. If you can, a few fights as Elemental or Restoration (or another class): `/eqt model`.

### 4a: what's counted, and from where

Every number comes first from what the game shows (the spell's description, resolved by the
game; a tooltip's cooldown), then from Forever's own client tables (Data/Generated.lua, built by
tools/next/build_data.py from wago.tools, product wowf, build 1.60.1.71091). A value from neither
isn't used. Expected values throughout (rate x average), no random simulation.

- **Stormstrike** (Forever's tables: 100% weapon damage, 8 s cooldown, +20% to the next nature
  spells): used on cooldown, special attack table (no glancing, no dual-wield miss), crits double.
  Item bonuses read from tooltips ("Increases the damage dealt by your Stormstrike ability by 10%":
  Rage of the Storm) multiply it. Its +20% to shocks isn't counted (spells come in 4b).
- **Windfury Weapon**: the imbue on your weapon (C_Item.GetWeaponEnchantInfo -> enchant ID ->
  Data/Generated.lua -> the spell of yours that puts it on). Chance, extra attacks and attack power
  from that spell's description; the internal cooldown from the tables (1.5 s on Forever's
  Windfury). Procs from landed main-hand hits (swings and Stormstrike): rate = lambda / (1 +
  lambda x icd). Each extra attack is a white swing with the extra attack power.
  - Forever's tables: every Windfury rank's enchant runs the same spell, 439431, whose attack power
    is 46 + 7.2 per level from 30 to 38 (103.6), while each rank's description names its own rank's
    spell (rank 2: 119 + 12.8 per level). Which one the server uses is for the measurement to tell.
  - Elemental Weapons: a spell's description already includes it (the game resolves talents into
    it). Only the game-data fallback adds it: +13/27/40% per rank (Classic's); 3/3 = 40% is
    confirmed in game (below).
- **Item procs** (IE.Model): damage ("Blasts the enemy for 80 Fire damage"; "Wounds the target for
  50 damage" as physical), extra attacks, stat buffs ("Increases your attack power by 120 for 10
  sec"). Rate: procs a minute measured on Warcraft Logs (4 items whose rate the server keeps), else
  the item's spell in the game's tables (chance per hit or procs a minute, internal cooldown), else
  **assumed once a minute, and said so** (confidence). A weapon's proc uses its own hand's hits.
  Damage procs: Classic's spell miss table (4/5/6/17%) is assumed; they don't crit.
- **Stat procs and use effects** count as their average: amount x time up (proc: 1 - e^(-rate x
  duration); use: duration / cooldown, used on cooldown).
- Comparisons: each setup's modelled effects (worn ones not replaced + the new item's), with an
  "item effects" part in the breakdown. Effects the models count no longer lower confidence.

Not counted yet: spells (shocks, Lightning Bolt, Lightning Shield's damage), mana and rage limits,
Flametongue / Frostbrand, Flurry from ability crits, extra attacks from Windfury triggering more.

### Checking it: /eqt measure

`C_DamageMeter` (Blizzard_APIDocumentationGenerated, build 71091; values secret in combat) gives
your damage per spell, per fight and over all fights since its reset. Forever has no target
dummies, so `/eqt measure` reads all fights since `/eqt measure reset` (15-20 ordinary mob fights);
`/eqt measure last` reads the last one. Short fights use an ability on cooldown at each pull too
(floor(fight / cooldown) + 1 times, not fight / cooldown): the model's share is adjusted to the
fights' lengths. `/eqt measure` compares the model's parts with it as
shares of the damage the model covers (so downtime and unmodelled spells don't skew it), lists the
spells not modelled, and marks a part "confirmed" when its share agrees within 15% (then its
unconfirmed numbers stop lowering confidence). The last 5 measurements are saved for the dump.

In-game test (0.4.0):
1. Put Windfury on your weapon. `/eqt abilities`: Stormstrike's and Windfury's text as the game
   shows them, and what the model takes from them.
2. `/eqt model`: the DPS parts (auto attack, Stormstrike, Windfury) and procs a minute.
3. `/eqt measure reset`, fight 15-20 mobs as you normally do, then `/eqt measure`.
4. Hover a few items (Rage of the Storm vs another weapon; a trinket or ring with a proc).
5. `/eqt dump` + `/reload`, send the SavedVariables file.

In-game results (0.4.0, level 42 Enhancement Shaman):
- Stormstrike's description says **110%** weapon damage (Forever's table: 100%): the game's text is
  what's used. 8 sec cooldown from its tooltip.
- Windfury rank 2's description: **2 extra attacks with 202 attack power**. 202 = (119 + 12.8 x
  (42 - 40)) x 1.40: rank 2's own spell (8236), with Elemental Weapons 3/3 = +40% already in it.
  0.4.0 added Elemental Weapons again (283): fixed in 0.4.1. Whether the server uses that or the
  shared spell 439431's 103.6 (x 1.4) is what `/eqt measure` will show.
- Model: 163 DPS = auto attack 46%, Stormstrike 25%, Windfury 29% (4.2 procs a minute).
- No target dummies in Forever: `/eqt measure` now reads all fights since a reset (0.4.1).

In-game results (0.4.1): 30 mob fights, 305 s in combat, 66,610 damage (218 DPS). By spell:
Attack 31%, Stormstrike 17%, Windfury 15%, Flame Shock 14%, Earth Shock 13%, Lightning Shield 6%,
Lightning Bolt 4%. Forever's damage meter calls auto attacks **"Attack"** (6603): 0.4.1 didn't
match it (fixed in 0.4.2). Recomputed as shares of what the model covers (63% of the damage):
- auto attack: model 42%, measured 49%
- Stormstrike: model 33%, measured 27% (casting shocks shares the global cooldown with it; fights
  of 10 s on average make the per-pull adjustment large)
- Windfury: model 25%, measured 23%: agrees. Its two attack-power readings (202 or 145) differ by
  ~5% per extra attack, too little to tell apart this way.
- The covered parts did 138 DPS over time in combat vs the model's 160 always attacking.

Also seen: wearing the 180-skill Flayer made Rage of the Storm +133% (the baseline was today's
untrained axe). 0.4.2 values weapons, worn or not, at your best weapon skill when theirs is more
than 5 below it, with today's % as a note; the comparison is now the same from either item.

## Milestone 3: complete gear evaluation (0.3.0)

Every comparison is now a complete resulting setup: which items come off, which go on, and what that
does to stats, set bonuses and weapons.

- **Weapons.** Speed comes from the tooltip's right side ("Speed 3.60"); damage per swing is its DPS x
  speed. The swing's flat part is what's left of the sheet's swing after weapon damage and attack power
  ("+N weapon damage" gear, a weapon enchant). On the real Shaman it's exactly the ring's 2.
  - **A two-hander** replaces the main hand and the off-hand.
  - **A one-hander** goes in the main hand. If you wield a two-hander, it's paired with your best shield
    or off-hand from your bags (chosen by the main metric), or with an empty off-hand, and the tooltip
    says which. If you can dual wield (`CanDualWield`), it's also tried in the off-hand.
  - **A shield or held-in-off-hand item** goes in the off-hand. If you wield a two-hander, it's paired
    with your best one-hander from your bags, or reported as needing one.
  - **Weapon skill** follows the weapon type: every weapon skill is scanned, and the game's glancing
    numbers are taken for each skill value.
  - **Dual wield:** off-hand swings at half damage, and +19 % miss on both hands (Classic; assumed for
    Forever).
  - **Ranged weapons and relics:** their stats and effects; ranged attacks aren't modelled.
- **Block only with a shield.** The sheet shows 4.84 % block with a two-hander. EHP now counts block
  only when a shield is worn, and a shield's "N Block" value counts as block value.
- **Enchants.** `GetItemStats` doesn't include them (the dump: Stamina gear 105 vs sheet 108). An
  enchant's text is the tooltip lines the enchanted item has and the same item without the enchant
  hasn't. Comparisons keep your enchant (it moves to the new item) and say so ("with your enchant on it
  (...)").
- **Set bonuses.** "(N) Set: ..." lines are read from the set's items. Before and after the swap, each
  bonus that turns on or off is gained or lost. Plain-stat bonuses count; others are listed and lower
  confidence to low.
- **Restrictions.**
  - `C_PlayerInfo.CanUseItem` false: "you can't use this".
  - Required level above yours: still compared, with "usable at level N".
  - `C_Item.GetItemUniquenessByID`: a unique item can't go in the second ring or trinket slot next to
    itself.
- **The breakdown** lists "the weapon itself (damage, speed, skill)" as one part, then each stat.

Real numbers (0.2.0 dump with 3.6 speed): the I'lalai Flayer (2.6 one-hand axe) for Rage of the Storm
(3.6 two-hand mace).
- Auto-attack DPS -11.6 %: the weapon itself -9.4 % (28.7 vs 35.6 DPS) and -12 Strength -2.4 %.
- EHP -2.9 % with an empty off-hand; +12.8 % paired with a 900-armor shield.
- A slow two-hander's real edge for Enhancement is Windfury and Stormstrike, which come with
  milestone 4.

In-game test (0.3.0):
1. `/eqt gear`: weapons show speed; enchanted items show their enchant's text.
2. Hover one-handers, shields and two-handers: the tooltip says what it pairs with and what it replaces.
3. Hover items of your Scarlet set and other belts or legs: set bonus gained or lost.
4. `/eqt compare` on a weapon: "the weapon itself" part, then stats.
5. `/eqt dump` + `/reload`: weapon speeds, enchant texts and set bonuses become test data.

In-game results (0.3.0) and the 0.3.1 fixes (each has a regression test from the dump):
- Weapon speeds, enchant texts (tooltip with vs without the enchant) and inactive set bonuses read right.
  Overlinked Chain Armor: DPS -2.0 %, EHP -0.7 %, high confidence.
- I'lalai Flayer + Savage Boar's Guard read DPS -63 %: the character's Axes skill was 180 of 210, and
  the game's glancing calculator gives 70 % glancing at -89.5 % for that. True today, misleading as a
  verdict: a weapon type below your current main-hand's skill is now valued at that skill, with
  today's % as a note ("... until it's trained up").
- "Equip: Increases your chance to block attacks with a shield by 2%." (Quillord Mail Leggings) isn't
  in GetItemStats: Equip lines the stat table lacks are now parsed as stats (IT.ExtraStats); a % line
  the item already has as a rating isn't counted twice. Block still counts only with a shield.
- An active set bonus shows as "Set: ..." without its count: the count is inferred (the lowest
  numbers from 2 no inactive line has, in order).
- Effects that change neither damage nor survivability (faster revive, mana cost, movement, mounts,
  threat...) are still listed but no longer make confidence low (IE.IRRELEVANT). Mana cost and
  threat matter again with the caster and tank models (milestone 4).
- Forever writes enchants as "Stamina +3 and Armor +24" (name first): parsed.

In-game results (0.3.1): Flayer DPS -9.5 % at trained skill (-63.4 % today, as a note); Saltscale
Girdle shows the Scarlet 2-piece lost (EHP -4.9 %: 10 Stamina of 2205 health); remaining "low"
confidences are real (Rage of the Storm's Stormstrike bonus, Gigaflux's Use: damage; milestone 4).
Quillord was still "low": Forever writes "chance to Block attacks ... by 2.0%" (capital B) and also
gives it as block rating, so the line was neither a known stat line nor extra: stat-line matching is
now case-blind (0.3.2).

## Milestone 2: basic evaluation (0.2.0)

How an item is evaluated:
1. **Start from the character sheet.** The state is the game's own numbers, buffs included. Before it's
   used for anything, the model rebuilds the sheet from the gear. On the real level-42 Shaman, the average
   swing comes out as 35.56 weapon DPS x 3.6 + 502 AP / 14 x 3.6 + 2 flat weapon damage = 259.09,
   exactly the sheet's 259.0857. Gear attack power, 73, is the sheet's AP bonus.
2. **Apply the swap as a difference:** the new item's stats minus the replaced item's, through:
   - the game's conversions measured on this character (AP per Strength and Agility, crit per Agility,
     spell crit per Intellect, dodge per Agility, health per Stamina);
   - rating to % from `GetCombatRatingBonusForCombatRatingValue`;
   - talent conversions (`Data/Talents.lua`, `Engine/TalentInterpreter.lua`).
3. **Model performance before and after.** Upgrade % = after / before - 1, separately per metric. DPS and
   EHP are never combined.
4. **Pick the best slot.** Rings and trinkets try both slots; the best is chosen on the spec's main metric
   (DPS for melee specs, else EHP).

Models:
- **Melee DPS (auto-attacks).**
  - Forever's attack table from Blizzard's Camelot UI code: miss 5.0 / 5.2 / 5.4 / 9.0 % vs a target
    0-3 levels above you, minus your hit; target dodge 5.0 / 5.5 / 6.0 / 6.5 %; 0.04 % per point of weapon
    skill vs the target's defense on hit, dodge and crit.
  - Glancing chance and penalty from `GetGlancingBlowChance` / `GetGlancingBlowPenalty`.
  - Crit is double damage. Haste is counted, and Flurry speeds up the swing after a crit (uptime
    1 - (1 - crit)^3).
  - Not yet counted (milestone 4): abilities, imbues, procs, off-hand.
- **EHP.**
  - Health / share of raw damage taken.
  - The attacker table from Blizzard's formulas: miss 5 % and crit 5 %, each moving 0.04 % per point of
    defense gap; crushing at 15+ points; your dodge, parry and block.
  - Armor from the game's `C_PaperDollInfo.GetArmorEffectiveness` (its K, measured at your armor) and
    block value.
  - 20 % magic damage split over five schools, cut by resistance. The raid mixes come later.
- **Spell damage and healing:** not modelled yet (milestone 4). Casters and healers get EHP only, and the
  tooltip says so.

Talents (`Data/Talents.lua`): only talents that change how stats turn into performance; flat bonuses are
already in the sheet.
- **Mental Dexterity 3/3 = all Intellect as attack power.** Confirmed on the sheet: base AP 429 =
  2 x 139 Str + (2 x 42 - 20) + 87 Int.
- **Mental Quickness: measured at run time.** (Sheet spell damage - gear) / Intellect; on the dump,
  (37 - 7) / 87 for both damage and healing.
- **Flurry: % from its description in game** (`C_Spell.GetSpellDescription`). If the description shows
  rank 1's number at a higher rank, the Classic table (10/15/20/25/30) gives that rank's value. This is
  marked unconfirmed.

Every result carries a confidence:
- **low:** the new or the replaced item has effects the models don't count (procs, use effects: listed
  by name, never silently zero).
- **medium:** assumptions (a Classic constant where the game gave nothing, an unconfirmed talent number,
  an unknown rating conversion, stats from before combat), and for melee, abilities not in DPS yet.
- **high:** none of the above.

Not in milestone 2:
- Weapons, shields, off-hands and relics (milestone 3).
- Set bonuses (counted, not valued: milestone 3).
- Enchants on the compared item vs yours (milestone 3).
- Separating buffs from gear: buffs stay in the baseline. `/eqt sheet` shows what's beyond gear.
- Hit rating is assumed to raise melee, ranged and spell hit like crit rating does. Not confirmed: no
  hit-rating item seen in game yet.

Real numbers from the fixture (level 42 Enhancement Shaman, glancing and armor assumed since the
0.1.0 dump has no calculators):
- vs same level: 78.5 white DPS (miss 0.04 %, dodge 5.04 %, glancing 12 %, crit 10.35 %, Flurry up
  28 %), EHP 3163.
- Per point: Strength 0.199 % DPS (= 2 AP), Intellect 0.099 % (= 1 AP, Mental Dexterity), crit rating
  0.093 %, hit 0 (the 5 % miss is already covered by +5 % hit). Stamina 0.438 % EHP.

In-game test (0.2.0):
1. `/eqt sheet`: rating conversions, glancing and armor reduction read from the game.
2. `/eqt model`: DPS and EHP with the attack table; talent lines (Flurry's % from its description).
3. `/eqt weights`: does the order look right for your character?
4. Hover items (bags, vendors, quest rewards): an "EqT Next: DPS +x% EHP +y%" line, the slot it
   replaces, and confidence. Check a few against your expectations; `/eqt compare <shift-click item>`
   for each slot and each stat's part.
5. `/eqt target 3` and `/eqt model`: vs a boss, hit should start to matter.
6. `/eqt dump` and `/reload`: the calculators' values become test data.

In-game test of 0.2.0 (level 42 Shaman, build 71091):
- **The calculators read correctly:**
  - Rating per point: crit 0.0714 % (14 per 1 %); hit, haste and expertise 0.1 %; dodge 0.0833 %;
    parry 0.0667 %; block 0.2 %.
  - Defense: 1 skill per rating point.
  - Glancing at the same level 12 % / -5 %; +1: 22 % / -5 %; +2: 32 % / -19 %; +3: 42 % / -39 %.
  - Armor reduction 24.0 % vs your level (1256 armor).
- **Talent descriptions show rank 1's numbers, whatever your rank.** Elemental Weapons 3/3 reads
  "Windfury 13 %", and Thundering Strikes 5/5 reads "1 %".
- **Flurry's description says "1 %", and is unusable.** In Forever's data its talent spell 16256 is a
  marker (aura 4, value 1); the haste is on the buff spell 16257 (aura 319 = attack speed, 10 at rank 1).
  0.2.0 took the 1 %. 0.2.1 uses the Flurry buff's own value when it's seen on you (aura `points`), else
  Classic 10/15/20/25/30 %, marked unconfirmed (regression test added).
- **The cloak's "Improves your chance to get a critical strike by 0.5 %" was listed as an uncounted
  effect.** It's its crit rating. Decimals are now matched (regression test).
- **Gear vs sheet:** Strength and attack power match exactly. Stamina: gear 105, sheet +108. Armor:
  gear 1132, sheet bonus 1118. Enchants (chest 8484, boots 8485) aren't in `GetItemStats`; they come in
  milestone 3.
- **Flurry confirmed in game (0.2.1):** the Flurry buff (16257, 3 charges) carries its value; 2/5 =
  **12 %** on Forever, not Classic's 15 %. `Data/Talents.lua` now has Forever's rank 1 (10, data) and
  rank 2 (12, seen); ranks 3-5 stay Classic until seen. A seen buff value always wins and is remembered.
  With it, same-level white DPS is 75.5 (Flurry up 27 %).
- **With the fix, on the 0.2.0 dump** (glancing and armor from the game):
  - Same level: 76.1 white DPS; 10 crit rating ≈ 9.2 AP; hit ≈ 0.
  - +3: 59.1 DPS; 10 crit rating ≈ 11.2 AP; 10 hit rating ≈ 12.1 AP.

## In-game test 1 (0.1.0, level 42 Orc Shaman, Enhancement, build 71091)

Worked:
- All 17 slots match the client, every event registered, 0 errors, no items stuck loading.
- Set 163 counted (2 pieces), enchant IDs from the links, the Windfury temp enchant (284), and the
  weapon skill (Two-Handed Maces 209/210).
- 150 stat values read; 118 spells; buffs.
- The game's conversions are confirmed: `GetAttackPowerForStat(STR, 139)` = 278,
  `GetCritChanceFromStat(AGI, 46)` = 0.03229 (a fraction: ×100 for %, as the paper doll does),
  `GetSpellCritChanceFromStat(INT, 87)` = 0.02192, `GetDodgeChanceFromAttribute()` = 0.03229.
- **Forever has combat ratings:** 7 crit rating gave +0.5% crit at level 42.
- `C_SpecializationInfo.GetSpecialization()` returned 1 for an Enhancement build, so it's not the
  talent tree. Recorded only.

Found and fixed in 0.1.1 and 0.1.2:
- **Talents:** 33 points read, but only 6 placed in a tree. The dump showed why: a Forever talent
  node's groups are mostly its **row** in the tree (groups 11350-11369, 12795, 12800 for the Shaman:
  the groups that unlock rows), and only some nodes list their tree's group (here Concussion and
  Convection → Elemental Combat 11326, Mental Dexterity, Ancestral Knowledge and Earth's Grasp →
  Enhancement 11363, Improved Healing Wave and Tidal Mastery → Restoration 11362). The trees are laid
  out side by side: Elemental x 1020-2820, Enhancement 5020-6820, Restoration 9080-10880.
  `CharacterProfile.AssignTrees` puts a node in the tree it lists, else in the tree whose column it
  sits in. With the real layout as a test fixture (`Tests/FixtureTalents.lua`, no character data) it
  gives Elemental 0, Enhancement 26, Restoration 7, the true split. Points per tree are also checked
  against the game's own count (`C_Traits.GetGroupCurrencyInfo`, as the released Equip This! uses).
- `GetRealmName()` returned an empty string. The dump key no longer has a trailing dash.
- **Combat (0.1.1 in game): confirmed.** In combat `C_Secrets.ShouldUnitStatsBeSecret()` and
  `ShouldAurasBeSecret()` are true and the crit probe reads hidden; nothing is scanned, and the
  rescan waits for combat to end. Out of combat everything reads.
- **Issues of a part not re-read were dropped** (0.1.1 showed "issues: none" while talents were
  misplaced). Fixed in 0.1.3: each issue remembers which part raised it and stays until that part is
  read again (regression test added).
- **`GetGlancingBlowChance([playerWeaponSkill], targetDefenseSkill)`** needs arguments. It's a
  calculator for the performance model, not a character-sheet value, so it's no longer scanned.
- A missing optional return (no off-hand speed) was listed as "unavailable". It no longer is.
- **`/eqt status` showed the last scan, not the present.** It now also shows live: in combat now,
  stats hidden now (with a probe read), auras hidden now, and whether a rescan is waiting for combat
  to end.

Still to check: `CR_WEAPON_SKILL` doesn't exist on Forever (reported, fine). Mana isn't read (hidden).

**0.1.3 in game: validated.** Talents: Elemental Combat 0, Enhancement 26, Restoration 7, the same as
the game's own count for each tree; 0 errors, no issues, all slots and events fine.

## Testing

Offline (no game): `python3 tools/run_next_tests.py` (needs `pip install lupa`), or
`cd EquipThisNext && lua5.1 Tests/run.lua`. The runner loads the files in the .toc's order against
`Tests/MockAPI.lua`, a stand-in client shaped like the documented API. Knobs can turn on hidden stats,
hidden auras, items that load late, missing events and API errors. 50 tests cover the cache, the
compatibility layer, link parsing, sets, talent points, profile validation, fingerprints, the full
scan, late-loading items, combat, gear and talent changes, and every `/eqt` command.

Passing tests only mean the code does what the mock describes. Whether the mock matches Forever is
what the in-game test checks.

In game (milestone 1 check):
1. `/eqt status`: client build 71091 and interface 16001, all 17 slots match, all events
   registered, 0 errors.
2. `/eqt char` and `/eqt talents`: three trees with the right points; your talents with ranks.
3. `/eqt gear`: every worn item with item level, enchant and set, nothing stuck on "loading".
4. `/eqt stats`: crit, hit, attack power, spell damage per school, resistances, defense skill, weapon
   skill, and the conversions (`critFromStat.AGI`...).
5. `/eqt api`: no missing or erroring functions.
6. Enter combat, then `/eqt status`: "stats-hidden" issue, last readable stats kept. Leave combat:
   fresh again.
7. `/eqt dump`, then `/reload`: the snapshot lands in `SavedVariables/EquipThisNext.lua`. Send it
   over; it becomes a test fixture for milestone 2.

## Known limitations (milestone 1)

- No item evaluation, tooltips or quest-reward marks yet. That's milestone 2 onward.
- **Set bonuses:** sets are counted (`setID`, name, pieces worn); what the bonuses do isn't read yet.
- **Gems:** read from the link (gem IDs) and socket counts, but Forever's Classic content may have
  no sockets.
- **Buffs** are read only out of combat. The character sheet includes them; separating gear from
  buffs is milestone 2.
- **Feral druids:** the paper doll uses a special weapon skill (3014) in forms. Not handled yet.

## Outstanding

- Milestones 1-3: done. A second class's `/eqt dump` (e.g. a rogue or warrior) would widen the fixtures.
- Milestone 4a: the in-game test and `/eqt measure` (Windfury's attack power, Elemental Weapons).
- Milestone 4c: the in-game test; a tank character to check threat.
- Milestone 5-6: done offline; real players of other classes (an opt-in `/eqt report` beta) would
  check them in game.
- Released Equip This!: fix the `UnitDefense` call (see above).

## Engineering review, Phase 3: the fight recorder and learned rotations (Equip This! 5.3.0)

Confirmed defects, fixed (regression tests in `Tests/Phase3Tests.lua`):
1. **Fights from earlier levels skewed the rates.**
   - Was: each fight's damage was added to running totals, and the rotation was learned from the
     totals with today's damage per cast. Damage done at lower levels, divided by today's higher
     damage per cast, read as fewer casts: leveling made every learned rate low.
   - Now: each fight is learned on its own with that fight's character (`Evaluator.LearnRotation`),
     and the rates are averaged, weighted by the time you were fighting.
2. **A respec within the same tree kept the old rates.** The key is class and tree, so dropping a
   talent ability left its rate in. Now a talent with fewer points than before starts the averages
   over. The rotation learned before is used until 8 new fights learn the new one.
3. **Multi-target fights.** Area spells (Chain Lightning, Fire Nova, Magma Totem, Whirlwind...) hit
   each enemy, so their rate per target came out high. Now a fight where more than one enemy took
   damage (`MeterAPI.Enemies`, the meter's EnemyDamageTaken) isn't learned from. Unreadable is
   counted as unknown, never one.
4. **Low-uptime fights.** Casts at the pull over a few seconds of auto-attacking gave high rates
   (the uptime was only floored at 5 %). Melee and ranged fights with an auto-attack reading under
   0.15 are now left out (`Evaluator.Uptime`, `FightRecorder.MIN_UPTIME`): almost no melee. First
   0.5, then 0.3: both left out normal fights in the in-game test (readings 38 % and 59 %), since
   the melee model has no target armor and the run-in counts as not attacking. `/eqt model` shows
   the latest 10 readings.
5. **Investigated, not a defect: the target's armor.** The PvE model has none, so physical damage
   in fights reads low against it, and so does the time attacking. Physical rates come out as
   played; spells' come out high by 1 / (1 − armor). Together they give each part its share of
   your real damage, which is what verdicts use (test: armor 0, 30 and 45 %). Only the casts a
   minute shown for spells and the DPS total are off; `/eqt model` says so.
6. **A log with no fights would be "repaired" away** (with its rotation) at login, once fights can
   be left out. `Repair` now only drops logs with an impossible fight length.

Kept as they were:
- Sharing: the opt-in records are still raw damage per spell, recorded whether or not the fight is
  learned from. Nothing new is recorded or shared.
- `/eqt measure` learns from what you measure, as before (you choose the fights).
- A log from before 5.3.0 is replaced (its totals can't be split back into fights); the rotation
  learned from it stays until relearned.

`/eqt model` shows the fights learned from, the ones left out and why, the fights whose enemy count
couldn't be read, and restarts after a respec.

## Engineering review, Phase 4: classes and specs (Equip This! 5.3.0)

All 27 specs evaluated, and what each one's model leaves out is listed in MODEL_ASSUMPTIONS.md
("Classes and specs"). Confirmed defects, fixed (regression tests in `Tests/Phase4Tests.lua` and
`EQT5Tests.lua`):
1. **Druid forms weren't modelled.** In Cat and Bear Form a weapon's damage counted fully: a
   feral was told a high-damage staff with no stats was a big upgrade (+52 DPS in the test). And
   the weapon's own skill was used, where Forever's paper doll uses the Feral Combat skill (3014)
   in any form. Now, in a form (or as a Feral druid out of one) only a weapon's stats count, the
   Feral Combat skill is read (`StatEngine.Form`), and both are said with each comparison.
2. **Tanks other than Protection were half-recognized.** The engine counted Defensive Stance, Bear
   Form and Righteous Fury as tanking in any spec, but the settings' side (`Bridge.IsTank`) only
   knew Protection and the "I tank" box: a Fury warrior in Defensive Stance or a bear got threat
   from the engine with a damage dealer's survival mix, label and raid magic share (69 % magic vs
   a tank's 12 % in Naxxramas). Now both use the stance, form or aura; the box shows it, greyed.

Found in the in-game test of Phase 4 (fixed, with regression tests):
3. **A worn ring that isn't unique was compared against your other ring**, as if you had a second
   copy ("Determined Band: vs Knucklebone Ring, Upgrade +0.2 %"). A unique one said Equipped only
   because a second copy wasn't allowed. Now an item worn in any of its slots says Equipped.
4. **"Rage, energy..." in a shaman's confidence line.** Now named only for warriors (rage), rogues
   (energy) and druids (both).

Made visible (said with each comparison): pets' damage (hunters, warlocks), poisons (rogues), and
the paladin spells missing from the spell data (Consecration, Holy Shield, Seal of Command).

Found, not fixed (data, recorded in MODEL_ASSUMPTIONS.md):
- 15 of 27 specs have no Warcraft Logs rotation of their own. They borrow a sibling's (limited to
  their spellbook), use the spell model's, or count no spells until learned. The logs need the
  Warcraft Logs API (a key this project doesn't have here).
- The Feral Combat logs are bear tanks' (Maul): a cat uses them until learned.
- Consecration, Holy Shield and Seal of Command aren't in the generated spell data, so they're
  dropped even when learned. Adding them means regenerating `Data/Generated.lua` from Forever's
  game tables.

## Engineering review, Phase 5: tests and diagnostics (Equip This! 5.3.0)

- The offline harness (`Tests/run.lua`, Lua 5.1, the mock client) already covered most of the
  review's list. Added for the gaps (`Tests/Phase5Tests.lua`): dual wielding (both hands offered,
  off-hand-only weapons), a two-hander replacing a one-hander and shield, trinkets, and every one of
  the 27 specs with 8 kinds of item (status, main metric, no NaN or infinite numbers). No defects
  found by them.
- TESTING.md maps each area of the list to its tests ("Coverage") and every confirmed defect of
  Phases 1-4 to its regression test ("Regression index").
- Automated: `.github/workflows/tests.yml` runs the tests on every push and pull request; the
  release workflow runs them before building and won't upload on a failure. Both check that
  `Engine/` is the bundled `EquipThisNext/` (a release with a stale engine was possible before).
- Diagnostics (in game): `/eqt model` (the model, assumptions, learned rotation and the fight
  recorder's counts), `/eqt defense` (each outcome per attacker level), `/eqt measure` (the model
  against the damage meter), `/eqt sheet`, `/eqt weights`, `/eqt compare`, `/eqt dump`.

Totals: 201 tests, all passing.

## 5.3.1: the welcome

- `Welcome.lua` (the addon, not the engine): each character's first login with 5.3.1 or later
  (any install, new or updated) opens a window (`UI.Popup`, the settings' design) once the engine has
  read the character, out of combat. It says learning takes `FightRecorder.LEARN_AFTER` fights
  against a single enemy and what's used until then (the rotation's source: own logs, borrowed,
  assumed, or none). "Don't show this again" sets `welcome.chat`: later characters get one chat
  line. (`welcome.v = 2`: the test build gave updated installs the chat line; they're reset to get
  the window.)
- `Bridge.Learning()`: the learning's progress for Shift and the Fight Logs page.
- `FightRecorder.OnLearned`: called the first time a log learns (again after a respec), not at
  each relearning; the addon prints one line.

## 5.3.2: Retrain, and 10 fights

- `FightRecorder.LEARN_AFTER` is 10 (was 8): a better sample before the first learning.
- `FightRecorder.Forget(key)`: forgets a class and spec's fight log, learned rotation and its `/eqt
  measure` measurements (`Ev.Rotation` would otherwise fall back to the last one). `Bridge.Retrain`
  asks first (`UI.Confirm`), then forgets the current spec's; the settings' "Retrain" button (Fight
  Logs) and `/eqt retrain`. The first learning after it says so (`FightRecorder.OnLearned`).
- `FightRecorder.OnFight({ fights, need, why })`: after each fight while a log hasn't learned yet
  (first time, after a respec or a Retrain); the addon prints the count, or why the fight wasn't
  counted. Nothing once learned.

## 5.3.3: Resurrection Sickness

`Evaluator.ResSick(profile)`: the debuff on you (by name, or Classic's spell ID 15007, not
confirmed for Forever). The character is read as it is, so while it lasts the numbers are off:
`ctx.resSick` adds a reason (confidence low), a tooltip line (`Bridge.Compare` → `Display`) and a
line in `/eqt model`. When it ends, UNIT_AURA reads the character again.

## 5.3.4: gear changed before combat

Gear isn't read in combat (the game hides stats then), so a change just before a pull left the
profile on the old gear: the ring taken off read Equipped, the one put on was compared against it
(seen in game). `EquipmentAPI.Changed(profile)`: each slot's link (or ID) now vs as read. When it
differs, `Tooltip.Evaluate` returns `code = "gearChanged"` and the tooltip says so; reading after
combat (or the change's own rescan out of combat) puts it right.
