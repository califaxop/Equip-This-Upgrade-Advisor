-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Spell model (milestone 4b): damage and healing from spells. Pure Lua, expected values.
--
-- Per cast:
--   damage: (direct + coef x spell damage) x (1 - miss) x (1 + crit x 0.5)  +  (DoT + coef x spell
--           damage) x (1 - miss)                     (DoT ticks don't crit; DoT coef = per tick x ticks)
--   heal:   (direct + coef x healing) x (1 + crit x 0.5)  +  (HoT + coef x healing)
--   spell miss vs 0-3 levels above: 4 / 5 / 6 / 17 %, at least 1%, less your spell hit (Classic's
--   table, assumed for Forever); spell crits do 150% (Classic's; talents that change it aren't in yet).
-- How often each spell is cast: the rotation (Evaluator: learned from your fights by /eqt measure,
-- else a stated assumption). Output: parts per spell, DPS, HPS, healing per mana.
local _, ns = ...; ns = ns.Engine
local S = ns and ns.Module and ns.Module("SpellModel") or {}
S.CRIT_MULT = 1.5
S.MISS = { [0] = 4, 5, 6, 17 }
S.MIN_MISS = 1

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

function S.Miss(state, ctx)
  local off = math.max(0, math.min(3, ctx.offset or 0))
  return math.max(S.MIN_MISS, S.MISS[off] - (state.spellHit or 0))
end

-- average damage or healing of one cast in this state. out (optional): filled with the parts of the
-- sum (power, crit, land, direct, dot, mod), for the Model Breakdown. raw: without S.Mods (6.0.1: what
-- your recorded fights' casts were worked out against)
function S.PerCast(sp, state, ctx, out, raw)
  local school = sp.school and state.spBySchool and state.spBySchool[sp.school:upper()]
  local power = sp.kind == "heal" and (state.HEAL or 0) or (school or state.SP or 0)
  local crit = math.max(0, math.min(100, state.spellCrit or 0)) / 100
  local land = sp.kind == "heal" and 1 or (1 - S.Miss(state, ctx) / 100)
  local direct, dot = 0, 0
  if sp.direct then direct = (sp.direct.avg + sp.direct.coef * power) * land * (1 + crit * (S.CRIT_MULT - 1)) end
  if sp.dot then dot = (sp.dot.total + sp.dot.coef * power) * land end
  local mod, why = 1, nil
  if not raw and sp.kind ~= "heal" then
    local m, _, _, w = S.Mods(sp.name, ctx)
    mod, why = m, w
  end
  if out then out.power, out.crit, out.land, out.direct, out.dot, out.schoolPower, out.mod, out.modWhy = power, crit, land, direct, dot, school ~= nil, mod, why end
  return (direct + dot) * mod
end

-- rates: { [name] = casts per second }; scale: { [name] = your damage a cast / the model's } (6.0: with
-- counted casts). -> dps, hps, parts = { { name, dps | hps, perCast, perMin } }, manaPerSec
function S.Output(state, ctx, spells, rates, scale)
  local dps, hps, mana, parts = 0, 0, 0, {}
  -- (6.0.1: a rotation learned from your fights was worked out against the spell data alone, so it
  -- keeps that: your fights already hold Maelstrom Weapon and Stormstrike; S.Mods count elsewhere)
  local measured = ctx and ctx.rotation and ctx.rotation.source == "measured"
  for name, r in pairs(rates or {}) do
    local sp = spells and spells[name]
    if sp and r > 0 then
      local raw = S.PerCast(sp, state, ctx, nil, true)
      local m, _, costM = S.Mods(name, ctx)
      if sp.kind == "heal" then m = 1 end
      local model = raw * m
      local k = scale and scale[name] or 1
      local per = (measured and raw or model) * k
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
