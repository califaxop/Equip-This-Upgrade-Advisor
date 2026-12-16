-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- TalentInterpreter: the profile's raw talents -> modifiers the stat engine and the models use.
-- Pure Lua. Talents are matched by spell ID, then by class and name (Data/Talents.lua).
--   conversions = { { from = "INT", to = "AP", pct = 1.0, talent, check } }
--   flurry      = { haste = 0.20, swings = 3, talent, check } or nil
--   spellMods   = { [spell name] = { damage, cast, cost (multipliers), talent, rank, check } } (6.0.1)
--   abilityMods = { [spell or ability name] = { damage, periodic (multipliers), critBonus (% more
--                   critical strike damage bonus), why = { text } } } (6.0.1 talent audit: every
--                   passive talent in Forever's client tables that changes them, Data/TalentMods.lua)
--   notes       = { text }           (how each number was found)
--   unchecked   = n                  (effects whose number isn't confirmed: lowers confidence)
local _, ns = ...; ns = ns.Engine
local TI = ns and ns.Module and ns.Module("TalentInterpreter") or {}

local function find(class, n)
  local TD = ns.TalentData
  return (n.spellID and TD.BY_SPELL[n.spellID]) or TD.BY_NAME[tostring(class) .. ":" .. tostring(n.name)]
end

-- sheetMinusGear: { SP = x, HEAL = y, AP = z } what the sheet has beyond gear and buffs (for measured conversions)
-- the generated talent table's entry for a node (by spell ID, then class and name)
local byName
local function findMods(class, n)
  local TM = ns.TalentMods
  if not (TM and TM.BY_SPELL) then return nil end
  local e = n.spellID and TM.BY_SPELL[n.spellID]
  if e then return e, n.spellID end
  if not byName then
    byName = {}
    for id, x in pairs(TM.BY_SPELL) do byName[x.class .. ":" .. x.name] = id end
  end
  local id = byName[tostring(class) .. ":" .. tostring(n.name)]
  return id and TM.BY_SPELL[id], id
end
TI.FindMods = findMods

-- a talent's value at a rank (its rank table: Forever's own, TraitDefinitionEffectPoints)
function TI.AtRank(ranks, rank)
  if not ranks or #ranks == 0 or not rank or rank <= 0 then return nil end
  return ranks[math.min(rank, #ranks)]
end

local OP_TEXT = { damage = "%+g%% damage", periodic = "%+g%% periodic damage", critBonus = "%+g%% critical strike damage bonus" }

function TI.Interpret(profile, sheetMinusGear)
  local out = { conversions = {}, notes = {}, unchecked = 0 }
  local class = profile.identity and profile.identity.class
  local INT = profile.stats and profile.stats.values and profile.stats.values["stat.INT.effective"]
  for _, n in ipairs(profile.talents and profile.talents.nodes or {}) do
    local rank = n.rank or 0
    local tm = rank > 0 and findMods(class, n)
    if tm then
      local said = {}
      for _, m in ipairs(tm.mods) do
        local val = TI.AtRank(m.ranks, rank)
        if val and val ~= 0 then
          out.abilityMods = out.abilityMods or {}
          for _, sp in ipairs(m.spells) do
            local a = out.abilityMods[sp]
            if not a then a = { damage = 1, periodic = 1, critBonus = 0, why = {} }; out.abilityMods[sp] = a end
            if m.op == "critBonus" then a.critBonus = a.critBonus + val
            elseif m.op == "periodic" then a.periodic = a.periodic * (1 + val / 100)
            else a.damage = a.damage * (1 + val / 100) end
            a.why[#a.why + 1] = { talent = tm.name, rank = rank, op = m.op, value = val }
          end
          said[#said + 1] = string.format(OP_TEXT[m.op] or "%g", val) .. " to " .. table.concat(m.spells, ", ")
        end
      end
      if #said > 0 then
        out.notes[#out.notes + 1] = string.format("%s %d/%s: %s (Forever's client tables)", tm.name, rank,
          tostring(n.maxRank or tm.maxRank), table.concat(said, "; "))
      end
    end
    local e = rank > 0 and find(class, n)
    if e and e.kind == "convert" then
      for _, to in ipairs(e.to) do
        local pct, check = nil, e.check
        if e.measure then
          local extra = sheetMinusGear and sheetMinusGear[to]
          if extra and INT and INT > 0 then pct = extra / INT end
          if not pct then pct, check = 0, "unmeasured" end
        else
          pct = (e.pctPerRank or 0) * rank
        end
        out.conversions[#out.conversions + 1] = { from = e.from, to = to, pct = pct, talent = e.name, rank = rank, check = check }
        out.notes[#out.notes + 1] = string.format("%s %d/%s: %s -> %s x%.3f (%s)", e.name, rank, tostring(n.maxRank), e.from, to, pct, check)
        if check ~= "sheet" then out.unchecked = out.unchecked + 1 end
      end
    elseif e and e.kind == "spellmod" then
      local st = e.stacks or 1
      local m = { damage = 1 + (e.damagePerStack or 0) * st, cast = math.max(0, 1 + (e.castPerStack or 0) * st),
        cost = math.max(0, 1 + (e.costPerStack or 0) * st), talent = e.name, rank = rank, check = e.check, stacks = st }
      out.spellMods = out.spellMods or {}
      out.spellMods[e.spell] = m
      out.notes[#out.notes + 1] = string.format("%s %d/%s: %s at %d stacks: %+d%% damage, %s, %s (Forever's client tables)",
        e.name, rank, tostring(n.maxRank), e.spell, st, (m.damage - 1) * 100 + 0.5,
        m.cast == 0 and "instant" or string.format("%d%% of its cast time", m.cast * 100 + 0.5),
        m.cost == 0 and "no mana" or string.format("%d%% of its mana", m.cost * 100 + 0.5))
    elseif e and e.kind == "flurry" then
      -- the buff's own value, seen on you (aura points), else the Classic table for your rank
      local v, check
      for _, a in ipairs(profile.buffs and profile.buffs.helpful or {}) do
        if a.name == e.buffName and type(a.points) == "table" and type(a.points[1]) == "number" and a.points[1] > 0 then
          v, check = a.points[1], "buff"
        end
      end
      if not v and profile.calc and profile.calc.seenBuffs and profile.calc.seenBuffs[e.buffName or ""] then
        v, check = profile.calc.seenBuffs[e.buffName], "buff"
      end
      -- (6.0.1: Forever's rank table for the talent, TraitDefinitionEffectPoints: 6/12/18/24/30 for
      -- shamans; rank 2's 12 is what the buff showed in game)
      if not v then
        local TM = ns.TalentMods
        local r = TM and TM.RANKS and n.spellID and TM.RANKS[n.spellID]
        if not r and TM and TM.RANKS then
          for _, x in pairs(TM.RANKS) do if x.class == class and x.name == e.name then r = x end end
        end
        local x = r and TI.AtRank(r[0], rank)
        if x and x > 0 then v, check = x, "forever" end
      end
      if not v and e.forever and e.forever[rank] then v, check = e.forever[rank], "forever" end
      if not v then v, check = e.hastePerRankDefault and e.hastePerRankDefault[rank], "source" end
      if v then
        out.flurry = { haste = v / 100, swings = e.swings or 3, talent = e.name, rank = rank, check = check }
        out.notes[#out.notes + 1] = string.format("%s %d/%s: +%g%% attack speed for %d swings after a crit (%s)",
          e.name, rank, tostring(n.maxRank), v, e.swings or 3,
          check == "buff" and "from the Flurry buff seen on you" or check == "forever" and "Forever's value for this rank"
            or "Classic value for this rank, not confirmed on Forever yet")
        if check == "source" then out.unchecked = out.unchecked + 1 end
      end
    end
  end
  return out
end
