# Model Breakdown: architecture audit (milestone 1)

This is the Phase 0 audit for the Model Breakdown tab, done against Equip This! 5.4.4 and Forever's
client UI source (Blizzard_UIPanels_Game/Camelot). It records what the later milestones build on.

## 1. Forever's character panel
- **Not Blizzard's classic PaperDollFrame tabs.** Forever ships its own "Camelot" CharacterFrame (`CharacterFrameMixin`, 631x484, or 398 wide with the right pane closed). It has two panes, `LeftPaneHost` (398) and `RightPaneHost` (233), and vertical side tabs `CharacterFrame.ModeTabs.Tabs[1..6]`. Each tab uses `CharacterFrameModeSideTabTemplate`, which inherits `LargeSideTabButtonTemplate` with `SidePanelTabButtonMixin`.
- **How a tab switches.** Clicking a tab runs `OnModeTabClicked`, then `ToggleCharacter(frameName, true)`, then `ShowSubFrame`. `ShowSubFrame` walks the global `CHARACTERFRAME_SUBFRAMES` (PaperDoll, Reputation, Token, PVPRank, Skills, Statistics). Last comes `RefreshDisplay`: size, portrait, title and `SetSelectedModeTabByFrame`.
- **Registering a new tab.** There's no API for it. Joining Blizzard's flow would mean writing to `CHARACTERFRAME_SUBFRAMES`, `ModeTabs.Tabs`, `activeSubframe` and `selectedTab`, and that taints the panel and the UI-panel manager it calls. So we don't.
- **What we do instead (`ModelBreakdown.lua`):**
  - Our own side tab, made from Blizzard's template and placed under Blizzard's last visible tab. It's placed again after `UpdateTabLayout`.
  - A page of our own over both panes, drawn with the panes' own art. It sits at HIGH strata, which the panel's own Reputation list and detail panes also use, at level panel+530 so it's above the panel's HIGH parts at 520.
  - Blizzard's tabs, `ShowSubFrame` and the panel's `OnHide` close our page. These are post-hooks only (`HookScript`, `hooksecurefunc`).
  - The only change we make to Blizzard's frames: the selected tab's glow texture is hidden while our page shows.
  - The paper doll stays underneath, untouched.
  - We never open the panel ourselves.
- **Limits:**
  - The panel's right-pane arrow is under our page. The page fits whichever width the panel has: with the right pane closed, the sections move across the top.
  - Other MEDIUM-strata windows dragged over the panel draw under our page.
  - Gamepad navigation doesn't include our tab.
- **In-game check:** `/eqt breakdown probe`. It reports how the page joined, any missing art, and whether `issecurevariable` says Blizzard's panel state stayed secure.
- **Seen in game (test 3, Califax, level 56 Shaman):**
  - The panel is 631x484 at level 1, with 6 side tabs. Our tab uses Blizzard's template with its own mouse-up handler.
  - All 6 Blizzard tabs have a `SelectedTexture`, and no art is missing.
  - The border and portrait sit at level 400. Gear, model and stats are at 102 or below. The page goes at level 397 (MEDIUM).
  - `activeSubframe`, `selectedTab`, `CHARACTERFRAME_SUBFRAMES` and `ToggleCharacter` are all secure.
  - Tests 1 and 2 found two problems. HIGH strata covered the border and portrait, and the right pane's art is shorter than the pane. Test 2 fixed both, and test 3 moved the title clear of the portrait.

## 2. Context, profile, baseline and rotation
- **Profile:** `ns.Engine.profile`. `profile.meta.fingerprint` comes from `CharacterProfile.Fingerprint`.
- **Context:**
  - `ns.Engine.Context()` (UI/Tooltip.lua) caches it in `ns.evalContext`. The settings come from Bridge (`ns.BeforeContext`).
  - It's rebuilt after `evalContext = nil` plus `Cache.Invalidate("evaluation")`, which CharacterScanner, FightRecorder and Diagnostics do.
- **`Evaluator.Context(profile, settings)` builds:**
  - `ctx.state`: `StatEngine.Baseline`, plus effects, talents and the untrained-weapon state.
  - `ctx.base`: `Performance(state, ctx)`.
  - `ctx.rotation`: `Rotation(ctx, settings)`.
  - The threat sources, the calc tables, `tank`/`front` and `pvpBase`.
- **`Evaluator.Rotation(ctx, settings)`** returns the rotation's source:
  - `measured`: `/eqn measure`, or the last measurement through `LearnRotation(ctx, rec)`;
  - `logs`: Warcraft Logs (`RotationFromLogs`);
  - `assumed` (`SpellModel.DefaultRotation`), or `none`.
- **FightRecorder:** learns after 10 fights and relearns every 3. It writes `db.rotation[key].auto` when it learns on its own. `Bridge.Learning()` gives `{fights, need, relearn}`. Learning is off when `Eng.db.learn == false`.

## 3. Outputs we can show (formulas unchanged)
- **`Evaluator.Performance(state, ctx)`** returns:
  - `dps` and `dpsInfo`. For melee: table, perSwing, speedMult, flurryUptime, offHand, landed, assumed, procStats, and `parts`. Ranged and spells are covered too.
  - Each part: name, kind, dps/hps, perCast, perMin, rate, school, cooldown, cast, procsPerMin, rateSource.
  - `manaInfo {cost, available, limit, fight}`, `hps` and `hpsInfo {parts, manaPerSec}`.
  - `tps`, and `ehp` with `ehpInfo` (from `SurvivalModel.EHP`: taken, melee, spell, armorReduction, assumedK, table).
- **`Evaluator.Weights(ctx, step)`:** a % change per point for 17 stats, for dps, hps, tps and ehp.
- **`StatEngine.Baseline`:** the slopes (AP, crit, dodge, health and regen per stat), ratings, spell power by school, manaMax and regenCast.
- **`Evaluator.Assumptions(ctx)`, `MainMetric`, `Score`, `Evaluate`, `Compare`:** the verdict pipeline. It covers each stat's part, the weapon and effects parts, sets, and confidence.
- **Diagnostics already prints most of this as text** (`/eqt model`, `/eqn weights`). The inspector will return it as data instead.

## 4. Hypothetical states (What-If)
- **Attributes:** `StatEngine.Apply(state, delta, talents, weapons)` returns a copy, then `Evaluator.Performance(copy, ctx)`. `Evaluator.Weights` works the same way.
- **Equipment:** `Evaluator.Evaluate(ctx, changes, label)` takes `{[slot] = item | false}` without equipping anything. It handles weapons (MH/OH/2H/shield), sets and effects.
- **Mutation:** `Performance` and the models don't write to `ctx` or `state`.
  - The only context writes are in `Context()` itself, plus a lazy `ctx.pvpCtx` cache in `PvPContext`.
  - The What-If milestone adds tests that snapshot profile, ctx, db and cache before and after.
- **Caching:** What-If results go in a separate table keyed by the profile fingerprint plus the scenario. They never go in `Cache` "evaluation".

## 5. What's missing and has to be added
- **Absolute stat-impact changes:**
  - `Weights` returns % per point only.
  - The inspector will run the same `Apply` plus `Performance` call with the chosen step and report absolute and % changes.
- **Per-ability calculation steps** (base, coefficient, power, crit, hit, talent multipliers) aren't returned today. Optional diagnostic outputs will add them without changing results.
- **A defensive impact table with parry, block value and resistances:** these aren't in `WEIGHT_STATS`. They'll come from the same `Apply` plus `EHP` path.

## 6. Build and tests
- **Engine source and bundled copy are separate:**
  - The engine's source is `EquipThisNext/`.
  - `Engine/` is generated by `python3 tools/next/bundle.py .`, which also writes the toc block. Engine changes (the ModelInspector) go in `EquipThisNext/` and are then bundled.
  - The page (`ModelBreakdown.lua`) is Equip This!'s own file, like Bridge and Display, because it uses Bridge and settings.
- **Tests:** `python3 tools/run_next_tests.py`, which runs Lua 5.1 with lupa. Model Breakdown's tests are in `EquipThisNext/Tests/MBTests.lua`.

## Milestone 2: the inspector
- **`EquipThisNext/Engine/ModelInspector.lua`** (bundled to `Engine/Engine/`):
  - `Snapshot(ctx)` returns copies of `ctx.base` (dps, hps, tps, ehp), each with a state (ok, na, unknown or incomplete), its inputs and their sources, and its parts with shares. It also returns the character, the main metric and mix, the attacker level, the rotation source, assumptions and mana.
  - `Learning(ctx)` reads the fight recorder's saved data and never writes to it.
  - `Get()` keeps one snapshot per `ns.Context()`. The learning status is read fresh each time.
- **Sources:**
  - **Rotation:** `measured` (`/eqn measure`) is Measured, `measured` with `auto` is Learned, Warcraft Logs and the default rotation are Assumed, and `none` is Unavailable.
  - **Sheet values, spell data and Blizzard's tables:** Game data.
  - **Classic rules:** Inferred.
  - **Enemy level, magic share and enemy swing:** Assumed.
- **HPS:**
  - **N/A** when you have no heal spells.
  - **Unknown** when the rotation is `none`.
  - **0** when the rotation is counted but has no heals.
  - The page never shows a made-up 0.
- **Refresh:** the page re-reads the numbers after post-hooks on our own engine functions: `CharacterScanner.Refresh`, `FightRecorder.Add` and `Forget`, and `Bridge.Sync`. This happens at most every 0.5 s, and only while the page is open.
- **Tests:**
  - `InspectorTests.lua` checks the four numbers against `Performance` and EHP against `Survival.EHP`, on the level 42 Shaman fixture and all 27 class specs.
  - It also checks that parts add up to totals and shares to 100%, that nothing is mutated (deep dumps of the context, profile and saved data), the value states, the learning statuses, and the cache.
  - `MBTests.lua` checks the page and At a glance against the inspector, the leveling EHP inputs, that refreshing creates no frames, the Incomplete state, and refresh only while open.

## Milestone 3: DPS, Healing and mana
- **Engine changes (additive; no result changes):**
  - Each model part now carries a `calc` record of the numbers it was worked out from: swing, speed, the attack table, Flurry, weapon %, item bonus, proc chance or rate, and landed hits a minute. This covers `Melee.DPS` (auto attack, off-hand, strikes, physical abilities, Windfury, item procs) and `Ranged.DPS` (Auto Shot, physical).
  - `SpellModel.PerCast(sp, state, ctx, out)` fills `out` with the power, crit, landing share, and direct and over-time parts it summed. The formula is the same one.
  - `Evaluator.ManaBudget(state, ctx, cost)` is Performance's mana formula, moved out unchanged (pool / fight length + regen while casting). It also gives `oom`, the seconds of nonstop casting before the pool runs dry.
  - `Performance` now keeps `spellMana`, the rotation's mana a second.
- **Inspector:**
  - `Abilities(ctx, base, key)` gives one row per part: its value, share, per cast, a minute, source, the steps (what, value, unit, source, note) and the formula in words.
  - `Default(ctx)` applies when the rotation is learned or measured. It runs the same `Performance` with `Evaluator.Rotation(ctx, nil)` on a copy of your stats in a context that reads through to yours, so nothing of yours is written. It returns the default's DPS, HPS and each ability's a-minute and value.
  - `Mana(ctx, base)` gives the mana status:
    - **Sustainable:** regen covers the cost, or no spells cost mana.
    - **Partially sustainable:** you run dry, but only after the fight length.
    - **Unsustainable:** you run dry before the fight ends.
    - **Insufficient data:** your spells aren't counted yet, or a mana class has no pool read.
    - Warriors and rogues get N/A.
- **Sources per ability:**
  - **Auto attacks:** Game data (the weapon's speed).
  - **Strikes:** Learned or Measured once learned; Assumed (on cooldown) before.
  - **Spells and physical abilities:** the rotation's source.
  - **Windfury:** Game data.
  - **Item procs:** Game data, or Assumed (Warcraft Logs or once a minute).
  - **Physical abilities:** no cast count (the meter counts damage, not casts), so "a cast" and "a min" show "-", never 0.
- **Overhealing:** Blizzard's damage meter (C_DamageMeter, DamageMeterCombatSpell) has no overhealing field, only overkill for damage. So effective healing is shown as Unavailable, and HPS is labelled theoretical.
- **Mana for learned rotations:** `Performance` doesn't cut a measured rotation for mana, because you cast that much in your fights. The Mana part still rates it, and says why it isn't cut.
- **UI:**
  - `B.Table(col, columns, id)` rows with a `detail` open and close on a click. Their open state is kept for the session, and no frames are made when they open.
  - **DPS:** Total (sources, how often, the default comparison, any mana cut); Abilities (Ability, Dmg/cast, Casts/min, DPS, Share, Source); How often you use them (learning status, then Yours vs Default).
  - **Healing:** Total plus the overhealing line; Spells; Mana (status, explanation, and an Input, Value, Source table). The Mana part is hidden for classes without mana.
- **Tests:**
  - `InspectorTests`: for all 27 specs (98 rows), per cast × a minute ÷ 60 = the row's value (spells: times the mana cut), rows add up to the total, and the context is unchanged. The auto attack's steps are the model's own table.
  - Also in `InspectorTests`: the default comparison equals `Performance` with the default rotation, `Performance` on a copy of the stats equals the original, and all mana statuses and the warrior N/A.
  - `MBTests`: rows match the inspector, a row opens and closes with no frames made, the learned-vs-default table, the Healing page with overhealing and mana, step formatting, and every spec's rows rendered as text.

## Milestone 4: Survivability
- **Engine change (additive; results unchanged):** `SurvivalModel.EHP`'s info now also carries numbers it already worked out: the attacker's level, your defense, armor and K, the raw swing, the share of a blocked hit you still take (`blockedTaken`), block value, the magic share, and each school's part of the magic and the share of it you take.
- **Inspector:** `Survival(ctx, base)` returns the EHP, health and info (copies) and a `before` record. Its `impacts` cover each `MI.DEFENSIVE` change: +10 Stamina, +10 Defense, +1% Dodge, +1% Parry, +1% Block, +10 Block Value, +100 Armor, +10 Fire Resistance, +10 Nature Resistance.
  - Each impact is `SurvivalModel.EHP(StatEngine.Apply(state, delta, talents), ctx)`, the same path as the stat weights, on Apply's copy.
  - Only point and % stats are used (what Forever's gear has), so no rating conversion is needed.
  - Parry is N/A with no parry on the sheet; Block and Block Value are N/A without a shield. Those show "N/A" with a reason, never 0.
  - Below the level cap: the leveling magic share (20%, split evenly), no raid's numbers; the raid's mix and boss swing only at the cap, as the Bridge already does.
- **UI** (three parts):
  - **Effective health:** the value, what "Prevented" means with your numbers, the magic share and its source, bars for the melee, spell and total share you take, and the inputs with their sources.
  - **Defenses:** the attack table against a level N enemy (bars adding to 100%), armor and its reduction with its source, block value against the enemy's swing, parry and shield notes, defense, and per-school resistances (yours, the school's share of all damage, the share you take).
  - **What each stat adds:** Change, EHP, +EHP, %. A row opens to show what moved, from the model's own before and after: health (with Stamina's per-point value), each table entry, armor reduction, the blocked-hit share, each school's share taken, and the total share and EHP.
- **Tests:**
  - `InspectorTests`, on the level 42 Shaman:
    - EHP = health / share taken, and the share is the melee/spell mix; the table adds up to 100%.
    - Stamina adds only health (10 × the sheet's per point), and each impact equals `SurvivalModel.EHP` on Apply's copy.
    - More defense never lowers EHP; armor, fire resistance and defense move the right numbers.
    - N/A without a shield or parry; a shield case for block and block value; copies; and Unknown with no EHP.
  - `InspectorTests`, wider: all 27 specs unchanged and never lower, and the raid at 60 (its magic share, its schools only, the boss swing, nature resistance worth 0 against a fire and shadow raid).
  - `MBTests`: the page text, table bars, defenses, resistances, inputs, impact rows matching the inspector, why-text for Stamina and Defense, no frames made, and nothing shown without a character.

## Milestone 5: Stat Weights
- **Engine changes (results unchanged; they keep a hypothetical from touching your numbers):**
  - `Evaluator.StatChange(ctx, delta)` returns Apply's copy and its `Performance`. `Evaluator.Weights` now uses it, so the verdicts' weights and this page share one path.
  - `AverageStats` no longer writes an unused `uptime` field (it went into a table copies shared with yours).
  - `StatEngine.Apply` gives the copy its own `missingRating` list, so working out a copy can't add to yours.
- **Inspector:**
  - `Weights(ctx, step)`: for each of `Evaluator.WEIGHT_STATS`, before, after, change, % and per point for DPS, HPS, TPS and EHP, plus what the stat turned into (`Converts`: attack power, crit, health, armor, resistances...).
    - Unknown (never 0) when a rating's conversion to % wasn't read; N/A where a number doesn't apply (no heals).
    - Sorted by the % change of the number that decides your verdicts.
  - `Connections(ctx)`: what 1 point of each main stat becomes, from `StatEngine.Apply` alone.
  - `GetWeights(step)`: kept per evaluation context and step; a rebuilt context works them out again.
- **UI:**
  - **Stat table:** a step to choose (+1, +5, +10, +20, or your own number, 1 to 1000), then one line a stat with the change and % for DPS, HPS, TPS and EHP; the number that decides your verdicts is in white.
    - A line opens on what the stat becomes and each number before and after, with per point.
    - A note: weights are marginal (each stat alone, on top of your gear) and don't add up to a whole item.
  - **How your stats connect:** 1 point of each main stat as its conversions. Read in game for your character, apart from armor from Agility (2) and block value from Strength (1 per 20): fixed numbers in Blizzard's own character sheet code for Forever (`Camelot/PaperDollFrameStats.lua`), which addons can't read, so the engine holds the same constants.
- **Tests:**
  - `InspectorTests`, on the level 42 Shaman:
    - each value equals `Performance` on Apply's copy and `Evaluator.Weights`; per point = change / step;
    - unknown exactly when a rating conversion is missing; sorted;
    - Stamina's health = 10 × health a point;
    - nothing in the context, profile or saved data changes.
  - `InspectorTests`, wider: all 27 specs with no errors and no changes; connections (Stamina, Strength, crit rating, unread hit rating); the cache per context and step.
  - `MBTests`: rows match the inspector, cell text, a line's detail with no frames made, the step buttons and your own number (0 and 5000 refused), and nothing shown without a character.

## Milestone 6: What-If
- **Engine (`Engine/WhatIf.lua`, new; nothing else changed):**
  - **Scenarios:** a store `{ list, current, nextId }` with Create, Duplicate, Rename, Reset (clear changes), Delete (the last one is cleared instead), Switch, SetChange and AddChange.
    - Changes are whole points of `Evaluator.WEIGHT_STATS`, within ±1000; up to 8 scenarios; names up to 24 characters.
    - `Store(saved)` rebuilds a store from saved data and drops unknown stats and bad numbers.
  - **`Evaluate(ctx, changes, mix)`:** `StatEngine.Apply`'s copy, then `Performance`, the path the weights and verdicts use. It returns:
    - each number before and after, what the changes turned into (`ModelInspector.Converts`), and the abilities that moved;
    - health and the share of damage taken before and after;
    - each change on its own (to show that stats work together);
    - rating stats whose conversion wasn't read (said, not a silent 0);
    - stats cut at 0;
    - the verdict score (`Evaluator.Score`).
  - **Cache:** its own, per evaluation context, keyed by the scenario's changes. The weighing isn't part of the key: the score is worked out again from the kept %.
- **Integrity:** no writes to the profile, the context, your stats, the engine's saved data (fights, learning) or the evaluation cache.
  - Scenarios are kept in `EquipThisDB.whatif[character]`, apart from everything else.
  - The score uses your build's weighing.
- **UI** (four parts, all open):
  - **Scenarios:** a button for each scenario, a Name box, and New / Copy / Reset / Delete.
  - **Changes:** a step (+1/+5/+10/+20 or a typed number) and, for each stat, − / a box / +. The boxes update at once; the numbers are worked out 0.25 s after the last change.
  - **Your character vs What-If:** each number (Yours, What-If, change and %), the verdict score at the weighing, and all scenarios side by side (a click switches).
  - **Why it changed:** the changes, what they become, ability by ability, effective health (health and share taken), each change on its own vs together, and the score.
- **Also:**
  - Block and block value are no longer listed as conversions without a shield.
  - The Stat Weights note now says armor from Agility and block value from Strength are Blizzard's own character-sheet constants. They're `local` in `Camelot/PaperDollFrameStats.lua`, so addons can't read them.
- **Tests:**
  - `WhatIfTests`:
    - scenario operations and saved-data checks;
    - Evaluate = `Performance` on Apply's copy, and the score = `Evaluator.Score`; each change alone; the abilities add up; cut at 0; unknown ratings;
    - nothing changed (context, profile, saved data, evaluation cache);
    - recommended stats (`ModelInspector.Rank`): the stat weights' %, weighed at 0, 0.25 and 1, with tiers;
    - all 27 specs; the cache.
  - `MBTests`:
    - the page: debounce (one recalculation for three clicks), typed numbers, the step;
    - the score row uses your build's weighing;
    - scenario buttons; saved across a reload;
    - nothing of yours changed; nothing shown without a character.

### Recommended Stats (its own section, after Stat Weights)
- From your character as it is: nothing from What-If reaches it.
- **Inspector:** `Rank(ctx, weights, mix)` ranks `Weights(ctx, 10)` by `Evaluator.Score` at the weighing: `(1 − mix) × main % + mix × EHP %` for +10 of each stat.
  - `mix` nil means your build's (the settings' slider).
  - Tiers by share of the top stat's score: Best (≥ 2/3), Good (≥ 1/3), Some (> 0), None.
  - Stats whose rating conversion wasn't read are left unranked and named.
- **UI:**
  - **Best stats for your build:** your spec and build; a Weighing slider starting at yours (session only, with "Your build's" to go back, and a note when another is tried); "Best now: A > B ~ C…"; bars scaled to the best, colored by tier; the stats that do little or nothing, and those not known.
  - **Every stat, in detail:** score, main number and EHP for each. A click shows what +10 becomes and the score worked out (`75% x +4.24% + 25% x +0.00% = +3.18%`).
- **Tests:** `WhatIfTests` (`Rank` = the stat weights' %, weighed; `Evaluator.Score`; tiers; all specs) and `MBTests` (rows, bars, details, the slider re-ranks without changing the build, What-If changes don't reach it, nothing without a character).

## Milestone 7: Hypothetical equipment
- **Engine (`Engine/WhatIf.lua`; one additive change in `Evaluator.lua`):**
  - `Evaluator.Evaluate(ctx, changes, label, notes, extra)`: an optional stat delta added on top, and it now also returns the stats it worked out (`opt, s`). Existing callers are unchanged.
  - **A scenario's equipment:** `items = { [slot] = link | false }` (false: the slot emptied, only ever the off-hand under a two-hander). The saved data is checked: valid slots, item links only.
  - **`Place(ctx, store, id, link)`:** `Evaluator.Compare`, the tooltips' own comparison, then the best option by `Evaluator.Score`. So an item goes where its verdict would put it, with the same rules:
    - both ring and trinket slots tried; the scenario's free slot preferred, so two new rings fill both;
    - a two-hander empties the off-hand; an off-hand under a worn two-hander comes with the one-hander from your bags (as the tooltip pairs them);
    - unique items: not twice; an item you wear: refused, with the reason;
    - item data not loaded yet: "loading" (the client is asked for it; the UI tries again).
  - `RemoveItem` (a two-hander gives back the off-hand it emptied) and `SwapSlot` (rings, trinkets).
  - **`Evaluate(ctx, changes, mix, items)`:** with items, `Evaluator.Evaluate` on the whole setup (set bonuses gained and lost, enchants, procs, weapon skill, all as the tooltip does it), plus the stat changes on top. It adds what came in and out, set bonuses, effects not counted, and the equipment and stat changes each alone.
  - `SlotVerdict(ctx, slot, link)`: an item's own verdict in that slot, against what you wear. `BagGear(ctx)`: every equippable bag item's tooltip verdict, best first.
  - Not cached while an item is loading; a two-hander with something in the off-hand is refused.
- **Integrity:** only the item info the client gives (the same reading a tooltip does). Your profile, stats, numbers and saved engine data are unchanged.
- **UI:**
  - **What-If, Equipment** (new part 3): a box to drop an item on, or to click and then shift-click an item. Its rows show slot, item, its own verdict, Swap (rings and trinkets) and x. Then the best 8 items from your bags with their verdicts; a click adds one.
    - Shift-click: a post-hook on `ChatFrameUtil.InsertLink` (what Forever's `HandleModifiedItemClick` calls) or `ChatEdit_InsertLink`, only while the box has focus.
  - **Your character vs What-If:** "Compare with" cycles through your character and your other scenarios.
  - **Why it changed:** equipment first (in, out, set bonuses, effects not counted, enchants left behind, notes), then the stat changes, then the numbers; "equipment alone / stat changes alone / together".
  - **Overview, Your numbers:** your build's weighing slider. It's the same setting as Settings → Your build: moving it makes the build "Your mix", and the engine is told 0.3 s after the last move (every verdict, Recommended Stats and What-If follow). It's hidden when your verdicts are effective health only.
  - **Recommended Stats:** "Save to build" when a weighing is tried, which makes it your build's.
- **Tests:**
  - `WhatIfTests`: placement = the tooltip's slot, second ring to the free slot, loading waits and asks, swap/remove, the two-hander's off-hand back. A scenario's % and score = the tooltip option's; `SlotVerdict`; extra stats = `Evaluate` with `extra`; each alone. Loading isn't cached; a two-hander with an off-hand is refused; saved items checked; bag gear = tooltip verdicts; nothing of yours changed.
  - `MBTests`: drop (the cursor emptied), shift-click (only with focus), bag row click, loading then added, refused with the reason, x removes, compare with another scenario; the Overview slider sets and syncs the build; Recommended's save.

## Milestone 8: Methodology
- **Inspector:** `ModelInspector.Verdict(ctx, res)` reads out an item's verdict from the tooltips' own comparison (`Tooltip.Evaluate`, kept per item; `Evaluator.Compare`).
  - It gives what goes in and out, the other setups tried with their scores, the stats that change (the comparison's own delta, gear and set bonuses), set bonuses gained, lost or not counted, enchants left on the slot, effects of removed items not counted, assumed proc rates, and notes.
  - Each number before, with the item, and the %; the score (`Evaluator.Score`); the reasons and confidence.
  - The factors: each part the comparison already has (each stat alone, the weapon itself, item effects), scored at your weighing with `Evaluator.Score`, largest first.
  - Nothing else is worked out; pure (reads ctx and res, returns copies).
- **UI** (Methodology, five parts):
  - **Where the numbers come from:** the six source classes and their colours.
  - **Your calculations:** damage, healing, threat (tanks), effective health, mana (mana users), stat weights and the verdict, each with your number and what it rests on. A click opens:
    - the stages, in the order `Evaluator.Performance` and the models take them (melee table and swing, off-hand, strikes, procs, stat procs by uptime; Auto Shot; spells per cast, mana limit; threat multipliers; the EHP table, armor K, melee and magic taken), only those that apply to you;
    - your own inputs with their sources (the inspector's), the output, and the limits;
    - for effective health and mana, your numbers in the formula (`health / taken = EHP`).
  - **How an item is judged:** the pipeline in ten steps: baseline, setups, stat changes and set bonuses, weapons and trained skill, enchants and effects, numbers again, the main number (yours), the score with your weighing, the best setup, the verdict and its 1% band. Also the difference between each number's change and the one verdict.
  - **An item, step by step:** drop or shift-click an item (the What-If box, now `MB.ItemBox`, shared). It shows the tooltip's own lines (`Display.Lines`), then the breakdown, the score worked out (`75% x -0.55% + 25% x +2.95% = +0.32%`) and the verdict. **Try it in What-If** makes a scenario named after the item, with it placed, and opens What-If.
  - **Assumptions and limits:** the settings that stand in for what isn't known (the enemy's level, fight length, magic share, the enemy's swing, the rotation's source, your weighing), `Evaluator.Assumptions` for your character (the list Shift shows on a tooltip), and what always holds.
- **Also:** Recommended Stats' "Your build's" and "Save to build" use Blizzard's dropdown-button box (Hereabouts' Zone / All look). They sit under the weighing line, beside the slider.
- **Tests:**
  - `WhatIfTests`: `Verdict` = the comparison (score, %, before and after, stats = delta, factors = `Score` of each part, the other slot, in and out), nothing changed, not comparable said.
  - `MBTests`: the calculation rows (your numbers, sources, stages, inputs, limits; EHP's formula gives the number shown); the pipeline with your weighing.
    - An item shift-clicked (only when its part is open): the tooltip's own lines; the score equal to the tooltip's verdict; "What decided it"; into What-If with the same score there.
    - An equipped item said; a loading item shown once its data came.
    - The assumptions list; nothing without a character.

## Milestone 9: Final validation (5.5.0)
- **Fixes:** Methodology's mana row put its state in the Yours column, where "Unsustainable" was cut off. The state now sits in the name ("Mana: Unsustainable", coloured), and Yours shows the share of the rotation's rate your mana allows (42%).
- **Tests added** (267 in all, offline):
  - **Every class and spec (27):** with the live tab, all eight sections are built and refreshed for each, and Methodology's calculations, every stat ranked, What-If and a ring's verdict all work out. Each context is unchanged, there are no engine errors, and a second pass makes no frames (rows are kept and reused).
  - **End to end:** every section, every part opened, every row's detail opened, Stat Weights' steps, a weighing tried on Recommended Stats, What-If stats and gear and compare and copy, a Methodology item sent to What-If, the panel closed and opened again. Your stats, numbers, character as read, the engine's saved data, Equip This!'s other saved data and the evaluation context are all unchanged; only What-If's scenarios are kept.
- **Performance (offline, Lua 5.1):** all eight sections worked out from scratch for one character in at most 14 ms (Enhancement Shaman, the heaviest). Tooltip comparisons are unchanged (at most 0.64 ms, the benchmark). No OnUpdate; What-If waits 0.25 s after the last change and the weighing slider 0.3 s; each section's rows are made once.
- **Compatibility:** load-order and second-copy tests as in milestone 1. Shift-click uses guarded post-hooks on `ChatFrameUtil.InsertLink` / `ChatEdit_InsertLink` only (no replaced globals).
- **Version:** 5.5.0 (toc, Changes.lua with 5.5.0 and 5.4.4, CHANGELOG.md, README: a "See how it works it out" section, `/eqt breakdown` in the commands, Recent changes).

## Plain-language pass (5.5.0)
- Every text a player reads in the tab was rewritten to be short and plain: section intros, notes, source meanings, the mana and survival explanations, What-If and Recommended Stats notes, Methodology's steps, item breakdown and assumptions, and the engine's explanations, inputs, learning status and ability steps (`ModelInspector`).
- Formulas stay where they help (armor, effective health, mana) but are said in words first; the score is said as "75% of your damage change + 25% of your survival change" (`MB.ScoreWords`), with your own numbers.
- Methodology's calculation detail headings: "How it's worked out", "What it uses", "Result", "Keep in mind".
- The tooltip assumptions list (`Evaluator.Assumptions`, also under Shift) uses the same plainer wording.
- No number, rule or result changed; tests matching the old wording were updated (267 pass).

## 6.0.0: Your fights, packs, Warcraft Logs and Model health

The DPS section's fights view (single target, small packs 2-3, large packs 4+), the model next to
your fights per ability, your damage among Forever players of your spec (raid first clears, dungeon
pulls), common builds, Model health and the confidence line are documented with the 6.0 milestones
in `EquipThisNext/ARCHITECTURE.md` (Progress: M3-M7). The page reads `Insights`; nothing on it
changes the evaluation (`Tests/InsightsTests.lua`, `Tests/MBTests.lua`).

## 6.0.1: sources, places, tanks and healers

- Every number added in 6.0.1 carries the Methodology legend's tag: **Observed** (your fights),
  **Warcraft Logs** (other players), **Inferred** (the model's estimate, a tank's sheet avoidance),
  **Unavailable** (no tank numbers for the spec, a healer with no healing read).
- Your fights: damage a second (all over all the time) and the middle fight's, healing a second for
  anyone who healed, a history line (fights with other talents or gear), and "How sure" (rotation,
  damage, healing).
- The comparison: your number is placed (a band) only on fights like the players' (raid bosses /
  dungeons); otherwise shown with why. Tanks see tanks' numbers and avoided / blocked swings; healers
  see healing a second with the overhealing caveat. "How sure" for the comparison: your place among
  them, and their numbers.
