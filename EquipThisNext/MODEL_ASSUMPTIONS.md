# Equip This!: model assumptions

What each calculation is based on, and how far to trust it. Every formula is in one of five classes:

| Class | Meaning |
|---|---|
| **Verified in Forever** | Seen working in the WoW: Forever client (an in-game test, numbers compared). |
| **Documented by Forever's UI** | Written in Forever's own client UI code (`Interface/AddOns/Blizzard_UIPanels_Game/Camelot/`, client 1.60.1.71091) or its API documentation. |
| **Generated** | Built from a known data source (Forever's game tables via wago.tools, Warcraft Logs). |
| **Inferred** | From observed behaviour, or from Classic server emulation (CMaNGOS Classic), not from Forever's own server (which isn't public). |
| **Assumed** | Classic 1.12 mechanics, not checked for Forever. Shown to the player as "assumed" where it matters. |

Phase 1 (5.3.0) covers defense and the choice of metric. Phase 2 (5.3.0) classifies every other
model below. Phase 3 (5.3.0) covers the rotations learned from your fights. Phase 4 (5.3.0) checks every class
and spec ("Classes and specs").

The assumptions that touch a character's numbers are listed with each comparison
(`Evaluator.Assumptions`). They show on the tooltip with Shift ("Assumed: ...") and in `/eqt model`,
so none of them is silent.

**Forever's UI files.** Forever's client loads `Camelot/PaperDollFrame.lua` first, then
`Camelot/PaperDollFrameStats.lua`; where both define a constant, the later file's value is the one
in effect. So:
- `BASE_ENEMY_DODGE_CHANCE` is 5 / 5.5 / 6 / 6.5. The retail "Task 67449" table (−4.5 ... 0) in
  the earlier file is replaced.
- `ATTACK_POWER_MAGIC_NUMBER` is 14, not 3.5.

**Forever-wide hit.** A level 42 Shaman with no hit gear or hit talents reads +5 % melee, off-hand,
ranged and spell hit (`GetHitModifier` and the others, in-game test). The models use the game's
number, so this is counted, whatever its cause.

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

## Melee (`Models/Melee.lua`)

| Formula | Class |
|---|---|
| Miss vs a target 0-3 levels above, at full weapon skill: 5.0 / 5.2 / 5.4 / 8.0 %, less your hit (6.0.4: +3 was 9.0) | Documented by Forever's UI: the character sheet's hit tooltip ("To never miss Raid Bosses: 8.00% Melee", "Lvl 60 Targets: 5.00% Melee"; seen in game). Its `meleeMissChances` table says 9.0 for +3 but the sheet doesn't use it; we follow the tooltip |
| The target's dodge, at full skill: 5.0 / 5.5 / 6.0 / 6.5 % | Documented by Forever's UI (`BASE_ENEMY_DODGE_CHANCE`, as loaded) |
| Weapon skill under or over full (5 × level): ±0.04 % miss and dodge a point. **5.3.0 fix:** this was the whole gap to the target's defense, adding the level difference the tables already have (+0.6 % miss and dodge vs a +3 boss) | Assumed (Classic's 0.04; CMaNGOS uses 0.1-0.4 vs NPCs past 10 points) |
| Dual wielding: +19 % miss for auto attacks, none for special attacks | Documented by Forever's UI (`DUAL_WIELD_HIT_PENALTY`) for the 19; Inferred (CMaNGOS) for specials |
| Off-hand hit: the game's own (`GetOffhandHitModifier` + hit rating; **5.3.0**: it used the main hand's) | Verified in Forever (read) |
| Off-hand damage: half | Assumed (Classic); talents that raise it aren't counted, shown as an assumption |
| Crit vs higher levels: −0.04 % per point of the target's defense over your skill | Assumed (Classic; CMaNGOS has −0.2 % a point vs NPCs). Shown as an assumption |
| Crits: double damage | Assumed (Classic); talents that raise it aren't counted |
| Glancing chance and penalty: `GetGlancingBlowChance` / `GetGlancingBlowPenalty` for your skill and the target's level | Verified in Forever (0.2.0 test: 12 % / −5 % same level ... 42 % / −39 % at +3). If unreadable: 10 % + 2 % a point, −5 % (Classic), and the comparison says so (confidence) |
| Target's parry: not counted (attacks from behind) | Assumed; shown to tanks, who attack from the front |
| Special attacks (Stormstrike...): one roll, the crit share inside the table | Assumed (a simplification of Classic's two rolls: overstates their crit a little) |
| Haste: the sheet's melee haste, less Flurry's while its buff is on you (6.0.2: GetMeleeHaste() includes it, 30 with Flurry up and 0 after, checked in game); Flurry up = 1 − (1 − crit)^swings | Verified (sheet, in game); Flurry's value: the buff seen on you, else per rank (TalentInterpreter: its source is shown) |
| Attack power to damage: AP / 14 × weapon speed | Documented by Forever's UI (`ATTACK_POWER_MAGIC_NUMBER`, as loaded) |

## Ranged (`Models/Ranged.lua`, hunters)

| Formula | Class |
|---|---|
| Miss and dodge: melee's tables, less ranged hit; your ranged weapon's skill under or over full moves them 0.04 % a point (**5.3.0**: skill wasn't counted) | Documented (tables); Assumed (0.04) |
| No glancing; crits double | Assumed (Classic) |
| Shot: the sheet's average ranged hit and speed, moved by gear; ammo and scopes are the flat part left | Verified in Forever (read) |
| "Attack Power" gear counts for ranged too; Agility's ranged crit = its melee crit | Assumed (Classic) |

## Spells and healing (`Models/Spells.lua`)

| Formula | Class |
|---|---|
| Spell miss vs 0-3 levels above: 4 / 5 / 6 / 17 %, less spell hit, down to 0 (6.0.3: no 1 % floor) | Documented by Forever's UI: `spellMissChances`, and the character sheet's hit tooltip ("To never miss Raid Bosses: 17.00% Spells", "Lvl 60 Targets: 4.00% Spells"; seen in game) |
| Spell crits 150 %; damage over time doesn't crit | Assumed (Classic). Shown as an assumption |
| No partial resists from the target's level | Assumed. Shown as an assumption |
| Spell damage and healing per spell: the game's spell data and coefficients (`Data/Generated.lua`) | Generated (Forever's client tables via wago.tools) |
| Healing: every point counts (no overhealing) | Assumed. Shown to healers |

## Mana

| Formula | Class |
|---|---|
| Mana per Intellect: 15 | Documented by Forever's UI (`MANA_PER_INTELLECT`; over `INTELLECT_BREAK`) |
| Regen while casting: the sheet's (`GetManaRegen`); Spirit's share per point: `GetManaRegenFromSpirit` / Spirit × casting / base | Verified (read); proportional per point: Assumed |
| Over a fight of N seconds (180 by default, `/eqt fight`) you spend your pool plus regen; a rotation that costs more is cast that much less | Assumed (the fight length); not applied to a rotation learned from your own fights |

## Item procs and use effects

| Formula | Class |
|---|---|
| Chance on hit: the item's own (tooltip or game data); procs a minute: `ppm × speed / 60` a hit | Generated or read; where neither has it, once a minute: Assumed, and the comparison says which item |
| Rate from Warcraft Logs where measured (`Data/MeasuredProcs.lua`) | Generated (Classic Era logs) |
| Internal cooldown: rate / (1 + rate × cooldown) | Inferred (the standard expected-value model) |
| A proc's spell damage: misses on the spell table, **with your spell hit (5.3.0: it ignored it)**; doesn't crit | Documented (table); Assumed (no crit) |
| A stat proc's uptime: 1 − e^(−rate × duration); a use effect: duration / cooldown | Inferred |

## Threat (`Models/Threat.lua`)

| Formula | Class |
|---|---|
| Threat = damage × the "mod threat" auras on you for its school (stances, forms, Righteous Fury, talents, class passives) | Generated (Forever's spell data) |
| Several modifiers multiply | Assumed |
| A talent's modifier × its rank | Assumed (its description shows rank 1's: unconfirmed, counted as such) |
| Abilities' own threat (Sunder Armor, Heroic Strike, Rockbiter...), healing threat, taunts: not counted | Shown to tanks as an assumption |

## Stat engine (`StatEngine.lua`)

| Formula | Class |
|---|---|
| Attack power, crit, dodge per stat point: the game's own conversions measured on your character (`GetAttackPowerForStat`, `GetCritChanceFromStat`...) | Verified in Forever |
| % per rating point: `GetCombatRatingBonusForCombatRatingValue` | Verified in Forever (0.2.0 test) |
| Health per Stamina: `UnitHPPerStamina` (else 10, listed as assumed) | Verified (read) |
| Armor per Agility 2; block value per Strength 1/20 | Documented by Forever's UI (`ARMOR_PER_AGILITY`, `BLOCK_VALUE_PER_STRENGTH`) |
| Talent conversions (Mental Dexterity: Intellect → attack power) | Verified on the sheet where measured; else per rank, counted as unconfirmed |

## Abilities (`AbilityInterpreter.lua`, `Evaluator.PhysicalScale`)

| Formula | Class |
|---|---|
| Weapon strikes: "N% weapon damage" from the spell's own description (the game resolves your talents into it), else game data; cooldown from the tooltip, else game data | Verified (read); each says its source |
| Windfury Weapon: its chance, extra attacks and attack power from its description | Verified in Forever (0.4.0 test, `/eqt measure` agreed) |
| Other physical abilities: your weapon's damage + AP at a normalized speed (1H 2.4, 2H 3.3, dagger 1.7, ranged 2.8), on the special attack table | Inferred (TBC's normalization; not confirmed for Forever). Shown as an assumption |
| How often each is used: learned from your fights, else Warcraft Logs, else on cooldown | See "Learned rotations" |

## Learned rotations (`Scanner/FightRecorder.lua`, `Evaluator.LearnRotation`)

After each fight the game's damage meter gives your damage and healing per spell. From that, each
ability's and spell's casts per second of fighting are learned, per class and talent tree.

| Behaviour | Class |
|---|---|
| Damage and healing per spell, per fight: `C_DamageMeter.GetCombatSessionSourceFromID` (types 0, 2) | Verified in Forever (read since 0.4.x; `/eqt measure` agreed with the model) |
| Casts = the spell's damage / the model's damage per cast, for that fight's character | Inferred (the model's per-cast damage is itself classified above) |
| "Fighting" time = combat time × auto-attack uptime (measured auto-attack damage / the model's) | Inferred: the model is always attacking, so rates are on its footing |
| Each fight learned with its own character, averaged weighted by fighting time | Inferred (5.3.0; was: damage added up over levels and divided by today's damage per cast) |
| Enemies in a fight: `C_DamageMeter.GetCombatSessionFromID(id, 10)` (EnemyDamageTaken), sources with damage | Verified in Forever (5.3.0 test: one enemy and a pack told apart) |
| More than one enemy took damage: the fight is left out | Inferred: area spells hit each enemy, so their rate per target comes out high. Anyone's damage counts, so in a group an enemy others hit counts too (cautious: fewer fights are learned from) |
| Enemy count unreadable: learned from as before, and counted ("enemies unread" in `/eqt model`) | Assumed one target. Never silent |
| Melee and ranged: an auto-attack reading under 0.15 (`MIN_UPTIME`): left out | Assumed (tuning): only fights with almost no melee (kiting). The melee model has no target armor and the run-in counts as not attacking, so normal fights read well under 1: 38-75 % in the 5.3.0 test (13 fights), and 0.5, then 0.3, left out normal fights. `/eqt model` shows the latest 10 readings |
| The target's armor isn't modelled (PvE): the reading counts it as time not attacking | Inferred, tested: spells' learned rates come out high by 1 / (1 − the armor's reduction), physical ones as played, so the share of damage each part has is your fights' own (`Phase3Tests`, armor 0 / 30 / 45 %). Verdicts follow those shares, so they aren't affected; the casts a minute shown for spells and the DPS total are (`/eqt model` says so). Correcting the spell rates alone would undervalue spell power; a mob armor value would be assumed (it isn't read) |
| A talent with fewer points than before: the averages start over; the old rotation is used until 10 new fights learn a new one | Inferred (a respec within the same tree). Talents not read are never taken for a respec |
| Learned from 10 fights (8 before 5.3.2), again every 3; older fights count half past 60 | Assumed (tuning) |
| Retrain (5.3.2): this spec's fight log, learned rotation and `/eqt measure` measurements are forgotten; the default rotation until learned again | Your choice |
| A log from before 5.3.0 (damage totals): replaced; the rotation learned from it is kept until relearned | Its totals can't be split back into fights |
| Abilities you started using while leveling count as unused in the fights before | Assumed; the halving past 60 fights lets it fade |

## Classes and specs (Phase 4)

Every spec is evaluated (27 tests, `Tests/ClassTests.lua`). What decides each one's verdict, and
how far its model goes before your own fights are learned from:

- **Default rotation:** "own logs" = Warcraft Logs for that spec (Generated); "borrowed" = the
  closest logged spec of your class, limited to abilities in your spellbook (Generated, a weaker
  fit); "assumed" = the spell model's own rotation; "none" = spells aren't counted until learned.
- Every spec's rotation is replaced by your own once 10 fights are learned from (Phase 3).

| Class | Spec | Kind (main metric) | Default rotation | Not modelled, or a weaker fit |
|---|---|---|---|---|
| Druid | Balance | caster (DPS) | assumed | |
| Druid | Feral Combat | melee (DPS; threat in Bear Form) | own logs | The logs are raid bear tanks (Maul): a cat's rotation until learned. Forms: see below |
| Druid | Restoration | healer (HPS) | own logs | |
| Hunter | Beast Mastery | ranged (DPS) | borrowed (Marksmanship) | Pet damage |
| Hunter | Marksmanship | ranged (DPS) | own logs | Pet damage |
| Hunter | Survival | ranged (DPS) | borrowed (Marksmanship) | Pet damage |
| Mage | Arcane | caster | borrowed (Fire) | |
| Mage | Fire, Frost | caster | own logs | |
| Paladin | Holy | healer | own logs | |
| Paladin | Protection | melee (threat) | none | Consecration, Holy Shield, Seal of Command (not in the spell data) |
| Paladin | Retribution | melee | none | Seal of Command, Consecration (not in the spell data) |
| Priest | Discipline | healer | borrowed (Holy) | |
| Priest | Holy | healer | own logs | |
| Priest | Shadow | caster | assumed | |
| Rogue | Assassination | melee | own logs | Poisons |
| Rogue | Combat, Subtlety | melee | borrowed (Assassination: a dagger rotation) | Poisons |
| Shaman | Elemental | caster | assumed | |
| Shaman | Enhancement | melee | none | Learned in game (5.3.0 test: Stormstrike, shocks, Lightning Shield) |
| Shaman | Restoration | healer | own logs | |
| Warlock | Affliction, Demonology | caster | borrowed (Destruction) | Pet damage; Life Tap (Stamina as mana) |
| Warlock | Destruction | caster | own logs | Pet damage; Life Tap |
| Warrior | Arms | melee | borrowed (Fury: no Mortal Strike until learned) | |
| Warrior | Fury | melee | own logs | |
| Warrior | Protection | melee (threat) | own logs | |

Casters' wands: their own damage isn't modelled; a wand's tooltip says so and lowers confidence.
What isn't modelled for your class is listed with each comparison ("Assumed: ...").

### Tanks

| Who | How it's known | Class |
|---|---|---|
| Protection (Warrior, Paladin) | The talent tree | Verified (read) |
| Any spec in a threat-raising stance, form or aura: Defensive Stance, Bear Form, Dire Bear Form, Righteous Fury | Forever's "mod threat" auras (Generated) on you | Generated. 5.3.0: the settings' mix, label and raid damage share now follow it too (they only knew Protection and the box) |
| Anyone else who tanks (an Enhancement shaman, a Retribution paladin off-tanking...) | "I tank", kept per spec | Your setting. Verified in game: an Enhancement shaman's threat with Spirit Weapons −30 % |

Threat counted: damage × the threat modifiers on you (Threat above). Not counted: abilities' own
threat (Sunder Armor, Maul, Heroic Strike, Rockbiter...), healing threat, and for a Protection
paladin Consecration and Holy Shield (not in the spell data). A paladin tank's threat is therefore
low before learning; learning doesn't add those spells either.

### Druid forms (5.3.0)

| Behaviour | Class |
|---|---|
| In any form, a druid fights with the Feral Combat skill (3014), not the weapon's | Documented by Forever's UI (`PaperDollFrame_GetEquippedWeaponSkillID`: `FERAL_WEAPON_SKILL` when `GetShapeshiftForm() ~= 0`) |
| In Cat and Bear Form a weapon's damage and speed don't count, only its stats | Inferred (Classic); not verified in Forever. Said with each comparison |
| A Feral Combat druid seen out of form is taken to fight in one | Assumed (gear is often compared in caster form); said with each comparison |
| The form's swing: the character sheet's, read in the form | Verified (read), when scanned in a form. Out of form, the weapon's swing stands in for it (the attack power's value per second is the same) |
| Moonkin Form: not a melee form | Inferred |

## Temporary debuffs (5.3.3)

| Behaviour | Class |
|---|---|
| Resurrection Sickness on you: numbers said to be off, confidence low (not corrected) | Seen in game: a +4 Defense ring read EHP −2.8 % with it on (about −2 % without). The debuff found by name, or Classic's spell ID 15007 (Inferred for Forever) |

## Your fights' numbers (6.0.1)

- **Damage (healing) a second** is all of it over all the fight seconds, as a damage meter shows it:
  the target's armor, misses and time not attacking are in it. The model's number is before armor.
- **Healing** is Blizzard's meter's `totalAmount` for your spells. Whether it leaves out overhealing
  (`overkillAmount`, assumed to be overhealing) isn't confirmed in game; Warcraft Logs' healing does.
  `/eqt probe heal` shows both. Healing that couldn't be read (hidden) is unavailable, never 0.
- **Places** come from `GetInstanceInfo`'s instance type and `ENCOUNTER_START` (Forever's API docs;
  not checked in game before 6.0.1). A raid boss is a raid fight with an encounter on; a dungeon boss
  stays "dungeon". Fights before 6.0.1 are "unknown".
- **Placement among Warcraft Logs players** only on fights like theirs: your raid-boss fights for raid
  kills (3 or more), your dungeon fights for dungeon pulls. Other fights are shown, not placed.
- **Tanks** are compared with tanks of their spec on raid bosses: damage a second (Warcraft Logs keeps
  no threat), and the share of melee swings missed, dodged or parried, and blocked, every attacker in
  the fight included. Yours is estimated from the sheet against the boss level used (Survival model).
  Shamans can tank on Forever but Warcraft Logs logs them as damage dealers or healers, and no log
  shows one tanking: in the 200 raid kills pulled no shaman took more than 6% of a fight's melee swings,
  and in 283 endgame dungeon reports of the last 30 days (709 shamans) none took the most melee damage
  (at most 13%, third most). So there are no shaman tank numbers. A shaman is treated as a tank with `/eqt role tank`.
- **Openers**: casts within 2.5 s before combat count with the fight when the fight has that spell's
  damage or healing and they were cast after the last fight ended. (6.0.1 fix: a fight starting
  under 2.5 s after the last one dropped them all, so chain pulling counted the opener's damage
  without its cast. The author's Flame Shock read 741 a cast, from fights before 6.0.1 and chain
  pulls; the 9 fights since: 584 with one opener still uncounted, model 578.)
- **How sure**: rotation and damage/healing are the standard error of their mean over recent fights
  (rotation: 8% / 15% for high / moderate; output: 5% / 10%); placement by your fights like theirs
  (10 / 3); reference by logged players (20 / 10). Overall confidence is capped: under 5 fights at
  most "developing", under 10 at most "established".

## Maelstrom Weapon and Stormstrike (6.0.1)

- From Forever's client tables (build 71427): the Maelstrom Weapon buff (408505) stacks to 5; each
  stack takes 20% off Lightning Bolt's cast time and mana cost and adds 15% to its damage, and the
  bolt uses it up. Stormstrike (17364) makes your next Lightning Bolt, Chain Lightning or Earth Shock
  on the target take 20% more (one charge).
- Assumed until your casts are counted: Lightning Bolt cast at 5 stacks (instant, no mana, +75%), as
  Enhancement players do; Stormstrike's charge on as many of those casts as your Stormstrikes cover
  (all of them when it isn't known). Only for a shaman who fights in melee (the stacks come from
  melee hits).
- A rotation learned from your fights is worked out against Blizzard's spell data alone and uses your
  own damage a cast, so both are already in it and aren't counted again; the model's number shown next
  to yours includes them. One fight of the author's (level 57): 792 a cast seen against about 1,030
  from the model with both, so not every bolt goes out at 5 stacks with a Stormstrike charge.

## Talents: damage, healing and crit damage (6.0.1 talent audit)

- Every class's talents from Forever's client tables (build 71427), by `tools/next/build_talents.py`
  into `Data/TalentMods.lua`: each talent's spell (TraitNodeEntry -> TraitDefinition), its "add %"
  modifiers (aura 108) on damage and healing (SpellModOp 0), periodic damage and healing (22) and the
  critical strike damage bonus (15), the spells they reach (EffectSpellClassMask against
  SpellClassOptions, kept to spells a class learns), and the value at each rank from Forever's rank
  curves (TraitDefinitionEffectPoints -> CurvePoint). A talent spell's base points are sometimes rank
  1's and sometimes the top rank's, so they're only used for 1-rank talents. 49 passive talents.
- Checked against the game: the shaman Flurry curve (6/12/18/24/30) gives 12% at rank 2, what the buff
  showed in game. Not yet checked in game: the rest.
- How they count: % damage on a spell's direct part (op 0), % periodic on its DoT or HoT (op 22), so a
  talent with both (Shadow Mastery, Call of Flame) counts each once. A crit damage bonus of +100%
  doubles what a crit adds: spells 150% -> 200%, melee and ranged 200% -> 300% (Impale 2/2, +20%:
  220%; Mortal Shots 5/5, +30%: Auto Shot 230%).
- A rotation learned from your fights keeps your own damage a cast (the % talents are in it already).
  Only a crit damage bonus moves it: by how much more a cast does with the bonus at the new crit than
  at your current crit, so crit from gear gets the worth the bonus adds. The same for abilities learned
  from your fights or the logs (Mortal Strike, Sinister Strike...). Warcraft Logs and assumed rotations
  use the model with all of them.
- Left out: talents you cast (Arcane Power, Shadowform, Ice Barrier, Bestial Wrath, Death Wish, Power
  Infusion): they're up only some of the time. Debuffs on the target (Hemorrhage, Stormstrike: its own
  model above). Talents changing pets' damage count only for the pet (its damage is counted as your
  fights show it: "Pets, totems and summons" below).
- Your % physical damage (UnitDamage's last value; Two-Handed Weapon Specialization, Bastion, Crusade,
  Lone Wolf...) is in your sheet's swing; attack power and weapon damage from gear now get it too
  (before, they were added without it). Ranged the same with UnitRangedDamage's.

## Buffs in your spells' tooltips (6.0.1 fix)

- A spell's damage is read from its tooltip (`C_Spell.GetSpellDescription`), and its cast time, mana
  and cooldown from the tooltip's lines: a rune spell's level scaling is only there (Molten Blast,
  Starsurge, Chaos Bolt keep one base number in the client tables). The game writes your talents and
  your buffs into these texts. A buff's (Maelstrom Weapon: Lightning Bolt +15% damage, -20% cast time
  and mana a stack) stayed until the next reading (an imbue put on, a spell learned, a login), and
  fights were worked out against it: the author's Lightning Bolt read about 7.7% high, so those fights
  learned too few casts of it and it showed 745 a cast for 803 seen. Earth Shock and Flame Shock,
  which none of those buffs touches, matched to 0.1%. Confirmed in game (6.0.1 m6g): Lightning
  Bolt rank 10 at 57 reads 395 to 434 with no stacks, 691 to 759 (x1.75, instant, no mana line) at 5.
- Spell power: the tooltip's amount has your spell damage (or healing) in it too. The same reading,
  395 to 434, is the client tables' 336 to 374 (as wide) moved up by 59, which is 0.714 x the ~83
  spell damage then (Mental Quickness). EQT added your spell power on top of it again, so the model's
  number for every spell read from a tooltip was too high (learned rotations, which keep your own
  damage a cast, only through the repair below). Your spell damage for the spell's school
  (`GetSpellBonusDamage`, healing: `GetSpellBonusHealing`) is now kept with each reading and taken
  out: base = tooltip / your % talents - share x that power; with no power kept, yours now.
- Temporary modifiers: `Data/TalentMods.lua` TEMP (generated, see DEVELOPMENT.md): every buff or
  debuff of a class (not passive; a set duration, or used up by casts) with "add" modifiers (aura 107
  or 108) on damage, periodic damage, effect values, cast time, mana or cooldown, and the spells
  each reaches. 133 in Forever 71427, druid, hunter, mage, paladin, priest, shaman and warlock (none
  for warriors and rogues: Stormstrike and Windfury Weapon, the strikes and imbues read from
  tooltips, have none). Forms and set bonuses (Moonkin Form, Metamorphosis) are always there while
  they apply, so their tooltips are right: left out.
- While one is up, the tooltips it reaches aren't read: the session's last reading of that rank is
  kept; with none (logged in with it up), game data is used, fights don't learn that spell, and the
  tooltip is read again at each aura change until it's gone (AbilityScanner, CharacterScanner).
- Saved spell rates are made again once from each spell's own damage (or healing) in all the fights
  over its spell data now (FR.RepairStrikes, `spellsBase`), as strikes were; not while a tooltip is
  held back.
- Talents: your % damage and % periodic talents are in a tooltip's amount already (as Elemental
  Weapons is in Windfury Weapon's), so 6.0.1's talent audit counted them twice there (Warcraft Logs
  and assumed rotations; learned ones keep your own damage). A tooltip's amount is divided by them
  to get the spell data alone; they're applied once on top (Model Breakdown's base shows it without
  them). Inferred (the game resolves buffs' modifiers and spell power into these texts, both seen in
  game); not checked against a talent's tooltip in game yet.

## Pets, totems and summons (6.0.1 fix)

- Blizzard's meter lists your pets', totems' and summons' damage under you: each entry
  (DamageMeterCombatSpell, Forever's API docs 1.60.1.71346) has spellID, totalAmount and creatureName.
  Equip This! read it by spell alone, so a summon's spell named like one of yours was counted as
  yours. Searing Totem's bolts (3606, 6350, 6351, 6352, 10435, 10436) are named "Attack" in Forever's
  client tables, as your auto attack (6603) is: an Enhancement shaman's Searing Totem was counted as
  their auto attacks, which also set how long they were taken to be attacking, so every learned rate
  moved with it. A pet's melee would be the same if the meter gives it 6603 (not seen in game).
- Now an entry with a creatureName (not empty, not your own name) is that creature's, kept under its
  name (MeterAPI.Creature). When the meter gives no name, a spell named "Attack" that a class spell's
  tooltip points to is its summoner's (Data/Generated.lua summons: Searing Totem's, from the client
  tables). Seen in game (/eqt probe meter, m6k): Searing Totem's bolt (10435) with creatureName
  "Searing Totem V", your own entries with it empty. Not yet seen for a hunter's or warlock's pet.
  A totem's or one of your spells' rank is left off its name (MeterAPI.BaseName: "Searing Totem"), so
  the next rank goes on learning; a pet's own name is kept as it is. Saved under a rank's name: put
  under the base name once (FR.RepairStrikes).
- A summon that is one of your spells (Searing Totem, Magma Totem) is learned as that spell: its damage
  a cast (all of a totem's damage over its life) from your fights. Any other (a hunter's or warlock's
  pet) is a part of its own: its damage a second of fighting as your fights show it, the same whatever
  you wear (Classic: pets' and totems' damage doesn't grow with your gear; not checked for Forever).
  Its threat is its own, so it isn't in yours. Never learned as one of your physical abilities.
- The opt-in shared records list summons as "summon": a pet's own name (a hunter names theirs) never
  goes in.
- Fights recorded before this keep a summon's damage where it was counted (Searing Totem's in your
  auto attacks): /eqt retrain starts over.

## Strikes learned from your fights (6.0.1 fix)

- A strike's casts a second worked out from its damage (Evaluator.LearnRotation) were divided by the
  model's damage a use with the learned scale already in it. With counted casts the scale is the rate
  from damage over the counted rate, so each relearning divided by the last: it settled at the square
  root of the true ratio (the author's Stormstrike: 207 seen, model 345, true x0.60, shown x0.80, 276).
  Now divided by the model's damage a use alone (rawPerCast), as spells are. Saved strike rates are
  made again once from each strike's own damage over the current model's damage a use alone
  (FR.RepairStrikes, when the context is next made), and the learned rotation with them.
- Physical abilities from the logs or your fights (Mortal Strike, Sinister Strike, Shred, Multi-Shot,
  Holy Strike...) were skipped by LearnRotation while the rotation in use already had them (taken as
  ones the model works out per cast), so a new character's fights didn't teach them over the logs'
  rotation, and learning flip-flopped after that. Now always learned. Saved ones are made again once
  from each ability's damage in all fights over its scale now (FR.RepairStrikes). A test plays 40
  fights at 60% of the model for each of the 27 specs and checks every spell, heal, strike and
  physical ability settles at 60%.
- DPS parts' casts a minute (/eqt model) are a minute of auto-attacking as measured; the target's
  armor shortens that, so they read about 2x the counted line's casts a minute of fighting. Unchanged.
