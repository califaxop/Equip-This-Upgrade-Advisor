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
