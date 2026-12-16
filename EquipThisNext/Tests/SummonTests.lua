-- 6.0.1: Blizzard's meter lists your pets', totems' and summons' damage under you, each entry with
-- creatureName. It was read by spell alone: Searing Totem's bolts (spells named "Attack", as your
-- auto attack 6603 is) were counted as your auto attacks, and a hunter's pet's melee could be the
-- same. Every class: a pet, totem or summon is kept apart by its name, and the model counts its
-- damage as your fights show it.
local function boot()
  MOCK.Reset()
  local ns = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  return ns
end
local function parts(ctx)
  local by = {}
  for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p end
  return by
end

T.Test("6.0.1: Searing Totem's bolts are named \"Attack\" in Forever's client tables, as auto attack is", function()
  local ns = boot()
  local G = ns.GENERATED.summons
  for _, id in ipairs({ 3606, 6350, 6351, 6352, 10435, 10436 }) do T.Eq(G[id], "Searing Totem", tostring(id)) end
  T.Eq(G[6603], nil, "your own auto attack")
end)

T.Test("6.0.1: the meter's entries: a creature's name (or a totem's spell) is a summon's, never yours", function()
  local ns = boot()
  local Meter = ns.MeterAPI
  MOCK.meter = { id = 41, duration = 20, spells = { [6603] = 1000, [403] = 500 },
    summons = { { 6603, 300, "Wolf" }, { 3606, 200 }, { 6603, 50, "Thrall" }, { 8187, 120, "Magma Totem" } } }
  local m = Meter.MySpells(41, "Player-1")
  T.Eq(m.spells[6603], 1050, "yours, and an entry with your own name is yours")
  T.Eq(m.spells[403], 500)
  T.Eq(m.summons.Wolf, 300, "a pet's melee: its own, not your auto attacks")
  T.Eq(m.summons["Searing Totem"], 200, "no name given: Searing Totem's bolt by its spell")
  T.Eq(m.summons["Magma Totem"], 120)
  T.Eq(m.total, 2170, "the whole fight's damage still counts")
end)

T.Test("6.0.1: fights with a pet and a totem: your auto attacks are yours alone; the model counts the summons' damage", function()
  local ns = boot()
  ns.db.learn = true
  local n = ns
  local ctx = n.Context()
  local by = parts(ctx)
  local key = n.Evaluator.RotationKey(n.profile)
  local auto = by["auto attack"].dps * 18
  local id = 2000
  local function fight(summons)
    id = id + 1
    MOCK.meter = { id = id, duration = 20, enemies = { 500 }, spells = { [6603] = auto }, summons = summons }
    MOCK.Fire("PLAYER_REGEN_DISABLED")
    MOCK.clock = MOCK.clock + 21
    MOCK.Fire("PLAYER_REGEN_ENABLED"); MOCK.RunTimers()
    return n.FightRecorder.Spec(n.db, key)
  end
  local log = fight(nil)
  local plain = log.readings[1]
  log = fight({ { 3606, auto * 0.3 }, { 6603, auto * 0.5, "Wolf" } })
  T.Eq(log.readings[1], plain, "auto attacking read the same: the totem's and pet's damage isn't yours")
  local P = log.profiles.single
  T.Ok(P.summons and P.summons["Searing Totem"] and P.summons.Wolf, "marked as summons")
  T.Near(P.abilities.Wolf.damage / P.abilities["Searing Totem"].damage, 0.5 / 0.3, 1e-9, "each kept by its own name")
  for _ = 1, 8 do fight({ { 3606, auto * 0.3 }, { 6603, auto * 0.5, "Wolf" } }) end
  local rot = n.FightRecorder.RotationFrom(P, "single")
  T.Ok(rot.fixed and rot.fixed.Wolf and rot.fixed["Searing Totem"], "the model counts them")
  T.Near(rot.fixed.Wolf, P.abilities.Wolf.damage / P.active, 1e-9, "its damage a second of fighting")
  T.Eq(next(rot.physical), nil, "never learned as one of your physical abilities")
  -- in the model: a part each, the same whatever gear (its damage as seen)
  n.db.rotation = n.db.rotation or {}; n.db.rotation[key] = rot
  n.evalContext = nil; n.Cache.Invalidate("evaluation")
  local c = n.Context()
  local b = parts(c)
  T.Ok(b.Wolf and b.Wolf.summon, "the pet's part")
  T.Near(b.Wolf.dps, rot.fixed.Wolf, 1e-9)
  T.Near(b["Searing Totem"].dps, rot.fixed["Searing Totem"], 1e-9)
  local asm = table.concat(n.Evaluator.Assumptions(c), "; ")
  T.Ok(asm:find("pets', totems' and summons' damage is counted as your fights show it", 1, true), asm)
  -- Model Breakdown explains it
  local rows = n.ModelInspector.Abilities(c, c.base)
  local seen
  for _, r in ipairs(rows.rows or rows) do if r.name == "Wolf" then seen = r end end
  T.Ok(seen and seen.kind == "summon" and seen.formula:find("whatever gear", 1, true), "Model Breakdown's row")
end)

T.Test("6.0.1: the anonymous shared records never hold a pet's own name", function()
  local ns = boot()
  ns.db.share = true
  MOCK.meter = { id = 3001, duration = 20, enemies = { 500 }, spells = { [6603] = 900 }, summons = { { 6603, 300, "Sir Fluffington" } } }
  MOCK.Fire("PLAYER_REGEN_DISABLED")
  MOCK.clock = MOCK.clock + 21
  MOCK.Fire("PLAYER_REGEN_ENABLED"); MOCK.RunTimers()
  local text, n = ns.FightRecorder.ReportText()
  T.Eq(n, 1)
  T.Ok(not text:find("Fluffington", 1, true), "no pet name")
  T.Ok(text:find("summon=300", 1, true), text)
end)

T.Test("6.0.1: a totem's rank isn't part of its name (the meter says \"Searing Totem V\"); a pet's name is kept", function()
  local ns = boot()
  local Meter = ns.MeterAPI
  T.Eq(Meter.BaseName("Searing Totem V"), "Searing Totem", "seen in game")
  T.Eq(Meter.BaseName("Magma Totem III"), "Magma Totem")
  T.Eq(Meter.BaseName("Lightning Bolt IV"), "Lightning Bolt", "one of your spells")
  T.Eq(Meter.BaseName("Wolf"), "Wolf")
  T.Eq(Meter.BaseName("Sir Fluffington II"), "Sir Fluffington II", "a pet's own name, as it is")
  MOCK.meter = { id = 51, duration = 20, spells = { [6603] = 100 }, summons = { { 10435, 164, "Searing Totem V" }, { 10436, 30, "Searing Totem VI" } } }
  T.Eq(Meter.MySpells(51, "Player-1").summons["Searing Totem"], 194, "two ranks, one row")
  -- saved by m6k under the rank's name: put under its base name once
  ns.db.learn = true
  local ctx = ns.Context()
  local key = ns.Evaluator.RotationKey(ns.profile)
  local spec = ns.FightRecorder.Spec(ns.db, key, true)
  local P = spec.profiles.single
  P.summons = { ["Searing Totem V"] = true }
  P.abilities["Searing Totem V"] = { damage = 300, healing = 0, casts = 2, castsSeen = 2 }
  P.abilities["Searing Totem"] = { damage = 100, healing = 0, casts = 1, castsSeen = 1 }
  T.Ok(ns.FightRecorder.RepairStrikes(ns.db, ctx))
  T.Eq(P.abilities["Searing Totem V"], nil); T.Eq(P.abilities["Searing Totem"].damage, 400); T.Eq(P.abilities["Searing Totem"].casts, 3)
  T.Ok(P.summons["Searing Totem"] and not P.summons["Searing Totem V"])
end)
