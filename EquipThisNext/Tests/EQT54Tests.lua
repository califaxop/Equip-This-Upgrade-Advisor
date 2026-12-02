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
