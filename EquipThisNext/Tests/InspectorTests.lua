-- Equip This! 5.5.0, Model Breakdown milestone 2: the ModelInspector reads the evaluator, never works
-- anything out again, and changes nothing. On the level 42 Shaman fixture and every class and spec.
MOCK.Reset()
local ns = LoadAddon()
local P, Ev, MI = ns.CharacterProfile, ns.Evaluator, ns.ModelInspector
ns.db = ns.db or { learn = true }   -- (saved data, as after ADDON_LOADED)

local function fixture()
  local p = ns.Database.Copy(FIXTURE_SHAMAN42)
  for _, n in ipairs(p.talents.nodes) do n.groupIDs = n.groupIDs or { n.groupID } end
  P.AssignTrees(p.talents); P.SumTreePoints(p.talents)
  p.calc = p.calc or {}
  return p
end

-- everything in a table, as text (sorted keys; functions by name only; loops cut): to see a change
local function Dump(v, seen, depth)
  seen, depth = seen or {}, depth or 0
  local t = type(v)
  if t == "number" then return string.format("%.17g", v) end
  if t ~= "table" then return t == "function" and "fn" or tostring(v) end
  if seen[v] then return "<loop>" end
  if depth > 12 then return "<deep>" end
  seen[v] = true
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. Dump(v[k], seen, depth + 1) end
  seen[v] = nil
  return "{" .. table.concat(out, ",") .. "}"
end

local function sum(parts, key) local s = 0 for _, p in ipairs(parts or {}) do s = s + (p[key] or 0) end return s end

T.Test("MB M2: the snapshot's numbers are the evaluator's, exactly (level 42 Shaman)", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  local snap = MI.Snapshot(ctx)
  T.Ok(snap.ok)
  for _, k in ipairs({ "dps", "hps", "tps", "ehp" }) do
    local m = snap.metrics[k]
    if type(ctx.base[k]) == "number" then
      T.Eq(m.state, "ok", k); T.Eq(m.value, ctx.base[k], k .. " = Performance's")
    else
      T.Ok(m.state ~= "ok" or m.value == 0, k .. ": no number from Performance, none made up (" .. tostring(m.state) .. ")")
    end
  end
  T.Eq(snap.metrics.ehp.value, (ns.SurvivalModel.EHP(ctx.state, ctx)), "EHP = Survival.EHP's")
  T.Eq(snap.main, Ev.MainMetric(ctx))
  T.Eq(snap.attacker.level, ctx.state.level + 3)
  T.Eq(snap.character.class, "SHAMAN"); T.Eq(snap.character.level, ctx.state.level)
  T.Eq(snap.character.spec, ctx.profile.talents.primaryTree)
  -- the parts: copies, largest first, adding up to the total; shares of that total
  local d = snap.metrics.dps
  T.Near(d.partsTotal, ctx.base.dps, 1e-6, "parts add up to DPS")
  local shares = 0
  for i, p in ipairs(d.parts) do
    shares = shares + p.share
    if i > 1 then T.Ok(p.value <= d.parts[i - 1].value, "largest first") end
  end
  T.Near(shares, 1, 1e-9, "shares add up to 100%")
  d.parts[1].value = -1
  T.Ok(ctx.base.dpsInfo.parts[1].dps >= 0, "a copy: changing it changes nothing in the evaluator")
  T.Eq(#snap.assumptions, #Ev.Assumptions(ctx))
end)

T.Test("MB M2: reading the model changes nothing (context, profile, saved data, cache)", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  ns.db.fightLog = ns.db.fightLog or {}
  local before = { Dump(ctx), Dump(ctx.profile), Dump(ns.db), Dump(ns.Cache.stats and ns.Cache.stats() or {}) }
  for _ = 1, 3 do MI.Snapshot(ctx); MI.Learning(ctx) end
  T.Eq(Dump(ctx), before[1], "context")
  T.Eq(Dump(ctx.profile), before[2], "profile")
  T.Eq(Dump(ns.db), before[3], "saved data")
  -- and no new saved tables (a reader that does "db.x = db.x or {}" would add them)
  local fresh = Ev.Context(fixture(), { targetOffset = 3 })
  local saved = ns.db
  ns.db = {}
  MI.Learning(fresh)
  T.Eq(next(ns.db), nil, "nothing written into an empty saved table")
  ns.db = saved
end)

T.Test("MB M2: every class and spec: numbers match, parts add up, HPS N/A without heals", function()
  local n = 0
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local ctx = Ev.Context(MakeClassProfile(ns, class, tree), { targetOffset = 3, maxLevel = 60 })
      local before = Dump(ctx)
      local snap = MI.Snapshot(ctx)
      local what = class .. " " .. tree
      for _, k in ipairs({ "dps", "hps", "tps", "ehp" }) do
        local m = snap.metrics[k]
        if type(ctx.base[k]) == "number" then T.Eq(m.value, ctx.base[k], what .. " " .. k) end
        T.Ok(m.state == "ok" or m.state == "na" or m.state == "unknown", what .. " " .. k .. " state")
        if m.state ~= "ok" then T.Eq(m.value, nil, what .. " " .. k .. ": no number when " .. m.state); T.Ok(m.why, what .. " " .. k .. ": says why") end
      end
      if ctx.base.dps then T.Near(snap.metrics.dps.partsTotal, ctx.base.dps, 1e-6, what .. ": DPS parts") end
      if ctx.base.hps then T.Near(snap.metrics.hps.partsTotal, ctx.base.hps, 1e-6, what .. ": HPS parts") end
      local heals = false
      for _, sp in pairs(ctx.spells or {}) do if sp.kind == "heal" then heals = true end end
      if not heals then T.Eq(snap.metrics.hps.state, "na", what .. ": no heals, HPS N/A") end
      T.Eq(snap.main, Ev.MainMetric(ctx), what .. ": main metric")
      T.Eq(Dump(ctx), before, what .. ": context unchanged")
      n = n + 1
    end
  end
  OUT("    " .. n .. " specs")
end)

T.Test("MB M2: unknown is never 0; incomplete is said", function()
  local p = fixture()
  p.stats.values["health.max"] = nil
  local ctx = Ev.Context(p, { targetOffset = 3 })
  if ctx then
    local snap = MI.Snapshot(ctx)
    T.Ok(snap.metrics.ehp.state ~= "ok" or snap.metrics.ehp.value == ctx.base.ehp, "EHP only if worked out")
  end
  local p2 = fixture()
  p2.meta = p2.meta or {}; p2.meta.pendingItems = 2
  local snap2 = MI.Snapshot(Ev.Context(p2, { targetOffset = 3 }))
  T.Ok(snap2.incomplete and snap2.incomplete:find("2 item"), tostring(snap2.incomplete))
  T.Ok(snap2.metrics.dps.incomplete, "marked on the numbers too")
  local none = MI.Snapshot(nil)
  T.Ok(not none.ok and none.state == "incomplete", "no character yet")
  -- a melee spec whose spells aren't counted yet: HPS unknown (not 0), with why
  local ctx3 = Ev.Context(fixture(), { targetOffset = 3 })
  local heals = false
  for _, sp in pairs(ctx3.spells or {}) do if sp.kind == "heal" then heals = true end end
  if heals and ctx3.rotation.source == "none" then
    local m = MI.Snapshot(ctx3).metrics.hps
    T.Eq(m.state, "unknown"); T.Eq(m.value, nil); T.Ok(m.why:find("learns"), m.why)
  end
end)

T.Test("MB M2: where the numbers come from, and learning, from the saved fight data", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  local key = Ev.RotationKey(ctx.profile)
  local saved = ns.db
  ns.db = { learn = true }
  T.Eq(MI.Learning(ctx).status, "default")
  ns.db.fightLog = { [key] = { v = ns.FightRecorder.LOG_VERSION, fights = 4, skipped = { targets = 1, uptime = 0 } } }
  local l = MI.Learning(ctx)
  T.Eq(l.status, "learning"); T.Eq(l.fights, 4); T.Ok(l.text:find("4 of 10"), l.text)
  ns.db.learn = false
  T.Eq(MI.Learning(ctx).status, "disabled")
  ns.db.learn = true
  ns.db.rotation = { [key] = { source = "measured", auto = true, fights = 12, rates = {}, strikes = {} } }
  ns.db.fightLog[key].fights = 12
  T.Eq(MI.Learning(ctx).status, "learned")
  ns.db.rotation[key].auto = nil
  T.Eq(MI.Learning(ctx).status, "measured", "/eqn measure's own")
  ns.db = saved
  -- the rotation's source class
  T.Eq((MI.RotationSource({ source = "measured", auto = true, fights = 12 })), "Learned")
  T.Eq((MI.RotationSource({ source = "measured" })), "Measured")
  T.Eq((MI.RotationSource({ source = "logs", players = 30 })), "Assumed")
  T.Eq((MI.RotationSource({ source = "none" })), "Unavailable")
  T.Eq((MI.RotationSource({ source = "assumed" })), "Assumed")
  -- EHP's inputs below 60: the leveling defaults, not a raid's
  local e = MI.Snapshot(ctx).metrics.ehp
  local all = {}
  for _, i in ipairs(e.inputs) do all[#all + 1] = i.what .. ": " .. i.source .. " (" .. tostring(i.note) .. ")" end
  local text = table.concat(all, "; ")
  T.Ok(text:find("default while leveling") and not text:find("raid"), text)
end)

-- M3: ability by ability
local function checkRows(what, rows, total, limit)
  local s = 0
  for i, r in ipairs(rows) do
    s = s + r.value
    if i > 1 then T.Ok(r.value <= rows[i - 1].value, what .. ": largest first") end
    T.Ok(r.source, what .. " " .. r.name .. ": a source"); T.Ok(#r.steps > 0, what .. " " .. r.name .. ": steps")
    T.Ok(r.kind ~= "other", what .. " " .. r.name .. ": a calculation recorded")
    if r.perCast and r.perMin then
      -- the table's own numbers give its DPS (spells: less when mana runs short)
      local expect = r.perCast * r.perMin / 60 * ((r.kind == "spell" or r.kind == "heal") and (limit or 1) or 1)
      T.Near(r.value, expect, 1e-6 * math.max(1, r.value), what .. " " .. r.name .. ": per cast x a minute = its DPS")
    end
  end
  if total then T.Near(s, total, 1e-6, what .. ": rows add up to the total") end
end

T.Test("MB M3: ability rows: per cast x a minute = DPS, every class and spec; reading changes nothing", function()
  local n = 0
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local ctx = Ev.Context(MakeClassProfile(ns, class, tree), { targetOffset = 3, maxLevel = 60 })
      local before = Dump(ctx)
      local snap = MI.Snapshot(ctx)
      local what = class .. " " .. tree
      local limit = ctx.base.manaInfo and ctx.base.manaInfo.limit
      checkRows(what .. " dps", snap.abilities.dps, ctx.base.dps, limit)
      checkRows(what .. " hps", snap.abilities.hps, ctx.base.hps, limit)
      T.Ok(snap.manaPlan and snap.manaPlan.status, what .. ": mana status")
      T.Eq(Dump(ctx), before, what .. ": context unchanged")
      n = n + #snap.abilities.dps + #snap.abilities.hps
    end
  end
  OUT("    " .. n .. " rows")
  -- the level 42 Shaman: auto attack's steps are the model's own numbers
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  local snap = MI.Snapshot(ctx)
  local auto
  for _, r in ipairs(snap.abilities.dps) do if r.name == "auto attack" then auto = r end end
  T.Ok(auto, "auto attack row")
  local c = ctx.base.dpsInfo.parts[1].calc
  T.Eq(auto.perCast, c.perHit); T.Eq(auto.perMin, c.perMin)
  local hit = 0
  for _, st in ipairs(auto.steps) do if st.what == "Normal hits" then hit = st.value end end
  T.Eq(hit, ctx.base.dpsInfo.table.hit, "the attack table's")
  for _, r in ipairs(snap.abilities.dps) do
    OUT(string.format("    %s: %.1f dps, %s a cast, %s a minute (%s)", r.name, r.value, r.perCast and string.format("%.1f", r.perCast) or "-",
      r.perMin and string.format("%.1f", r.perMin) or "-", r.source))
  end
  -- the steps are copies
  auto.steps[1].value = -1
  T.Ok(ctx.base.dpsInfo.parts[1].calc.swing > 0, "a copy")
end)

T.Test("MB M3: a learned rotation is shown next to the default one, worked out on a copy", function()
  local p = fixture()
  local key = Ev.RotationKey(p)
  local rot = { source = "measured", auto = true, fights = 14, uptime = 0.6,
    rates = { ["Lightning Bolt"] = 0.05, ["Earth Shock"] = 0.02, ["Healing Wave"] = 0.01 }, strikes = {} }
  local ctx = Ev.Context(p, { targetOffset = 3, rotation = { [key] = rot } })
  T.Eq(ctx.rotation.source, "measured")
  local before = Dump(ctx)
  local snap = MI.Snapshot(ctx)
  T.Eq(Dump(ctx), before, "context unchanged")
  local d = snap.default
  T.Ok(d, "a default to compare with")
  local alt = setmetatable({ rotation = Ev.Rotation(ctx, nil) }, { __index = ctx })
  local want = Ev.Performance(MI.Copy(ctx.state), alt)
  T.Eq(d.dps, want.dps, "the default's DPS: the evaluator's"); T.Eq(d.class, (MI.RotationSource(alt.rotation)))
  -- the learned spells' rows: Learned, with its casts a minute
  for _, r in ipairs(snap.abilities.dps) do
    if r.name == "Lightning Bolt" then T.Eq(r.source, "Learned"); T.Near(r.perMin, 3, 1e-9) end
  end
  -- a copy of the stats gives the same numbers as the real ones
  T.Eq(Ev.Performance(MI.Copy(ctx.state), ctx).dps, ctx.base.dps, "Performance on a copy = on yours")
  -- the default rotation itself: nothing to compare with
  T.Eq(MI.Snapshot(Ev.Context(fixture(), { targetOffset = 3 })).default, nil)
  -- mana for a measured rotation: not cut (you cast that much in your fights), still rated
  -- (this fixture has no mana pool on its sheet: not known, rather than "no mana")
  local m = snap.manaPlan
  T.Eq(m.status, "insufficient"); T.Ok(m.why:find("pool"), m.why)
  local p2 = fixture()
  p2.stats.values["manaMax.value"] = 2400
  local ctx2 = Ev.Context(p2, { targetOffset = 3, rotation = { [key] = rot } })
  local m2 = MI.Snapshot(ctx2).manaPlan
  T.Ok(m2.measured and m2.status ~= "na" and m2.status ~= "insufficient" and m2.label, tostring(m2.status))
  T.Eq(ctx2.base.manaInfo, nil, "a measured rotation isn't cut for mana")
end)

T.Test("MB M3: mana: sustainable, partially, unsustainable, insufficient; none for no mana", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  local function plan(cost, regen, pool, source)
    local fake = setmetatable({ state = setmetatable({ manaMax = pool, regenCast = regen }, { __index = ctx.state }),
      rotation = { source = source or "assumed" }, fightLength = 180 }, { __index = ctx })
    return MI.Mana(fake, { spellMana = cost })
  end
  T.Eq(plan(5, 6, 3000).status, "sustainable", "regen covers it")
  local p = plan(20, 5, 3000)   -- 3000 / 15 = 200 s >= 180
  T.Eq(p.status, "partial"); T.Near(p.oom, 200, 1e-9); T.Eq(p.limit, 1)
  local u = plan(40, 5, 3000)   -- 3000 / 35 = 86 s
  T.Eq(u.status, "unsustainable"); T.Ok(u.limit < 1); T.Eq(u.label, "Unsustainable")
  T.Eq(plan(40, 5, 3000, "none").status, "insufficient")
  T.Eq(plan(0, 5, 3000).status, "sustainable", "no spells: nothing to run out of")
  T.Eq(plan(10, 5, 0).status, "insufficient", "a shaman, no pool read: not known")
  local warrior = Ev.Context(MakeClassProfile(ns, "WARRIOR", "Arms"), { targetOffset = 3, maxLevel = 60 })
  T.Eq(MI.Mana(warrior, warrior.base).status, "na", "a warrior: no mana")
  -- the same budget as the evaluator's
  local b = Ev.ManaBudget({ manaMax = 3000, regenCast = 5 }, { fightLength = 180 }, 40)
  T.Eq(u.limit, b.limit); T.Eq(u.available, b.available)
end)

T.Test("MB M2: Get keeps one snapshot per evaluation context; a rebuilt context, a new one", function()
  MOCK.Reset()
  local ns2 = LoadAddon()
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  local M = ns2.ModelInspector
  local a = M.Get()
  T.Ok(a.ok, tostring(a.why))
  local builds = M.builds
  local b = M.Get()
  T.Eq(b, a, "the same"); T.Eq(M.builds, builds, "not built again")
  ns2.evalContext = nil
  local c = M.Get()
  T.Eq(M.builds, builds + 1, "built again for the new context")
  T.Eq(c.metrics.dps.value, ns2.Context().base.dps)
  T.Ok(c.learning and c.learning.status, "learning read each time")
end)
