-- 6.0 M5: Warcraft Logs reference data (Data/Benchmarks.lua, tools/wcl/build.py): metadata and
-- freshness, damage distributions, pack-fight rotations, weapon setups, items and sets, pruning to
-- your class, and what Insights and Model Breakdown make of them.
MOCK.Reset()
local ns = LoadAddon()
local Ref = ns.Reference

local CONTEXTS = { raid = true, single = true, small = true, large = true }
local SPECS = {}
for class, trees in pairs(FOREVER_SPECS) do for _, t in ipairs(trees) do SPECS[class .. ":" .. t] = true end end

T.Test("6.0 M5: the reference data says what it is: source, game, dates, reports, fights, players", function()
  local m = ns.REFERENCE_META
  T.Ok(m and m.version and m.built and m.source == "forever.warcraftlogs.com" and m.game == "WoW: Forever")
  T.Ok(tostring(m.built):match("^%d%d%d%d%-%d%d%-%d%d$"), "built: a date")
  for _, c in ipairs({ "raids", "packs" }) do
    local x = m[c]
    T.Ok(x and x.reports and x.fights and x.players and x.days and x.from and x.to, c)
    T.Ok(x.from == "?" or (x.from <= x.to and x.to <= x.pulled), c .. ": the data's dates end by the pull")
    T.Ok(x.pulled == "none" or tostring(x.pulled):match("^%d%d%d%d%-%d%d%-%d%d$"), c .. ": pulled")
  end
  T.Ok(m.raids.fights > 0 and m.raids.players > 0, "raid kills behind it")
  local meta = Ref.Meta()
  T.Eq(meta.pulled, m.raids.pulled); T.Eq(meta.built, m.built); T.Ok(meta.specs > 0 and meta.players > 0)
end)

T.Test("6.0 M5: distributions: ordered percentiles, P25-P75 only with 10+ players, P90 only with 20+, known specs and contexts", function()
  local n = 0
  for key, ctxs in pairs(ns.BENCHMARKS) do
    T.Ok(SPECS[key], "a Forever spec: " .. key)
    for c, d in pairs(ctxs) do
      T.Ok(CONTEXTS[c], key .. ": context " .. c)
      T.Ok(d.n >= 1 and d.fights >= d.n * 0 and d.fights >= 1, key .. " " .. c .. ": sample")
      if d.p50 then
        n = n + 1
        T.Ok(d.n >= 10, key .. " " .. c .. ": a spread needs 10 players")
        T.Ok(d.p25 <= d.p50 and d.p50 <= d.p75, key .. " " .. c .. ": ordered")
        if d.p90 then T.Ok(d.n >= 20 and d.p75 <= d.p90, key .. " " .. c .. ": P90") end
      else
        T.Ok(d.n < 10 and not d.p25 and not d.p90, key .. " " .. c .. ": too few for a spread")
      end
    end
  end
  T.Ok(n >= 20, "most specs have a raid spread: " .. n)
end)

T.Test("6.0 M5: setups and pack rotations: shares 0-1, popularity and performance kept apart (performance only with 10+ players)", function()
  for key in pairs(ns.SETUPS) do
    local s = Ref.Setup(key)
    T.Ok(SPECS[key] and s.players >= 5, key)
    local sum = 0
    for _, w in ipairs(s.weapons) do
      T.Ok(w.share > 0 and w.share <= 1, key .. " weapon share"); sum = sum + w.share
      if w.perf then T.Ok(w.perf.n >= 10 and w.perf.vsMedian > 0, key .. " weapon perf") end
    end
    T.Ok(sum <= 1.02, key .. ": weapon setups add up to at most everyone (shares rounded to 0.01)")
    for slot, list in pairs(s.items) do
      T.Ok(ns.ModelInspector.SETUP_SLOTS[slot], key .. ": slot " .. slot)
      for _, it in ipairs(list) do T.Ok(it.id > 0 and it.share > 0 and it.share <= 1 and (not it.perf or it.perf.n >= 10), key .. " " .. slot) end
    end
    for _, st in ipairs(s.sets) do T.Ok(st.id > 0 and st.pieces >= 2 and st.share <= 1, key .. " set") end
  end
  for key in pairs(ns.PACK_ROTATIONS) do
    for _, b in ipairs({ "small", "large" }) do
      local x = Ref.PackRotation(key, b)
      if x then
        local sum = 0
        for _, a in ipairs(x.damage) do T.Ok(a.share > 0 and type(a.name) == "string", key); sum = sum + a.share end
        T.Ok(sum <= 1.001 and x.players >= 5, key .. " " .. b) -- shares rounded to 0.0001
      end
    end
  end
end)

T.Test("6.0 M5: freshness: the data's age in days, and stale past 180 days", function()
  local y, mo, d = Ref.PULLED:match("^(%d+)-(%d+)-(%d+)$")
  local t0 = time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 })
  T.Eq(Ref.AgeDays("raids", t0 + 10 * 86400), 10)
  T.Eq(Ref.AgeDays("raids", t0 - 86400), 0, "never negative")
  T.Ok(Ref.AgeDays("raids", t0 + 200 * 86400) > Ref.STALE_DAYS)
  local saved = MOCK.now
  MOCK.now = t0 + 200 * 86400
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  ns.db = ns.db or {}
  local ctx = ns.Evaluator.Context(ns.Database.Copy(ns.profile), { targetOffset = 0, maxLevel = 60 })
  local c = ns.Insights.Confidence(ctx)
  local fresh
  for _, f in ipairs(c.factors) do if f.what == "Freshness" then fresh = f end end
  T.Ok(fresh and fresh.level == "medium" and fresh.why:find("200 days old", 1, true), fresh and fresh.why)
  MOCK.now = t0 + 5 * 86400
  c = ns.Insights.Confidence(ctx)
  for _, f in ipairs(c.factors) do if f.what == "Freshness" then fresh = f end end
  T.Eq(fresh.level, "high")
  MOCK.now = saved
end)

T.Test("6.0 M5: pruned to your class at login: other classes' rows gone, yours (and borrowing within your class) kept", function()
  -- (the freshness test above logged in: the mock character is a shaman)
  T.Eq(Ref.PRUNED, "SHAMAN")
  for _, t in ipairs({ ns.ROTATIONS, ns.BUILDS, ns.BENCHMARKS, ns.PACK_ROTATIONS, ns.SETUPS }) do
    for k in pairs(t) do T.Ok(k:find("^SHAMAN:"), "kept only the shaman's: " .. k) end
  end
  T.Ok(ns.ROTATIONS["SHAMAN:Enhancement"] and ns.BENCHMARKS["SHAMAN:Enhancement"] and Ref.Setup("SHAMAN:Enhancement").weapons[1])
  T.Eq(Ref.Prune("WARRIOR"), 0, "once")
  T.Ok(ns.ROTATIONS["SHAMAN:Enhancement"])
end)

-- Insights and Model Breakdown, on a level 60 Enhancement shaman with fights of each kind
MOCK.Reset()
ns = LoadAddon()
for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
local Ev, FR, DB, I, MI = ns.Evaluator, ns.FightRecorder, ns.Database, ns.Insights, ns.ModelInspector
ns.db = { learn = true }
local function context(level)
  local p = DB.Copy(ns.profile)
  p.identity.level = level or 60
  return Ev.Context(p, { targetOffset = 0, maxLevel = 60 })
end
local ctx = context()
local key = Ev.RotationKey(ctx.profile)

T.Test("6.0 M5: where your damage a second sits among players of your spec: a band at 60 with 3+ fights; else why not", function()
  local b = I.Benchmark(ctx, "single")
  T.Eq(b.context, "raid"); T.Ok(b.ref and b.enough, "Enhancement has a raid spread")
  T.Ok(not b.you and b.why:find("fewer than 3", 1, true), b.why)
  local r = b.ref
  -- 3 single-target fights at the raiders' median damage
  for _ = 1, 3 do FR.Add(ctx, key, { Attack = r.p50 * 24 + 1 }, {}, 30, 1, nil, "high") end
  -- (6.0.1) fights with no place recorded (before 6.0.1) are shown, never placed among raid bosses
  b = I.Benchmark(context(), "single")
  T.Ok(b.you and not b.band and b.match == "approximate" and b.why:find("on raid bosses", 1, true), b.why)
  for _ = 1, 3 do FR.Add(ctx, key, { Attack = r.p50 * 24 + 1 }, {}, 30, 1, nil, "high", { cx = "raid", boss = true }) end
  b = I.Benchmark(context(), "single")
  T.Ok(b.you and b.band and b.match == "direct" and b.youFights == 3, b.why)
  T.Ok(b.band == "the median to P75" or b.band == "P25 to the median", b.band .. " " .. b.you)
  b = I.Benchmark(context(42), "single")
  T.Ok(not b.you and b.why:find("level 42", 1, true), "below 60: not placed")
  T.Ok(I.BANDS[1][2] == "above P90")
end)

T.Test("6.0 M5: packs: you next to players in pulls of 2-3 enemies (level 55-60 dungeons), not raid bosses", function()
  local orig = ns.PACK_ROTATIONS[key]
  ns.PACK_ROTATIONS[key] = { small = "40|30|auto attack:0.5000:;Stormstrike:0.2000:3.00;Fire Nova:0.3000:6.00" }
  local d = ns.Reference.PackRotation(key, "small")
  T.Ok(d.players == 40 and d.fights == 30 and #d.damage == 3 and d.damage[3].cpm == 6 and not d.damage[1].cpm, "decoded")
  local v = I.VsReference(context(), "small")
  T.Ok(v.packs and not v.none and v.players == 40 and v.profile == "small")
  local names = {}
  for _, r in ipairs(v.rows) do names[r.name] = r end
  T.Ok(names["Fire Nova"] and names["Stormstrike"], "the pack split")
  T.Ok(I.VsReference(context(), "large").none, "no large pulls in this data")
  local single = I.VsReference(context(), "single")
  T.Ok(not single.packs and single.players == ns.ROTATIONS[key].players, "single target: raid bosses as before")
  ns.PACK_ROTATIONS[key] = orig
end)

T.Test("6.0 M5: your build: weapon setup, common items in slots where you wear none of them, set bonuses", function()
  local p = DB.Copy(ns.profile)
  local su = { players = 50, weapons = { { setup = "two-hand", share = 0.9, perf = { n = 45, vsMedian = 1.0 } }, { setup = "one-hand", share = 0.1 } },
    items = { back = { { id = 999001, share = 0.4, perf = { n = 20, vsMedian = 1.1 } } } , mainhand = { { id = p.equipment.slots[16].itemID, share = 0.3 } } },
    sets = { { id = 777, pieces = 3, share = 0.5 } } }
  local out = {}
  MI.AddSetups(out, su, p)
  T.Eq(out.weapons.mine, MI.WeaponSetup(p.equipment.slots))
  T.Eq(#out.weapons.list, 2)
  local slots = {}
  for _, it in ipairs(out.items) do slots[it.slot] = it end
  T.Ok(slots.back and slots.back.id == 999001 and slots.back.perf.n == 20, "back: you wear none of the common ones")
  T.Ok(not slots.mainhand, "main hand: you wear the common one")
  T.Eq(out.sets[1].mine, 0); T.Eq(out.sets[1].pieces, 3)
  T.Eq(MI.WeaponSetup({ [16] = { equipLoc = "INVTYPE_2HWEAPON" } }), "two-hand")
  T.Eq(MI.WeaponSetup({ [16] = { equipLoc = "INVTYPE_WEAPON" }, [17] = { equipLoc = "INVTYPE_SHIELD" } }), "one-hand and shield")
  T.Eq(MI.WeaponSetup({ [16] = { equipLoc = "INVTYPE_WEAPONMAINHAND" }, [17] = { equipLoc = "INVTYPE_WEAPON" } }), "dual wield")
  T.Eq(MI.WeaponSetup({ [16] = { equipLoc = "INVTYPE_WEAPON" }, [17] = { empty = true } }), "one-hand")
  -- the real data, through MI.Build
  local b = MI.Build(context())
  T.Ok(b.weapons and #b.weapons.list > 0, "Enhancement's weapon setups")
end)

T.Test("6.0 M5: the compact strings decode: setups (popularity and performance apart) and pack rotations", function()
  local s = ns.Reference.DecodeSetup({ players = 50, weapons = "two-hand:0.90:45:1.02;one-hand:0.10:", items = "back=272411:0.46:44:1.10,272414:0.27:;finger=1:0.20:",
    sets = "77:3:0.40:12:0.95" })
  T.Eq(s.players, 50); T.Eq(#s.weapons, 2); T.Eq(s.weapons[1].setup, "two-hand"); T.Eq(s.weapons[1].perf.n, 45); T.Eq(s.weapons[1].perf.vsMedian, 1.02)
  T.Ok(s.weapons[2].perf == nil, "no performance under 10 players")
  T.Eq(#s.items.back, 2); T.Eq(s.items.back[1].id, 272411); T.Ok(s.items.back[2].perf == nil); T.Eq(s.items.finger[1].id, 1)
  T.Eq(s.sets[1].id, 77); T.Eq(s.sets[1].pieces, 3); T.Eq(s.sets[1].perf.vsMedian, 0.95)
  local e = ns.Reference.DecodeSetup({ players = 5, weapons = "", items = "", sets = "" })
  T.Eq(#e.weapons, 0); T.Eq(next(e.items), nil)
  T.Eq(ns.Reference.DecodePack("bad"), nil)
end)

T.Test("6.0 M5: model health says where the reference data is from and how old", function()
  local rows = I.Health(context())
  local wl
  for _, r in ipairs(rows.list or rows) do if r.what == "Warcraft Logs" then wl = r end end
  local span = ns.Reference.Span("raids")
  T.Ok(wl and wl.text:find(span and ("kills " .. span) or ("pulled " .. ns.Reference.PULLED), 1, true), wl and wl.text)
  T.Ok(not ns.REFERENCE_META.packs.fights or ns.REFERENCE_META.packs.fights == 0 or wl.text:find("dungeon pulls", 1, true), wl.text)
end)

T.Test("6.0: temporary buffs stay in the numbers, and model health says so (user's call)", function()
  local p = { buffs = { helpful = {
    { name = "Warchief's Blessing", duration = 3600 }, { name = "Flurry", duration = 15 },
    { name = "Mark of the Wild", duration = 1800 }, { name = "Mark of the Wild", duration = 1800 }, { name = "Seal", duration = 0 } } } }
  local tb = I.TemporaryBuffs(p)
  T.Eq(#tb, 2, "procs (Flurry) and auras without an end left out; one each")
  T.Eq(tb[1], "Warchief's Blessing")
  T.Eq(#I.TemporaryBuffs({}), 0)
  local rows = I.Health(context())
  local b
  for _, r in ipairs(rows.list or rows) do if r.what == "Buffs" then b = r end end
  T.Ok(b and b.text:find("counted while they're on", 1, true) or (b and b.text:find("include them", 1, true)), b and b.text)
end)

-- (6.0.1) tanks: their own numbers, never the damage dealers'
T.Test("6.0.1 H: a tank is placed among tanks only: none without tank numbers, never the spec's damage dealers", function()
  local c = context()
  c.tank = true
  local b = I.Benchmark(c, "single")
  T.Ok(b.none and b.tank and not b.ref, "a shaman tank: no tank numbers, and not Enhancement's damage numbers")
  T.Ok(b.notTankClass, "shamans aren't logged as tanks: said so, not 'none yet'")
  T.Ok(I.Benchmark(c, "small").none, "packs: tanks were left out of the dungeon pulls")
  -- with tank numbers for the spec: placed by damage among tanks, swings kept for the sheet
  ns.TANK_BENCHMARKS = ns.TANK_BENCHMARKS or {}
  local tk = key .. ":tank"
  ns.TANK_BENCHMARKS[tk] = { n = 30, fights = 60, dps = { n = 30, p25 = 100, p50 = 200, p75 = 300, p90 = 400 },
    avoid = { n = 25, p25 = 0.3, p50 = 0.33, p75 = 0.36 }, block = { n = 25, p25 = 0.3, p50 = 0.35, p75 = 0.4 } }
  b = I.Benchmark(c, "single")
  T.Ok(b.tank and not b.none and b.ref.p50 == 200 and b.ref.p50 ~= ns.BENCHMARKS[key].raid.p50, "tanks' damage, not the spec's")
  T.Ok(b.you and b.band, b.why)   -- (3 fights recorded in the test above)
  T.Ok(b.avoid.p50 == 0.33 and b.block.p50 == 0.35)
  T.Ok(b.sheet and b.sheet.avoid > 0 and b.sheet.avoid < 1 and b.sheet.attacker, "yours from the sheet")
  c.tank = false
  T.Ok(I.Benchmark(c, "single").ref == ns.BENCHMARKS[key].raid, "not a tank: the spec's damage dealers as before")
  ns.TANK_BENCHMARKS[tk] = nil
end)

T.Test("6.0.1 H: tank numbers are Warcraft Logs' tanks apart from damage dealers: known tank specs, ordered, shares 0-1", function()
  MOCK.Reset()
  local n2 = LoadAddon()   -- (unpruned)
  local TB = n2.TANK_BENCHMARKS
  T.Ok(TB and TB["WARRIOR:Protection:tank"] and TB["PALADIN:Protection:tank"], "both Protection specs")
  T.Ok(TB["DRUID:Feral Combat:tank"], "bears, apart from cats")
  for k, t in pairs(TB) do
    local spec = k:match("^(.-):tank$")
    T.Ok(spec and SPECS[spec], "a Forever spec: " .. k)
    T.Ok(t.n >= 1 and t.fights >= t.n, k .. ": sample")
    for _, m in ipairs({ "dps", "avoid", "block" }) do
      local d = t[m]
      if d and d.p50 then
        T.Ok(d.n >= 10 and d.p25 <= d.p50 and d.p50 <= d.p75, k .. " " .. m .. ": ordered, 10+ tanks")
        if m ~= "dps" then T.Ok(d.p25 >= 0 and (d.p90 or d.p75) <= 1, k .. " " .. m .. ": a share") end
      end
    end
  end
  T.Ok(TB["DRUID:Feral Combat:tank"].block.p75 == 0, "bears don't block")
  T.Ok(n2.Reference.TankBenchmark("WARRIOR:Protection") == TB["WARRIOR:Protection:tank"])
  T.Ok(n2.Reference.TankBenchmark("SHAMAN:Enhancement") == nil, "no shaman tanks logged")
  n2.Reference.Prune("WARRIOR")
  for k in pairs(TB) do T.Ok(k:find("^WARRIOR:"), "pruned with the rest: " .. k) end
end)
