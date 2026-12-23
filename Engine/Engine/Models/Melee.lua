-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Melee model: damage per second against a target of a given level. Pure Lua. Expected values
-- (no random simulation: every part here is a rate times an average).
--   milestone 2: auto attacks: your average swing (weapon + attack power + flat weapon damage, from
--     the sheet and moved by gear), the attack table, crits (double damage), glancing blows, haste,
--     Flurry, the off-hand.
--   milestone 4: weapon strikes used on cooldown (Stormstrike: no glancing, no dual-wield miss),
--     item bonuses to them ("Stormstrike +10%"), Windfury Weapon's extra attacks, item procs
--     (damage, extra attacks) per landed hit with the game's chance / procs a minute and internal
--     cooldown. Stat procs and use effects are averaged into stats by the Evaluator.
--   not yet: spells (shocks, Lightning Bolt), mana and rage limits, Flametongue / Frostbrand.
--
-- The attack table (EquipThisNext/MODEL_ASSUMPTIONS.md, "Melee"):
--   miss chance vs a target 0/1/2/3 levels above you: 5.0 / 5.2 / 5.4 / 8.0 %, minus your hit
--     (Forever's Camelot paper doll: its hit tooltip, "To never miss Raid Bosses: 8.00% Melee", "Lvl 60
--     Targets: 5.00% Melee"; its meleeMissChances table says 9.0 for +3, unused there; 6.0.4 follows the
--     tooltip. With dual wielding +19 %, DUAL_WIELD_HIT_PENALTY)
--   the target's dodge: 5.0 / 5.5 / 6.0 / 6.5 % (Camelot's BASE_ENEMY_DODGE_CHANCE, the one loaded last)
--   Both tables are at full weapon skill (5 x your level): the level difference is in them. Skill
--   below that (an untrained weapon) or above it (racials) moves miss and dodge 0.04 % a point (5.3.0:
--   it was the whole gap to the target's defense, which counted the level difference twice).
--   crit: 0.04 % less per point of the target's defense over your skill (Classic, assumed for Forever)
--   glancing chance and damage penalty: the game's GetGlancingBlowChance / GetGlancingBlowPenalty
local _, ns = ...; ns = ns.Engine
local M = ns and ns.Module and ns.Module("MeleeModel") or {}
local function SE_AP_PER_DPS() return ns.StatEngine and ns.StatEngine.AP_PER_DPS or 14 end

M.MISS = { [0] = 5.0, 5.2, 5.4, 8.0 }   -- (6.0.4: +3 was 9.0, the paper doll's table; its hit tooltip says 8%, which we follow)
M.DUAL_WIELD_MISS = 19     -- (Classic: +19 % miss for both hands while dual wielding: assumed for Forever)
M.OFFHAND_DAMAGE = 0.5     -- (Classic: an off-hand hit does half damage)
M.DODGE = { [0] = 5.0, 5.5, 6.0, 6.5 }
-- the target's parry, from the front only (5.4.0): Forever's Camelot PaperDollFrame.lua,
-- BASE_ENEMY_PARRY_CHANCE (-1.5 / 0 / 1.5 / 3.0; below 0 is none). In game both tables are read
-- from the client itself (CalcScanner: ctx.enemyDodge / ctx.enemyParry); these are the fallback.
M.PARRY = { [0] = 0, 0, 1.5, 3.0 }

-- the target's dodge and parry against you, after your expertise (5.4.0), the way the game's own
-- GetEnemyDodgeChance / GetEnemyParryChance work it out: expertise (in %) takes off the dodge, and
-- what's left of it over the dodge comes off the parry. Parry only when you face the target
-- (ctx.front: a tank); from behind (everyone else) nothing is parried. Not in PvP (a player's own
-- dodge isn't known: 5% assumed, as before).
function M.Avoid(state, ctx, off, gap)
  if ctx.pvp then return math.max(0, M.PVP_DODGE + gap), 0 end
  local d = (ctx.enemyDodge and ctx.enemyDodge[off]) or M.DODGE[off]
  local exp = math.max(0, state.expertise or 0)
  local dodge = math.max(0, d + gap - exp)
  local parry = 0
  if ctx.front then
    local p = (ctx.enemyParry and ctx.enemyParry[off]) or M.PARRY[off]
    parry = math.max(0, p - math.max(0, exp - d))
  end
  return dodge, parry
end
M.CRIT_MULT = 2.0
-- vs a player (PvP, ctx.pvp): no glancing blows (they're a mob thing); the target's dodge 5% (assumed:
-- a player's own dodge isn't known); parry not counted (hit from behind: assumed)
M.PVP_DODGE = 5

-- (6.0.1) how much more an ability's hit does in this state than in your current one, from your
-- talents' crit damage bonus to it alone (Impale, Lethality, Natural Instinct...; 1 without one): for
-- abilities whose damage a use comes from your fights or the logs, so crit gets the worth the bonus
-- adds. ranged: Auto Shot's table (Mortal Shots).
function M.CritRatio(state, ctx, name, ranged, base)
  local SM = ns.SpellModel
  local a = SM.TalentMod(name, ctx)
  if not (a and a.critBonus ~= 0) then return 1 end
  base = base or (ranged and ns.RangedModel.CRIT_MULT or M.CRIT_MULT)
  local cm = SM.CritMultFor(base, name, ctx)
  local function r(st)
    local y = ranged and ns.RangedModel.Table(st, ctx) or M.Special(st, ctx)
    local without = y.hit + y.crit * base
    return without > 0 and (y.hit + y.crit * cm) / without or 1
  end
  local ref = ctx.state or state
  local r0 = r(ref)
  return r0 > 0 and r(state) / r0 or 1
end

-- Special attacks (abilities): the same table without glancing blows or the dual-wield miss.
-- your weapon skill below its maximum (5 x level), in % (negative: above it): moves miss and dodge
function M.SkillGap(state, weaponSkill) return (state.level * 5 - weaponSkill) * 0.04 end

function M.Special(state, ctx, weaponSkill)
  local off = math.max(0, math.min(3, ctx.offset or 0))
  weaponSkill = weaponSkill or state.weaponSkill or state.level * 5
  local gap = M.SkillGap(state, weaponSkill)
  local critDown = ((state.level + off) * 5 - weaponSkill) * 0.04
  local miss = math.max(0, M.MISS[off] + gap - (state.hit or 0))
  local dodge, parry = M.Avoid(state, ctx, off, gap)
  local crit = math.min(math.max(0, (state.crit or 0) - critDown), math.max(0, 100 - miss - dodge - parry))
  return { miss = miss, dodge = dodge, parry = parry, crit = crit, hit = math.max(0, 100 - miss - dodge - parry - crit) }
end

-- Procs a second from landed hits a second. rate: { chance = % per hit } or { ppm = procs a minute
-- (a per-hit chance of ppm x weapon speed / 60) }, icd = internal cooldown in seconds. With an
-- internal cooldown: lambda / (1 + lambda x icd) (the proc can't come back for icd seconds).
function M.ProcRate(rate, hitsPerSec, speed)
  if not rate then return 0 end
  local per
  if rate.ppm and rate.ppm > 0 then per = rate.ppm * (speed or 2) / 60 else per = (rate.chance or 0) / 100 end
  local lambda = (hitsPerSec or 0) * math.min(1, per)
  if rate.icd and rate.icd > 0 and lambda > 0 then lambda = lambda / (1 + lambda * rate.icd) end
  return lambda
end

-- Windfury Totem's aura, by rank (client data 1.60.1.71346: spells 8515, 10609, 10612: proc chance
-- 20, proc cooldown 100 ms; effect 1 the attack power)
M.WINDFURY_TOTEM = { chance = 20, icd = 0.1, ap = { 95, 179, 246 } }
-- (test21) its damage against the model's with it always up is kept up to this (a sanity limit)
M.TOTEM_MAX = 10
-- its attack power: your own highest rank; without one (another shaman's totem) rank 1, guessed
function M.WindfuryTotemAP(ctx)
  local best
  for _, n in pairs(ctx.profile and ctx.profile.spells and ctx.profile.spells.known or {}) do
    local s = tostring(n)
    if s:find("^Windfury Totem") then
      local r = tonumber(s:match("Rank (%d+)")) or 1
      if not best or r > best then best = r end
    end
  end
  local ranks = M.WINDFURY_TOTEM.ap
  if best then best = math.min(best, #ranks); return ranks[best], best, false end
  return ranks[1], 1, true
end

-- landed hits a second for an effect on an item in `slot` (a weapon's own procs: its hand only)
function M.HitsFor(slot, landed)
  if slot == 16 then return landed.mh elseif slot == 17 then return landed.oh end
  return landed.mh + landed.oh
end

-- ctx: { offset = 0..3, glancing = { chance (0-1), penalty (0-1) } or nil, talents = TalentInterpreter output }
-- handHit (optional): the hand's own hit (the off-hand's, GetOffhandHitModifier); else your melee hit
function M.Table(state, ctx, weaponSkill, dualWield, handHit)
  local off = math.max(0, math.min(3, ctx.offset or 0))
  weaponSkill = weaponSkill or state.weaponSkill or state.level * 5
  local diff = (state.level + off) * 5 - weaponSkill   -- target defense - your skill (crit, assumed glancing)
  local gap = M.SkillGap(state, weaponSkill)
  local miss = math.max(0, M.MISS[off] + (dualWield and M.DUAL_WIELD_MISS or 0) + gap - (handHit or state.hit or 0))
  local dodge, parry = M.Avoid(state, ctx, off, gap)
  -- glancing: the game's numbers for this skill (or the main-hand's when that's all there is)
  local bySkill = ctx.glancingBySkill and ctx.glancingBySkill[weaponSkill]
  local g = (bySkill and bySkill[off]) or (weaponSkill == state.baseSkill and ctx.glancing) or (not ctx.glancingBySkill and ctx.glancing) or nil
  local glance, penalty, assumed
  if ctx.pvp then
    glance, penalty = 0, 0
  elseif g and g.chance then
    glance, penalty = g.chance * 100, g.penalty or 0
  else
    -- (Classic: 10% + 2% per point of defense above your skill; ~5% less damage) - assumed
    glance, penalty, assumed = math.max(0, 10 + math.max(0, diff) * 2), 0.05, true
  end
  local crit = math.max(0, (state.crit or 0) - diff * 0.04)
  crit = math.min(crit, math.max(0, 100 - miss - dodge - parry - glance))
  local hit = math.max(0, 100 - miss - dodge - parry - glance - crit)
  return { miss = miss, dodge = dodge, parry = parry, glance = glance, glancePenalty = penalty, crit = crit, hit = hit, assumedGlancing = assumed }
end

-- Auto-attack DPS, or nil and why.
function M.DPS(state, ctx)
  if not (state.swing and state.speed and state.speed > 0) then return nil, "no main-hand weapon damage on the sheet" end
  local dw = state.oh ~= nil
  local t = M.Table(state, ctx, nil, dw)
  local perSwing = (t.hit + t.glance * (1 - t.glancePenalty) + t.crit * M.CRIT_MULT) / 100
  local speedMult = 1 + (state.haste or 0) / 100
  local f = ctx.talents and ctx.talents.flurry
  local flurryUp = 0
  if f and f.haste > 0 then
    -- a swing is hasted if any of the last `swings` swings critted
    flurryUp = 1 - (1 - t.crit / 100) ^ (f.swings or 3)
    speedMult = speedMult * (1 + f.haste * flurryUp)
  end
  local dps = state.swing / state.speed * perSwing * speedMult
  -- (calc on each part: the numbers it was worked out from, for the Model Breakdown; not used here)
  local parts = { { name = "auto attack", dps = dps, school = "Physical",
    calc = { kind = "auto", swing = state.swing, speed = state.speed, haste = state.haste or 0, speedMult = speedMult,
      flurry = flurryUp, flurryHaste = f and f.haste or 0, table = t, perSwing = perSwing,
      perHit = state.swing * perSwing, perMin = speedMult / state.speed * 60 } } }
  local landed = { mh = speedMult / state.speed * (t.hit + t.glance + t.crit) / 100, oh = 0 }
  local ohDps
  if dw and state.oh.speed and state.oh.speed > 0 then
    local line = state.oh.subclass and ns.StatDefs.WEAPON_SKILL[state.oh.subclass]
    local ohSkill = line and state.skills and state.skills[line] or state.weaponSkill
    local to = M.Table(state, ctx, ohSkill, true, state.ohHit)
    local ohSwing = (state.oh.dps + (state.AP or 0) / 14) * state.oh.speed * M.OFFHAND_DAMAGE * (state.physPct or 1)
    ohDps = ohSwing / state.oh.speed * (to.hit + to.glance * (1 - to.glancePenalty) + to.crit * M.CRIT_MULT) / 100 * speedMult
    dps = dps + ohDps
    local ohPer = (to.hit + to.glance * (1 - to.glancePenalty) + to.crit * M.CRIT_MULT) / 100
    parts[#parts + 1] = { name = "off-hand", dps = ohDps, school = "Physical",
      calc = { kind = "offhand", swing = ohSwing, speed = state.oh.speed, speedMult = speedMult, skill = ohSkill, table = to,
        perSwing = ohPer, perHit = ohSwing * ohPer, perMin = speedMult / state.oh.speed * 60, share = M.OFFHAND_DAMAGE } }
    landed.oh = speedMult / state.oh.speed * (to.hit + to.glance + to.crit) / 100
  end
  local assumed = {}
  -- abilities used on cooldown, with item bonuses to them
  local ab = ctx.abilities
  local abilityPct = {}
  for _, e in ipairs(state.effects or {}) do
    if e.kind == "abilityPct" then abilityPct[e.ability] = (abilityPct[e.ability] or 0) + e.pct end
  end
  if ab and #ab.strikes > 0 then
    local y = M.Special(state, ctx)
    local learned = ctx.rotation and ctx.rotation.strikes or {}
    local scales = ctx.rotation and ctx.rotation.scale or {}
    for _, st in ipairs(ab.strikes) do
      -- how often: learned from your fights (/eqt measure: shocks share the global cooldown), else on cooldown
      local casts = learned[st.name] or 1 / st.cooldown
      local raw = state.swing * st.weaponPct / 100 * (1 + (abilityPct[st.name] or 0) / 100) * (y.hit + y.crit * M.CRIT_MULT) / 100
      -- (6.0.1: your talents: % damage and crit damage bonus. A rotation learned from your fights
      -- keeps your damage a use; only the crit bonus moves it, with your crit, M.CritRatio)
      local SM = ns.SpellModel
      local a = SM.TalentMod(st.name, ctx)
      local model = raw
      if a then
        local cm = SM.CritMultFor(M.CRIT_MULT, st.name, ctx)
        model = state.swing * st.weaponPct / 100 * (1 + (abilityPct[st.name] or 0) / 100) * (y.hit + y.crit * cm) / 100 * a.damage
      end
      local k = scales[st.name] or 1      -- (6.0: your damage a use / the model's, with counted uses)
      local measuredRot = ctx.rotation and ctx.rotation.source == "measured"
      local per = measuredRot and raw * k * M.CritRatio(state, ctx, st.name) or model * k
      local d = casts * per
      parts[#parts + 1] = { name = st.name, dps = d, rate = casts, perMin = casts * 60, school = "Physical", cooldown = st.cooldown, perCast = per,
        modelPerCast = model, rawPerCast = raw, scale = math.abs(per / model - 1) > 1e-9 and per / model or nil,
        calc = { kind = "strike", swing = state.swing, weaponPct = st.weaponPct, bonusPct = abilityPct[st.name] or 0, table = y,
          learned = learned[st.name] ~= nil } }
      dps = dps + d
      landed.mh = landed.mh + casts * (y.hit + y.crit) / 100
    end
  end
  -- physical abilities learned from your fights or the logs (Mortal Strike, Sinister Strike...)
  -- (5.7.1: never an imbue's own damage, which the imbue model counts from the one you have on;
  -- rotations saved before 5.7.1 can hold one)
  for name, ph in pairs(ctx.rotation and ctx.rotation.physical or {}) do
    if not ph.ranged and not ns.Evaluator.IsImbueDamage(name) and name ~= "Windfury Totem" then
      local scale = ns.Evaluator.PhysicalScale(state, ctx, false, name)
      local d = ph.k * scale
      parts[#parts + 1] = { name = name, dps = d, school = "Physical", calc = { kind = "physical", k = ph.k, scale = scale } }
      dps = dps + d
    end
  end
  -- Windfury Weapon: extra main-hand attacks (white attacks) with its attack power
  local imb = ab and ab.imbue
  if imb and imb.kind == "windfury" and imb.slot == 16 then
    local lambda = M.ProcRate({ chance = imb.chance, icd = imb.icd }, landed.mh, state.speed)
    local per = (state.swing + (imb.ap or 0) / SE_AP_PER_DPS() * state.speed * (state.physPct or 1)) * perSwing
    local d = lambda * (imb.attacks or 1) * per
    parts[#parts + 1] = { name = imb.name or "Windfury", dps = d, procsPerMin = lambda * 60, school = "Physical",
      calc = { kind = "windfury", chance = imb.chance, icd = imb.icd or 0, attacks = imb.attacks or 1, ap = imb.ap or 0,
        hitsPerMin = landed.mh * 60, perHit = per, perProc = per * (imb.attacks or 1) } }
    dps = dps + d
  end
  -- Windfury Totem (yours or another shaman's): on Forever an aura (client data 1.60.1: 8515, 10609,
  -- 10612), not a weapon enchant, so it adds to your imbue instead of replacing it: 20% of your
  -- main-hand hits (at most one each 0.1 s) give 1 extra attack with its attack power. How much of
  -- the time it was up is learned from its damage in your fights (rotation.totems, 0-1)
  local wft = ctx.rotation and ctx.rotation.totems and ctx.rotation.totems["Windfury Totem"]
  local wtSeen = ctx.rotation and ctx.rotation.totemDps and ctx.rotation.totemDps["Windfury Totem"]
  if (wft and wft > 0) or (wtSeen and wtSeen > 0) then
    local ap, rank, guessed = M.WindfuryTotemAP(ctx)
    local full = M.ProcRate({ chance = M.WINDFURY_TOTEM.chance, icd = M.WINDFURY_TOTEM.icd }, landed.mh, state.speed)
    local per = (state.swing + ap / SE_AP_PER_DPS() * state.speed * (state.physPct or 1)) * perSwing
    -- (its damage a second of attacking, seen, against the model's with it always up: up to 1 the time
    -- it was up; above 1 (test20: ~4x in an Enhancement shaman's fights) it did more than Blizzard's data
    -- gives even when always up: each proc counts for that much more, as spells keep the damage a cast
    -- your fights show. Why it's more on Forever isn't known.)
    if wtSeen and wtSeen > 0 then wft = (full * per > 0) and math.min(M.TOTEM_MAX, wtSeen / (full * per)) or 0 end
    local up, boost = math.min(1, wft), math.max(1, wft)
    local lambda = full * up
    local d = lambda * per * boost
    parts[#parts + 1] = { name = "Windfury Totem", dps = d, procsPerMin = lambda * 60, school = "Physical",
      calc = { kind = "windfuryTotem", chance = M.WINDFURY_TOTEM.chance, icd = M.WINDFURY_TOTEM.icd, attacks = 1, ap = ap, rank = rank,
        rankGuessed = guessed, uptime = up, boost = boost > 1 and boost or nil, hitsPerMin = landed.mh * 60, perHit = per, perProc = per * boost } }
    dps = dps + d
  end
  -- item procs: damage and extra attacks
  for _, e in ipairs(state.effects or {}) do
    if e.kind == "procDamage" or e.kind == "procExtra" then
      local hits = M.HitsFor(e.slot, landed)
      local speed = e.slot == 17 and state.oh and state.oh.speed or state.speed
      local lambda = M.ProcRate(e.rate, hits, speed)
      local d
      if e.kind == "procDamage" then
        d = lambda * e.avg * (1 - ns.SpellModel.Miss(state, ctx) / 100)   -- (a spell: your spell hit counts, 5.3.0)
      else
        d = lambda * (e.attacks or 1) * state.swing * perSwing
      end
      parts[#parts + 1] = { name = e.item or "item proc", dps = d, procsPerMin = lambda * 60, rateSource = e.rate and e.rate.source,
        school = e.kind == "procDamage" and e.school or "Physical",
        calc = { kind = e.kind, avg = e.avg, attacks = e.attacks or 1, rate = e.rate, hitsPerMin = hits * 60,
          perProc = lambda > 0 and d / lambda or nil, spellMiss = e.kind == "procDamage" and ns.SpellModel.Miss(state, ctx) or nil } }
      if e.rate and e.rate.source == "assumed" then assumed[#assumed + 1] = (e.item or "an item") .. "'s proc rate" end
      dps = dps + d
    end
  end
  return dps, { table = t, perSwing = perSwing, speedMult = speedMult, flurryUptime = flurryUp, offHand = ohDps,
    parts = parts, landed = landed, assumed = assumed }
end
