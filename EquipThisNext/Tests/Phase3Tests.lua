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
    ["Lightning Bolt"] = lb * S.PerCast(ctx.spells["Lightning Bolt"], ctx.state, ctx, nil, true) * active }
end
local function fresh() ns.db = { learn = true }; return Ev.RotationKey(ctxWith().profile) end

T.Test("a fight from an earlier level counts the same as today's (regression: leveling made the learned rates low)", function()
  local key = fresh()
  local weak, strong = ctxWith(), ctxWith(400, 200)
  local lbW, lbS = S.PerCast(weak.spells["Lightning Bolt"], weak.state, weak, nil, true), S.PerCast(strong.spells["Lightning Bolt"], strong.state, strong, nil, true)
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

T.Test("6.0: a fight against several enemies is learned into a pack profile (2-3 small, 4+ large), never the single-target one", function()
  local key = fresh()
  local ctx = ctxWith()
  local rot, why = FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.2), {}, 30, 3)
  T.Eq(rot, nil); T.Eq(why, "small")
  local sp = FR.Spec(ns.db, key)
  T.Eq(sp.profiles.single.fights, 0); T.Eq(sp.profiles.small.fights, 1)
  _, why = FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.2), {}, 30, 6)
  T.Eq(why, "large"); T.Eq(sp.profiles.large.fights, 1)
  FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  T.Eq(sp.profiles.single.fights, 1, "one enemy: single target")
  T.Eq(ns.db.rotation and ns.db.rotation[key], nil, "pack fights never make the rotation gear is judged on")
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
  -- (6.0) unknown: not learned into any profile (a pack could read as one), and counted so /eqn model can say so
  local key = fresh()
  local ctx = ctxWith()
  local _, why = FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, nil)
  local sp = FR.Spec(ns.db, key)
  T.Eq(why, "unknown"); T.Eq(sp.profiles.single.fights, 0); T.Eq(sp.unknownTargets, 1); T.Eq(sp.skipped.unknown, 1)
end)

T.Test("melee: a fight with little auto-attacking is left out (regression: a pull's casts over a few seconds of attacking came out as high rates)", function()
  local key = fresh()
  local ctx = ctxWith()
  local _, why = FR.Add(ctx, key, play(ctx, 30, 0.1, 0.1, 0.05), {}, 30, 1)
  T.Eq(why, "uptime")
  local _, kept = FR.Add(ctx, key, play(ctx, 30, 0.2, 0.1, 0.05), {}, 30, 1)
  T.Eq(kept, nil, "a normal fight can read low (mob armor, the run-in): 0.2 is kept (regression: 0.5 and 0.3 left those out)")
  T.Eq(table.concat(FR.Spec(ns.db, key).readings, ","), "20,10", "the readings, latest first, for /eqn model")
  T.Eq(FR.Spec(ns.db, key).skipped.uptime, 1)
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
  T.Eq(FR.Spec(ns.db, key).profiles.single.fights, 11, "a talent point added: kept")
  -- a talent with fewer points: started over
  local less = ctxWith(nil, nil, function(p)
    for _, n in ipairs(p.talents.nodes) do if n.name == name then n.rank = n.rank - 1 end end
    p.talents.nodes[#p.talents.nodes + 1] = { name = "New Talent", rank = 1 }
  end)
  FR.Add(less, key, play(less, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  local log = FR.Spec(ns.db, key)
  T.Eq(log.profiles.single.fights, 1, "started over"); T.Eq(log.restarts, 1)
  T.Eq(ns.db.rotation[key], before, "the old rotation stays until the new one is learned")
  -- talents not read: never taken for a respec
  local unread = ctxWith(nil, nil, function(p) p.talents.readable = false; p.talents.nodes = {} end)
  FR.Add(unread, key, play(unread, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  T.Eq(log.profiles.single.fights, 2, "unread talents: no restart"); T.Eq(log.restarts, 1)
end)

T.Test("a log from before 5.3.0 isn't carried over; the rotation learned from it is kept; an empty profile isn't 'repaired'", function()
  local key = fresh()
  local old = { auto = true, source = "measured", rates = { ["Lightning Bolt"] = 0.03 }, strikes = {} }
  ns.db.rotation = { [key] = old }
  ns.db.fightLog = { [key] = { duration = 600, fights = 20, spells = { Attack = 9000 }, healing = {}, learnedAt = 18 } }
  local ctx = ctxWith()
  FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, 1)
  T.Eq(FR.MigrateLogs(ns.db), 0, "(6.0) only a 5.7.1 log (version 3) is migrated")
  T.Eq(FR.Spec(ns.db, key).profiles.single.fights, 1)
  T.Eq(ns.db.rotation[key], old, "kept until 10 new fights learn it again")
  -- every single-target fight so far: none (a pack fight), which isn't a meter glitch
  ns.db.personal = nil
  FR.Add(ctx, key, play(ctx, 30, 0.8, 0.1, 0.05), {}, 30, 4)
  ns.db.shared = {}
  local _, rots = FR.Repair()
  T.Eq(rots, 0); T.Ok(FR.Spec(ns.db, key), "kept"); T.Eq(ns.db.rotation[key], old)
end)

T.Test("after a real fight: a multi-target one goes to the small-pack profile, and /eqn model says how many", function()
  MOCK.Reset()
  local n = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  local by = parts(n.Context())
  MOCK.meter = { id = 901, duration = 20, enemies = { 800, 600 }, spells = { [6603] = by["auto attack"].dps * 18, [403] = 400 } }
  MOCK.Fight(); MOCK.RunTimers()
  local log = n.FightRecorder.Spec(n.db, n.Evaluator.RotationKey(n.profile))
  T.Eq(log.profiles.small.fights, 1); T.Eq(log.profiles.single.fights, 0)
  MOCK.meter = { id = 902, duration = 20, enemies = { 800 }, spells = { [6603] = by["auto attack"].dps * 18, [403] = 400 } }
  MOCK.Fight(); MOCK.RunTimers()
  T.Eq(log.profiles.single.fights, 1)
  T.Eq(log.profiles.single.recent[1].conf, "low", "the meter alone: low confidence")
  T.Eq(log.profiles.single.recent[1].w, 0.5, "and half the weight")
  PRINTS = {}
  SlashCmdList.EQUIPTHISNEXT("model")
  local out = table.concat(PRINTS, " ")
  T.Ok(out:find("your fights: single target 1 (confidence: insufficient), small packs (2-3) 1 (confidence: insufficient), large packs (4+) 0 (confidence: insufficient); gear is judged on single target (learns at 10)", 1, true), out)
  T.Ok(out:find("left out: 0 auto-attacking under 15% of the time, 0 where enemies couldn't be counted", 1, true), out)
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
    local lb = rot.rates["Lightning Bolt"] * S.PerCast(ctx.spells["Lightning Bolt"], ctx.state, ctx, nil, true)   -- (6.0.1: a learned rotation is against the spell data alone)
    local real = dmg["Lightning Bolt"] / (dmg.Attack + dmg.Stormstrike + dmg["Lightning Bolt"])
    T.Near(lb / (auto + ss + lb), real, 1e-9, "Lightning Bolt's share, armor " .. r)
    T.Near(rot.strikes["Stormstrike"], 1 / 10, 1e-9, "physical rates as played")
    T.Near(rot.rates["Lightning Bolt"], (1 / 20) / (1 - r), 1e-9, "spell rates high by 1 / (1 - armor): what keeps the split")
  end
end)

T.Test("5.7.1: a pack the meter lists as one enemy is left out: enemies are counted from nameplates too; a version 2 log is learned again", function()
  MOCK.Reset()
  local n = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  local by = parts(n.Context())
  local key = n.Evaluator.RotationKey(n.profile)
  local guids = { nameplate1 = "Creature-1", nameplate2 = "Creature-2", nameplate3 = SECRET_VALUE, nameplate4 = "Creature-4" }
  local saved = { UnitGUID, UnitCanAttack, UnitThreatSituation }
  UnitGUID = function(u) return guids[u] or "Player-1-0001" end
  UnitCanAttack = function(_, u) return u ~= "nameplate4" end            -- (4: a friendly plate)
  UnitThreatSituation = function(_, u) return u ~= "nameplate5" and 0 or nil end   -- (5: someone else's mob)
  local id = 950
  local function fight(plates, meterEnemies)
    id = id + 1
    MOCK.meter = { id = id, duration = 20, enemies = meterEnemies, spells = { [6603] = by["auto attack"].dps * 18 } }
    MOCK.Fire("PLAYER_REGEN_DISABLED")
    for _, u in ipairs(plates) do
      MOCK.Fire("NAME_PLATE_UNIT_ADDED", u)
      MOCK.Fire("UNIT_COMBAT", u, "WOUND", "", 100, 1)
      MOCK.Fire("UNIT_COMBAT", u, "WOUND", "CRITICAL", 200, 1)   -- (the same enemy again: once)
      MOCK.Fire("UNIT_COMBAT", u, "MISS", "", 0, 1)
    end
    MOCK.Fire("UNIT_COMBAT", "target", "WOUND", "", 100, 1)        -- (the target's own token: its plate counts it)
    MOCK.clock = MOCK.clock + 21
    MOCK.Fire("PLAYER_REGEN_ENABLED"); MOCK.RunTimers()
    return n.FightRecorder.Spec(n.db, key)
  end
  local log = fight({ "nameplate1" }, { 500 })
  local function single() return log.profiles.single end
  T.Eq(single().fights, 1, "one enemy on both: learned"); T.Eq(log.counts[1], "1/1"); T.Eq(single().recent[1].conf, "high")
  log = fight({ "nameplate1", "nameplate2", "nameplate3" }, { 1500 })
  T.Eq(single().fights, 1, "the meter says one, three plates took damage: not single target"); T.Eq(log.profiles.small.fights, 1); T.Eq(log.counts[1], "1/3")
  T.Eq(log.profiles.small.recent[1].conf, "medium")
  log = fight({ "nameplate1", "nameplate4", "nameplate5" }, { 500 })
  T.Eq(single().fights, 2, "a friendly plate and someone else's mob don't count"); T.Eq(log.counts[1], "1/1")
  log = fight({}, { 500 })
  T.Eq(single().fights, 3, "no nameplates (turned off): the meter decides, low confidence"); T.Eq(log.counts[1], "1/?")
  T.Eq(single().recent[1].conf, "low")
  log = fight({ "nameplate1" }, { 500, 300 })
  T.Eq(log.profiles.small.fights, 2, "the meter says two: a small pack"); T.Eq(log.counts[1], "2/1")
  -- the same token handed to another enemy (its GUID hidden): a new plate, a new enemy
  log = fight({ "nameplate3", "nameplate3" }, { 500 })
  T.Eq(log.profiles.small.fights, 3, "a reused plate token with a hidden GUID: two enemies")
  local out = (function()
    PRINTS = {}; SlashCmdList.EQUIPTHISNEXT("model"); return table.concat(PRINTS, "\n")
  end)()
  T.Ok(out:find("Blizzard's meter / nameplates", 1, true) and out:find("1/2, 2/1, 1/?, 1/1, 1/3, 1/1", 1, true), out)
  UnitGUID, UnitCanAttack, UnitThreatSituation = saved[1], saved[2], saved[3]
  -- learned before 5.7.1 (a version 2 log): it and the rotation from it go; other logs and rotations stay
  n.db.fightLog = { [key] = { v = 2, fights = 41 }, ["X:Y"] = { v = n.FightRecorder.LOG_VERSION, fights = 3, duration = 60 } }
  n.db.rotation = { [key] = { auto = true, source = "measured" }, ["X:Y"] = { auto = true } }
  PRINTS = {}; MOCK.Fire("PLAYER_LOGIN")
  T.Eq(n.db.fightLog[key], nil); T.Eq(n.db.rotation[key], nil)
  T.Ok(n.db.rotation["X:Y"] and n.db.fightLog["X:Y"], "the others kept")
  T.Ok(table.concat(PRINTS, " "):find("learned again from your next 10 single-target fights", 1, true), table.concat(PRINTS, " "))
  PRINTS = {}; MOCK.Fire("PLAYER_LOGIN")
  T.Ok(not table.concat(PRINTS, " "):find("learned again", 1, true), "once")
  T.Eq(n.errors.count, 0)
end)
