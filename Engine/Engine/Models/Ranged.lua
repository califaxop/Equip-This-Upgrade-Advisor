-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Ranged model (milestone 5: hunters): Auto Shot and ranged abilities. Pure Lua, expected values.
--   shot = the sheet's average ranged hit (ranged weapon + ranged attack power / 14 x speed + ammo
--   and scopes), moved by gear; every (speed / ranged haste) seconds.
--   table: miss 5 / 5.2 / 5.4 / 9 % vs +0-3 levels less your ranged hit, and the target's dodge, as
--   for melee (Forever's paper doll tables, at full skill; your ranged weapon's skill below or above
--   it moves them 0.04 % a point); no glancing; crits double, more with talents that raise the crit
--   damage bonus (6.0.1: Mortal Shots, +30%: 2.0 -> 2.3).
-- Abilities (Multi-Shot, Aimed Shot...) come from your rotation as physical parts that scale with
-- the ranged weapon and ranged attack power (Evaluator.PhysicalScale).
local _, ns = ...; ns = ns.Engine
local R = ns and ns.Module and ns.Module("RangedModel") or {}
R.CRIT_MULT = 2.0

function R.Table(state, ctx)
  local M = ns.MeleeModel
  local off = math.max(0, math.min(3, ctx.offset or 0))
  -- your ranged weapon's skill below (or above) its maximum moves miss and dodge, as in melee (5.3.0)
  local line = state.ranged and state.ranged.subclass and ns.StatDefs.WEAPON_SKILL[state.ranged.subclass]
  local skill = line and state.skills and state.skills[line]
  local gap = skill and M.SkillGap(state, skill) or 0
  local miss = math.max(0, M.MISS[off] + gap - (state.rangedHit or 0))
  local dodge = math.max(0, (ctx.pvp and M.PVP_DODGE or M.DODGE[off]) + gap)
  local crit = math.min(math.max(0, state.rangedCrit or 0), math.max(0, 100 - miss - dodge))
  return { miss = miss, dodge = dodge, crit = crit, hit = math.max(0, 100 - miss - dodge - crit) }
end

function R.DPS(state, ctx)
  if not (state.rangedSwing and state.rangedSpeed and state.rangedSpeed > 0) then return nil, "no ranged weapon damage on the sheet" end
  local t = R.Table(state, ctx)
  -- (6.0.1: Mortal Shots and other talents raising Auto Shot's crit damage bonus)
  local cm = ns.SpellModel.CritMultFor(R.CRIT_MULT, "Auto Shot", ctx)
  local per = (t.hit + t.crit * cm) / 100
  local speedMult = 1 + (state.rangedHaste or 0) / 100
  local dps = state.rangedSwing / state.rangedSpeed * per * speedMult
  local parts = { { name = "auto shot", dps = dps, school = "Physical",
    calc = { kind = "autoShot", swing = state.rangedSwing, speed = state.rangedSpeed, haste = state.rangedHaste or 0, speedMult = speedMult,
      table = t, perSwing = per, perHit = state.rangedSwing * per, perMin = speedMult / state.rangedSpeed * 60 } } }
  for name, ph in pairs(ctx.rotation and ctx.rotation.physical or {}) do
    if ph.ranged then
      local scale = ns.Evaluator.PhysicalScale(state, ctx, true, name)
      local d = ph.k * scale
      parts[#parts + 1] = { name = name, dps = d, school = "Physical", calc = { kind = "physical", k = ph.k, scale = scale, ranged = true } }
      dps = dps + d
    end
  end
  return dps, { table = t, perShot = per, speedMult = speedMult, parts = parts, landed = { mh = speedMult / state.rangedSpeed * (t.hit + t.crit) / 100, oh = 0 } }
end
