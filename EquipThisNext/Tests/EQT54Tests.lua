-- 5.4.0: block value against a raid boss's real swing; resistances by the raid's schools once one is picked.
MOCK.Reset()
local ns = LoadAddon()
local S = ns.SurvivalModel

local function res() return { RES_FIRE = 0, RES_FROST = 0, RES_NATURE = 0, RES_SHADOW = 0, RES_ARCANE = 0, RES_HOLY = 0 } end
local function tank() return { level = 60, health = 8000, armor = 9000, defense = 420, sheetDefense = 420, dodge = 12, parry = 12, block = 15,
  hasShield = true, blockValue = 150, res = res() } end
local function copy(t) local o = {} for k, v in pairs(t) do o[k] = type(v) == "table" and copy(v) or v end return o end

T.Test("5.4.0: block value counts against a raid boss's swing (it was worth nothing against 2 x level)", function()
  local base = tank()
  local more = copy(base); more.blockValue = 160
  local function gain(ctx) return S.EHP(more, ctx) / S.EHP(base, ctx) - 1 end
  T.Eq(gain({ offset = 3, magicShare = 0.12 }), 0, "the old 2 x level swing: every block absorbs it whole")
  local naxx = gain({ offset = 3, magicShare = 0.12, swingRaw = 6640 })
  local mc = gain({ offset = 3, magicShare = 0.32, swingRaw = 2656 })
  T.Ok(naxx > 0 and mc > 0, "block value counts")
  T.Ok(mc > naxx, string.format("worth more against smaller hits: MC +%.4f%%, Naxx +%.4f%%", mc * 100, naxx * 100))
  -- a block takes the block value off a hit, never more than the hit
  local _, info = S.EHP(base, { offset = 3, magicShare = 0.12, swingRaw = 6640 })
  T.Ok(info.melee > 0 and info.melee < 1)
end)

T.Test("5.4.0: no raid picked: resistances count as a whole; a raid picked: its schools", function()
  local base = tank()
  local fire, all = copy(base), copy(base)
  fire.res.RES_FIRE = 10
  for k in pairs(all.res) do if k ~= "RES_HOLY" then all.res[k] = 10 end end
  local even = { offset = 3, magicShare = 0.32, swingRaw = 2656 }
  local gF = S.EHP(fire, even) / S.EHP(base, even) - 1
  local gA = S.EHP(all, even) / S.EHP(base, even) - 1
  T.Near(gF * 5, gA, gA * 0.02, "split evenly: fire is a fifth of all five")
  local mc = { offset = 3, magicShare = 0.32, swingRaw = 2656, magicSchools = { RES_FIRE = 0.78, RES_SHADOW = 0.18, RES_ARCANE = 0.04 } }
  local gMC = S.EHP(fire, mc) / S.EHP(base, mc) - 1
  T.Ok(gMC > gF * 3, string.format("Molten Core: fire +%.3f%% vs evenly +%.3f%%", gMC * 100, gF * 100))
  local nature = copy(base); nature.res.RES_NATURE = 10
  T.Near(S.EHP(nature, mc), S.EHP(base, mc), 1e-9, "Molten Core: nature resistance does nothing")
  -- the parts are weights: they needn't add to exactly 1
  local half = { offset = 3, magicShare = 0.32, swingRaw = 2656, magicSchools = { RES_FIRE = 0.39, RES_SHADOW = 0.09, RES_ARCANE = 0.02 } }
  T.Near(S.EHP(fire, half), S.EHP(fire, mc), 1e-6)
end)

T.Test("5.4.0: the evaluator passes the raid's swing and schools; PvP keeps its own", function()
  local Ev = ns.Evaluator
  local P = ns.CharacterProfile
  local p = ns.Database.Copy(FIXTURE_SHAMAN42)
  for _, n in ipairs(p.talents.nodes) do n.groupIDs = n.groupIDs or { n.groupID } end
  P.AssignTrees(p.talents); P.SumTreePoints(p.talents)
  p.calc = p.calc or {}
  local ctx = Ev.Context(p, { targetOffset = 3, magicShare = 0.76, magicSchools = { RES_FIRE = 1 }, bossSwing = 2656 })
  T.Eq(ctx.swingRaw, 2656); T.Eq(ctx.magicSchools.RES_FIRE, 1)
  local pc = Ev.PvPContext(ctx)
  T.Eq(pc.magicSchools, nil, "PvP: any school")
  T.Ok(pc.swingRaw ~= 2656, "PvP: a player's swing, not a boss's")
end)

T.Test("5.4.0: leveling: a tank's block value counts against an elite's swing", function()
  local lv = { level = 40, health = 2500, armor = 3000, defense = 200, sheetDefense = 200, dodge = 6, parry = 6, block = 8,
    hasShield = true, blockValue = 45, res = res() }
  local more = copy(lv); more.blockValue = 55
  local function gain(ctx) return S.EHP(more, ctx) / S.EHP(lv, ctx) - 1 end
  local solo, tanking = gain({ offset = 0 }), gain({ offset = 0, tank = true })
  T.Ok(tanking > solo, string.format("tanking elites +%.3f%% vs soloing +%.3f%%", tanking * 100, solo * 100))
  T.Ok(tanking > 0.001, "worth something to a leveling tank")
end)

T.Test("5.4.0: Shield Slam scales with its rank's base plus block value (Forever's data), not the weapon", function()
  local Ev = ns.Evaluator
  local G = ns.GENERATED.blockValue["Shield Slam"]
  T.Ok(G and #G == 4 and G[4][2] == 655 and G[4][3] == 60, "four ranks from the game's tables")
  T.Eq(Ev.BlockValueBase("Shield Slam", { level = 60, blockValue = 150 }), 805)
  T.Eq(Ev.BlockValueBase("Shield Slam", { level = 50, blockValue = 100 }), 605, "rank 2 at level 50")
  T.Eq(Ev.BlockValueBase("Mortal Strike", { level = 60, blockValue = 150 }), nil)
  -- the model's scale follows block value, and a weapon change doesn't touch it
  local st = { level = 60, blockValue = 150, AP = 1000, mh = { dps = 50, speed = 2.6 }, swing = 200, speed = 2.6, weaponSkill = 300, hit = 0, crit = 5 }
  local ctx = { offset = 3 }
  local okA, a = pcall(Ev.PhysicalScale, st, ctx, false, "Shield Slam")
  T.Ok(okA, "the scale: " .. tostring(a))
  local st2 = copy(st); st2.blockValue = 250
  local b = Ev.PhysicalScale(st2, ctx, false, "Shield Slam")
  T.Near(b / a, 905 / 805, 1e-6, "100 more block value: 905 / 805 of the damage")
  local st3 = copy(st); st3.mh.dps = 90
  T.Near(Ev.PhysicalScale(st3, ctx, false, "Shield Slam"), a, 1e-9, "the weapon doesn't change it")
end)

T.Test("5.4.0: expertise takes off the target's dodge, then its parry; parry only from the front (tanks)", function()
  local M = ns.MeleeModel
  local st = { level = 60, weaponSkill = 300, hit = 9, crit = 10, expertise = 0 }
  local behind = M.Special(st, { offset = 3 })
  T.Eq(behind.dodge, 6.5); T.Eq(behind.parry, 0, "from behind: nothing parried")
  local front = M.Special(st, { offset = 3, front = true })
  T.Eq(front.parry, 3.0, "from the front: Forever's paper doll parry (3% vs +3)")
  st.expertise = 5
  local e5 = M.Special(st, { offset = 3, front = true })
  T.Near(e5.dodge, 1.5, 1e-9); T.Eq(e5.parry, 3.0, "expertise below the dodge: parry untouched")
  st.expertise = 8
  local e8 = M.Special(st, { offset = 3, front = true })
  T.Eq(e8.dodge, 0); T.Near(e8.parry, 1.5, 1e-9, "past the dodge: the rest comes off the parry")
  -- the client's own tables win when read (ctx.enemyDodge / enemyParry)
  st.expertise = 0
  local live = M.Special(st, { offset = 3, front = true, enemyDodge = { [3] = 6.5 }, enemyParry = { [3] = 7.5 } })
  T.Eq(live.parry, 7.5)
  -- white swings too
  local w = M.Table(st, { offset = 3, front = true }, 300)
  T.Eq(w.parry, 3.0)
  T.Near(w.miss + w.dodge + w.parry + w.glance + w.crit + w.hit, 100, 1e-9)
end)

T.Test("5.4.0: Bear Form armor from items (Forever's tables) and no parry for those who can't parry", function()
  local SE = ns.StatEngine
  T.Eq(ns.GENERATED.itemArmor["Dire Bear Form"], 360); T.Eq(ns.GENERATED.itemArmor["Bear Form"], 180)
  local P = ns.CharacterProfile
  local p = ns.Database.Copy(FIXTURE_SHAMAN42)
  for _, n in ipairs(p.talents.nodes) do n.groupIDs = n.groupIDs or { n.groupID } end
  P.AssignTrees(p.talents); P.SumTreePoints(p.talents)
  local base = SE.Baseline(p)
  base.parry, base.itemArmorPct = 0, 360
  base.rating.CR_PARRY = base.rating.CR_PARRY or 1 / 15
  local a0 = base.armor
  local s = SE.Apply(base, { ARMOR = 100, PARRY_RATING = 15 })
  T.Eq(s.armor, a0 + 460, "100 armor on an item: 460 in Dire Bear Form")
  T.Eq(s.parry, 0, "can't parry: parry rating does nothing")
  base.parry = 5
  T.Ok(SE.Apply(base, { PARRY_RATING = 15 }).parry > 5, "can parry: it counts")
  base.parry = 0
  -- Thick Hide: armor per Defense point (above 5 x level here)
  base.armorPerDefense, base.armorPerDefenseAbove = 2, true
  base.defense = base.level * 5 + 5
  local s2 = SE.Apply(base, { DEFENSE_SKILL = 10 })
  T.Eq(s2.armor, a0 + 20, "10 Defense above 5 x level: 20 armor from Thick Hide")
  base.defense = base.level * 5 - 4
  T.Eq(SE.Apply(base, { DEFENSE_SKILL = 10 }).armor, a0 + 12, "only the part beyond 5 x level counts")
end)

T.Test("5.4.0: Thick Hide read from the game's description (either wording)", function()
  local SE = ns.StatEngine
  local function prof(text) return { talents = { nodes = { { name = "Thick Hide", rank = 1, spellID = 1 } } }, calc = { talentText = { [1] = text } } } end
  local per, above = SE.ThickHide(prof("While in Bear Form, you gain 3 additional base Armor per level and another 1.00 base Armor for each point of defense skill beyond five times your level."))
  T.Eq(per, 1); T.Eq(above, true)
  per, above = SE.ThickHide(prof("While in Bear Form, Dire Bear Form, or Moonkin Form, you gain additional base Armor equal to 100% of your Defense skill."))
  T.Eq(per, 1); T.Eq(above, false)
  T.Eq(SE.ThickHide(prof("Something else")), nil)
end)
