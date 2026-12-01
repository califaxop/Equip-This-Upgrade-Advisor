-- 5.3.0 Phase 3: the fight recorder and learned rotations. Each fight is learned with its own
-- character; fights that would skew the rates are left out and counted; a respec starts over.
MOCK.Reset()
local ns = LoadAddon()
for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
local Ev, FR, S, Meter = ns.Evaluator, ns.FightRecorder, ns.SpellModel, ns.MeterAPI
local SCHOOLS = { "ARCANE", "FIRE", "FROST", "HOLY", "NATURE", "SHADOW" }
local SECRET_VALUE = MOCK.SECRET_VALUE

-- the mock's level 42 Enhancement Shaman as scanned, optionally stronger (as at a later level) or changed
local function ctxWith(extraAP, extraSP, change)
  local p = ns.Database.Copy(ns.profile)
  local v = p.stats.values
  v["ap.base"] = v["ap.base"] + (extraAP or 0)
  for _, sch in ipairs(SCHOOLS) do v["spellDamage." .. sch] = v["spellDamage." .. sch] + (extraSP or 0) end
  if change then change(p) end
  return Ev.Context(p, { targetOffset = 0, maxLevel = 60 })
end
local function parts(ctx)
  local by = {}
  for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p end
  return by
end
-- the damage a fight does when you play the same way: auto-attacking `up` of the time, Stormstrike
-- `ss` and Lightning Bolt `lb` times a second of that
local function play(ctx, dur, up, ss, lb)
  local by, active = parts(ctx), dur * up
  local st = by["Stormstrike"]
  return { Attack = by["auto attack"].dps * active, Stormstrike = ss * (st.dps / st.rate) * active,
    ["Lightning Bolt"] = lb * S.PerCast(ctx.spells["Lightning Bolt"], ctx.state, ctx) * active }
end
local function fresh() ns.db = { learn = true }; return Ev.RotationKey(ctxWith().profile) end

T.Test("a fight from an earlier level counts the same as today's (regression: leveling made the learned rates low)", function()
  local key = fresh()
  local weak, strong = ctxWith(), ctxWith(400, 200)
  local lbW, lbS = S.PerCast(weak.spells["Lightning Bolt"], weak.state, weak), S.PerCast(strong.spells["Lightning Bolt"], strong.state, strong)
  T.Ok(lbS > lbW * 1.1, "(the stronger character does more per cast)")
  local rot
  for i = 1, 13 do
    local ctx = i <= 6 and weak or strong
    rot = FR.Add(ctx, key, play(ctx, 30, 0.8, 1 / 10, 1 / 20), {}, 30, 1) or rot
  end
  T.Ok(rot and rot.auto and rot.source == "measured", "learned")
  T.Eq(rot.fights, 13)
  T.Near(rot.rates["Lightning Bolt"], 1 / 20, 1e-9, "Lightning Bolt: the rate played")
  T.Near(rot.strikes["Stormstrike"], 1 / 10, 1e-9, "Stormstrike: the rate played")
  T.Near(rot.uptime, 0.8, 1e-9, "auto-attacking 80 % of the time")
  T.Eq(ns.db.rotation[key], rot)
end)

T.Test("a fight where more than one enemy took damage is left out and counted (area spells hit each)", function()
  local key = fresh()
  local ctx = ctxWith()
  local rot, why = FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.2), {}, 30, 3)
  T.Eq(rot, nil); T.Eq(why, "targets")
  local log = ns.db.fightLog[key]
  T.Eq(log.fights, 0); T.Eq(log.skipped.targets, 1)
  FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  T.Eq(log.fights, 1, "one enemy: learned from")
end)

T.Test("the enemy count from the damage meter; unreadable is unknown, never one", function()
  MOCK.meter = { id = 5, duration = 20, enemies = { 500, 0, 300 } }
  T.Eq(Meter.Enemies(5), 2, "two took damage")
  MOCK.meter.enemies = { 500 }
  T.Eq(Meter.Enemies(5), 1)
  MOCK.meter.enemies = {}
  T.Eq(Meter.Enemies(5), nil, "none listed")
  MOCK.meter.enemies = { 500, SECRET_VALUE }
  T.Eq(Meter.Enemies(5), nil, "a hidden value")
  MOCK.meter = nil
  -- unknown: learned from as before, and counted so /eqn model can say so
  local key = fresh()
  local ctx = ctxWith()
  FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, nil)
  local log = ns.db.fightLog[key]
  T.Eq(log.fights, 1); T.Eq(log.unknownTargets, 1); T.Eq(log.skipped.targets, 0)
end)

T.Test("melee: a fight with little auto-attacking is left out (regression: a pull's casts over a few seconds of attacking came out as high rates)", function()
  local key = fresh()
  local ctx = ctxWith()
  local _, why = FR.Add(ctx, key, play(ctx, 30, 0.1, 0.1, 0.05), {}, 30, 1)
  T.Eq(why, "uptime")
  local _, kept = FR.Add(ctx, key, play(ctx, 30, 0.2, 0.1, 0.05), {}, 30, 1)
  T.Eq(kept, nil, "a normal fight can read low (mob armor, the run-in): 0.2 is kept (regression: 0.5 and 0.3 left those out)")
  T.Eq(table.concat(ns.db.fightLog[key].readings, ","), "20,10", "the readings, latest first, for /eqn model")
  T.Eq(ns.db.fightLog[key].skipped.uptime, 1)
  local none = play(ctx, 30, 0.8, 0.1, 0.05); none.Attack = nil
  local _, why2 = FR.Add(ctx, key, none, {}, 30, 1)
  T.Eq(why2, "uptime", "no auto attacks at all")
  -- a caster has no auto-attack uptime: never left out for it
  local mage = Ev.Context(MakeClassProfile(ns, "MAGE", "Fire"), { targetOffset = 0, maxLevel = 60 })
  T.Eq(Ev.Uptime(mage, Ev.RecordFrom(mage, { Fireball = 1000 }, {}, 30, 1)), nil)
  T.Eq(FR.Skip(mage, Ev.RecordFrom(mage, { Fireball = 1000 }, {}, 30, 1), 1), nil)
end)

T.Test("a respec starts the averages over; the rotation learned before is used until the new one is learned", function()
  local key = fresh()
  local ctx = ctxWith()
  for _ = 1, 10 do FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, 1) end
  local before = ns.db.rotation[key]
  T.Ok(before, "learned")
  -- leveling: one more point in a talent isn't a respec
  local name
  for _, n in ipairs(ctx.profile.talents.nodes) do if (n.rank or 0) > 0 then name = n.name; break end end
  T.Ok(name, "(the fixture has talents)")
  local more = ctxWith(nil, nil, function(p) p.talents.nodes[#p.talents.nodes + 1] = { name = "New Talent", rank = 1 } end)
  FR.Add(more, key, play(more, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  T.Eq(ns.db.fightLog[key].fights, 11, "a talent point added: kept")
  -- a talent with fewer points: started over
  local less = ctxWith(nil, nil, function(p)
    for _, n in ipairs(p.talents.nodes) do if n.name == name then n.rank = n.rank - 1 end end
    p.talents.nodes[#p.talents.nodes + 1] = { name = "New Talent", rank = 1 }
  end)
  FR.Add(less, key, play(less, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  local log = ns.db.fightLog[key]
  T.Eq(log.fights, 1, "started over"); T.Eq(log.restarts, 1)
  T.Eq(ns.db.rotation[key], before, "the old rotation stays until the new one is learned")
  -- talents not read: never taken for a respec
  local unread = ctxWith(nil, nil, function(p) p.talents.readable = false; p.talents.nodes = {} end)
  FR.Add(unread, key, play(unread, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  T.Eq(log.fights, 2, "unread talents: no restart"); T.Eq(log.restarts, 1)
end)

T.Test("a log from before 5.3.0 is replaced; the rotation learned from it is kept; an empty log isn't 'repaired'", function()
  local key = fresh()
  local old = { auto = true, source = "measured", rates = { ["Lightning Bolt"] = 0.03 }, strikes = {} }
  ns.db.rotation = { [key] = old }
  ns.db.fightLog = { [key] = { duration = 600, fights = 20, spells = { Attack = 9000 }, healing = {}, learnedAt = 18 } }
  local ctx = ctxWith()
  FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  local log = ns.db.fightLog[key]
  T.Eq(log.v, FR.LOG_VERSION); T.Eq(log.fights, 1); T.Eq(log.spells, nil)
  T.Eq(ns.db.rotation[key], old, "kept until 8 new fights learn it again")
  -- every fight left out so far: the log has no fights, which isn't a meter glitch
  ns.db.fightLog[key] = nil
  FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, 4)
  ns.db.shared = {}
  local _, rots = FR.Repair()
  T.Eq(rots, 0); T.Ok(ns.db.fightLog[key], "kept"); T.Eq(ns.db.rotation[key], old)
end)

T.Test("after a real fight: a multi-target one is left out, and /eqn model says how many", function()
  MOCK.Reset()
  local n = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  local by = parts(n.Context())
  MOCK.meter = { id = 901, duration = 20, enemies = { 800, 600 }, spells = { [6603] = by["auto attack"].dps * 18, [403] = 400 } }
  MOCK.Fight(); MOCK.RunTimers()
  local log = n.db.fightLog[n.Evaluator.RotationKey(n.profile)]
  T.Eq(log.skipped.targets, 1); T.Eq(log.fights, 0)
  MOCK.meter = { id = 902, duration = 20, enemies = { 800 }, spells = { [6603] = by["auto attack"].dps * 18, [403] = 400 } }
  MOCK.Fight(); MOCK.RunTimers()
  T.Eq(log.fights, 1)
  PRINTS = {}
  SlashCmdList.EQUIPTHISNEXT("model")
  local out = table.concat(PRINTS, " ")
  T.Ok(out:find("fights learned from: 1 %(learns at 10%); left out: 1 with more than one enemy, 0 auto%-attacking under 15%% of the time; enemies unread: 0"), out)
  T.Ok(out:find("auto attacks vs the model's, latest fight first: 90, 90%%"), out)
  T.Eq(n.errors.count, 0)
end)

T.Test("the target's armor (not modelled) cancels out: the learned rotation gives your fights' damage split", function()
  local ctx = ctxWith()
  for _, r in ipairs({ 0, 0.3, 0.45 }) do
    -- a fight where armor cuts physical damage by r
    local dmg = play(ctx, 30, 0.8, 1 / 10, 1 / 20)
    dmg.Attack, dmg.Stormstrike = dmg.Attack * (1 - r), dmg.Stormstrike * (1 - r)
    local rot = Ev.LearnRotation(ctx, Ev.RecordFrom(ctx, dmg, {}, 30, 1))
    local by = parts(ctx)
    local auto, ss = by["auto attack"].dps, rot.strikes["Stormstrike"] * by["Stormstrike"].dps / by["Stormstrike"].rate
    local lb = rot.rates["Lightning Bolt"] * S.PerCast(ctx.spells["Lightning Bolt"], ctx.state, ctx)
    local real = dmg["Lightning Bolt"] / (dmg.Attack + dmg.Stormstrike + dmg["Lightning Bolt"])
    T.Near(lb / (auto + ss + lb), real, 1e-9, "Lightning Bolt's share, armor " .. r)
    T.Near(rot.strikes["Stormstrike"], 1 / 10, 1e-9, "physical rates as played")
    T.Near(rot.rates["Lightning Bolt"], (1 / 20) / (1 - r), 1e-9, "spell rates high by 1 / (1 - armor): what keeps the split")
  end
end)
