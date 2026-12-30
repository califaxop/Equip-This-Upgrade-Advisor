# Changelog

## 6.0.8

- We've updated Equip This! for WoW: Forever's latest build (1.60.1.71619): Mage spells (Fireball, Fire Blast, Scorch, Pyroblast, Arcane Missiles, Arcane Blast, Arcane Wrath) hit harder, Holy Shock and Penance heal for twice as much, Riptide's cooldown is 8 seconds and its heal over time gains twice as much from healing power, and Eureka! now covers Arcane Barrage and Arcane Wrath. Gear comparisons for Mages, Holy Paladins, Discipline Priests and Restoration Shamans use the new values.

## 6.0.7

- We've fixed characters with the same first name sharing their presets and What-If scenarios: WoW: Forever names have a surname, and Equip This! now keeps them by full name. Presets go to the character whose class they're for (a Shaman's to the Shaman, not to a Warrior of the same name); What-Ifs, your raid choice and the welcome carry over.

## 6.0.6

- We've made Equip This! ready for WoW: Forever 1.60.2 (on the test realm now): it lists both 1.60.1 and 1.60.2, so it won't show as out of date when 1.60.2 arrives. We checked what it uses against 1.60.2's code and nothing it needs changes.

## 6.0.5

- We've fixed crafted items (the ones that say "Made by") not being read at all: Model Breakdown said they were "still loading" forever, and comparisons for their slots and their set bonuses (Ironfeather Armor...) left them out. Their item links carry who made them, which Equip This! didn't expect. Items with no stats on them (a totem, libram or idol, or a trinket with only a Use: or Equip: effect) are now read as having no stats too, and if an item really is still loading, the Overview says which slot it's in.
- We've moved your hit cap line to the top of Model Breakdown's Overview (Your numbers, open by default), so the green "Hit capped" note, or how much hit you still need, is the first thing you see. It was under Your character, which starts closed.

## 6.0.4

- We've matched the melee hit cap to Forever's own character sheet too: 8% hit means your attacks never miss a raid boss (it was 9%). Melee hit's worth in your stat weights and the hit lines on tooltips now follow it, for melee classes, hunters and tanks. New: Model Breakdown's Overview and Stat Weights now say in green when you're hit capped (8% melee, 17% spells against a raid boss), so you know more hit does nothing.

## 6.0.3

- We've matched the spell hit cap to Forever's own character sheet: 17% spell hit means your spells never miss a raid boss (it was 16%, from Classic's rule that 1% of spells always miss, which Forever's sheet doesn't have), and 4% an enemy of your level. Casters' hit on tooltips, the hit cap in Model Breakdown, and spell hit's worth in your stat weights now follow it.

## 6.0.2

- We've tidied up Model Breakdown's Your fights table: Model and Learned (each ability's share of the model's damage and of your fights'), DPS (its damage a second in your fights, Auto Attack and Windfury included) and Dmg/cast. Dmg/cast now shows only for what you cast: totems no longer show all they did between drops as one cast (Windfury Totem's 1,092).
- We've fixed Enhancement shamans' and warriors' Auto Attack reading low next to your fights (23% for 29% seen): a character sheet read just after a fight, with Flurry still on you, already had Flurry's attack speed in it, and the model added Flurry again, so the time you spent auto-attacking was underestimated. Flurry now counts once. Fights learned before this catch up as new ones come in.
- We've fixed Windfury's row in Model Breakdown's Your fights showing 0.1 casts a minute and tens of thousands of damage a cast: putting the imbue on your weapon was counted as a cast. A weapon imbue's row now shows its share of your damage only, as Auto Attack does.

## 6.0.1

- We've made the damage and healing a second Equip This! learns from your fights add up all of your damage (or healing) over all of your fight time, as a damage meter does, so a 10-second burst no longer counts as much as a 5-minute fight. Damage and healing are also kept apart: off-healing no longer shrinks your damage shares, and healing that couldn't be read is left out instead of counted as none.
- We've made Equip This! remember your talents and gear with each fight: a respec keeps your old build's learning apart (going back to it brings it back), points added while leveling keep learning going, and Model Breakdown says how many of your recent fights were with other talents or gear. After a respec, holding Shift on a tooltip says it's relearning for your new talents.
- We've made Equip This! note where each fight was (out in the world, a dungeon, a raid, or a raid boss) and place you among Warcraft Logs players only on fights like theirs: raid bosses for raid kills, dungeons for dungeon pulls. Otherwise your number is shown, not placed, with why. /eqt model counts your fights by place.
- We've added tank numbers from Forever's Warcraft Logs: Protection warriors, Protection paladins and bear druids are compared with tanks of their spec (damage a second, and the share of boss swings they avoided and blocked, next to your character sheet's), never with damage dealers. Bears no longer get Feral cats' damage numbers. Shamans can tank on Forever but Warcraft Logs doesn't list them as tanks, so a shaman tank is told there's nothing to compare with.
- We've added healers' healing a second next to healers of your spec on raid bosses, with a note that Warcraft Logs leaves out overhealing (whether Blizzard's meter does isn't confirmed yet). New: /eqt probe heal shows your last fight's healing and overhealing per spell.
- We've made "how sure" stricter and clearer: a few alike fights can't read "high" any more (under 5 fights at most "developing", under 10 at most "established"), and Model Breakdown rates your rotation, damage, healing, your place among other players, and their numbers each on its own.
- We've made a spell you cast just before a pull (within 2.5 seconds, like an opening Lightning Bolt or Flame Shock) count with that fight, so its damage a cast isn't overstated, also when you pull the next enemy right after the last one dies.
- We've added Forever's Maelstrom Weapon and Stormstrike to Lightning Bolt for Enhancement shamans: until your own fights are counted, Lightning Bolt is taken as cast at 5 stacks (instant, no mana, +75% damage), and Stormstrike's +20% counts on your next Lightning Bolt, Chain Lightning or Earth Shock (as many as your Stormstrikes cover). Once your casts are counted, your own damage a cast is used, as before; the model's number next to it now includes both.
- We've gone through every class's talents in Forever's client tables. Talents that raise your critical strike damage (Elemental Fury, Ice Shards, Ruin, Vengeance, Pandemic, Impale, Lethality, Natural Instinct, Mortal Shots...) now give crit from gear the extra worth they add, and talents that add a % to a spell's or ability's damage or healing (Concussion, Call of Flame, Shadow Mastery, Purification...) count until your own fights show your damage a cast. Flurry now uses Forever's own value for each rank (shamans 6/12/18/24/30%, warriors 10/20/30%). Fixed: talents that raise all of your physical damage (Two-Handed Weapon Specialization...) now also raise what attack power and weapon damage from gear add, as your character sheet does.
- We've fixed what Equip This! learns from your fights for melee and ranged abilities, for every class: Stormstrike's damage a use settled partway between the model's number and yours (276 shown for 207 seen), and physical abilities such as Mortal Strike, Sinister Strike, Shred or Multi-Shot were only learned from some of your fights while the starting rotation from Warcraft Logs had them. Both now settle at what your fights show (checked for all 27 specs), and the fights you've already recorded are corrected once, the first time Equip This! works anything out after the update.
- We've fixed buffs leaking into what Equip This! reads from your spells' tooltips, for every class: a spell's damage, cast time, mana and cooldown were read from its tooltip, and while a buff that changes it was up (Maelstrom Weapon, Clearcasting, Nature's Swiftness, Presence of Mind, Arcane Power, Inner Focus, Shadow Trance and the rest from Forever's client tables, 133 in all) the tooltip had the buff in it and kept it until the next reading. A Lightning Bolt read at one Maelstrom Weapon stack showed 745 a cast against the 803 your fights saw. Now a tooltip is read again once the buff is gone, your saved spells are worked out again once from their own damage, and your spell power and % damage talents, which the game also writes into a tooltip, count once instead of twice (a Lightning Bolt tooltip of 395 to 434 is Blizzard's 336 to 374 plus your spell power).
- We've fixed your pets', totems' and summons' damage being counted as yours, for every class: Blizzard's meter lists it under you, and Searing Totem's bolts are named "Attack" as your auto attack is, so an Enhancement shaman's Searing Totem was counted as their own swings (and how long they were taken to be attacking, which every learned number depends on). A hunter's pet's melee could be the same. Now each pet, totem or summon is kept by the creature's own name: one that is your spell (Searing Totem, Magma Totem) is learned as that spell, any other (a hunter's or warlock's pet) counts as your fights show it, the same whatever you wear. /eqt probe meter shows what Blizzard's meter gives. Fights from before keep it where it was: /eqt retrain starts over.
- We've made every command work under /eqt: the engine's checks that were only under /eqn (/eqt measure, /eqt weights, /eqt probe heal...) are now there too, and /eqt help lists them all. /eqn still works. (One slot's item stats are /eqt slot <number>, since /eqt item is the full working for an item.) Fixed: /eqn fight, /eqn pvp and /eqn role didn't stick (the settings window's own values replaced them); they now change those settings (Mana needs to last, PvP numbers too, I tank).
- We've tagged every new number in Model Breakdown with where it comes from (Observed: your fights; Warcraft Logs; Inferred: Equip This!'s estimate), and say Unavailable instead of showing 0 when something can't be read.
- We've updated Equip This!'s spell and item data to Forever's latest client (1.60.1.71427): Mend Pet's larger heals and the new Taldramir, the Whispering Wood. No verdict changes.

## 6.0.0

- We've made Equip This! start over any part of its saved data it can't read (a damaged or hand-edited SavedVariables file), with a line in chat at login, instead of stopping with an error; your settings and other fights are kept. Also fixed: /eqn status listed every equipment slot as missing on Forever, and two /eqn help lines showed garbled (/eqn diagnostics now works too).
- We've made tooltips stay ready while nothing about your character changed: a buff renewing or Blizzard sending your stats again no longer makes every item compare again (20 buff renewals with tooltips open went from ~45 ms to ~14 ms in our tests). Model Breakdown's pack tables and Model health also reuse your packs' numbers until your next fight.
- We've made the tooltip answer first: one line with the verdict and what it's against ("Downgrade -1.0% vs [Royal Decorated Armor]"), then one line for each number your build counts with the 2 stats that move it most ("EHP -7.9% (-26 Stamina, -56 Armor)"). Hold Shift for the rest: numbers your build doesn't count (HPS for a damage dealer), your damage/survival mix and the enchant lines.
- We've added your hit cap: on items that change your hit, the tooltip says how much more hit you need so your melee, ranged or spell attacks stop missing and what the item changes (for example "You need 3% more hit for the melee hit cap (9%); 1.5% with this item"), or that its hit would be wasted. Model Breakdown's Overview and Stat Weights say it too. Against a raid boss the cap is 9% for melee and ranged, dual wielders included, and 16% for spells. Healers don't get the line: heals can't miss.
- We've made every way Forever's items word hit count: spell hit ("chance to hit with spells", "Spell Hit chance"), ranged hit ("with ranged weapons"), off-hand hit, "all spells and attacks", and the same on use effects, procs and set bonuses. Before, items with these lines showed them as "Not counted" and their hit wasn't valued.
- We've made enchants count, with a line of their own on Shift whenever one is in the picture, saying what it adds for your build: "Enchanted with [Stamina +5 and Armor +40]: +0.2% for your build", and when yours is different, "If enchanted with [Stamina +10] (yours) instead: +0.6% for your build". An item is judged with its own enchant, and an enchant's hit (a +3% Hit scope, a +1% Hit head or leg enchant) moves the hit cap line too. Enchants that aren't plain stats (procs like Crusader, runes) say they aren't counted.
- We've renamed "About the same" to "Sidegrade", now with its %, and lowered it from 1% to 0.2% either way: an item 0.2% better or worse for your build is an Upgrade or Downgrade. Numbers an item moves by 0.2% or more now show too.
- We've fixed fights against a pack being learned as single-target fights: Blizzard's damage meter could count several enemies as one, so area spells (an Enhancement shaman's Fire Nova and Magma Totem) looked like part of your single-target rotation. Enemies are now also counted from nameplates (keep enemy nameplates on), your rotation is learned again from your next 10 single-target fights, and /eqn model lists each fight's count.
- We've fixed Spirit Weapons always counting as 30% less threat: on Forever it's 30% less only without Rockbiter Weapon, and 30% more while Rockbiter Weapon is on one of your weapons. Threat now follows your imbue (Rockbiter's own extra threat isn't counted yet: Blizzard's data doesn't give its size).
- We've fixed Windfury Weapon being counted twice for Enhancement shamans: Warcraft Logs' Windfury Weapon damage (about a quarter of the spec's) was added on top of the Windfury on your weapon, and was counted even with Rockbiter Weapon on. Your imbue's damage now only comes from the imbue you actually have on.
- We've added "Your fights" to Model Breakdown's DPS section: switch between your single-target fights and small (2-3) or large (4+) packs to see how many fights each has, how long they were, the damage a second seen there next to the model's, and ability by ability your share of damage, casts a minute and damage a cast next to what Blizzard's data gives. Also new: "You and Warcraft Logs raiders" (your casts a minute next to raiders', and whether a difference means anything), "Model health" on the Overview, which abilities each stat helps most, and one "How sure" for every verdict (where your rotation comes from, how many fights it rests on, close calls).
- We've made Equip This! learn from what you actually cast: your casts are counted as you fight (not worked out from damage), fights against 2-3 or 4+ enemies are kept apart from single-target fights (gear is still judged on single target), older fights fade so the rotation follows how you play now, and an unusual fight counts for less. /eqn model shows each kind of fight, how sure Equip This! is about your rotation, and your casts a minute. Your fights so far are kept.
- We've added Windfury Totem to Enhancement shamans' damage: on Forever it's its own 20% chance for an extra attack with more attack power, on top of your Windfury Weapon (not instead of it). How much of the time it's up for you is learned from its damage in your fights (Warcraft Logs raiders' until then), and Model Breakdown's DPS section shows it with its "Up" %. Before, it was either missing or counted as a plain ability.
- We've added where you stand among players of your spec on WoW: Forever's Warcraft Logs: Model Breakdown's DPS section shows their damage a second (from the slower quarter to the top tenth, with how many players) on raid bosses, and, when you switch to small or large packs, in dungeon pulls of that size, along with how they use their abilities there. At level 60 it places your own fights among them. The Overview also lists their weapon setups, the items most of them wear where you wear none of those, and their set bonuses, with how those players did kept apart from how many use them. It's for context only and changes no number. Equip This! keeps only your class's data once you log in, and says which dates the data covers (the new raids' first clears, and the last 30 days of dungeons).
- We've fixed healers' overhealing in Forever's raids not being shown since 5.7.0: the share is back in Model Breakdown and the tooltips' assumptions.
- We've added a Buffs line to Model health: it names the temporary buffs on you (world buffs, flasks, food, blessings), since your numbers include them while they're on.

## 5.7.0

- We've switched Raid at 60 to WoW: Forever's own raids: The Barrow Deeps, Hyjal Summit and Onyxia's Lair. How much of what hits you is magic, its schools and how hard the bosses swing are now measured on Forever's own Warcraft Logs from recent public raid kills. If you had a Classic raid picked, pick one of these.
- We've rebuilt the default rotations (used until Equip This! learns yours) from those Forever raid kills for all 27 specs, healers included.
- We've added "Your build next to other raiders'" to Model Breakdown's Overview: the talents at least half of your spec's raiders take that you don't (or take fewer ranks of), and the enchant most of them use in each slot. It's for you to judge: it changes no number.
- We've fixed spells that hit harder on Forever than Blizzard's spell data says (a hunter's Serpent Sting, an Enhancement shaman's Lightning Bolt) being counted as cast far more often than players cast them, which made spell damage look worth much more for those specs.
- We've shown how much of your spec's healing is overhealing in Forever's raids (Model Breakdown and the tooltips' assumptions). All of your healing still counts, so no verdict changes.
- We've measured how often the Highborne Research Tablet's Arcane damage goes off on Forever's raid logs (about 6.6 times a minute for melee and ranged), instead of assuming once a minute.

## 5.6.1

- We've fixed items that go in your weapon slot but have no weapon damage (like the Torch of Retribution quest item) being judged as if you kept your current weapon's damage: they now count as no weapon, so they show as the big downgrade they are.

## 5.6.0

- We've added build presets you can link to sets in Blizzard's Equipment Manager: click the gear icon on a set, then "Equip This! build", and pick a preset in the small Build Presets window. Putting that set on switches Equip This! to it, so a tank set is judged for tanking and a healing set for healing.
- We've added a Build Presets window, like Proc This!'s list: "+ New preset", "Edit" (name, spec, build, weighing, tanking) and "Delete". Open it from a set's gear icon, or from Settings, Your Build, "Manage presets...".
- We've fixed a spec picked in the settings carrying over to characters of other classes: there it now counts as Auto.

## 5.5.0

- We've added Model Breakdown to your character panel (its own tab at the side): how Equip This! sees your character, section by section: Overview, DPS, Healing, Survivability, Stat Weights, Recommended Stats, What-If and Methodology.
- We've shown every number apart with where it comes from (measured, learned from your fights, Blizzard's data, inferred or assumed), and each ability's damage, healing and mana worked out step by step.
- We've added What-If: try more or less of any stat, or gear you don't wear (drop or shift-click an item, or pick one from your bags), in up to 8 scenarios per character, and see why the numbers change. Nothing of your real character changes.
- We've added Recommended Stats, the stats that raise your build's score the most, and put your build's weighing slider on the Overview.
- We've added Methodology: the formulas behind each number, how an item's verdict is reached, any item taken apart step by step (and sent to What-If), and the assumptions in use.

## 5.4.4

- We've fixed the addon's description at the top of the settings window running under the search box when several of our addons are installed: it now stops short of it, in a smaller font on two lines when it's long.

## 5.4.3

- We've called Blizzard's damage meter, tables and character sheet Blizzard's in the settings and chat, rather than "the game's".

## 5.4.2

- Data refreshed from Blizzard's tables (build 1.60.1.71346, was 71091): Seal of Fury and
  Judgement of Fury deal less (coefficient 0.1 -> 0.082 and 0.429 -> 0.352, lower base), Holy
  Shock heals more (+20% base) and Righteous Fury's threat on every school is +80% (was +33%).

## 5.4.0

- Block value counts at the level cap. Survivability weighed a block against an enemy's raw swing
  of 2 x its level (about 126 from a level 63 boss), which any block absorbed whole, so more block
  value was worth nothing. It now uses the median raw swing of the raid's bosses (Raid at 60:
  Molten Core 2656, Blackwing Lair 4150, Ahn'Qiraj 3560, Naxxramas 6640, before your armor),
  inferred from the public CMaNGOS Classic database since Forever's own isn't public. While
  leveling a normal mob's 2 x level stays (close to that database's median), and a tank's is an
  elite's, 3 times that (elites there hit 2.6 to 3.3 times as hard as normal mobs of their level),
  so block value counts for tanks on the way to 60 too.
- Shield Slam's damage is its rank's base (430, 505, 580, 655 from Forever's spell tables) plus
  your block value, as its description says ("increased by your Block Value"), instead of scaling
  with your weapon. Block value then raises a warrior's damage and threat too. It counts once Equip
  This! has learned your rotation from your fights (Learn from my fights): the default Protection
  rotation, from Classic logs, has no Shield Slam.
- Expertise counts. It was read from your character sheet but never used. As in Blizzard's own
  GetEnemyDodgeChance / GetEnemyParryChance, expertise (a %) takes off the target's dodge, and what's
  over the dodge comes off its parry. Tanks face their target, so their attacks can be parried (the
  client's own tables, read in game: 6.5% dodge and 3% parry against a boss in Forever's paper doll
  code; everyone else is taken to attack from behind, where nothing is parried). Expertise now raises
  a tank's damage and threat up to its caps.
- Bear Form, Dire Bear Form and Moonkin Form raise the armor from items (+180%, +360% and +360% on
  Forever, read from its spell tables): items' armor is valued that way while you're in the form, and
  for a Feral Combat druid who tanks seen out of form (Dire Bear Form once known). Armor was worth
  about a quarter of what it should be for a bear.
- Thick Hide (Forever's version gives base armor for Defense skill in bear) counts: read from the
  talent's own description in game, so Defense is worth more to a bear.
- Parry on gear no longer counts for characters with no parry (druids, shamans without it).
- The melee hit cap stays at 9% against a boss three levels up: that's Forever's own paper doll
  (meleeMissChances 5.0 / 5.2 / 5.4 / 9.0), which some guides give as 8%.
- `/eqn model` shows the target's dodge and parry from Blizzard's tables, your expertise, whether
  you face the target, and your form's armor bonus and Thick Hide.
- Resistances follow the raid you pick: its magic is weighed by school, measured on Warcraft Logs
  (4.3.0's mixes), so Fire resistance counts in Molten Core and Blackwing Lair, Nature in
  Ahn'Qiraj. Raid at 60 has a new "Not picked yet" (the default): Naxxramas' numbers, with every
  resistance counted the same. Picking Naxxramas is now kept as a choice.

## 5.3.6

- We've added a Changelogs tab to the settings window (the note icon at the end of the icon row): the latest changes to each of our addons you have installed.

## 5.3.5

- A number an item changes by less than 1 % either way (e.g. "HPS -0.4%") is no longer shown on
  its tooltip (5.3.4 hid only 0.0 %), the same 1 % as an "About the same" verdict. Shift's "From:"
  breakdown still lists the small parts.

## 5.3.4

- Fixed: gear changed just before combat was still compared as it was before (a ring taken off read
  as Equipped; the one put on was compared against it), since your gear is read again only after
  combat. Until then tooltips now say "Gear will be re-evaluated after combat".
- A number the item doesn't change (0.0 %, e.g. "HPS +0.0%") is no longer shown on its tooltip.
- A verdict under 1 % either way now reads "About the same" (was under 0.1 %): too small to act on.
  Such an item doesn't glow as the best quest reward.

## 5.3.3

- Resurrection Sickness lowers your stats while it lasts, and Equip This! reads your character as it
  is: while it's on you, tooltips say "Resurrection Sickness: numbers are off until it wears off",
  confidence is low, and /eqt model says so. When it wears off your character is read again.

## 5.3.2

- New: Retrain (/eqt > Fight Logs, or /eqt retrain). After asking, it forgets what Equip This!
  learned of how you play in this spec (its fights and /eqn measure's measurements; other specs are
  kept) and learns it again from your next fights. Until then comparisons use the default rotation.
- Learning now takes 10 fights against a single enemy (was 8): a better sample.
- While learning, a chat line after each fight says how far it's got ("learning how you play: 4 of
  10 fights"), or why a fight wasn't counted (more than one enemy, too little auto-attacking).
  Quiet once learned.

Earlier versions: README.md, "Recent changes". The engine's development notes: EquipThisNext/DEVELOPMENT.md.

## 5.3.1

- New: a welcome window for each character, in the settings' design: Equip This! learns how you
  play from your fights (8 against a single enemy), and what it uses until then for your spec.
  "Don't show this again" makes it a chat line for your other characters. It can be turned back on
  in /eqt > Fight Logs; /eqt welcome opens it any time.
- Quest rewards: the upgrade reads "Upgrade for your build" (was "Best for <spec, build>"), the
  best to sell "Best Vendor Price" (was "Sells for most").
- Shift on an item shows how far the learning has got ("Learning your rotation from your fights:
  3 of 8"), as does the Fight Logs page; a chat line says when it's learned.

## 5.3.0 (engineering review, Phase 1: evaluation correctness)

- Fixed: Defense was counted twice. Each point from gear added its dodge, parry and block twice, and
  the defense already on your character sheet was added again. Tanks' survival was overrated, and
  Defense gear looked better than it is. It's now applied once, by Blizzard's own rules (EquipThisNext/MODEL_ASSUMPTIONS.md).
- Fixed: a character who can't parry (or dodge) could get a little parry from Defense.
- Fixed: "+N Defense" raised dodge only; it now counts like Defense Rating.
- Fixed: if Defense couldn't be read, it counted as 0, as if every hit were a crit. It's now
  5 x level, and the tooltip says it's assumed.
- Fixed: the slot an item replaces (rings, trinkets) and the item it's paired with from your bags were
  chosen by damage alone, while the verdict used threat for tanks and your build's damage / survival
  mix. Both now use the same: threat for tanks, and your mix.
- Fixed: a hunter's bow, gun or crossbow said "its own damage isn't modelled yet" (and lowered the
  confidence) though it is.
- A tank's "where the numbers come from" shows threat for each stat.
- New: `/eqn defense`: your miss, dodge, parry, block, crit and crushing chances against each
  attacker level, and how to check them in game.

Phase 2: model accuracy
- Fixed: against higher-level targets your melee miss and the target's dodge counted the level
  difference twice (+0.6 % each vs a boss), for auto attacks and abilities.
- Fixed: weapons that proc spell damage ignored your spell hit, so they were undervalued.
- Fixed: the off-hand now uses its own hit (the game reports it apart), and a hunter's ranged
  weapon skill now counts.
- Shift on a tooltip lists what the model assumes for your character ("Assumed: ..."), e.g. a
  tank's parry and ability threat, or a healer's overhealing. `/eqn model` shows it too.
- Every formula is classified by source and confidence (EquipThisNext/MODEL_ASSUMPTIONS.md).
- Fixed: "Increased Defense +N" counted twice (it's also in Blizzard's stat table as Defense Rating).
- Fixed: after a /reload or login, "I tank" and your damage / survival mix weren't used by the
  numbers (only by the label) until you changed a setting.
- Fixed: a stat's internal name ("DEFENSE_SKILL") on the tooltip; every stat has a readable name.

Phase 3: learned rotations
- Fixed: fights from earlier levels made the rotation learned from your fights come out low
  (fewer casts than you made). Each fight is now learned with that fight's character.
- Fights against more than one enemy are no longer learned from (area spells counted once per
  enemy hit), nor melee and ranged fights with little auto-attacking.
- A respec starts the learning over; your rotation from before is used until the new one is learned.
- `/eqn model` shows how many fights were learned from and how many were left out, and why.

Phase 4: classes and specs
- Fixed: druids in Cat or Bear Form were scored on a weapon's damage, which forms don't use; now
  only its stats count, and the Feral Combat skill is used (Forever's character sheet does).
- Fixed: tanking in any spec by stance, form or aura (Defensive Stance, Bear Form, Righteous Fury)
  now also sets your build's mix, label and raid damage share; "I tank" shows it.
- Fixed: a worn ring (or trinket) that isn't unique was compared against the one in your other
  slot, as if you had a second copy; it now says Equipped.
- Fixed: the confidence line mentioned rage and energy to classes that don't use them.
- What isn't modelled for your class is listed on Shift: pets, poisons, a paladin's Consecration,
  Holy Shield and Seal of Command.

Phase 5: tests
- More tests (201): dual wielding, two-handers and shields, trinkets, and every class and spec with
  every kind of item. They run automatically, and a release stops if one fails.
