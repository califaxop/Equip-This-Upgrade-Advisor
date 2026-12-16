-- 6.0.1: data integrity. Damage and healing are kept apart all the way (shares, unusual fights,
-- totals); damage (healing) a second is all of it over all the time; healing that wasn't read is
-- unavailable, never 0; 6.0.0's saved fights keep working (migration 5).
MOCK.Reset()
local ns = LoadAddon()
for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
local Ev, FR, DB = ns.Evaluator, ns.FightRecorder, ns.Database
local ctx = Ev.Context(DB.Copy(ns.profile), { targetOffset = 0, maxLevel = 60 })
local key = Ev.RotationKey(ctx.profile)
local by = {}
for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p end
local ssPer = by["Stormstrike"].dps / by["Stormstrike"].rate
-- a fight's damage, auto-attacking 80% of `secs` (so it's learned), Stormstrike ss casts a second;
-- scaled by k (a fight that hit harder)
local function play(secs, ss, k)
  local active = secs * 0.8
  return { Attack = by["auto attack"].dps * active * (k or 1), Stormstrike = (ss or 0.1) * ssPer * active * (k or 1) }
end
local function sum(t) local s = 0 for _, v in pairs(t) do s = s + v end return s end
local function fresh() ns.db = { learn = true } end
-- an unusual damage split that's still learned (enough auto-attacking: FR.MIN_UPTIME)
local function odd(secs) local d = play(secs); return { Attack = d.Attack * 0.3, Stormstrike = d.Stormstrike * 20 } end
local function single() return FR.Spec(ns.db, key).profiles.single end

-- Group A: damage and healing apart ------------------------------------------------------------
T.Test("6.0.1 A: a fight's shares are over its own table: damage shares and healing shares each add up to 100%", function()
  local ds, dt = FR.Shares({ A = 50000, B = 50000 })
  local hs, ht = FR.Shares({ H = 400000 })
  T.Near(ds.A, 0.5, 1e-9, "50,000 of 100,000 damage is 50%, not 10% of damage + healing"); T.Eq(dt, 100000)
  T.Near(hs.H, 1, 1e-9); T.Eq(ht, 400000)
  local s3 = FR.Shares({ A = 1, B = 1, C = 1 })
  T.Near(s3.A + s3.B + s3.C, 1, 0.002, "about 100% (to 3 decimals)")
  local none, z = FR.Shares({})
  T.Eq(next(none), nil); T.Eq(z, 0)
end)

T.Test("6.0.1 A: off-healing doesn't shrink damage shares, and damage doesn't shrink healing shares", function()
  fresh()
  local d = play(30)
  FR.Add(ctx, key, d, { ["Healing Wave"] = sum(d) * 4 }, 30, 1)
  local e = single().recent[1]
  T.Near(e.ds.Attack + e.ds.Stormstrike, 1, 0.002, "the damage split is all damage")
  T.Near(e.hs["Healing Wave"], 1, 1e-9, "the healing split is all healing")
  T.Eq(e.shares, nil, "no mixed split any more")
  local obs = ns.Personal.Observed(ns.db, key, "single")
  T.Near(obs.Attack.damageShare + obs.Stormstrike.damageShare, 1, 1e-9, "observed damage shares: 100% with 4x the damage in healing")
  T.Near(obs["Healing Wave"].healingShare, 1, 1e-9); T.Eq(obs["Healing Wave"].damageShare, 0)
  T.Eq(obs.Attack.healingShare, 0, "no healing from Attack")
  T.Near(obs.Attack.share, obs.Attack.damageShare, 1e-12, "share (for damage callers) is the damage share")
  -- a healer's fight with some damage: healing shares untouched by it
  fresh()
  FR.Add(ctx, key, play(30), { ["Healing Wave"] = 3000, ["Chain Heal"] = 1000 }, 30, 1)
  obs = ns.Personal.Observed(ns.db, key, "single")
  T.Near(obs["Healing Wave"].healingShare, 0.75, 1e-9); T.Near(obs["Chain Heal"].healingShare, 0.25, 1e-9)
end)

T.Test("6.0.1 A: healing that wasn't read is unavailable (nil), not 0; healing read as none is 0", function()
  fresh()
  FR.Add(ctx, key, play(30), nil, 30, 1)
  local P = single()
  T.Eq(P.recent[1].hps, nil, "no healing a second for that fight"); T.Eq(P.recent[1].hs, nil)
  T.Eq(P.healSeconds, 0, "its seconds aren't healing seconds")
  T.Eq(FR.Totals(P).hps, nil, "the profile: unavailable")
  FR.Add(ctx, key, play(30), {}, 30, 1)
  P = single()
  T.Eq(P.recent[1].hps, 0, "read, and none: 0")
  T.Near(P.healSeconds, 30, 1e-9)
  local row = ns.Insights.Profiles(ctx).list[1]
  T.Eq(row.seenHps, nil, "Model Breakdown shows no healing line without healing")
  FR.Add(ctx, key, play(30), { ["Healing Wave"] = 600 }, 30, 1)
  row = ns.Insights.Profiles(ctx).list[1]
  T.Near(row.seenHps, 600 / (30 * FR.DECAY + 30), 1e-6, "healing over the seconds it was read in only")
end)

T.Test("6.0.1 A: unusual fights are checked on damage and on healing apart; only the profile's own kind lowers the weight", function()
  fresh()
  for _ = 1, 10 do FR.Add(ctx, key, play(30), { ["Healing Wave"] = 500 }, 30, 1) end
  -- the same damage, a different healing split
  FR.Add(ctx, key, play(30), { ["Chain Heal"] = 500 }, 30, 1)
  local e = single().recent[1]
  T.Eq(e.outH, true, "unusual healing"); T.Eq(e.outD, nil, "usual damage")
  T.Eq(e.outlier, nil, "a damage dealer's fight isn't unusual for it"); T.Eq(e.w, 1, "full weight")
  -- a different damage split, usual healing
  FR.Add(ctx, key, odd(30), { ["Healing Wave"] = 500 }, 30, 1)
  e = single().recent[1]
  T.Eq(e.outD, true); T.Eq(e.outH, nil, "usual healing"); T.Eq(e.outlier, true); T.Eq(e.w, FR.OUTLIER_WEIGHT)
  -- a healer's profile (more healing than damage): the healing split decides
  fresh()
  for _ = 1, 10 do FR.Add(ctx, key, play(30), { ["Healing Wave"] = sum(play(30)) * 5 }, 30, 1) end
  T.Eq(FR.Primary(single()), "hs")
  FR.Add(ctx, key, odd(30), { ["Healing Wave"] = sum(play(30)) * 5 }, 30, 1)
  e = single().recent[1]
  T.Eq(e.outD, true, "its damage is unusual"); T.Eq(e.outlier, nil, "but a healer's weight follows healing"); T.Eq(e.w, 1)
end)

-- Group B: damage a second over all the time -----------------------------------------------------
T.Test("6.0.1 B: damage a second is all the damage over all the time (a 10 s burst can't count as much as a 5-minute fight)", function()
  fresh()
  local short, long = play(10, 0.1, 2), play(300, 0.1, 1)
  FR.Add(ctx, key, short, {}, 10, 1)
  FR.Add(ctx, key, long, {}, 300, 1)
  local x = FR.DECAY
  local want = (sum(short) * x + sum(long)) / (10 * x + 300)
  local t = FR.Totals(single())
  T.Near(t.dps, want, 1e-6, "summed damage / summed seconds (each faded alike)")
  local avg = (sum(short) / 10 + sum(long) / 300) / 2
  T.Ok(math.abs(t.dps - sum(long) / 300) < math.abs(avg - sum(long) / 300) / 10, "near the long fight's, not the average of the two")
  local row = ns.Insights.Profiles(ctx).list[1]
  T.Near(row.seenDps, want, 1e-6, "Model Breakdown's number is that one")
  T.Near(row.medianDps, (math.floor(sum(short) / 10 + 0.5) + math.floor(sum(long) / 300 + 0.5)) / 2, 1e-9, "the middle fight, apart")
  T.Eq(row.medianOf, 2)
  -- the other way round, and equal lengths
  fresh()
  FR.Add(ctx, key, play(300, 0.1, 2), {}, 300, 1); FR.Add(ctx, key, play(10), {}, 10, 1)
  T.Ok(FR.Totals(single()).dps > sum(play(300, 0.1, 2)) / 300 * 0.95, "the long high fight leads")
  fresh()
  FR.Add(ctx, key, play(30), {}, 30, 1); FR.Add(ctx, key, play(30, 0.1, 3), {}, 30, 1)
  T.Near(FR.Totals(single()).dps, (sum(play(30)) * x + sum(play(30, 0.1, 3))) / (30 * x + 30), 1e-6, "equal lengths")
end)

T.Test("6.0.1 B: a weighted-down fight weighs less in both its damage and its seconds; fights that aren't learned don't count", function()
  fresh()
  -- the meter alone counted the enemies: half weight
  FR.Add(ctx, key, play(30), {}, 30, 1, nil, "low")
  FR.Add(ctx, key, play(60, 0.1, 2), {}, 60, 1, nil, "high")
  local x = FR.DECAY
  local want = (sum(play(30)) * 0.5 * x + sum(play(60, 0.1, 2))) / (30 * 0.5 * x + 60)
  T.Near(FR.Totals(single()).dps, want, 1e-6)
  -- no enemy count / no auto-attacking: left out, and out of the totals
  local before = FR.Totals(single()).dps
  FR.Add(ctx, key, play(30, 0.1, 9), {}, 30, nil)
  FR.Add(ctx, key, { Stormstrike = 1e6 }, {}, 30, 1)
  T.Near(FR.Totals(single()).dps, before, 1e-9, "unchanged")
  T.Eq(FR.Totals({ abilities = {}, duration = 0 }).dps, nil, "no seconds: none, not a division by 0")
end)

-- Group I: saved data from 6.0.0 -----------------------------------------------------------------
T.Test("6.0.1 I: 6.0.0's saved fights: healing seconds added once (migration 5), mixed splits kept but used by no check", function()
  local legacyRing = {}
  for i = 1, 12 do legacyRing[i] = { n = i, seconds = 30, dps = 100, w = 1, enemies = 1, conf = "high", shares = { Attack = 0.6, Stormstrike = 0.4 } } end
  local P = { fights = 12, weight = 12, duration = 360, active = 288, learnedAt = 10, rates = {}, strikes = {}, physical = {},
    abilities = { Attack = { damage = 21600, healing = 0, casts = 0, castsSeen = 0 }, ["Healing Wave"] = { damage = 0, healing = 3600, casts = 0, castsSeen = 0 } },
    observedActive = 0, observedDuration = 0, totems = {}, recent = legacyRing }
  ns.db = { learn = true, migrated = 4, personal = { schema = 1, specs = { [key] = { profiles = { single = P, small = FR.NewProfile(), large = FR.NewProfile() },
    skipped = { uptime = 0, unknown = 0 }, unknownTargets = 0, restarts = 0 } } } }
  ns.db.personal.specs[key].profiles.small.healSeconds = nil
  T.Eq(FR.CheckStore(ns.db), 0, "the store reads as good")
  DB.Migrate(ns.db)
  T.Eq(ns.db.migrated >= 5, true)
  T.Eq(P.healSeconds, 360, "a 6.0.0 profile's seconds were read with healing")
  T.Eq(ns.db.personal.specs[key].profiles.small.healSeconds, 0)
  T.Eq(FR.AddHealSeconds(ns.db), 0, "again: nothing to do (idempotent)")
  local t = FR.Totals(P)
  T.Near(t.dps, 60, 1e-9, "damage a second from the kept totals"); T.Near(t.hps, 10, 1e-9)
  local obs = ns.Personal.Observed(ns.db, key, "single")
  T.Near(obs.Attack.damageShare, 1, 1e-9, "shares exact again from the kept totals"); T.Near(obs["Healing Wave"].healingShare, 1, 1e-9)
  T.Eq(FR.Confidence(P), "unrated", "the mixed splits don't rate it")
  T.Eq(FR.IsOutlier(P.recent, { Attack = 0.1, Other = 0.9 }), false, "nor make a fight unusual")
  T.Eq(#P.recent, 12, "and they're kept")
  -- the next fights do
  for _ = 1, 3 do FR.Add(ctx, key, play(30), {}, 30, 1) end
  T.Ok(FR.Confidence(single()) ~= "unrated", "rated from 3 new fights")
  ns.db.personal.specs[key].profiles.single.healSeconds = "x"
  T.Eq(FR.CheckStore(ns.db), 1, "a healSeconds that isn't a number: started over")
end)

-- Group C: talent builds -------------------------------------------------------------------------
local function withTalents(nodes)
  local p = DB.Copy(ctx.profile)
  p.talents = { readable = true, nodes = nodes, primaryTree = ctx.profile.talents and ctx.profile.talents.primaryTree }
  return setmetatable({ profile = p }, { __index = ctx })
end
local function node(id, entry, rank, name) return { nodeID = id, entryID = entry, rank = rank, name = name or ("T" .. id) } end
local A = { node(1, 11, 5), node(2, 21, 3), node(3, 31, 1) }

T.Test("6.0.1 C: the talent fingerprint covers every talent and choice, in any order; unread talents give none", function()
  local a = FR.TalentBuild(withTalents(A).profile)
  local b = FR.TalentBuild(withTalents({ A[3], A[1], A[2] }).profile)
  T.Eq(a.fp, b.fp, "the same build in another order"); T.Eq(a.points, 9)
  T.Ok(#a.fp == 8, "8 hex digits")
  local zero = FR.TalentBuild(withTalents({ node(1, 11, 5), node(2, 21, 3), node(3, 31, 1), node(4, 41, 0) }).profile)
  T.Eq(zero.fp, a.fp, "a talent with 0 points is the same as none")
  T.Eq(FR.TalentBuild({ talents = { readable = false } }), nil, "unread: no fingerprint"); T.Eq(FR.TalentBuild({}), nil)
  local function change(nodes) return FR.BuildChange(a.ranks, FR.TalentBuild(withTalents(nodes).profile).ranks) end
  T.Eq(change(A), "same")
  T.Eq(change({ node(1, 11, 5), node(2, 21, 3), node(3, 31, 2) }), "grew", "a point added")
  T.Eq(change({ node(1, 11, 5), node(2, 21, 3), node(3, 31, 1), node(5, 51, 1) }), "grew", "a new talent")
  T.Eq(change({ node(1, 11, 5), node(2, 21, 2), node(3, 31, 1) }), "respec", "a point taken away")
  T.Eq(change({ node(1, 11, 5), node(2, 21, 2), node(3, 31, 2) }), "respec", "a point moved: same total")
  T.Eq(change({ node(1, 11, 5), node(2, 22, 3), node(3, 31, 1) }), "respec", "another choice on a choice node, same ranks")
  T.Eq(FR.BuildChange(nil, a.ranks), "same", "nothing before: nothing to compare")
end)

T.Test("6.0.1 C: leveling points mark the fights before them and learning goes on; a respec keeps the old build apart and coming back restores it", function()
  fresh()
  local c1 = withTalents(A)
  for _ = 1, 10 do FR.Add(c1, key, play(30), {}, 30, 1) end
  local rot1 = ns.db.rotation[key]
  T.Ok(rot1 and rot1.build == FR.TalentBuild(c1.profile).fp, "the learned rotation says which build")
  -- one more point (leveling): same profiles, the fights before are marked
  local c2 = withTalents({ node(1, 11, 5), node(2, 21, 3), node(3, 31, 2) })
  FR.Add(c2, key, play(30), {}, 30, 1)
  T.Eq(single().fights, 11, "learning goes on")
  local h = ns.Insights.History(c2, single())
  T.Eq(h.fewerPoints, 10, "10 fights before the latest point"); T.Eq(h.otherBuild, 0)
  T.Ok(ns.Insights.HistoryText(h):find("10 before your latest talent points"), "said in words")
  -- a respec: the old build is archived, a new one starts; the rotation in use stays until learned
  local c3 = withTalents({ node(1, 11, 4), node(2, 21, 3), node(3, 31, 3) })
  FR.Add(c3, key, play(30), {}, 30, 1)
  local spec = FR.Spec(ns.db, key)
  T.Eq(single().fights, 1, "the new build learns apart"); T.Eq(#spec.archive, 1); T.Eq(spec.archive[1].profiles.single.fights, 11, "the old build's fights kept")
  T.Eq(spec.restarts, 1); T.Ok(ns.db.rotation[key] ~= nil, "the old rotation stays in use")
  c3.rotation = ns.db.rotation[key]   -- (the evaluation picks the saved rotation up when it rebuilds)
  local pr = ns.Insights.Profiles(c3)
  T.Ok(pr.gear.previousBuild, "and is said to be from your previous talents")
  -- back to the leveling build: its profiles and rotation come back
  FR.Add(c2, key, play(30), {}, 30, 1)
  spec = FR.Spec(ns.db, key)
  T.Eq(single().fights, 12, "picked up where it was"); T.Eq(spec.restored, 1); T.Eq(#spec.archive, 1, "the other build archived")
  -- only the last ARCHIVE builds are kept
  for i = 1, 4 do FR.Add(withTalents({ node(1, 11, 5 - i), node(9, 91, i) }), key, play(30), {}, 30, 1) end
  T.Eq(#FR.Spec(ns.db, key).archive, FR.ARCHIVE, "bounded")
  -- talents unread: nothing changes, the fight is unmarked
  local before = FR.Spec(ns.db, key).restarts
  FR.Add(setmetatable({ profile = { talents = { readable = false }, identity = ctx.profile.identity, equipment = ctx.profile.equipment } }, { __index = ctx }), key, play(30), {}, 30, 1)
  T.Eq(FR.Spec(ns.db, key).restarts, before, "no respec from unread talents"); T.Eq(single().recent[1].tf, nil, "unknown build")
end)

T.Test("6.0.1 C: 6.0.0's talents (by name) still tell a respec from leveling once, then the new record takes over", function()
  fresh()
  for _ = 1, 3 do FR.Add(ctx, key, play(30), {}, 30, 1) end
  local spec = FR.Spec(ns.db, key)
  spec.build = nil; spec.talents = { T1 = 5, T2 = 3, T3 = 1 }
  FR.Add(withTalents({ node(1, 11, 5), node(2, 21, 3), node(3, 31, 2) }), key, play(30), {}, 30, 1)
  spec = FR.Spec(ns.db, key)
  T.Eq(spec.restarts, 0, "a point added: no respec"); T.Ok(spec.build and spec.talents == nil, "the new record")
  spec.build = nil; spec.talents = { T1 = 5, T2 = 3, T3 = 2 }
  FR.Add(withTalents({ node(1, 11, 5), node(2, 21, 1), node(3, 31, 4) }), key, play(30), {}, 30, 1)
  T.Eq(FR.Spec(ns.db, key).restarts, 1, "points moved: a respec")
end)

-- Group E: gear ---------------------------------------------------------------------------------
local function withGear(change)
  local p = DB.Copy(ctx.profile)
  for slot, id in pairs(change or {}) do
    if id == false then p.equipment.slots[slot] = { slot = slot, empty = true }
    else p.equipment.slots[slot] = { slot = slot, itemID = id } end
  end
  return setmetatable({ profile = p }, { __index = ctx })
end

T.Test("6.0.1 E: the gear fingerprint tells weapons, trinkets and set pieces apart; a gear change keeps every fight", function()
  local g0 = FR.GearBuild(withGear().profile)
  T.Ok(g0 and #g0.fp == 8, "worn gear read")
  T.Eq(FR.GearBuild(withGear().profile).fp, g0.fp, "the same gear")
  local mh = FR.GearBuild(withGear({ [16] = 999001 }).profile)
  T.Ok(mh.fp ~= g0.fp and mh.weapons ~= g0.weapons, "a main hand change: other weapons")
  local oh = FR.GearBuild(withGear({ [17] = 999002 }).profile)
  T.Ok(oh.fp ~= g0.fp and oh.weapons ~= g0.weapons, "an off hand change")
  local tr = FR.GearBuild(withGear({ [13] = 999003 }).profile)
  T.Ok(tr.fp ~= g0.fp and tr.weapons == g0.weapons, "a trinket: other gear, same weapons")
  local set = FR.GearBuild(withGear({ [5] = 999004 }).profile)
  T.Ok(set.fp ~= g0.fp, "a chest (set piece) change")
  T.Eq(FR.GearBuild({ equipment = { slots = {} } }), nil, "nothing read: none"); T.Eq(FR.GearBuild({}), nil)
  fresh()
  for _ = 1, 10 do FR.Add(ctx, key, play(30), {}, 30, 1) end
  local c = withGear({ [16] = 999001 })
  FR.Add(c, key, play(30), {}, 30, 1)
  T.Eq(single().fights, 11, "a new weapon keeps learning"); T.Ok(ns.db.rotation[key], "and the rotation")
  local h = ns.Insights.History(c, single())
  T.Eq(h.otherGear, 10); T.Eq(h.otherWeapons, 10)
  T.Ok(ns.Insights.HistoryText(h):find("10 in other gear %(10 with other weapons%)"))
  -- 6.0.0's fights: no gear recorded
  single().recent[1].gf, single().recent[1].gw, single().recent[1].tf = nil, nil, nil
  h = ns.Insights.History(c, single())
  T.Eq(h.unknownGear, 1); T.Ok(ns.Insights.HistoryText(h):find("without a record"))
end)

-- Group D: where a fight was ------------------------------------------------------------------
T.Test("6.0.1 D: where a fight is: the instance's type, a raid boss when an encounter is on; unreadable is unknown", function()
  for itype, want in pairs({ none = "world", party = "dungeon", raid = "raid", pvp = "pvp", arena = "pvp", scenario = "unknown" }) do
    MOCK.instanceType = itype
    T.Eq(FR.Where(), want, itype)
  end
  local real = GetInstanceInfo
  GetInstanceInfo = nil
  T.Eq(FR.Where(), "unknown", "missing in this client")
  GetInstanceInfo = real
  -- a raid fight with an encounter starting during it; one where it started just before the pull;
  -- trash after the boss
  MOCK.instanceType = "raid"
  MOCK.Fire("PLAYER_REGEN_DISABLED"); MOCK.Fire("ENCOUNTER_START", 1, "Boss", 3, 20); MOCK.Fire("PLAYER_REGEN_ENABLED")
  T.Ok(FR.lastWhere.cx == "raid" and FR.lastWhere.boss, "boss during combat")
  MOCK.Fire("ENCOUNTER_END", 1, "Boss", 3, 20, 1, {})
  MOCK.Fire("ENCOUNTER_START", 2, "Boss 2", 3, 20); MOCK.Fire("PLAYER_REGEN_DISABLED"); MOCK.Fire("PLAYER_REGEN_ENABLED")
  T.Ok(FR.lastWhere.boss, "encounter on at the pull")
  MOCK.Fire("ENCOUNTER_END", 2, "Boss 2", 3, 20, 1, {})
  MOCK.Fire("PLAYER_REGEN_DISABLED"); MOCK.Fire("PLAYER_REGEN_ENABLED")
  T.Ok(FR.lastWhere.cx == "raid" and not FR.lastWhere.boss, "trash")
  T.Eq(FR.ContextKey({ cx = "raid", boss = true }), "boss"); T.Eq(FR.ContextKey({ cx = "dungeon", boss = true }), "dungeon")
  T.Eq(FR.ContextKey(nil), "unknown"); T.Eq(FR.ContextKey({ cx = "moon" }), "unknown")
  MOCK.instanceType, FR.lastWhere = nil, nil
  MOCK.RunTimers()
end)

T.Test("6.0.1 D: each context keeps its own damage over its own seconds; together they're the profile's; the fight says where", function()
  fresh()
  FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "world" })
  FR.Add(ctx, key, play(60, nil, 2), {}, 60, 1, nil, "high", { cx = "raid", boss = true })
  FR.Add(ctx, key, play(40), nil, 40, 1, nil, "high", { cx = "dungeon", boss = true })
  local P = single()
  T.Ok(P.contexts.world and P.contexts.boss and P.contexts.dungeon and not P.contexts.raid)
  T.Eq(P.contexts.boss.fights, 1); T.Eq(P.contexts.dungeon.healSeconds, 0, "healing not read: no healing seconds")
  local all, tot = FR.ContextTotals(P), FR.Totals(P)
  T.Near(all.damage, tot.damage, 1e-6); T.Near(all.seconds, tot.seconds, 1e-6); T.Eq(all.fights, 3)
  local boss = FR.ContextTotals(P, { "boss" })
  T.Ok(boss.dps > FR.ContextTotals(P, { "world" }).dps * 1.5, "the boss fight hit twice as hard")
  T.Ok(P.recent[1].cx == "dungeon" and P.recent[1].boss and P.recent[2].cx == "boss" and P.recent[3].cx == "world")
  FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high")
  T.Eq(P.recent[1].cx, "unknown", "no place given: unknown")
end)

T.Test("6.0.1 D: you're placed among their fights only on fights like theirs (raid bosses / dungeons); else shown, not placed", function()
  fresh()
  local I = ns.Insights
  local p60 = DB.Copy(ns.profile); p60.identity.level = 60
  local c60 = Ev.Context(p60, { targetOffset = 0, maxLevel = 60 })
  local b0 = ns.Reference.Benchmark(key, "raid")
  for _ = 1, 4 do FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "raid" }) end
  local b = I.Benchmark(c60, "single")
  T.Ok(b0 and b.you and not b.band and b.match == "contextual", "raid trash: near theirs, not placed")
  fresh()
  for _ = 1, 4 do FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "world" }) end
  b = I.Benchmark(c60, "single")
  T.Ok(b.you and not b.band and b.match == "approximate", "out in the world")
  for _ = 1, 3 do FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "raid", boss = true }) end
  b = I.Benchmark(c60, "single")
  T.Ok(b.band and b.match == "direct" and b.youFights == 3, "three raid bosses: placed on those alone")
end)

T.Test("6.0.1 I: 6.0.0's profiles get their fights under unknown once (migration 6), so they're never taken for raid bosses", function()
  fresh()
  for _ = 1, 3 do FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "raid", boss = true }) end
  local P = single()
  local tot = FR.Totals(P)
  P.contexts = nil
  local empty = FR.Spec(ns.db, key).profiles.large
  empty.contexts = nil
  T.Ok(FR.AddContexts(ns.db) >= 2)
  T.Ok(P.contexts.unknown and not P.contexts.boss and P.contexts.unknown.fights == 3)
  T.Near(P.contexts.unknown.damage, tot.damage, 1e-6); T.Near(P.contexts.unknown.seconds, tot.seconds, 1e-6)
  T.Ok(type(empty.contexts) == "table" and next(empty.contexts) == nil, "no fights: none")
  T.Eq(FR.AddContexts(ns.db), 0, "once")
  T.Ok(not ns.Insights.Benchmark(ctx, "single").band, "not placed among raid bosses")
  P.contexts = "bad"
  T.Ok(FR.CheckStore(ns.db) >= 1 and not FR.Spec(ns.db, key), "a broken one starts the spec over")
end)

-- Group F: how sure, each on its own ----------------------------------------------------------
T.Test("6.0.1 F: rotation, damage and healing sureness apart: steady fights high, uneven low, too few not rated", function()
  fresh()
  local I = ns.Insights
  FR.Add(ctx, key, play(30), {}, 30, 1, { Stormstrike = 3, ["Lightning Bolt"] = 2 }, "high")
  T.Eq(single().recent[1].c.Stormstrike, 3, "the fight's casts kept")
  local x = I.Profiles(ctx).list[1]
  T.Eq(x.dims.rotation.level, "insufficient"); T.Eq(x.dims.damage.level, "insufficient")
  for _ = 1, 5 do FR.Add(ctx, key, play(30), {}, 30, 1, { Stormstrike = 3, ["Lightning Bolt"] = 2 }, "high") end
  x = I.Profiles(ctx).list[1]
  T.Eq(x.dims.rotation.level, "high", x.dims.rotation.why); T.Eq(x.dims.damage.level, "high", x.dims.damage.why)
  T.Eq(x.dims.healing.level, "insufficient", "no healing in these fights")
  -- uneven: casts and damage swing fight to fight
  fresh()
  for i = 1, 6 do
    local k = i % 2 == 0 and 0.4 or 1.6
    FR.Add(ctx, key, play(30, nil, k), {}, 30, 1, { Stormstrike = i % 2 == 0 and 1 or 6 }, "high")
  end
  x = I.Profiles(ctx).list[1]
  T.Eq(x.dims.rotation.level, "low", x.dims.rotation.why); T.Ok(x.dims.damage.level ~= "high", x.dims.damage.why)
  -- healing read: its own
  fresh()
  for _ = 1, 4 do FR.Add(ctx, key, play(30), { ["Healing Wave"] = 30000 }, 30, 1, nil, "high") end
  x = I.Profiles(ctx).list[1]
  T.Eq(x.dims.healing.level, "high", x.dims.healing.why); T.Eq(x.dims.rotation.level, "insufficient", "no casts counted")
end)

T.Test("6.0.1 F: placement and reference sureness: fights like theirs and how many; their players logged", function()
  fresh()
  local I = ns.Insights
  local p60 = DB.Copy(ns.profile); p60.identity.level = 60
  local c60 = Ev.Context(p60, { targetOffset = 0, maxLevel = 60 })
  local b = I.Benchmark(c60, "single")
  T.Eq(b.dims.placement.level, "insufficient")
  T.Eq(b.dims.reference.level, (b.ref.n >= 20 and "high") or (b.ref.n >= 10 and "moderate") or "low")
  for _ = 1, 4 do FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "world" }) end
  T.Eq(I.Benchmark(c60, "single").dims.placement.level, "low", "out in the world")
  for _ = 1, 3 do FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "raid", boss = true }) end
  T.Eq(I.Benchmark(c60, "single").dims.placement.level, "moderate", "3 raid bosses")
  for _ = 1, 7 do FR.Add(ctx, key, play(30), {}, 30, 1, nil, "high", { cx = "raid", boss = true }) end
  T.Eq(I.Benchmark(c60, "single").dims.placement.level, "high", "10 raid bosses")
end)

-- Group G: healing and the casts before a pull -------------------------------------------------
T.Test("6.0.1 G: casts just before the pull count with the fight: within 2.5 s, only spells in its damage or healing, and after a fight just ended (chain pulling)", function()
  local SS, LB = 17364, 403
  MOCK.clock = 5000
  FR.Prepull(MOCK.clock, nil)   -- (start clean)
  FR.CastSeen("player", LB)                   -- 5000: 1 s before the pull
  MOCK.clock = 5001
  local pre = FR.Prepull(MOCK.clock, nil)
  local lbName = ns.SpellAPI.Name(LB)
  T.Ok(pre and pre[lbName] == 1, "an opener 1 s before")
  FR.CastSeen("player", LB); MOCK.clock = MOCK.clock + 3
  T.Eq(FR.Prepull(MOCK.clock, nil), nil, "3 s before: not the fight's")
  FR.CastSeen("player", LB); MOCK.clock = MOCK.clock + 1
  T.Eq(FR.Prepull(MOCK.clock, MOCK.clock - 0.5), nil, "cast before the last fight ended: not this one's")
  -- (6.0.1 fix) chain pulling: a fight ended 1.5 s ago, the opener cast after it is this fight's
  local ended = MOCK.clock
  MOCK.clock = MOCK.clock + 0.5; FR.CastSeen("player", LB); MOCK.clock = MOCK.clock + 1
  pre = FR.Prepull(MOCK.clock, ended)
  T.Ok(pre and pre[lbName] == 1, "an opener after a fight that ended 1.5 s ago: this fight's")
  FR.CastSeen("player", MOCK.SECRET_VALUE); FR.CastSeen("target", LB)
  T.Eq(FR.Prepull(MOCK.clock, nil), nil, "hidden IDs and others' casts: never")
  -- merged only for spells the fight has damage or healing from
  local m, added = FR.MergePrepull({ Stormstrike = 2 }, { [lbName] = 1, ["Lightning Shield"] = 1 }, { Stormstrike = 900, [lbName] = 400 }, {})
  T.Ok(m[lbName] == 1 and m.Stormstrike == 2 and not m["Lightning Shield"] and added == 1, "a buff before the pull isn't the fight's")
  T.Eq(FR.MergePrepull(nil, { [lbName] = 1 }, { [lbName] = 400 }), nil, "casts not counted in the fight: stay unknown")
  -- through the events: an opener before combat ends up in the fight's casts
  FR.CastSeen("player", LB); MOCK.clock = MOCK.clock + 0.5
  MOCK.Fire("PLAYER_REGEN_DISABLED"); FR.CastSeen("player", SS); MOCK.clock = MOCK.clock + 20; MOCK.Fire("PLAYER_REGEN_ENABLED")
  T.Ok(FR.lastPrepull and FR.lastPrepull[lbName] == 1 and FR.lastCasts and not FR.lastCasts[lbName], "kept apart until the fight's damage is read")
  -- the next mob pulled 1 s after (chain pulling): its opener is still its own
  MOCK.clock = MOCK.clock + 1; FR.CastSeen("player", LB); MOCK.clock = MOCK.clock + 0.2
  MOCK.Fire("PLAYER_REGEN_DISABLED"); MOCK.clock = MOCK.clock + 15; MOCK.Fire("PLAYER_REGEN_ENABLED")
  T.Ok(FR.lastPrepull and FR.lastPrepull[lbName] == 1, "chain pulled: the opener counted with its fight")
  FR.lastPrepull, FR.lastCasts, FR.lastWhere = nil, nil, nil
  MOCK.RunTimers()
end)

T.Test("6.0.1 G: a healer is placed by healing a second among healers on raid bosses; healing not read never counts as 0", function()
  fresh()
  local I = ns.Insights
  local p60 = DB.Copy(ns.profile); p60.identity.level = 60
  local c60 = Ev.Context(p60, { targetOffset = 0, maxLevel = 60 })
  c60.healer = true
  local orig = ns.BENCHMARKS[key]
  ns.BENCHMARKS[key] = { raid = { n = 50, fights = 90, p25 = 300, p50 = 400, p75 = 500, p90 = 600 } }
  local function heal(hps, secs) return { ["Healing Wave"] = hps * secs } end
  for _ = 1, 3 do FR.Add(ctx, key, play(30), nil, 30, 1, nil, "high", { cx = "raid", boss = true }) end
  local b = I.Benchmark(c60, "single")
  T.Ok(b.metric == "hps" and not b.you and b.why:find("healing read", 1, true) and b.healNote, b.why)
  fresh()
  for _ = 1, 3 do FR.Add(ctx, key, play(30), heal(450, 30), 30, 1, nil, "high", { cx = "raid", boss = true }) end
  b = I.Benchmark(c60, "single")
  T.Ok(b.match == "direct" and b.band == "the median to P75", tostring(b.band) .. " " .. tostring(b.why))
  T.Near(b.you, 450, 1, "healing a second over the seconds it was read in")
  T.Ok(I.Benchmark(c60, "small").none, "healers: raid bosses only")
  ns.BENCHMARKS[key] = orig
end)

T.Test("6.0.1 G: /eqn probe heal shows the last fight's healing per spell: totalAmount and overkillAmount", function()
  MOCK.meter = { id = 9, duration = 40, spells = {}, heal = { [331] = 12000, [8004] = 3000 }, overheal = { [331] = 2500 } }
  PRINTS = {}
  ns.Diagnostics.ProbeHeal()
  local all = table.concat(PRINTS, "\n")
  T.Ok(all:find("healing (totalAmount) 15000, overkillAmount 2500", 1, true), all)
  T.Ok(all:find("overkill 2500", 1, true) and all:find("Check:", 1, true), all)
  local h = ns.MeterAPI.MyHealing(9, "Player-1-0001")
  T.Ok(h.total == 15000 and h.overkill == 2500 and #h.spells == 2)
  MOCK.inCombat = true
  T.Ok(not ns.MeterAPI.MyHealing(9, "Player-1-0001"), "hidden in combat")
  MOCK.inCombat, MOCK.meter = false, nil
end)

T.Test("6.0.1 F: rotation sureness firms up with more fights, even when fights vary a lot (short world fights)", function()
  local function ring(n)
    local recent = {}
    for i = 1, n do recent[i] = { seconds = 20, c = { Stormstrike = i % 2 == 0 and 2 or 4 } } end   -- (+/-34% fight to fight)
    return { recent = recent }
  end
  local I = ns.Insights
  local few, many = I.RotationSureness(ring(4)), I.RotationSureness(ring(20))
  T.Eq(few.level, "low", few.why); T.Eq(many.level, "high", many.why)
  T.Ok(many.why:find("one fight to the next", 1, true), "the spread itself still said")
end)

-- 6.0.1 J: Maelstrom Weapon and Stormstrike (Forever's client tables: 408505, 17364)
local function withMaelstrom(rank, change)
  local p = ns.Database.Copy(ns.profile)
  local nodes = p.talents.nodes
  local found
  for _, n in ipairs(nodes) do if n.name == "Maelstrom Weapon" then n.rank, n.spellID, found = rank, 408498, true end end
  if not found then nodes[#nodes + 1] = { nodeID = 104741, entryID = 129401, rank = rank, maxRank = 5, name = "Maelstrom Weapon", spellID = 408498 } end
  if change then change(p) end
  return Ev.Context(p, { targetOffset = 0, maxLevel = 60 })
end

T.Test("6.0.1 J: Maelstrom Weapon: Lightning Bolt at 5 stacks is instant, free and +75%; Stormstrike adds +20% to it and Earth Shock", function()
  local S = ns.SpellModel
  local ctx = withMaelstrom(5)
  local m = ctx.talents.spellMods and ctx.talents.spellMods["Lightning Bolt"]
  T.Ok(m, "the talent is read")
  T.Near(m.damage, 1.75, 1e-9); T.Eq(m.cast, 0); T.Eq(m.cost, 0)
  local lb = ctx.spells["Lightning Bolt"]
  local raw = S.PerCast(lb, ctx.state, ctx, nil, true)
  T.Near(S.PerCast(lb, ctx.state, ctx), raw * 1.75 * 1.2, 1e-6, "x1.75 (Maelstrom) x1.2 (Stormstrike)")
  local es = ctx.spells["Earth Shock"]
  if es then T.Near(S.PerCast(es, ctx.state, ctx), S.PerCast(es, ctx.state, ctx, nil, true) * 1.2, 1e-6, "Earth Shock: Stormstrike only") end
  local fs = ctx.spells["Flame Shock"]
  if fs then T.Near(S.PerCast(fs, ctx.state, ctx), S.PerCast(fs, ctx.state, ctx, nil, true), 1e-9, "Flame Shock: neither") end
  -- the bolt costs no mana and the assumption is said
  local _, _, _, mana = S.Output(ctx.state, setmetatable({ rotation = { source = "assumed", rates = {}, strikes = {} } }, { __index = ctx }), ctx.spells, { ["Lightning Bolt"] = 0.05 })
  T.Eq(mana, 0, "no mana at 5 stacks")
  local said = false
  for _, a in ipairs(Ev.Assumptions(setmetatable({ rotation = { source = "logs" } }, { __index = ctx }))) do
    if a:find("Lightning Bolt is taken as cast at 5 Maelstrom Weapon stacks", 1, true) then said = true end
  end
  T.Ok(said, "the assumption is said")
  -- the breakdown names both
  local b = {}
  S.PerCast(lb, ctx.state, ctx, b)
  T.Eq(#b.modWhy, 2); T.Ok(b.modWhy[1].text:find("Maelstrom Weapon (5 stacks)", 1, true), b.modWhy[1].text)
end)

T.Test("6.0.1 J: Stormstrike's charge goes only as far as its casts; a caster gets neither; a learned rotation keeps your own damage", function()
  local S = ns.SpellModel
  local ctx = withMaelstrom(5)
  -- 1 Stormstrike for every 2 bolts and shocks: half of them get +20%
  local half = setmetatable({ rotation = { source = "logs", rates = { ["Lightning Bolt"] = 0.1, ["Earth Shock"] = 0.1 }, strikes = { Stormstrike = 0.1 } } }, { __index = ctx })
  T.Near((S.Mods("Lightning Bolt", half)), 1.75 * 1.1, 1e-9, "+20% on half")
  -- not in melee (an Elemental shaman with the talent): neither
  local caster = setmetatable({ melee = false }, { __index = ctx })
  T.Eq((S.Mods("Lightning Bolt", caster)), 1, "no melee, no stacks")
  -- a learned rotation (recorded against the spell data alone): its damage is the fights', not x2.1
  local lb = ctx.spells["Lightning Bolt"]
  local raw = S.PerCast(lb, ctx.state, ctx, nil, true)
  local learned = setmetatable({ rotation = { source = "measured", rates = {}, strikes = {} } }, { __index = ctx })
  local d, _, parts = S.Output(ctx.state, learned, ctx.spells, { ["Lightning Bolt"] = 0.05 }, { ["Lightning Bolt"] = 1.6 })
  T.Near(d, raw * 1.6 * 0.05, 1e-6, "your damage a cast (x1.6 seen), not the model's x2.1 on top")
  T.Near(parts[1].modelPerCast, raw * 2.1, 1e-6, "the model's number shown with both")
end)


-- 6.0.1 L: a strike's damage a use, learned from fights with counted casts, settles at what the
-- fights show (it settled at the square root: each relearning divided by the last)
local function ssParts(c)
  for _, p in ipairs(c.base.dpsInfo.parts) do if p.name == "Stormstrike" then return p end end
end
T.Test("6.0.1 L: Stormstrike at 60% of the model in every fight is learned as 60%, not its square root (77%)", function()
  fresh()
  ns.evalContext = nil
  local raw = ssParts(ns.Context()).rawPerCast
  T.Ok(raw and raw > 0, "the model's damage a use alone is on the part")
  local active = 30 * 0.8
  for _ = 1, 60 do
    local c = ns.Context()
    local d = { Attack = by["auto attack"].dps * active, Stormstrike = 0.1 * active * raw * 0.6 }
    FR.Add(c, key, d, {}, 30, 1, { Stormstrike = 0.1 * active }, "high")
  end
  ns.evalContext = nil
  local p = ssParts(ns.Context())
  T.Near(p.perCast / raw, 0.6, 0.02, string.format("damage a use / the model's: %.3f", p.perCast / raw))
  ns.evalContext = nil
end)

T.Test("6.0.1 L: strike rates saved before the fix are made again once from their own damage, and the rotation with them", function()
  fresh()
  ns.evalContext = nil
  local raw = ssParts(ns.Context()).rawPerCast
  local active = 30 * 0.8
  for _ = 1, 12 do
    FR.Add(ns.Context(), key, { Attack = by["auto attack"].dps * active, Stormstrike = 0.1 * active * raw * 0.6 }, {}, 30, 1, { Stormstrike = 0.1 * active }, "high")
  end
  -- what 6.0.1's earlier builds left: rates off by 1/0.77, and no mark
  local P = single()
  P.strikes.Stormstrike = P.strikes.Stormstrike / 0.77
  P.strikesRaw = nil
  ns.db.rotation[key] = FR.RotationFrom(P, "single")
  ns.evalContext = nil
  local p = ssParts(ns.Context())     -- (the context repairs them, then is made again)
  T.Eq(P.strikesRaw, true, "marked: once")
  T.Near(P.strikes.Stormstrike, P.abilities.Stormstrike.damage / raw, 1e-6, "its damage / the model's damage a use")
  T.Near(p.perCast / raw, 0.6, 0.02, "the rotation made again with it")
  T.Eq(FR.RepairStrikes(ns.db, ns.Context()), false, "not again")
  ns.evalContext = nil
end)

T.Test("6.0.1 L: physical abilities saved before the fix (learned in some fights only) are made again once from all their damage", function()
  local P = FR.NewProfile()
  P.active, P.fights, P.learnedAt = 100, 12, 0
  P.physical["Mortal Strike"] = { k = 1, ranged = false }      -- (learned in a few fights only)
  P.abilities["Mortal Strike"] = { damage = 5000, healing = 0, casts = 0, castsSeen = 0 }
  P.physicalRaw = nil
  ns.db = { learn = true, personal = { specs = {} } }
  local spec = FR.Spec(ns.db, key, true)
  spec.profiles.single = P
  local sc = Ev.PhysicalScale(ctx.state, ctx, false, "Mortal Strike")
  T.Eq(FR.RepairStrikes(ns.db, ctx), true)
  T.Near(P.physical["Mortal Strike"].k, 5000 / sc, 1e-9, "all of its damage / its scale")
  T.Eq(P.physicalRaw, true)
  T.Eq(FR.RepairStrikes(ns.db, ctx), false, "once")
  T.Eq(FR.NewProfile().physicalRaw, true, "new profiles don't need it")
end)

