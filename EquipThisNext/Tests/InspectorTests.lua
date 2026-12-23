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
  p2.meta = p2.meta or {}; p2.meta.pendingItems = 2; p2.meta.pendingSlots = { "Trinket 1", "Ranged / relic" }
  local snap2 = MI.Snapshot(Ev.Context(p2, { targetOffset = 3 }))
  T.Ok(snap2.incomplete and snap2.incomplete:find("2 item(s) still loading (Trinket 1, Ranged / relic)", 1, true), tostring(snap2.incomplete))
  T.Eq(snap2.metrics.dps.incomplete, "2 item(s) still loading", "each number: the short line")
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
  local sp = ns.FightRecorder.NewSpec()
  sp.profiles.single.fights = 4
  ns.db.personal = { schema = 1, specs = { [key] = sp } }
  local l = MI.Learning(ctx)
  T.Eq(l.status, "learning"); T.Eq(l.fights, 4); T.Ok(l.text:find("4 of 10"), l.text)
  ns.db.learn = false
  T.Eq(MI.Learning(ctx).status, "disabled")
  ns.db.learn = true
  ns.db.rotation = { [key] = { source = "measured", auto = true, fights = 12, rates = {}, strikes = {} } }
  sp.profiles.single.fights = 12
  T.Eq(MI.Learning(ctx).status, "learned")
  ns.db.rotation[key].auto = nil
  T.Eq(MI.Learning(ctx).status, "measured", "/eqn measure's own")
  ns.db = saved
  -- the rotation's source class
  T.Eq((MI.RotationSource({ source = "measured", auto = true, fights = 12 })), "Learned")
  T.Eq((MI.RotationSource({ source = "measured" })), "Measured")
  T.Eq((MI.RotationSource({ source = "logs", players = 30 })), "Warcraft Logs")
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

-- M4: survivability
T.Test("MB M4: effective health, its defenses and what each defensive stat adds (level 42 Shaman)", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  local before = Dump(ctx)
  local sv = MI.Snapshot(ctx).survival
  T.Eq(Dump(ctx), before, "context unchanged")
  T.Eq(sv.state, "ok"); T.Eq(sv.value, ctx.base.ehp, "EHP = the evaluator's")
  local i = sv.info
  T.Near(sv.value, sv.health / i.taken, 1e-9, "health / share taken")
  T.Near(i.taken, (1 - i.magicShare) * i.melee + i.magicShare * i.spell, 1e-12, "melee and spells, by the magic share")
  T.Eq(i.magicShare, ns.SurvivalModel.MAGIC_SHARE, "below 60: the leveling share, no raid's")
  T.Ok(sv.leveling, "leveling")
  local parts = 0
  for _, sc in pairs(i.schools) do parts = parts + sc.part; T.Near(sc.part, 0.2, 1e-12, "schools split evenly while leveling") end
  T.Near(parts, 1, 1e-12)
  local t = i.table
  T.Near(t.miss + t.dodge + t.parry + t.block + t.crit + t.crush + t.hit, 100, 1e-9, "the attack table adds up to 100%")
  T.Eq(i.attacker, ctx.state.level + 3)
  local by = {}
  for _, imp in ipairs(sv.impacts) do by[imp.key] = imp; OUT(string.format("    %s: %s%s", imp.label, imp.state,
    imp.state == "ok" and string.format(" %+.1f EHP (%+.2f%%)", imp.diff, imp.pct) or (" - " .. tostring(imp.why)))) end
  -- Stamina: health only (the share taken doesn't move): + health gained / share taken
  local st = by.STA
  st.before = sv.before
  T.Near(st.after.health - st.before.health, 10 * ctx.state.slope.hpPerSTA, 1e-9, "10 Stamina's health: the sheet's per point")
  T.Near(st.after.taken, st.before.taken, 1e-12, "Stamina doesn't change the share")
  T.Near(st.diff, (st.after.health - st.before.health) / st.before.taken, 1e-6)
  T.Near(st.pct, st.diff / sv.value * 100, 1e-9)
  -- each one: the survival model on Apply's copy, exactly
  for _, d in ipairs(MI.DEFENSIVE) do
    local imp = by[d.key]
    if imp.state == "ok" then
      local want = ns.SurvivalModel.EHP(ns.StatEngine.Apply(ctx.state, d.delta, ctx.talents), ctx)
      T.Eq(imp.ehp, want, d.key .. ": SurvivalModel.EHP on the changed stats")
      T.Ok(imp.diff >= 0, d.key .. ": more defense never lowers EHP")
    else
      T.Ok(imp.why and imp.ehp == nil, d.key .. ": says why, no number")
    end
  end
  T.Ok(by.ARMOR.after.armorReduction > sv.before.armorReduction, "armor cuts more")
  T.Ok(by.RES_FIRE.after.schools.RES_FIRE.taken < sv.before.schools.RES_FIRE.taken, "fire resistance: less fire taken")
  T.Near(by.RES_FIRE.after.melee, sv.before.melee, 1e-12, "resistance doesn't touch melee")
  T.Ok(by.DEFENSE.after.table.miss > sv.before.table.miss, "defense: more misses")
  -- with a shield: block and block value count
  local st2 = MI.Copy(ctx.state)
  st2.hasShield, st2.block, st2.blockValue = true, 5, 30
  local e2, i2 = ns.SurvivalModel.EHP(st2, ctx)
  local fake = setmetatable({ state = st2 }, { __index = ctx })
  local sh = MI.Survival(fake, { ehp = e2, ehpInfo = i2 })
  local sb = {}
  for _, imp in ipairs(sh.impacts) do sb[imp.key] = imp end
  T.Eq(sb.BLOCK.state, "ok"); T.Ok(sb.BLOCK.diff > 0, "block chance adds")
  T.Eq(sb.BLOCK_VALUE.state, "ok"); T.Ok(sb.BLOCK_VALUE.after.blockedTaken < sh.before.blockedTaken, "block value: a blocked hit does less")
  T.Ok(sh.before.table.block > 0, "blocks on the table")
  OUT(string.format("    with a shield: +1%% block %+.1f EHP, +10 block value %+.1f EHP", sb.BLOCK.diff, sb.BLOCK_VALUE.diff))
  -- no shield: block N/A; no parry on the sheet: parry N/A
  if not ctx.state.hasShield then T.Eq(by.BLOCK.state, "na"); T.Eq(by.BLOCK_VALUE.state, "na") end
  if (ctx.state.parry or 0) <= 0 then T.Eq(by.PARRY.state, "na") end
  -- copies
  st.after.table.hit = -1
  T.Ok(ctx.base.ehpInfo.table.hit >= 0, "a copy")
  -- no EHP: unknown, with why, no impacts made up
  local none = MI.Survival(ctx, { why = { ehp = "no health on the sheet" } })
  T.Eq(none.state, "unknown"); T.Eq(none.value, nil); T.Eq(none.impacts, nil)
end)

T.Test("MB M4: every class and spec: survivability's numbers, with a shield and parry where there are", function()
  local n, shield, parry = 0, 0, 0
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local ctx = Ev.Context(MakeClassProfile(ns, class, tree), { targetOffset = 3, maxLevel = 60 })
      local before = Dump(ctx)
      local sv = MI.Snapshot(ctx).survival
      local what = class .. " " .. tree
      T.Eq(Dump(ctx), before, what .. ": context unchanged")
      if ctx.base.ehp then
        T.Eq(sv.value, ctx.base.ehp, what)
        for _, imp in ipairs(sv.impacts) do
          if imp.state == "ok" then
            T.Ok(imp.diff >= -1e-9, what .. " " .. imp.key .. " never lowers EHP")
            if imp.key == "BLOCK_VALUE" then shield = shield + 1 end
            if imp.key == "PARRY" then parry = parry + 1 end
          end
        end
        n = n + 1
      else
        T.Eq(sv.state, "unknown", what)
      end
    end
  end
  OUT(string.format("    %d specs; block value counted for %d (a shield), parry for %d", n, shield, parry))
end)

T.Test("MB M4: at the level cap with a raid chosen: the raid's magic share and schools, said", function()
  local ctx = Ev.Context(MakeClassProfile(ns, "WARRIOR", "Protection"), { targetOffset = 3, maxLevel = 60, magicShare = 0.3,
    magicSchools = { RES_FIRE = 3, RES_SHADOW = 1 }, bossSwing = 2000 })
  local sv = MI.Snapshot(ctx).survival
  T.Eq(sv.info.magicShare, 0.3); T.Ok(not sv.leveling)
  T.Near(sv.info.schools.RES_FIRE.part, 0.75, 1e-12); T.Near(sv.info.schools.RES_SHADOW.part, 0.25, 1e-12)
  T.Eq(sv.info.schools.RES_NATURE, nil, "a school the raid doesn't use: not in it")
  T.Eq(sv.info.swingRaw, 2000, "the raid's boss swing")
  local nat
  for _, imp in ipairs(sv.impacts) do if imp.key == "RES_NATURE" then nat = imp end end
  T.Near(nat.diff, 0, 1e-9, "nature resistance: worth nothing against this raid")
end)

T.Test("MB M5: stat weights are Performance on StatEngine.Apply's copy; changing nothing (level 42 Shaman)", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  local before = { Dump(ctx), Dump(ctx.profile), Dump(ns.db) }
  local w = MI.Weights(ctx, 10)
  T.Eq(Dump(ctx), before[1], "context unchanged"); T.Eq(Dump(ctx.profile), before[2], "profile unchanged")
  T.Eq(Dump(ns.db), before[3], "saved data unchanged")
  T.Eq(w.step, 10); T.Eq(w.main, Ev.MainMetric(ctx)); T.Eq(#w.rows, #Ev.WEIGHT_STATS, "a row a stat")
  local old = Ev.Weights(ctx, 10)
  local known, unknown = 0, 0
  for _, r in ipairs(w.rows) do
    local s2 = ns.StatEngine.Apply(ctx.state, { [r.key] = 10 }, ctx.talents)
    local p = Ev.Performance(s2, ctx)
    local missing
    for _, cr in ipairs(ns.StatDefs.RATINGS[r.key] or {}) do if not ctx.state.rating[cr] then missing = true end end
    T.Eq(r.unknown ~= nil, missing == true, r.key .. ": unknown exactly when a rating conversion wasn't read")
    for _, m in ipairs({ "dps", "hps", "tps", "ehp" }) do
      local x = r.metrics[m]
      if r.unknown then T.Eq(x.state, "unknown", r.key .. " " .. m .. ": unknown, never 0")
      elseif type(ctx.base[m]) ~= "number" then T.Eq(x.state, "na", r.key .. " " .. m)
      else
        T.Eq(x.state, "ok", r.key .. " " .. m)
        T.Eq(x.before, ctx.base[m]); T.Near(x.after, p[m], 1e-9, r.key .. " " .. m .. " = Performance after Apply")
        T.Near(x.diff, p[m] - ctx.base[m], 1e-9); T.Near(x.perPoint, x.diff / 10, 1e-12, "a point")
        if ctx.base[m] ~= 0 then T.Near(x.pct, x.diff / ctx.base[m] * 100, 1e-9) end
        -- the same as the weights the verdicts use (Evaluator.Weights: % a point)
        if old[r.key][m] then T.Near(x.pct / 10, old[r.key][m], 1e-9, r.key .. " " .. m .. " = Evaluator.Weights") end
      end
    end
    if r.unknown then unknown = unknown + 1 else known = known + 1 end
  end
  T.Ok(known > 5 and unknown > 0, string.format("known %d, unknown %d (hit rating isn't read on the fixture)", known, unknown))
  -- sorted by the main number's %, largest first; not-known last
  local main, last = w.main, math.huge
  for _, r in ipairs(w.rows) do
    local x = r.metrics[main]
    local v = x.state == "ok" and (x.pct or 0) or -math.huge
    T.Ok(v <= last, "sorted: " .. r.key); last = v
  end
  -- what a stat turns into: Stamina into health, by the character's health a point
  local by = {}
  for _, r in ipairs(w.rows) do by[r.key] = r end
  local hp
  for _, c in ipairs(by.STA.converts) do if c.what == "health" then hp = c end end
  T.Ok(hp, "Stamina: health")
  T.Near(hp.after - hp.before, MI.Snapshot(ctx).survival.hpPerSTA * 10, 1e-6, "health a point of Stamina, x10")
  T.Eq(by.RES_NATURE.metrics.dps.diff, 0, "nature resistance: no damage")
  T.Ok(by.RES_NATURE.converts[1].what == "nature resistance")
  -- weights for another step: the same path, scaled (marginal: not exactly x2 for all)
  local w20 = MI.Weights(ctx, 20)
  for _, r in ipairs(w20.rows) do
    local x = r.metrics.dps
    if x.state == "ok" then T.Near(x.perPoint, x.diff / 20, 1e-12) end
  end
  T.Eq(Dump(ctx), before[1], "still unchanged after two steps")
end)

T.Test("MB M5: how your stats connect: 1 point of each, by Apply alone", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  local before = Dump(ctx)
  local cs = MI.Connections(ctx)
  T.Eq(Dump(ctx), before, "context unchanged")
  T.Eq(#cs, #MI.CONNECT)
  local by = {}
  for _, c in ipairs(cs) do by[c.key] = c end
  local function get(c, what) for _, x in ipairs(c.converts or {}) do if x.what == what then return x.after - x.before end end end
  T.Near(get(by.STA, "health"), MI.Snapshot(ctx).survival.hpPerSTA, 1e-9, "1 Stamina = health a point")
  T.Near(get(by.STR, "attack power") or 0, ctx.state.slope.apPerSTR, 1e-9, "1 Strength = the sheet's AP a point")
  T.Near(get(by.CRIT_RATING, "melee crit"), ctx.state.rating.CR_CRIT_MELEE, 1e-12, "1 crit rating = Blizzard's % a point")
  T.Ok(by.HIT_RATING.unknown and not by.HIT_RATING.converts, "hit rating: not read, so not known (not 0)")
end)

T.Test("MB M5: weights in every class and spec; no errors, no changes", function()
  local n = 0
  for class, specs in pairs(FOREVER_SPECS) do
    for _, spec in ipairs(specs) do
      local ctx = Ev.Context(MakeClassProfile(ns, class, spec), { targetOffset = 3, maxLevel = 60 })
      local before = Dump(ctx)
      local ok, w = pcall(MI.Weights, ctx, 10)
      T.Ok(ok, class .. " " .. spec .. ": " .. tostring(w))
      if ok then
        T.Eq(#w.rows, #Ev.WEIGHT_STATS)
        for _, r in ipairs(w.rows) do
          for m, x in pairs(r.metrics) do
            if x.state == "ok" then T.Ok(x.diff == x.diff and x.after == x.after, class .. " " .. r.key .. " " .. m .. ": a number") end
          end
        end
        n = n + 1
      end
      T.Eq(Dump(ctx), before, class .. " " .. spec .. ": unchanged")
    end
  end
  OUT(string.format("    %d specs", n))
end)

T.Test("MB M5: GetWeights keeps one table per context and step", function()
  MOCK.Reset()
  local ns2 = LoadAddon()
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  local M = ns2.ModelInspector
  local a = M.GetWeights(10)
  T.Ok(a, "weights")
  local n = M.weightBuilds
  T.Eq(M.GetWeights(10), a, "the same table"); T.Eq(M.weightBuilds, n, "not worked out again")
  local b = M.GetWeights(5)
  T.Ok(b ~= a and b.step == 5); T.Eq(M.weightBuilds, n + 1)
  ns2.evalContext = nil
  local c = M.GetWeights(10)
  T.Ok(c ~= a, "a new context: worked out again"); T.Eq(M.weightBuilds, n + 2)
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

T.Test("5.7.0: your build next to logged raiders': common talents you lack or have fewer ranks of, and enchants", function()
  local p = MakeClassProfile(ns, "PALADIN", "Retribution")
  local key = Ev.RotationKey(p)
  local b = ns.BUILDS[key]
  T.Ok(b and #b.talents >= 2, "Forever's logs have Retribution paladins")
  -- your talents: the first common one at its rank, one with ranks to spare a rank short
  local first, short = b.talents[1], nil
  for i = 2, #b.talents do if b.talents[i][3] > 1 then short = b.talents[i] break end end
  T.Ok(short, "a common talent with more than one rank")
  p.talents.nodes = { { nodeID = first[1], rank = first[3] }, { nodeID = short[1], rank = short[3] - 1 } }
  -- your enchants: the common one on one slot, none on another, a different one on a third
  local slots = {}
  for s in pairs(b.enchants) do slots[#slots + 1] = s end
  table.sort(slots)
  T.Ok(#slots >= 3, "enchants on at least three slots")
  local E = p.equipment.slots
  for i, s in ipairs({ slots[1], slots[2], slots[3] }) do
    E[s] = E[s] or { itemID = 1, name = "Test", loaded = true, stats = {} }
    E[s].empty = nil
    E[s].enchantID = (i == 1 and b.enchants[s][1]) or (i == 3 and 1 or nil)
    E[s].enchantText = i == 3 and "Something else" or nil
  end
  local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
  local before = ns.Database.Copy(p)
  local m = MI.Build(ctx)
  T.Eq(m.key, key); T.Eq(m.players, b.players); T.Eq(m.common, #b.talents); T.Eq(m.tank, false)
  T.Eq(m.have, 1, "the first one")
  T.Eq(#m.lower, 1, "a rank short"); T.Eq(m.lower[1].name, short[2]); T.Eq(m.lower[1].mine, short[3] - 1)
  T.Eq(m.have + #m.lower + #m.missing, m.common, "every common talent counted once")
  local by = {}
  for _, e in ipairs(m.enchants) do by[e.slot] = e end
  T.Ok(by[slots[1]].same, "yours too"); T.Ok(by[slots[2]].none, "you have none")
  T.Ok(not by[slots[3]].same and not by[slots[3]].none and by[slots[3]].mineText == "Something else", "yours: another")
  T.Eq(Dump(p), Dump(before), "reading it changes nothing")
  -- a tank's build is the tanks'
  local pt = MakeClassProfile(ns, "WARRIOR", "Protection")
  local ct = Ev.Context(pt, { targetOffset = 3, maxLevel = 60 })
  if ct.tank and ns.BUILDS["WARRIOR:Protection:tank"] then
    local mt = MI.Build(ct)
    T.Eq(mt.tank, true); T.Eq(mt.players, ns.BUILDS["WARRIOR:Protection:tank"].players)
  end
  -- a spec with no logged raiders: said, not made up
  local saved = ns.BUILDS[key]
  ns.BUILDS[key] = nil
  T.Eq(MI.Build(ctx).none, true)
  ns.BUILDS[key] = saved
  T.Ok(MI.Snapshot(ctx).build, "in the snapshot")
end)

T.Test("5.7.1: the hit cap: melee 8% vs a boss (dual wielders too; 6.0.4, was 9), spells 17% (6.0.3), ranged by skill; an item's hit moves it", function()
  local H = Ev.HitCap
  local m = H({ melee = true, offset = 3 }, { level = 60, weaponSkill = 300, hit = 6 })
  T.Eq(m.kind, "melee"); T.Eq(m.cap, 8); T.Eq(m.need, 2); T.Eq(m.white, nil)
  local dw = H({ melee = true, offset = 3 }, { level = 60, weaponSkill = 300, hit = 9, oh = { dps = 40, speed = 2 } })
  T.Eq(dw.cap, 8, "dual wielding: the cap is still 8%"); T.Eq(dw.need, 0); T.Eq(dw.white, 27)
  T.Near(H({ melee = true, offset = 3 }, { level = 60, weaponSkill = 305, hit = 0 }).cap, 7.8, 1e-9, "weapon skill +5: 0.2% less")
  T.Eq(H({ melee = true, offset = 0 }, { level = 30, weaponSkill = 150, hit = 1 }).need, 4, "an enemy of your level: 5%")
  local s = H({ offset = 3 }, { level = 60, spellHit = 3 })
  T.Eq(s.kind, "spell"); T.Eq(s.cap, 17); T.Eq(s.need, 14)   -- (6.0.3: 17%, Forever's character sheet; was 16)
  local r = H({ ranged = true, offset = 3 }, { level = 60, rangedHit = 10 })
  T.Eq(r.kind, "ranged"); T.Eq(r.need, 0); T.Eq(r.over, 2)
  T.Eq(H({ healer = true, offset = 3 }, { level = 60 }), nil, "heals don't miss")
  T.Eq(H({ healer = true, tank = true, melee = true, offset = 3 }, { level = 60, weaponSkill = 300, hit = 0 }).kind, "melee", "a tank: melee")
  -- the sentences
  local t = Ev.HitCapText(m)
  OUT("    " .. t)
  T.Ok(t:find("you have 6% melee hit; you stop missing an enemy 3 levels above you at 8%: you need 2% more.", 1, true), t)
  T.Ok(Ev.HitCapText(r):find("at the cap (8% vs an enemy 3 levels above you): more hit is worth nothing (2% over)", 1, true))
  local tdw = Ev.HitCapText(dw)
  OUT("    " .. tdw)
  T.Ok(tdw:find("at the cap (8%", 1, true) and tdw:find("only lowers your auto attacks' misses", 1, true), "dual wield: 8%, and why hit still counts")
  T.Ok(not tdw:find("worth nothing", 1, true))
  T.Ok(not Ev.HitCapText(s):find("always miss", 1, true), "6.0.3: no 1% floor")
  T.Eq(s.cap, 17, "spell hit cap vs a boss: 17% (Forever's character sheet)")
  T.Ok(Ev.HitCapText(nil):find("heals can't miss", 1, true))
  T.Eq(Ev.HitPct(2.5), "2.5"); T.Eq(Ev.HitPct(3), "3")
  -- an item with +2% hit: the comparison's own hit cap
  local p = MakeClassProfile(ns, "ROGUE", "Combat")
  local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
  local base = H(ctx)
  local opt = Ev.Evaluate(ctx, { [1] = { itemID = 99, name = "Hit Helm", link = "x", loaded = true, equipLoc = "INVTYPE_HEAD", stats = {}, extraStats = { HIT_PCT = 2 } } }, "Head")
  T.Ok(opt.hitCap, "the option has its hit cap")
  T.Near(opt.hitCap.have - base.have, 2, 1e-6, "+2% hit")
  T.Near(opt.hitCap.need, math.max(0, base.need - 2), 1e-6)
  T.Ok(MI.Snapshot(ctx).hitCap.cap == base.cap, "Model Breakdown's snapshot has it")
end)

T.Test("5.7.1: enchants: read from their line; an item's own enchant is weighed as it is, yours as the other choice", function()
  local IT = ns.ItemText
  local function S(t) local s = IT.EnchantStats(t); if not s then return "nil" end local k = {} for a, b in pairs(s) do k[#k + 1] = a .. "=" .. b end table.sort(k) return table.concat(k, ",") end
  T.Eq(S("Stamina +20/Hit +1%/Healing and Spell Damage +12"), "HEAL=12,HIT_PCT=1,SP=12,STA=20")
  T.Eq(S("+3% Hit"), "HIT_PCT=3"); T.Eq(S("Hit +2%"), "HIT_PCT=2"); T.Eq(S("Enchanted: +7 Stamina"), "STA=7")
  T.Eq(S("Healing and Spell Damage +18/Spell Hit +1%"), "HEAL=18,SP=18,SPELLHIT_PCT=1")
  T.Eq(S("Ranged Attack Power +24/Stamina +10/Hit +1%"), "HIT_PCT=1,RAP=24,STA=10")
  T.Eq(S("Poultry Precision Scope (+3% Hit)"), "HIT_PCT=3", "a scope's hit")
  T.Eq(S("Scope (+7 Damage)"), "nil", "a scope's damage: its ranged weapon's, not counted")
  T.Eq(S("Crusader"), "nil", "a proc: not counted"); T.Eq(S("Minor Speed"), "", "run speed: nothing")
  T.Eq(S("Stamina +16 and Armor +100"), "ARMOR=100,STA=16"); T.Eq(S("Healing +31 and 5 mana per 5 sec."), "HEAL=31,MP5=5")
  T.Eq(S("Fire Damage +20"), "SP_FIRE=20"); T.Eq(S("Stamina +20/Defense +7/Block Chance +2%"), "BLOCK_PCT=2,DEFENSE_SKILL=7,STA=20")
  -- comparisons
  local p = MakeClassProfile(ns, "ROGUE", "Combat")
  p.equipment.slots[1] = { slot = 1, slotName = "Head", itemID = 50, name = "Old Helm", link = "old", loaded = true,
    equipLoc = "INVTYPE_HEAD", stats = {}, enchantID = 1, enchantText = "Stamina +10" }
  local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
  local function helm(ench) return { itemID = 51, name = "New Helm", link = "new" .. tostring(ench), loaded = true, equipLoc = "INVTYPE_HEAD", stats = {}, enchantText = ench } end
  local same = Ev.Compare(ctx, helm("Stamina +10")).best
  T.Ok(same.enchant and same.enchant.same, "the same enchant")
  T.Ok(same.enchant.bare and same.enchant.bare.delta.STA == -10, "the item bare: your Stamina out")
  local none = Ev.Compare(ctx, helm(nil)).best
  T.Ok(none.enchant and not none.enchant.same and none.enchant.yours == "Stamina +10", "none on it: yours goes on it")
  T.Eq(none.delta.STA, nil, "yours stays: no Stamina lost")
  local other = Ev.Compare(ctx, helm("Hit +2%")).best
  T.Eq(other.enchant.own, "Hit +2%"); T.Eq(other.enchant.yours, "Stamina +10")
  T.Eq(other.delta.HIT_PCT, 2, "its hit in"); T.Eq(other.delta.STA, -10, "your Stamina out")
  T.Ok(other.enchant.alt and other.enchant.alt.delta.HIT_PCT == nil, "the other choice: with yours")
  T.Ok(other.enchant.bare and other.enchant.bare.delta.HIT_PCT == nil and other.enchant.bare.delta.STA == -10, "bare: neither")
  T.Near(other.hitCap.have - Ev.HitCap(ctx).have, 2, 1e-6, "the hit cap line sees its enchant")
  local proc = Ev.Compare(ctx, helm("Crusader")).best
  T.Eq(proc.enchant.uncounted, "Crusader", "a proc enchant: said, not weighed")
end)
