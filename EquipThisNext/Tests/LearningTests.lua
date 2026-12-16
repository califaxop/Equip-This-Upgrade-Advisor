-- 6.0 M3: context-aware learning. Fights go to a profile by how many enemies took damage (single,
-- small 2-3, large 4+); casts are counted, not worked out from damage; older fights fade; unusual
-- fights count less and are listed; each profile has a confidence; 5.7.1's log is migrated once.
MOCK.Reset()
local ns = LoadAddon()
for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
local Ev, FR, S, DB = ns.Evaluator, ns.FightRecorder, ns.SpellModel, ns.Database
local ctx = Ev.Context(DB.Copy(ns.profile), { targetOffset = 0, maxLevel = 60 })
local key = Ev.RotationKey(ctx.profile)
local by = {}
for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p end
local lbPer = S.PerCast(ctx.spells["Lightning Bolt"], ctx.state, ctx, nil, true)   -- (6.0.1: fights are recorded against the spell data alone)
local ssPer = by["Stormstrike"].dps / by["Stormstrike"].rate
-- a fight's damage: auto-attacking 80% of 30 s, Stormstrike ss and Lightning Bolt lb casts a second of
-- that; lbMult: how much harder Lightning Bolt hit than the model says (Forever's spells can)
local function play(ss, lb, lbMult)
  local active = 30 * 0.8
  return { Attack = by["auto attack"].dps * active, Stormstrike = ss * ssPer * active, ["Lightning Bolt"] = lb * lbPer * active * (lbMult or 1) }
end
local function casts(ss, lb) return { Stormstrike = ss * 24, ["Lightning Bolt"] = lb * 24 } end
local function fresh() ns.db = { learn = true } end

T.Test("6.0 M3: the enemy count and how sure it is: both agree high, they differ medium (the larger), the meter alone low, neither unknown", function()
  T.Eq(select(2, FR.EnemyCount(1, 1)), "high"); T.Eq((FR.EnemyCount(1, 1)), 1)
  T.Eq((FR.EnemyCount(1, 3)), 3); T.Eq(select(2, FR.EnemyCount(1, 3)), "medium")
  T.Eq((FR.EnemyCount(2, 1)), 2); T.Eq(select(2, FR.EnemyCount(2, 1)), "medium")
  T.Eq((FR.EnemyCount(nil, 2)), 2); T.Eq(select(2, FR.EnemyCount(nil, 2)), "medium")
  T.Eq((FR.EnemyCount(1, nil)), 1); T.Eq(select(2, FR.EnemyCount(1, nil)), "low")
  T.Eq((FR.EnemyCount(nil, nil)), nil)
  T.Eq(FR.ProfileOf(1), "single"); T.Eq(FR.ProfileOf(2), "small"); T.Eq(FR.ProfileOf(3), "small"); T.Eq(FR.ProfileOf(4), "large")
  T.Eq(FR.ProfileOf(12), "large"); T.Eq(FR.ProfileOf(nil), nil); T.Eq(FR.ProfileOf(0), nil)
end)

T.Test("6.0 M3: counted casts make the rotation (not damage / the model's damage a cast, A1)", function()
  fresh()
  local rot
  -- Lightning Bolt hits twice as hard as the model says: from damage, it'd read as cast twice as often
  for _ = 1, 10 do rot = FR.Add(ctx, key, play(0.1, 0.05, 2), {}, 30, 1, casts(0.1, 0.05), "high") or rot end
  T.Ok(rot and rot.auto, "learned at 10")
  T.Near(rot.rates["Lightning Bolt"], 0.05, 1e-9, "Lightning Bolt: as cast, not twice")
  T.Near(rot.strikes["Stormstrike"], 0.1, 1e-9, "Stormstrike: as cast")
  T.Ok(rot.observed["Lightning Bolt"] and rot.observed["Stormstrike"], "marked observed")
  T.Near(rot.scale["Lightning Bolt"], 2, 1e-9, "hits twice as hard as the model says")
  T.Near(rot.scale["Stormstrike"], 1, 1e-9)
  -- test12: counted casts alone dropped Lightning Bolt to the model's damage a cast. Its damage (and
  -- so its share, what the verdicts use) is the same as from damage alone
  local function lbDps(r)
    local c = Ev.Context(DB.Copy(ns.profile), { targetOffset = 0, maxLevel = 60, rotation = { [key] = r } })
    for _, p in ipairs(c.base.dpsInfo.parts) do if p.name == "Lightning Bolt" then return p.dps, p, c end end
  end
  local withCasts, part = lbDps(rot)
  T.Near(part.perMin, 3, 1e-9, "counted casts a minute"); T.Near(part.perCast, lbPer * 2, 1e-6, "damage a cast as seen")
  T.Near(part.modelPerCast, lbPer * (S.Mods("Lightning Bolt", ctx)), 1e-6, "the model's: with Stormstrike's +20% (6.0.1)")
  fresh()
  local fromDamage
  for _ = 1, 10 do fromDamage = FR.Add(ctx, key, play(0.1, 0.05, 2), {}, 30, 1, nil, "high") or fromDamage end
  T.Near(withCasts, (lbDps(fromDamage)), 1e-6, "the same damage either way")
  T.Near(lbPer * 2 * 0.05, withCasts, 1e-6)
  fresh()
  for _ = 1, 10 do rot = FR.Add(ctx, key, play(0.1, 0.05, 2), {}, 30, 1, casts(0.1, 0.05), "high") or rot end
  local src, note = ns.ModelInspector.RotationSource(rot)
  T.Eq(src, "Learned"); T.Ok(note:find("your casts counted", 1, true), note)
  -- without counts (a hidden spell ID): worked out from the damage, as before
  fresh()
  for _ = 1, 10 do rot = FR.Add(ctx, key, play(0.1, 0.05, 2), {}, 30, 1, nil, "high") or rot end
  T.Near(rot.rates["Lightning Bolt"], 0.1, 1e-9, "from damage: twice")
  T.Eq(next(rot.observed), nil)
  -- what was seen, per ability (Personal.Observed): casts a minute and damage a cast
  fresh()
  for _ = 1, 3 do FR.Add(ctx, key, play(0.1, 0.05, 2), {}, 30, 1, casts(0.1, 0.05), "high") end
  local obs = ns.Personal.Observed(ns.db, key, "single")
  T.Near(obs["Lightning Bolt"].castsPerMin, 3 * 0.8, 1e-9, "a minute of fighting (auto-attacking 80% of it)")
  T.Near(obs["Lightning Bolt"].damagePerCast, lbPer * 2, 1e-6, "damage a cast as seen (twice the model's)")
  -- (6.0.2) a weapon imbue's damage: its casts are putting it on the weapon, so no casts a minute or
  -- damage a cast (Windfury 3 showed 0.1 a minute and 28,684 a cast)
  fresh()
  for _ = 1, 3 do
    local dmg, c = play(0.1, 0.05, 2), casts(0.1, 0.05)
    dmg["Windfury Weapon"] = 3000; c["Windfury Weapon"] = 1
    FR.Add(ctx, key, dmg, {}, 30, 1, c, "high")
  end
  obs = ns.Personal.Observed(ns.db, key, "single")
  T.Ok(obs["Windfury Weapon"] and obs["Windfury Weapon"].share > 0, "its share of your damage still shows")
  T.Eq(obs["Windfury Weapon"].castsPerMin, nil, "no casts a minute")
  T.Eq(obs["Windfury Weapon"].damagePerCast, nil, "no damage a cast")
  T.Ok(obs["Lightning Bolt"].castsPerMin, "spells keep theirs")
end)

T.Test("6.0 M3: casts are counted from UNIT_SPELLCAST_SUCCEEDED in combat; a hidden spell ID makes the fight's count unusable", function()
  MOCK.Fire("PLAYER_REGEN_DISABLED")
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 403)
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g2", 403)
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g3", 17364)
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "g4", 403)   -- (someone else)
  MOCK.Fire("PLAYER_REGEN_ENABLED")
  T.Eq(FR.lastCasts["Lightning Bolt"], 2); T.Eq(FR.lastCasts["Stormstrike"], 1)
  MOCK.Fire("PLAYER_REGEN_DISABLED")
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 403)
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g2", MOCK.SECRET_VALUE)
  MOCK.Fire("PLAYER_REGEN_ENABLED")
  T.Eq(FR.lastCasts, nil, "one hidden: the whole count is left out")
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 403)
  T.Eq(FR.lastCasts, nil, "out of combat: not counted")
  MOCK.RunTimers()
end)

T.Test("6.0 M3: older fights fade (x0.97 a fight): the rotation follows how you play now", function()
  fresh()
  local rot
  for _ = 1, 20 do FR.Add(ctx, key, play(0.1, 0.02), {}, 30, 1, casts(0.1, 0.02), "high") end
  for _ = 1, 20 do rot = FR.Add(ctx, key, play(0.1, 0.08), {}, 30, 1, casts(0.1, 0.08), "high") or rot end
  local P = FR.Spec(ns.db, key).profiles.single
  T.Near(P.weight, (1 - 0.97 ^ 40) / 0.03, 1e-9, "weights: a geometric fade")
  local lb = FR.RotationFrom(P).rates["Lightning Bolt"]
  local expect = (0.02 * (0.97 ^ 20 - 0.97 ^ 40) + 0.08 * (1 - 0.97 ^ 20)) / (1 - 0.97 ^ 40)
  T.Near(lb, expect, 1e-9, "the faded mix")
  T.Ok(lb > 0.05, "closer to now (0.08) than the plain average (0.05): " .. lb)
end)

T.Test("6.0 M3: a fight far from your usual damage split counts for a quarter and is listed; usual ones don't", function()
  fresh()
  for i = 1, 12 do FR.Add(ctx, key, play(0.1 + i * 0.001, 0.05), {}, 30, 1, nil, "high") end
  local P = FR.Spec(ns.db, key).profiles.single
  T.Eq(P.recent[1].outlier, nil, "usual")
  -- all Lightning Bolt, no melee to speak of (kiting a caster mob?)
  local odd = play(0.0, 0.5); odd.Attack = odd.Attack * 0.3
  FR.Add(ctx, key, odd, {}, 30, 1, nil, "high")
  T.Eq(P.recent[1].outlier, true, "unusual"); T.Eq(P.recent[1].w, 0.25)
  T.Ok(P.recent[1].d > P.recent[1].limit and P.recent[1].limit >= 0.3, "how far, and the limit, kept")
  T.Eq(#ns.Personal.FightLog(ns.db, key).unusual, 1)
  FR.Add(ctx, key, play(0.1, 0.05), {}, 30, 1, nil, "high")
  T.Eq(P.recent[1].outlier, nil, "the next usual one isn't")
  T.Eq(ns.Personal.FightLog(ns.db, key).profiles.single.outliers, 1, "listed")
  -- too few fights to know what's usual (under 10): never unusual
  fresh()
  for _ = 1, 9 do FR.Add(ctx, key, play(0.1, 0.05), {}, 30, 1) end
  FR.Add(ctx, key, odd, {}, 30, 1)
  T.Eq(FR.Spec(ns.db, key).profiles.single.recent[1].outlier, nil)
end)

T.Test("6.0 M3: confidence from the spread of your top ability's share (insufficient, unrated, learning ... high)", function()
  local function P(list, fights)
    local recent = {}
    for i, x in ipairs(list) do recent[i] = { w = 1, ds = { Attack = x, Other = 1 - x } } end
    return { fights = fights or 10, recent = recent }   -- (6.0.1: 10+ fights, so no cap below)
  end
  T.Eq(FR.Confidence(P({ 0.5, 0.5 }, 2)), "insufficient", "2 fights")
  -- (6.0.1) few fights can't be sure however alike: under 5 at most developing, under 10 established
  T.Eq(FR.Confidence(P({ 0.5, 0.5, 0.5, 0.5 }, 4)), "developing", "4 identical fights")
  T.Eq(FR.Confidence(P({ 0.5, 0.5, 0.5, 0.5, 0.5, 0.5 }, 6)), "established", "6 identical fights")
  T.Eq(FR.Confidence(P({ 0.2, 0.8, 0.2, 0.8 }, 4)), "learning", "a wide spread stays as low as it is")
  T.Eq(FR.Confidence({ fights = 40, recent = {} }), "unrated", "migrated: no spread kept")
  local state, se, top = FR.Confidence(P({ 0.5, 0.5, 0.5, 0.5 }))
  T.Eq(state, "high"); T.Near(se, 0, 1e-9); T.Eq(top, "Attack")
  T.Eq(FR.Confidence(P({ 0.2, 0.8, 0.2, 0.8 })), "learning", "SE 15 points")
  T.Eq(FR.Confidence(P({ 0.35, 0.65, 0.35, 0.65 })), "developing", "SE 7.5")
  T.Eq(FR.Confidence(P({ 0.4, 0.6, 0.4, 0.6, 0.4, 0.6 })), "established", "SE ~4.1")
  T.Eq(FR.Confidence(P({ 0.45, 0.55, 0.45, 0.55, 0.45, 0.55, 0.45, 0.55 })), "high", "SE ~1.8")
  -- an unusual fight (w 0.25) moves it less than a usual one
  local a = P({ 0.5, 0.5, 0.5, 0.5, 0.9 }); local b = P({ 0.5, 0.5, 0.5, 0.5, 0.9 }); b.recent[5].w = 0.25
  T.Ok(select(2, FR.Confidence(b)) < select(2, FR.Confidence(a)), "weighted down")
end)

T.Test("6.0 M3: gear is judged on single target: pack fights never change the rotation; a respec starts every profile over", function()
  fresh()
  for _ = 1, 10 do FR.Add(ctx, key, play(0.1, 0.05), {}, 30, 1) end
  local rot = ns.db.rotation[key]
  T.Ok(rot and rot.profile == "single")
  for _ = 1, 15 do FR.Add(ctx, key, play(0.0, 0.3), {}, 30, 5) end
  T.Eq(ns.db.rotation[key], rot, "15 large-pack fights later: the same rotation")
  local sp = FR.Spec(ns.db, key)
  T.Eq(sp.profiles.large.fights, 15)
  local name
  for _, n in ipairs(ctx.profile.talents.nodes) do if (n.rank or 0) > 0 then name = n.name; break end end
  local p2 = DB.Copy(ctx.profile)
  for _, n in ipairs(p2.talents.nodes) do if n.name == name then n.rank = n.rank - 1 end end
  local less = Ev.Context(p2, { targetOffset = 0, maxLevel = 60 })
  FR.Add(less, key, play(0.1, 0.05), {}, 30, 1)
  sp = FR.Spec(ns.db, key)
  T.Eq(sp.profiles.single.fights, 1); T.Eq(sp.profiles.large.fights, 0, "every profile"); T.Eq(sp.restarts, 1)
end)

T.Test("6.0 M3: deterministic: the same fights give the same saved data", function()
  local function run()
    ns.db = { learn = true }
    for i = 1, 12 do
      FR.Add(ctx, key, play(0.1 + (i % 3) * 0.01, 0.05), {}, 30 + i, (i % 4) + 1, casts(0.1, 0.05), ({ "high", "medium", "low" })[(i % 3) + 1])
    end
    return ns.db
  end
  local function dump(v, ind)
    if type(v) ~= "table" then return type(v) == "number" and string.format("%.12g", v) or tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. dump(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  T.Eq(dump(run()), dump(run()))
end)

T.Test("6.0 M3: migration 1: a 5.7.1 log becomes the single-target profile, once; version 2 logs, measurements and other data untouched", function()
  MOCK.Reset()
  local key2 = "SHAMAN:Enhancement"
  EquipThisNextDB = {
    fightLog = {
      [key2] = { v = 3, fights = 14, duration = 420, active = 336, learnedAt = 13, rates = { ["Lightning Bolt"] = 16.8 },
        strikes = { Stormstrike = 33.6 }, physical = {}, talents = { Flurry = 5 }, skipped = { targets = 9, uptime = 2 },
        unknownTargets = 1, restarts = 0, counts = { "1/1" }, readings = { 80 } },
      ["MAGE:Fire"] = { v = 2, fights = 30 },
    },
    rotation = { [key2] = { auto = true, source = "measured", fights = 13, rates = {}, strikes = {} }, ["PRIEST:Holy"] = { rates = {}, strikes = {} } },
    measurements = { { key = key2 } },
  }
  local n = LoadAddon()
  MOCK.Fire("ADDON_LOADED", "EquipThisNext")
  local db = n.db
  T.Eq(db.migrated, #n.Database.MIGRATIONS)
  local sp = n.FightRecorder.Spec(db, key2)
  T.Ok(sp, "migrated")
  local P = sp.profiles.single
  T.Eq(P.fights, 14); T.Eq(P.learnedAt, 13); T.Eq(P.inferred, true)
  T.Near(n.FightRecorder.RotationFrom(P).rates["Lightning Bolt"], 0.05, 1e-9, "the same rates as before")
  T.Near(n.FightRecorder.RotationFrom(P).strikes["Stormstrike"], 0.1, 1e-9)
  T.Eq(sp.skipped.uptime, 2); T.Eq(sp.counts[1], "1/1"); T.Eq(sp.talents.Flurry, 5)
  T.Eq(sp.profiles.small.fights, 0, "pack fights from 5.7.1 weren't kept: nothing to move")
  T.Eq(n.FightRecorder.Spec(db, "MAGE:Fire"), nil, "a version 2 log isn't migrated (relearned instead)")
  T.Ok(db.fightLog[key2], "the old log stays for one version")
  T.Ok(db.rotation[key2] and db.rotation["PRIEST:Holy"] and #db.measurements == 1, "rotations and measurements untouched")
  T.Eq(n.Personal.FightLog(db, key2).profiles.single.confidence, "unrated")
  -- once: loading again changes nothing
  P.fights = 99
  n.Database.Migrate(db)
  T.Eq(n.FightRecorder.Spec(db, key2).profiles.single.fights, 99, "not run twice")
  T.Eq(n.errors.count, 0)
end)

T.Test("6.0 M3: migration 2: a rotation learned by test12 (counted casts, no damage scale) is made again with the scale", function()
  MOCK.Reset()
  local n = LoadAddon()
  MOCK.Fire("ADDON_LOADED", "EquipThisNext")
  local FR2 = n.FightRecorder
  local db = { learn = true, migrated = 1, rotation = {} }
  local sp = FR2.Spec(db, "SHAMAN:Enhancement", true)
  local P = sp.profiles.single
  P.fights, P.learnedAt, P.duration, P.active, P.observedActive = 10, 10, 300, 240, 240
  P.rates["Lightning Bolt"] = 0.1 * 240                      -- from damage: 0.1 a second
  P.abilities["Lightning Bolt"] = { damage = 1, healing = 0, casts = 0.05 * 240, castsSeen = 10 }  -- counted: 0.05
  db.rotation["SHAMAN:Enhancement"] = { auto = true, source = "measured", rates = { ["Lightning Bolt"] = 0.05 }, strikes = {}, observed = { ["Lightning Bolt"] = true } }
  db.rotation["PRIEST:Holy"] = { rates = {}, strikes = {} }
  n.Database.Migrate(db)
  T.Eq(db.migrated, #n.Database.MIGRATIONS)
  local rot = db.rotation["SHAMAN:Enhancement"]
  T.Near(rot.rates["Lightning Bolt"], 0.05, 1e-9); T.Near(rot.scale["Lightning Bolt"], 2, 1e-9)
  T.Eq(db.rotation["PRIEST:Holy"].scale, nil, "others untouched")
end)

T.Test("6.0 M3: casts a minute are a minute of fighting; test13's profiles (no fight seconds kept) are estimated", function()
  local FR2 = ns.FightRecorder
  local P = FR2.NewProfile()
  P.duration, P.active, P.observedActive = 300, 90, 90
  P.observedDuration = nil
  T.Near(FR2.ObservedDuration(P), 300, 1e-9)
  P.abilities.Stormstrike = { damage = 7462, healing = 0, casts = 37.5, castsSeen = 10 }
  ns.db = { learn = true, personal = { schema = 1, specs = { [key] = FR2.NewSpec() } } }
  ns.db.personal.specs[key].profiles.single = P; P.fights = 10
  local obs = ns.Personal.Observed(ns.db, key, "single")
  T.Near(obs.Stormstrike.castsPerMin, 7.5, 1e-9, "not 25 (a minute of auto-attacking)")
end)

T.Test("6.0: Windfury Totem: how much of the time it was up is learned from its damage; its own part, never Windfury Weapon's or a physical ability's", function()
  T.Ok(not Ev.PartMatches("Windfury 3", "Windfury Totem"), "a totem isn't your imbue")
  T.Ok(Ev.PartMatches("Windfury 3", "Windfury Weapon"))
  T.Ok(Ev.PartMatches("Windfury Totem", "Windfury Totem"))
  -- the model's Windfury Totem damage with it up all of the time
  local probe = setmetatable({ totems = { ["Windfury Totem"] = 1 } }, { __index = ctx.rotation or {} })
  local perf = Ev.Performance(ctx.state, setmetatable({ rotation = probe }, { __index = ctx }))
  local full
  for _, p in ipairs(perf.dpsInfo.parts) do if p.name == "Windfury Totem" then full = p end end
  T.Ok(full and full.dps > 0 and full.calc.kind == "windfuryTotem", "a proc part at 100%")
  T.Near(full.calc.chance, 20, 1e-9, "20% (client data, 8515)")
  for _, up in ipairs({ 0.4, 1.6 }) do
    fresh()
    local rot
    for _ = 1, 10 do
      local d = play(0.1, 0.05)
      d["Windfury Totem"] = full.dps * up * 24
      rot = FR.Add(ctx, key, d, {}, 30, 1, casts(0.1, 0.05), "high") or rot
    end
    T.Ok(rot and rot.totemDps, "its damage carried (test22: the model works the uptime out)")
    T.Ok(not (rot.physical and rot.physical["Windfury Totem"]), "not also a physical ability (counted twice in test16)")
    local c = Ev.Context(DB.Copy(ns.profile), { targetOffset = 0, maxLevel = 60, rotation = { [key] = rot } })
    local n, dps, part = 0, 0, nil
    for _, p in ipairs(c.base.dpsInfo.parts) do if p.name == "Windfury Totem" then n, dps, part = n + 1, p.dps, p end end
    T.Eq(n, 1, "one part")
    local u = part.calc.uptime * (part.calc.boost or 1)
    T.Ok(math.abs(u - up) < 0.15, "~" .. up .. ": " .. u .. " (test21: above 1 kept, test20 in game: ~4x)")
    if up < 1 then T.Near(dps, full.dps * up, 1e-6, "its damage as seen")
    else T.Ok(math.abs(dps / (full.dps * up) - 1) < 0.1, "its damage as seen, not capped: " .. dps .. " vs " .. full.dps * up) end
    T.Ok(part.calc.uptime <= 1, "never up more than all of the time")
    if up > 1 then T.Near(part.calc.boost, u, 1e-9, "the rest: each proc counts for more")
      T.Eq(part.calc.uptime, 1, "procs as with it always up")
    else T.Eq(part.calc.boost, nil) end
  end
  -- (test20/22) saved rotations without it (before test17) or with test17-20's capped uptimes: the
  -- migrations remake them from the fights' totem damage (test19: "not in the model"; test21: 2% vs 7%)
  fresh()
  for _ = 1, 10 do
    local d = play(0.1, 0.05)
    d["Windfury Totem"] = full.dps * 0.4 * 24
    FR.Add(ctx, key, d, {}, 30, 1, casts(0.1, 0.05), "high")
  end
  local P = FR.Spec(ns.db, key).profiles.single
  local learned = 0.4
  P.totems = { ["Windfury Totem"] = P.active }   -- (a capped uptime of 1, as test20 saved them)
  ns.db.rotation[key] = { auto = true, source = "measured", rates = {}, strikes = {}, totems = { ["Windfury Totem"] = 1 } }
  ns.db.migrated = 2
  ns.Database.Migrate(ns.db)
  local rot = ns.db.rotation[key]
  T.Ok(rot.totemDps and not rot.totems, "its damage carried, uptime left to the model")
  local c = Ev.Context(DB.Copy(ns.profile), { targetOffset = 0, maxLevel = 60, rotation = { [key] = rot } })
  local wt
  for _, p in ipairs(c.base.dpsInfo.parts) do if p.name == "Windfury Totem" then wt = p end end
  T.Ok(wt, "a Windfury Totem part from fights without a learned uptime")
  T.Ok(math.abs(wt.calc.uptime - learned) < 0.1, "about the uptime learned fight by fight: " .. wt.calc.uptime .. " vs " .. learned)
end)
