# Equip This!: API compatibility

The game functions the evaluation depends on, and how far each is checked for WoW: Forever
(interface 16001, client 1.60.1). Every call goes through `API/Compatibility.lua` (`Compat.Call`).
A missing function or an error comes back as a value, never a thrown error. Hidden ("secret")
values never leave it.

The full list of functions read, and what was found while verifying them, is in DEVELOPMENT.md
("API findings"). This file covers what the 5.3.0 audit relied on.

| Function | Use | Status |
|---|---|---|
| `UnitDefenseSkill("player")` → base, modifier | Defense skill (base + modifier, as Forever's paper doll's `GetEffectiveDefenseSkill`) | Verified in Forever (read since 0.1.x). `UnitDefense` doesn't exist on Forever (DEVELOPMENT.md) |
| `GetDodgeChance()`, `GetParryChance()`, `GetBlockChance()` | Avoidance on the sheet, which includes defense vs your own level | Read, and that defense is included (0.04 % a point, below 5 × level too): Verified in Forever (5.3.0 test, MODEL_ASSUMPTIONS.md) |
| `GetShieldBlock()` | Block value | Verified in Forever (read) |
| `GetCombatRatingBonusForCombatRatingValue(CR_DEFENSE_SKILL, 100)` | Defense Rating → skill | Verified in Forever: 1 skill per point (0.2.0 test) |
| `C_PaperDollInfo.GetArmorEffectiveness(armor, attackerLevel)` | Armor reduction vs levels L..L+3 and 63 | Verified in Forever (24.0 % at 1256 armor vs level 42, 0.2.0 test) |
| `UnitLevel("player")` | Your level, the defense cap (5 × level) | Verified in Forever |
| `C_SkillInfo.GetSkillLineInfoByID(3014)` | A druid's Feral Combat skill, used in Cat and Bear Form | Documented by Forever's UI (`FERAL_WEAPON_SKILL = 3014`, `Camelot/PaperDollFrameStats.lua`, and the skills frame lists it as a weapon skill). Not read in game yet; unread is 5 × level, listed as assumed |
| `C_DamageMeter.GetCombatSessionSourceFromID(id, 0 or 2, guid)` | Your damage and healing per spell in a fight (the fight recorder) | Verified in Forever (read since 0.4.x) |
| `C_DamageMeter.GetCombatSessionFromID(id, 10)` | Enemies that took damage in a fight (`combatSources`, `totalAmount`): a fight with more than one isn't learned from | Verified in Forever (5.3.0 test: a single enemy read as 1, a pack as more than one; none unread). Documented in `DamageMeterDocumentation` (`DamageMeterType.EnemyDamageTaken` = 10, build 71091). Unreadable is "unknown", never 1 |
| `GetInstanceInfo()` → name, instanceType, … | Where a fight is (none, party, raid, pvp, arena) | Documented (`InstanceDocumentation`, build 71346). 6.0.1: not verified in game yet (`/eqn model` "where:") |
| `ENCOUNTER_START` / `ENCOUNTER_END` | A raid boss fight | Documented (`EncounterInfoDocumentation`). Not verified in game yet |
| `DamageMeterCombatSpell.overkillAmount` (healing) | Overhealing, for `/eqn probe heal` | Documented. Whether healing's `totalAmount` leaves it out isn't confirmed |

## Forever's UI code (client 1.60.1.71091) the defense model follows

From `Interface/AddOns/Blizzard_UIPanels_Game/Camelot/PaperDollFrameStats.lua`:

| Constant / function | Value |
|---|---|
| `BASE_ENEMY_MISS_CHANCE`, `BASE_ENEMY_CRIT_CHANCE` | 5.0, 5.0 |
| `SKILL_RANKS_PER_SKILL_LEVEL` | 5 |
| `CRUSHING_BLOW_MIN_SKILL_DIFF` | 15 |
| `GetEnemyChanceToMiss` | `5 − (5 × attacker level − defense) × 0.04` |
| `GetEnemyCritChance` | `5 + (5 × attacker level − defense) × 0.04` |
| `GetEnemyCrushingBlowChance` | Defense capped at `5 × your level`; `2 × difference − 15` from 15 points |
| `PaperDollFrame_SetDefense` | Extra defense over `5 × level` × 0.04 % (its tooltip: dodge, block, parry; hit and crit) |
