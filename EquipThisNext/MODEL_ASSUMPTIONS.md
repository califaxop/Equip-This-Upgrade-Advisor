# Equip This!: model assumptions

What each calculation is based on, and how far to trust it. Every formula is in one of five classes:

| Class | Meaning |
|---|---|
| **Verified in Forever** | Seen working in the WoW: Forever client (an in-game test, numbers compared). |
| **Documented by Forever's UI** | Written in Forever's own client UI code (`Interface/AddOns/Blizzard_UIPanels_Game/Camelot/`, client 1.60.1.71091) or its API documentation. |
| **Generated** | Built from a known data source (Forever's game tables via wago.tools, Warcraft Logs). |
| **Inferred** | From observed behaviour, or from Classic server emulation (CMaNGOS Classic), not from Forever's own server (which isn't public). |
| **Assumed** | Classic 1.12 mechanics, not checked for Forever. Shown to the player as "assumed" where it matters. |

Phase 1 (5.3.0) covers defense and the choice of metric. Phase 2 classifies the other models
(melee, ranged, spells, threat, stat conversions) the same way.

## Defense

### Where each value comes from

| Value | Source | Class |
|---|---|---|
| Defense skill (`state.defense`) | `UnitDefenseSkill("player")` → base + modifier (Forever's paper doll does the same: `GetEffectiveDefenseSkill`) | Verified in Forever (read since 0.1.x) |
| Defense not readable | 5 × level, listed in the comparison's "assumed" reasons (5.3.0; it was 0 before, which made the model think every hit crit) | Assumed |
| Dodge, parry, block on the sheet | `GetDodgeChance`, `GetParryChance`, `GetBlockChance` | Verified in Forever (read) |
| Defense Rating → skill | `GetCombatRatingBonusForCombatRatingValue(CR_DEFENSE_SKILL, 100) / 100` per rating point | Verified in Forever: 1 skill per rating point (in-game test of 0.2.0) |
| "+N Defense" (`DEFENSE_SKILL`) | N skill points | Documented by Forever's UI (item text) |
| Your level's cap | 5 × level (`SKILL_RANKS_PER_SKILL_LEVEL = 5`) | Documented by Forever's UI |
| An attacker's weapon skill | 5 × its level | Documented by Forever's UI (`GetEnemySkillDifference`) |

### What defense does, outcome by outcome

With `D` your defense, `L` your level, and an attacker of level `a` (weapon skill `5a`):

| Outcome | Formula | Class |
|---|---|---|
| Enemy misses you | `5 − (5a − D) × 0.04` (0-100 %) | Documented by Forever's UI (`GetEnemyChanceToMiss`) |
| Enemy crits you | `5 + (5a − D) × 0.04` (0-100 %) | Documented by Forever's UI (`GetEnemyCritChance`) |
| Crushing blow (NPCs) | `2 × (5a − min(D, 5L)) − 15` when `5a − min(D, 5L) ≥ 15`, else 0 | Documented by Forever's UI (`GetEnemyCrushingBlowChance`): **defense above 5 × level doesn't reduce it** |
| Your dodge, parry, block vs that attacker | `sheet + 0.04 × (D − D_sheet) − 0.2 × (a − L)` | The sheet part: Verified in Forever (5.3.0 test, below); the level part: Inferred (CMaNGOS) |

**The sheet's dodge, parry and block already include your defense.**
- CMaNGOS Classic (`Player::UpdateDodgePercentage`, `UpdateParryPercentage`, `UpdateBlockPercentage`)
  sets the value the character sheet shows to the real chance plus `(D − 5L) × 0.04`:
  "Set UI display value: modify value from defense skill against same level target".
- The combat roll (`Unit::CalculateEffectiveDodgeChance` and the parry and block versions) uses the
  real chance plus `(D − attacker's skill) × 0.04` instead. That's 0.04 either way for a player.
- So against an attacker `a − L` levels above you, it's the sheet's value, plus 0.04 % per point of
  defense gained since the sheet was read, less 0.2 % per level of difference.
- Forever's own Defense tooltip says the same about extra defense: +0.04 % dodge, parry and block per
  point over 5 × level (`DEFAULT_STATDEFENSE_TOOLTIP`).
- **The game's Defense tooltip agrees (5.3.0 test, defense 220 at level 44).** It says +0.00 % at
  the cap, "-5.60 % Critical Strike chance" (the model's crit vs level 47: 5.60), crits for 200 %,
  crushing from creatures 3+ levels above for 150 %, and no crits from raid bosses at 440 defense
  (5 + (315 − 440) × 0.04 = 0). Its wording isn't the per-level table in the 71091 UI code, so the
  live client (or another addon) words it differently, with the same numbers.
- **Verified in Forever (5.3.0 test, level 44 Shaman, build 71091):**
  - Swapping in Ring of Defense (+4 Defense, nothing else that changes avoidance) took defense from
    216 to 220.
  - The sheet moved from dodge 6.65 %, parry 4.84 %, block 4.84 % to 6.81 %, 5.00 %, 5.00 %:
    +0.16 % each, 4 × 0.04.
  - Below 5 × level counts too: at 216 the sheet's parry and block were 5 − 4 × 0.04 = 4.84 %.
  - An earlier reading of dodge was off by a buff; the repeat without it gave the numbers above.

A sheet value of 0 means you can't do it (no parry skill, no shield). It stays 0, whatever your
defense. Block counts only with a shield equipped (the state's `hasShield`), whatever the sheet says.

### How double counting is prevented

- Defense changes exactly one number in `StatEngine.Apply`: `state.defense`, from Defense Rating
  (the game's conversion) and "+N Defense".
- `StatEngine` never adds defense to dodge, parry or block.
- `StatEngine.Baseline` records the defense the sheet was read with (`state.sheetDefense`).
- Every effect of defense is applied once, in `SurvivalModel.EHP`: miss, crit, crushing, and the
  difference `D − D_sheet` on dodge, parry and block (`SurvivalModel.Avoidance`).
- The baseline and every candidate go through the same two functions, with or without a shield.

Before 5.3.0 there were two bugs:
1. **Each point of defense from gear counted twice.** `StatEngine` added 0.04 % to dodge, parry and
   block, and the survival model added another 0.04 % through the defense gap.
2. **The defense already in the sheet was applied again.** The model took the sheet's dodge and
   added `(D − 5a) × 0.04`. A tank at 320 defense got +0.8 % dodge, parry and block it doesn't have,
   and someone who can't parry got a phantom 0.2 % against lower-level attackers.

`Tests/Phase1Tests.lua` fails if either comes back.

### Still unverified for Forever

- Against higher-level attackers, avoidance falls 0.2 % per level (0.04 × 5 weapon skill per
  level). Inferred from CMaNGOS; the sheet only shows your own level.
- Players can't crush (no crushing in PvP), and NPCs' extra dodge at higher skill doesn't apply to
  players (CMaNGOS).
- In PvP, CMaNGOS uses at least your maximum defense. The model uses your defense as it is.

## The metric that decides (5.3.0)

| Rule | Where |
|---|---|
| A tank (Protection, the "I tank" setting, or a threat stance, form or aura): **threat** | `Evaluator.MainMetric` |
| A healer: **healing**; else **damage**; with none of them, **survival** | `Evaluator.MainMetric` |
| An option's score: `(1 − mix) × main % + mix × EHP %`, mix = the build's damage / survival slider | `Evaluator.Score` |
| The best slot (rings, trinkets, one-handers) and the best bag partner (off-hand, shield, one-hander) are chosen by that score, after every option is evaluated; the first of equal options is kept | `Evaluator.PickBest` |
| The tooltip's verdict is the same score of the same option | `Bridge.Compare` (calls `Evaluator.Score`) |

Before 5.3.0:
- The engine chose by damage alone (or healing).
- The tooltip showed threat for tanks, mixed with survival by the slider.
- So a tank's ring could be put in the slot that was best for damage, and the verdict could be for
  a pairing it didn't pick by.

DPS, HPS, TPS and EHP stay separate numbers in every option, and in each stat's part (threat
included since 5.3.0). They're only mixed into the verdict.

### Intentional exceptions

- **The slider's mix is the build's (Bridge).** A tank found by a threat stance or aura but not set
  as one gets threat as its metric, and the non-tank survival share of its build. "I tank" (or
  Protection) gives both.
- **PvP numbers are their own** (`Evaluator.PvP`). They're never mixed into the verdict.
