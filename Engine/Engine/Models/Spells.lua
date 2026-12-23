-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Spell model (milestone 4b): damage and healing from spells. Pure Lua, expected values.
--
-- Per cast:
--   damage: (direct + coef x spell damage) x (1 - miss) x (1 + crit x 0.5)  +  (DoT + coef x spell
--           damage) x (1 - miss)                     (DoT ticks don't crit; DoT coef = per tick x ticks)
--   heal:   (direct + coef x healing) x (1 + crit x 0.5)  +  (HoT + coef x healing)
--   spell miss vs 0-3 levels above: 4 / 5 / 6 / 17 %, less your spell hit, down to 0 (6.0.3: Forever's
--   own character sheet, spellMissChances and its "To never miss Raid Bosses: 17.00% Spells", "Lvl 60
--   Targets: 4.00% Spells": no 1% that always misses, as Classic had); spell crits do 150%, more with talents that raise the critical strike
--   damage bonus (6.0.1: Elemental Fury, Ice Shards, Ruin... +100% bonus: 150% -> 200%).
-- Talents (6.0.1 talent audit, Data/TalentMods.lua from Forever's client tables): % damage and healing
-- (SpellModOp 0) on the direct part, % periodic (22) on the DoT or HoT, % crit damage bonus (15).
-- How often each spell is cast: the rotation (Evaluator: learned from your fights by /eqt measure,
-- else a stated assumption). Output: parts per spell, DPS, HPS, healing per mana.
local _, ns = ...; ns = ns.Engine
local S = ns and ns.Module and ns.Module("SpellModel") or {}
S.CRIT_MULT = 1.5
S.MISS = { [0] = 4, 5, 6, 17 }
S.MIN_MISS = 0   -- (6.0.3: was 1, Classic's floor; Forever's sheet says 17% spell hit never misses a raid boss)

-- 6.0.1: what your talents and abilities do to a spell, beyond Blizzard's spell data. Stormstrike
-- (17364, Forever's client tables): your next Lightning Bolt, Chain Lightning or Earth Shock on the
-- target takes +20% (one charge), applied to as many of those casts as Stormstrikes allow.
S.DEBUFFS = {
  Stormstrike = { bonus = 0.20, spells = { ["Lightning Bolt"] = true, ["Chain Lightning"] = true, ["Earth Shock"] = true } },
}

local function hasStrike(ctx, name)
  for _, st in ipairs(ctx and ctx.abilities and ctx.abilities.strikes or {}) do if st.name == name then return true end end
  return false
end

-- -> damage, cast time and mana multipliers for the spell, and what they come from ({ text })
function S.Mods(name, ctx)
  local dmg, cast, cost, why = 1, 1, 1, {}
  -- (both come from melee: Maelstrom Weapon's stacks from your hits, Stormstrike is a strike; a
  -- shaman who doesn't fight in melee gets neither)
  if not (ctx and ctx.melee) then return dmg, cast, cost, why end
  local m = name and ctx.talents and ctx.talents.spellMods and ctx.talents.spellMods[name]
  if m then
    dmg, cast, cost = m.damage, m.cast, m.cost
    why[#why + 1] = { text = string.format("%s (%d stacks)", m.talent, m.stacks or 1), mult = m.damage }
  end
  for strike, d in pairs(S.DEBUFFS) do
    if d.spells[name] and hasStrike(ctx, strike) then
      -- the share of these casts a Stormstrike charge is there for: its casts / theirs (all, unknown)
      local rot, cover = ctx.rotation, 1
      local sr = rot and rot.strikes and rot.strikes[strike]
      if sr then
        local sum = 0
        for n in pairs(d.spells) do sum = sum + (rot.rates and rot.rates[n] or 0) end
        if sum > 0 then cover = math.min(1, sr / sum) end
      end
      dmg = dmg * (1 + d.bonus * cover)
      why[#why + 1] = { text = strike .. string.format(" (+%d%%%s)", d.bonus * 100, cover < 1 and string.format(" on %d%% of casts", cover * 100 + 0.5) or ""),
        mult = 1 + d.bonus * cover }
    end
  end
  return dmg, cast, cost, why
end

-- your talents' changes to a spell or ability ({ damage, periodic, critBonus, why }), or nil
function S.TalentMod(name, ctx)
  local t = name and ctx and ctx.talents and ctx.talents.abilityMods
  return t and t[name]
end

-- a crit's damage with your talents' bonus: base 1.5 (spells) or 2.0 (melee, ranged), and a +100%
-- bonus doubles what the crit adds (1.5 -> 2.0, 2.0 -> 3.0)
function S.CritMultFor(base, name, ctx)
  local a = S.TalentMod(name, ctx)
  local b = a and a.critBonus or 0
  return 1 + (base - 1) * (1 + b / 100), b
end

local OPWORD = { damage = "damage", periodic = "periodic", critBonus = "crit damage bonus" }
local function talentWhy(a)
  local out = {}
  for _, w in ipairs(a and a.why or {}) do
    out[#out + 1] = string.format("%s %d (%+g%% %s)", w.talent, w.rank, w.value, OPWORD[w.op] or w.op)
  end
  return table.concat(out, ", ")
end
S.TalentWhy = talentWhy

function S.Miss(state, ctx)
  local off = math.max(0, math.min(3, ctx.offset or 0))
  return math.max(S.MIN_MISS, S.MISS[off] - (state.spellHit or 0))
end

-- average damage or healing of one cast in this state. out (optional): filled with the parts of the
-- sum (power, crit, land, direct, dot, mod), for the Model Breakdown. raw: the spell data alone, with
-- no talents, Maelstrom Weapon or Stormstrike (6.0.1: what your recorded fights' casts were worked out
-- against); raw = "crit": the spell data with your talents' crit damage bonus only (S.CritRatio)
function S.PerCast(sp, state, ctx, out, raw)
  local school = sp.school and state.spBySchool and state.spBySchool[sp.school:upper()]
  local power = sp.kind == "heal" and (state.HEAL or 0) or (school or state.SP or 0)
  local crit = math.max(0, math.min(100, state.spellCrit or 0)) / 100
  local land = sp.kind == "heal" and 1 or (1 - S.Miss(state, ctx) / 100)
  local direct, dot = 0, 0
  local t = S.TalentMod(sp.name, ctx)
  local a = raw ~= true and t
  local cm = S.CRIT_MULT
  if a and a.critBonus ~= 0 then cm = S.CritMultFor(S.CRIT_MULT, sp.name, ctx) end
  -- (6.0.1) an amount read from the spell's tooltip has your spell power and % talents in it already
  -- (the game writes them in: Lightning Bolt rank 10 at 57, 336 to 374 in the client tables, reads
  -- 395 to 434 with about 83 spell damage; x1.75 at 5 Maelstrom Weapon stacks, the whole of it).
  -- tooltip = (base + share x power then) x talents, so base = tooltip / talents - share x power then
  -- (the power kept with the reading; else yours now). Counted once each below. Game data has neither.
  local function base(part, amount, mult)
    if not (amount and part.text) then return amount end
    if mult and mult > 0 then amount = amount / mult end
    return math.max(0, amount - (part.coef or 0) * (part.textPower or power))
  end
  local dAvg = sp.direct and base(sp.direct, sp.direct.avg, t and t.damage)
  local dTot = sp.dot and base(sp.dot, sp.dot.total, t and t.periodic)
  if sp.direct then direct = (dAvg + sp.direct.coef * power) * land * (1 + crit * (cm - 1)) end
  if sp.dot then dot = (dTot + sp.dot.coef * power) * land end
  local mod, why = 1, nil
  if not raw then
    if a then
      direct, dot = direct * a.damage, dot * a.periodic
      why = { { text = talentWhy(a), mult = sp.direct and a.damage ~= 1 and a.damage or (sp.dot and a.periodic) or cm / S.CRIT_MULT } }
    end
    if sp.kind ~= "heal" then
      local m, _, _, w = S.Mods(sp.name, ctx)
      mod = m
      if #w > 0 then
        why = why or {}
        for _, x in ipairs(w) do why[#why + 1] = x end
      end
    end
  end
  if out then out.power, out.crit, out.land, out.direct, out.dot, out.schoolPower, out.mod, out.modWhy, out.critMult = power, crit, land, direct, dot, school ~= nil, mod, why, cm end
  if out then out.baseDirect, out.baseDot = dAvg, dTot end
  return (direct + dot) * mod
end

-- how much more a cast does in this state than in your current one, from your talents' crit damage
-- bonus alone (1 without one). A rotation learned from your fights keeps the damage a cast you did
-- (worked out against the spell data alone); this gives crit from gear the worth the bonus adds to it.
function S.CritRatio(sp, state, ctx)
  local a = S.TalentMod(sp.name, ctx)
  if not (a and a.critBonus ~= 0 and sp.direct) then return 1 end
  local function r(st)
    local base = S.PerCast(sp, st, ctx, nil, true)
    return base > 0 and S.PerCast(sp, st, ctx, nil, "crit") / base or 1
  end
  local ref = ctx.state or state
  local r0 = r(ref)
  return r0 > 0 and r(state) / r0 or 1
end

-- rates: { [name] = casts per second }; scale: { [name] = your damage a cast / the model's } (6.0: with
-- counted casts). -> dps, hps, parts = { { name, dps | hps, perCast, perMin } }, manaPerSec
function S.Output(state, ctx, spells, rates, scale)
  local dps, hps, mana, parts = 0, 0, 0, {}
  -- (6.0.1: a rotation learned from your fights was worked out against the spell data alone, so it
  -- keeps that: your fights already hold Maelstrom Weapon, Stormstrike and your talents. Only a
  -- talent's crit damage bonus moves it, with your crit (S.CritRatio). The rest count elsewhere.)
  local measured = ctx and ctx.rotation and ctx.rotation.source == "measured"
  for name, r in pairs(rates or {}) do
    local sp = spells and spells[name]
    if sp and r > 0 then
      local raw = S.PerCast(sp, state, ctx, nil, true)
      local _, _, costM = S.Mods(name, ctx)
      local model = S.PerCast(sp, state, ctx)
      local k = scale and scale[name] or 1
      local per = measured and raw * k * S.CritRatio(sp, state, ctx) or model * k
      local x = per * r
      if sp.kind == "heal" then hps = hps + x else dps = dps + x end
      mana = mana + (sp.mana or 0) * costM * r
      local shown = model > 0 and per / model or 1
      parts[#parts + 1] = { name = name, kind = sp.kind, dps = sp.kind ~= "heal" and x or nil, hps = sp.kind == "heal" and x or nil,
        perCast = per, modelPerCast = model, scale = math.abs(shown - 1) > 1e-9 and shown or nil, perMin = r * 60, rate = r, school = sp.school, cooldown = sp.cooldown, cast = sp.cast }
    end
  end
  table.sort(parts, function(a, b) return (a.dps or a.hps) > (b.dps or b.hps) end)
  return dps, hps, parts, mana
end

-- A default rotation when none has been measured (a stated assumption):
--   damage: DoTs kept up (one cast per duration), spells with a cooldown on cooldown, and the
--           best damage-per-cast-time spell without one filling the rest of the time;
--   heal:   the best healing-per-cast-time heal without a cooldown, cast all the time.
function S.DefaultRotation(state, ctx, spells, kind)
  local rates, busy = {}, 0
  local filler, fillerRate
  -- spells that share a cooldown (a category: Earth / Flame / Frost Shock): only the best of them
  local bestOf = {}
  for name, sp in pairs(spells or {}) do
    if sp.kind == kind and sp.category then
      local b = bestOf[sp.category]
      if not b or S.PerCast(sp, state, ctx) > S.PerCast(spells[b], state, ctx) then bestOf[sp.category] = name end
    end
  end
  for name, sp in pairs(spells or {}) do
    if sp.kind == kind and (not sp.category or bestOf[sp.category] == name) then
      local _, castM = S.Mods(name, ctx)
      local t = math.max(sp.gcd or 1.5, (sp.cast or 0) * castM)
      if kind == "damage" and sp.dot and not sp.direct and sp.dot.ticks then
        local dur = sp.dot.duration or 0
        if dur > 0 then rates[name] = 1 / math.max(dur, sp.cooldown or 0); busy = busy + rates[name] * t end
      elseif sp.cooldown and sp.cooldown > 0 and kind == "damage" then
        rates[name] = 1 / sp.cooldown; busy = busy + rates[name] * t
      elseif not (sp.cooldown and sp.cooldown > 0) then
        local v = S.PerCast(sp, state, ctx) / t
        if not fillerRate or v > fillerRate then filler, fillerRate = name, v end
      end
    end
  end
  if filler then
    local sp = spells[filler]
    local _, castM = S.Mods(filler, ctx)
    rates[filler] = math.max(0, 1 - busy) / math.max(sp.gcd or 1.5, (sp.cast or 0) * castM)
  end
  return rates
end
