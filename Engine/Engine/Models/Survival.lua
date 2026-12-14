-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Survival model (milestone 2): effective health (EHP) = health / the share of an enemy's raw damage
-- you actually take. Pure Lua.
--
-- Melee (MODEL_ASSUMPTIONS.md, "Defense"). Defense is applied exactly once, here:
-- - Miss, crit, crushing: Forever's own paper doll (Camelot/PaperDollFrameStats.lua, client
--   1.60.1.71091) documents them. An attacker's weapon skill is 5 x its level; per point above your
--   defense it has 0.04 % less chance to miss you (5 % base) and 0.04 % more to crit (5 % base,
--   double damage). Crushing (+50 % damage, NPCs only) needs 15+ points over your defense CAPPED at
--   5 x your level (2 % per point - 15): defense above the cap doesn't reduce it.
-- - Dodge, parry, block: the sheet's values (GetDodgeChance...) already include your defense, as
--   (defense - 5 x your level) x 0.04, "against a same level target" (CMaNGOS Classic's Player::
--   UpdateDodgePercentage: inferred for Forever, whose server isn't public; Forever's Defense tooltip
--   states the same 0.04 % per point). In combat it's (defense - attacker's skill) x 0.04 instead
--   (CMaNGOS Unit::CalculateEffectiveDodgeChance), so against an attacker `o` levels above you:
--   sheet + 0.04 x (defense now - defense on the sheet) - 0.2 x o. 0 on the sheet: you can't (no
--   parry skill, no shield).
-- Armor: reduction = armor / (armor + K), K measured from the game's own
-- C_PaperDollInfo.GetArmorEffectiveness for that attacker level. A block takes your block value off the hit.
-- Spells: a share of the damage that comes at you is magic, cut only by resistance (on average
-- 75 % x resistance / (5 x attacker level), at most 75 %, Classic). While leveling 20 %, split evenly;
-- a choice of raids at the level cap comes later (the released Equip This! has the measured mixes).
local _, ns = ...; ns = ns.Engine
local S = ns and ns.Module and ns.Module("SurvivalModel") or {}

S.MAGIC_SHARE = 0.20
S.ELITE = 3            -- an elite's swing over a normal mob's of its level (tanks while leveling)
S.SCHOOLS = { "RES_FIRE", "RES_FROST", "RES_NATURE", "RES_SHADOW", "RES_ARCANE" }

-- K for an attacker level: from the game's armor effectiveness measured at the current armor, or the
-- Classic formula (assumed).
function S.ArmorK(ctx, attackerLevel, armor)
  local e = ctx.armorEffect and ctx.armorEffect[attackerLevel]
  if e and e > 0 and e < 1 and armor and armor > 0 then return armor * (1 - e) / e, false end
  if attackerLevel > 59 then return 467.5 * attackerLevel - 22167.5, true end
  return 400 + 85 * attackerLevel, true
end

local function clamp(x) return math.max(0, math.min(100, x)) end

-- your dodge, parry or block chance against an attacker of level a, from the sheet's value
-- (which includes your defense at the time of the sheet, vs your own level: see above)
function S.Avoidance(sheet, state, a)
  if not sheet or sheet <= 0 then return 0 end
  local now, onSheet = state.defense or state.level * 5, state.sheetDefense or state.defense or state.level * 5
  return clamp(sheet + 0.04 * (now - onSheet) - 0.04 * 5 * (a - state.level))
end

-- ctx: { offset, armorEffect = { [attackerLevel] = 0-1 at the baseline armor }, baselineArmor, swingRaw }
function S.EHP(state, ctx)
  if not (state.health and state.health > 0) then return nil, "no health on the sheet" end
  local off = math.max(0, math.min(3, ctx.offset or 0))
  local a = state.level + off
  local D = state.defense or state.level * 5
  local adj = (a * 5 - D) * 0.04                     -- (miss and crit: your whole defense vs its skill)
  local miss = clamp(5 - adj)
  local crit = clamp(5 + adj)
  local dodge = S.Avoidance(state.dodge, state, a)
  local parry = S.Avoidance(state.parry, state, a)
  local block = state.hasShield and S.Avoidance(state.block, state, a) or 0   -- (no shield: no block)
  local crushGap = a * 5 - math.min(D, state.level * 5)
  local crush = (not ctx.pvp and crushGap >= 15) and clamp(crushGap * 2 - 15) or 0   -- (players can't crush)
  -- fill the table in order; later rows get what's left
  local left = 100
  local function take(x) local t = math.min(x, left); left = left - t; return t end
  miss, dodge, parry, block, crit, crush = take(miss), take(dodge), take(parry), take(block), take(crit), take(crush)
  local hit = left
  local K, assumedK = S.ArmorK(ctx, a, ctx.baselineArmor)
  local dr = (state.armor or 0) / ((state.armor or 0) + K)
  dr = math.min(dr, 0.75)
  -- an enemy's raw swing: at the level cap the raid's boss (Equip This!'s raid choice, 5.4.0); while
  -- leveling about 2 x its level for a normal mob, and 3 times that for a tank, who takes the hits
  -- of elites in dungeons (the CMaNGOS Classic database's medians, levels 20-58: elites hit 2.6 to
  -- 3.3 times as hard as normal mobs of their level; inferred, Forever's own data isn't public)
  local raw = ctx.swingRaw or (ctx.tank and S.ELITE or 1) * 2 * a
  local after = raw * (1 - dr)
  local blocked = math.max(0, after - (state.blockValue or 0)) / after
  local melee = ((hit + crit * 2 + crush * 1.5 + block * blocked) / 100) * (1 - dr)
  -- the magic's schools: the raid's (ctx.magicSchools: { RES_FIRE = part, ... }), else split evenly
  local spell = 0
  local function cut(k) local r = state.res and state.res[k] or 0; return 1 - math.min(0.75, 0.75 * math.max(0, r) / (5 * a)) end
  -- (schools: each school's part of the magic and the share of it you take, for the Model Breakdown)
  local schools = {}
  if type(ctx.magicSchools) == "table" and next(ctx.magicSchools) then
    local sum = 0
    for k, part in pairs(ctx.magicSchools) do spell = spell + part * cut(k); sum = sum + part end
    if sum > 0 then spell = spell / sum end
    for k, part in pairs(ctx.magicSchools) do schools[k] = { part = sum > 0 and part / sum or 0, taken = cut(k) } end
  else
    for _, k in ipairs(S.SCHOOLS) do spell = spell + cut(k) / #S.SCHOOLS end
    for _, k in ipairs(S.SCHOOLS) do schools[k] = { part = 1 / #S.SCHOOLS, taken = cut(k) } end
  end
  local m = ctx.magicShare or S.MAGIC_SHARE
  local taken = (1 - m) * melee + m * spell
  return state.health / taken, { taken = taken, melee = melee, spell = spell, armorReduction = dr, assumedK = assumedK,
    table = { miss = miss, dodge = dodge, parry = parry, block = block, crit = crit, crush = crush, hit = hit },
    attacker = a, defense = D, armorK = K, swingRaw = raw, blockedTaken = blocked, blockValue = state.blockValue or 0,
    magicShare = m, schools = schools, armor = state.armor or 0 }
end
