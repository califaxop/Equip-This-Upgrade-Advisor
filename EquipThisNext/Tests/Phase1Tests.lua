-- 5.3.0 Phase 1: evaluation correctness.
-- Defense: applied exactly once (MODEL_ASSUMPTIONS.md, "Defense"); the metric and the score that pick
-- the best option are the ones the verdict shows; every option is evaluated before one is picked.
MOCK.Reset()
local ns = LoadAddon()
local SE, SM, Ev = ns.StatEngine, ns.SurvivalModel, ns.Evaluator

-- A level 60 tank against a level 63 boss. Sheet: defense 320 (20 over 5 x 60), dodge 10, parry 12,
-- block 15 (shield). The game's defense rating conversion: 0.4 skill per rating point (as
-- GetCombatRatingBonusForCombatRatingValue would give it; the fixture's own number).
local function tank(over)
  local s = { level = 60, health = 8000, armor = 9000, defense = 320, sheetDefense = 320,
    dodge = 10, parry = 12, block = 15, blockValue = 100, hasShield = true, res = {},
    STR = 100, AGI = 100, STA = 500, INT = 0, SPI = 0, AP = 0, crit = 0, spellCrit = 0, hit = 0, spellHit = 0,
    haste = 0, expertise = 0, SP = 0, HEAL = 0, assumed = {},
    slope = { apPerSTR = 2, apPerAGI = 0, critPerAGI = 0, spellCritPerINT = 0, dodgePerAGI = 0.05, hpPerSTA = 10 },
    rating = { CR_DEFENSE_SKILL = 0.4 } }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end
local CTX = { offset = 3, swingRaw = 1000, baselineArmor = 9000, magicShare = 0 }
local function tab(s, ctx) local e, info = SM.EHP(s, ctx or CTX); return info.table, e end

T.Test("defense 1, baseline: each outcome by Forever's paper doll and the sheet (vs a level 63 boss)", function()
  local t = tab(tank())
  -- miss 5 - (315 - 320) x 0.04; crit 5 + (315 - 320) x 0.04 (Forever's GetEnemyChanceToMiss / ...CritChance)
  T.Near(t.miss, 5.2, 1e-9, "miss"); T.Near(t.crit, 4.8, 1e-9, "crit")
  -- avoidance: the sheet's (which includes the 20 extra points) less 0.04 x 5 per level of the boss
  T.Near(t.dodge, 9.4, 1e-9, "dodge"); T.Near(t.parry, 11.4, 1e-9, "parry"); T.Near(t.block, 14.4, 1e-9, "block")
  -- crushing: against defense capped at 300: 315 - 300 = 15 -> 2 x 15 - 15
  T.Near(t.crush, 15, 1e-9, "crush")
end)

T.Test("defense 2, one more point: every outcome moves 0.04 %, crushing doesn't (over the cap)", function()
  local a, ea = tab(tank())
  local b, eb = tab(tank({ defense = 321 }))
  T.Near(b.miss - a.miss, 0.04, 1e-9, "miss +0.04")
  T.Near(b.crit - a.crit, -0.04, 1e-9, "crit -0.04")
  T.Near(b.dodge - a.dodge, 0.04, 1e-9, "dodge +0.04")
  T.Near(b.parry - a.parry, 0.04, 1e-9, "parry +0.04")
  T.Near(b.block - a.block, 0.04, 1e-9, "block +0.04")
  T.Near(b.crush - a.crush, 0, 1e-9, "crushing: defense over the cap doesn't count")
  T.Ok(eb > ea, "EHP up")
end)

T.Test("defense 3, Defense Rating: through the game's conversion, the same as that much skill", function()
  local base = tank()
  local s = SE.Apply(base, { DEFENSE_RATING = 25 }, nil)   -- 25 x 0.4 = 10 skill
  T.Near(s.defense, 330, 1e-9, "skill from rating")
  local viaRating, eRating = tab(s)
  local viaSkill, eSkill = tab(tank({ defense = 330 }))
  for _, k in ipairs({ "miss", "dodge", "parry", "block", "crit", "crush" }) do T.Near(viaRating[k], viaSkill[k], 1e-9, k) end
  T.Near(eRating, eSkill, 1e-9, "EHP")
  -- and "+10 Defense" written as skill
  local s2 = SE.Apply(base, { DEFENSE_SKILL = 10 }, nil)
  T.Near(s2.defense, 330, 1e-9, "+10 Defense")
  T.Near(select(2, tab(s2)), eSkill, 1e-9, "the same EHP")
end)

T.Test("defense 4, applied once: rating doesn't move the sheet's avoidance; the model adds 0.04 a point, not 0.08", function()
  local base = tank()
  local s = SE.Apply(base, { DEFENSE_RATING = 25 }, nil)
  -- (regression: StatEngine added 0.04 a point to dodge, parry and block, and Survival another 0.04)
  T.Near(s.dodge, base.dodge, 1e-9, "sheet dodge untouched by defense")
  T.Near(s.parry, base.parry, 1e-9, "sheet parry untouched by defense")
  T.Near(s.block, base.block, 1e-9, "sheet block untouched by defense")
  local a, b = tab(base), tab(s)
  T.Near(b.dodge - a.dodge, 0.4, 1e-9, "10 points: +0.4 dodge, once")
  T.Near(b.parry - a.parry, 0.4, 1e-9, "parry")
  T.Near(b.block - a.block, 0.4, 1e-9, "block")
  -- (regression: the sheet's own 20 extra points were applied again: vs a same-level attacker the
  -- sheet's value is the answer, whatever the defense on it)
  local same = tab(base, { offset = 0, swingRaw = 1000, baselineArmor = 9000, magicShare = 0 })
  T.Near(same.dodge, 10, 1e-9, "vs your level: the sheet's dodge"); T.Near(same.parry, 12, 1e-9); T.Near(same.block, 15, 1e-9)
end)

T.Test("defense 5, enemy crit: 0.04 % less a point, once", function()
  local a = tab(tank())
  local b = tab(tank({ defense = 340 }))
  T.Near(b.crit, 5 + (315 - 340) * 0.04, 1e-9, "4.0 %")
  T.Near(a.crit - b.crit, 0.8, 1e-9, "20 points: 0.8 % less")
  -- below the boss's skill by enough: no crits at all, never negative
  T.Near(tab(tank({ defense = 450 })).crit, 0, 1e-9, "never below 0")
end)

T.Test("defense 6, crushing blows: against defense capped at 5 x level; 15 points over it to start", function()
  T.Near(tab(tank({ defense = 300, sheetDefense = 300 })).crush, 15, 1e-9, "at the cap: 15 %")
  T.Near(tab(tank({ defense = 340 })).crush, 15, 1e-9, "over the cap: still 15 %")
  T.Near(tab(tank({ defense = 295, sheetDefense = 295 })).crush, 25, 1e-9, "5 under the cap: 20 points -> 25 %")
  local ctx2 = { offset = 2, swingRaw = 1000, baselineArmor = 9000, magicShare = 0 }
  T.Near(tab(tank({ defense = 300 }), ctx2).crush, 0, 1e-9, "a level 62: 10 points, none")
  local pvp = { offset = 3, swingRaw = 1000, baselineArmor = 9000, magicShare = 0, pvp = true }
  T.Near(tab(tank(), pvp).crush, 0, 1e-9, "players don't crush")
end)

T.Test("defense 7, shield or not: no block without a shield, no parry where the sheet has none", function()
  local noShield = tank({ hasShield = false })
  T.Near(tab(noShield).block, 0, 1e-9, "no shield: no block, whatever the sheet says")
  T.Near(tab(SE.Apply(noShield, { DEFENSE_RATING = 25 }, nil)).block, 0, 1e-9, "no phantom block from defense")
  local noParry = tank({ parry = 0 })
  T.Near(tab(noParry).parry, 0, 1e-9, "can't parry")
  T.Near(tab(SE.Apply(noParry, { DEFENSE_RATING = 25 }, nil)).parry, 0, 1e-9, "no phantom parry from defense")
  -- with a shield, block value takes part of the blocked hits
  local _, e1 = tab(tank())
  local _, e2 = tab(tank({ blockValue = 300 }))
  T.Ok(e2 > e1, "block value counts with a shield")
end)

T.Test("defense not on the sheet: 5 x level, said so (never 0, which made every hit a crit)", function()
  local p = ns.Database.Copy(FIXTURE_SHAMAN42)
  p.calc = p.calc or {}
  p.stats.values["defense.base"], p.stats.values["defense.modifier"] = nil, nil
  local s = SE.Baseline(p)
  T.Eq(s.defense, s.level * 5, "assumed")
  local found = false
  for _, a in ipairs(s.assumed) do if a:find("defense") then found = true end end
  T.Ok(found, "in the assumed list: " .. table.concat(s.assumed, "; "))
end)

---------------------------------------------------------------------------
-- The metric and the score: one choice for picking and for the verdict
---------------------------------------------------------------------------
T.Test("metric: a tank's is threat, a healer's healing, else damage, else survival", function()
  T.Eq(Ev.MainMetric({ tank = true, base = { tps = 1, dps = 1 } }), "tps")
  T.Eq(Ev.MainMetric({ healer = true, base = { hps = 1, dps = 1 } }), "hps")
  T.Eq(Ev.MainMetric({ base = { dps = 1 } }), "dps")
  T.Eq(Ev.MainMetric({ base = {} }), "ehp")
end)

T.Test("pick: every option before choosing; the best isn't the first; ties keep the first", function()
  local tankCtx = { tank = true, base = { tps = 1, dps = 1 }, mix = 0 }
  local opts = { { status = "ok", dps = 5, tps = 1, ehp = 0 }, { status = "ok", dps = 1, tps = 5, ehp = 0 } }
  local _, best = Ev.PickBest(tankCtx, opts, function(o) return o end)
  T.Eq(best, opts[2], "a tank: by threat, not damage (regression: picked by DPS, shown in threat)")
  local mixCtx = { base = { dps = 1 }, mix = 0.5 }
  local o2 = { { status = "ok", dps = 10, ehp = -10 }, { status = "ok", dps = 2, ehp = 2 } }
  _, best = Ev.PickBest(mixCtx, o2, function(o) return o end)
  T.Eq(best, o2[2], "the slider's mix: 2 beats 0 (regression: picked by damage alone)")
  local tie = { { status = "ok", dps = 3 }, { status = "ok", dps = 3 }, { status = "equipped" } }
  _, best = Ev.PickBest({ base = { dps = 1 } }, tie, function(o) return o end)
  T.Eq(best, tie[1], "ties: the first")
  local none = { { status = "equipped" }, { status = "unique" } }
  T.Eq(select(2, Ev.PickBest({ base = { dps = 1 } }, none, function(o) return o end)), nil, "nothing to pick")
end)

local function fixture()
  local p = ns.Database.Copy(FIXTURE_SHAMAN42)
  for _, n in ipairs(p.talents.nodes) do n.groupIDs = n.groupIDs or { n.groupID } end
  ns.CharacterProfile.AssignTrees(p.talents); ns.CharacterProfile.SumTreePoints(p.talents)
  p.calc = p.calc or {}
  return p
end
local RING = { link = "item:9001", itemID = 9001, equipLoc = "INVTYPE_FINGER", loaded = true,
  stats = { ITEM_MOD_STAMINA_SHORT = 8, ITEM_MOD_ATTACK_POWER_SHORT = 20 }, effects = {} }

T.Test("rings: the weaker ring is replaced wherever it's worn (the best option isn't the first)", function()
  local p = fixture()
  local a = Ev.Compare(Ev.Context(p, { targetOffset = 0 }), RING)
  local weaker = a.best.slot
  -- the same two rings, swapped between the slots: the same ring is replaced, in its new slot
  p.equipment.slots[11], p.equipment.slots[12] = p.equipment.slots[12], p.equipment.slots[11]
  local b = Ev.Compare(Ev.Context(p, { targetOffset = 0 }), RING)
  T.Eq(#b.options, 2, "both slots evaluated")
  T.Eq(b.best.slot, weaker == 11 and 12 or 11, "followed the ring, not the slot order")
  T.Near(b.best.dps, a.best.dps, 1e-9, "the same result")
end)

T.Test("the mix picks too: all survival, the ring that loses less Stamina is the one replaced", function()
  local p = fixture()
  local s11, s12 = p.equipment.slots[11], p.equipment.slots[12]
  -- ring 11: much Stamina, nothing else; ring 12: much attack power
  s11.stats = { ITEM_MOD_STAMINA_SHORT = 20 }; s12.stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 }
  local cand = { link = "item:9002", itemID = 9002, equipLoc = "INVTYPE_FINGER", loaded = true, stats = { ITEM_MOD_STAMINA_SHORT = 5 }, effects = {} }
  local dmg = Ev.Compare(Ev.Context(p, { targetOffset = 0, mix = 0 }), cand)
  local surv = Ev.Compare(Ev.Context(p, { targetOffset = 0, mix = 1 }), cand)
  T.Eq(dmg.best.slot, 11, "damage: keep the attack power ring")
  T.Eq(surv.best.slot, 12, "survival: keep the Stamina ring")
end)

T.Test("a hunter's ranged weapon: modelled, so no 'isn't modelled' note and no lower confidence for it", function()
  local bow = { link = "item:2", itemID = 2, name = "Better Bow", loaded = true, equipLoc = "INVTYPE_RANGED", classID = 2, subclassID = 2,
    canUse = true, effects = {}, modeled = {}, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 60 }, weapon = { dps = 60, speed = 3.0 } }
  local function noted(res)
    for _, n in ipairs(res.best and res.best.notes or {}) do if n:find("isn't modelled") then return true end end
    for _, r in ipairs(res.reasons or {}) do if r:find("isn't modelled") then return true end end
    return false
  end
  local hunter = Ev.Compare(Ev.Context(MakeClassProfile(ns, "HUNTER", "Marksmanship"), { targetOffset = 3, maxLevel = 60 }), bow)
  T.Eq(hunter.status, "ok")
  T.Ok(hunter.best.dps > 5, "its damage counts: " .. tostring(hunter.best.dps))
  T.Ok(not noted(hunter), "no 'isn't modelled' (regression: said so for hunters too)")
  local warrior = Ev.Compare(Ev.Context(MakeClassProfile(ns, "WARRIOR", "Arms"), { targetOffset = 3, maxLevel = 60 }), bow)
  T.Eq(warrior.status, "ok"); T.Ok(noted(warrior), "a warrior's bow: its shots aren't modelled, said so")
  T.Near(warrior.best.dps, 0, 1e-9, "and its damage never lands in the melee swing")
end)

T.Test("threat is built from the same damage parts as DPS, for the option and the baseline", function()
  local p = fixture()
  p.buffs.helpful = { { name = "Righteous Fury", spellId = 25780 } }
  local ctx = Ev.Context(p, { targetOffset = 0 })
  T.Ok(ctx.tank, "a tank (threat aura)")
  local res = Ev.Compare(ctx, RING)
  local perf, TM = res.best.perf, ns.ThreatModel
  T.Near(perf.tps, TM.TPS(perf.dpsInfo.parts, ctx.threat), 1e-9, "the option's threat: its own damage parts")
  T.Near(ctx.base.tps, TM.TPS(ctx.base.dpsInfo.parts, ctx.threat), 1e-9, "the baseline's: its own")
  T.Near(res.best.tps, (perf.tps / ctx.base.tps - 1) * 100, 1e-9, "the % between them")
  T.Eq(res.metric, "tps", "and threat is what decides for a tank")
  for _, part in ipairs(res.best.parts) do T.Ok(part.tps ~= nil or part.dps == nil, "each stat's part has its threat %: " .. part.stat) end
end)

T.Test("/eqn defense: the table per attacker level, and how to check the sheet in game", function()
  MOCK.Reset()
  local n2 = LoadAddon()
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  PRINTS = {}
  SlashCmdList.EQUIPTHISNEXT("defense")
  local all = table.concat(PRINTS, "\n")
  T.Ok(all:find("defense %d+") and all:find("vs level") and all:find("crushing") and all:find("0.04%% per Defense point"), all)
end)
