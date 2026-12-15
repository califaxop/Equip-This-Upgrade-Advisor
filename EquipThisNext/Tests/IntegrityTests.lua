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
