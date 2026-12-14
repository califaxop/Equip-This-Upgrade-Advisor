-- Equip This! 5.5.0, Model Breakdown milestone 6: What-If. Scenarios are worked out on copies, by the
-- same path as the stat weights and verdicts, and nothing of yours changes; the recommendation
-- follows your build's weighing.
MOCK.Reset()
local ns = LoadAddon()
local P, Ev, WI, MI = ns.CharacterProfile, ns.Evaluator, ns.WhatIf, ns.ModelInspector
ns.db = ns.db or { learn = true }

local function fixture()
  local p = ns.Database.Copy(FIXTURE_SHAMAN42)
  for _, n in ipairs(p.talents.nodes) do n.groupIDs = n.groupIDs or { n.groupID } end
  P.AssignTrees(p.talents); P.SumTreePoints(p.talents)
  p.calc = p.calc or {}
  return p
end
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

T.Test("MB M6: scenarios: create, rename, copy, reset, delete, switch; saved data checked", function()
  local st = WI.Store(nil)
  T.Eq(#st.list, 1, "one to start"); T.Eq(WI.Current(st).name, "What-If 1")
  T.Ok(WI.SetChange(st, nil, "STR", 20)); T.Ok(WI.AddChange(st, nil, "STR", 5))
  T.Eq(WI.Current(st).changes.STR, 25)
  T.Ok(not WI.SetChange(st, nil, "NOT_A_STAT", 5), "only the weights' stats")
  WI.SetChange(st, nil, "AGI", 5000); T.Eq(WI.Current(st).changes.AGI, WI.MAX_CHANGE, "kept within the limit")
  WI.SetChange(st, nil, "AGI", 2.6); T.Eq(WI.Current(st).changes.AGI, 3, "whole points")
  WI.SetChange(st, nil, "AGI", 0); T.Eq(WI.Current(st).changes.AGI, nil, "0 removes it")
  T.Ok(WI.Rename(st, nil, "  Crit build  ")); T.Eq(WI.Current(st).name, "Crit build")
  T.Ok(not WI.Rename(st, nil, "   "), "no empty name"); T.Eq(WI.Current(st).name, "Crit build")
  WI.Rename(st, nil, string.rep("x", 40)); T.Eq(#WI.Current(st).name, WI.NAME_LEN)
  WI.Rename(st, nil, "Crit build")
  local first = WI.Current(st).id
  local copy = WI.Duplicate(st)
  T.Eq(copy.name, "Crit build copy"); T.Eq(copy.changes.STR, 25); T.Eq(WI.Current(st).id, copy.id, "the copy is current")
  copy.changes.STR = 1
  T.Eq(st.list[1].changes.STR, 25, "a copy: its own changes")
  local new = WI.Create(st)
  T.Eq(next(new.changes), nil, "new: empty"); T.Eq(new.name, "What-If 3")
  T.Ok(WI.Switch(st, first)); T.Eq(WI.Current(st).id, first)
  T.Ok(not WI.Switch(st, 999), "no such scenario")
  WI.Reset(st); T.Eq(next(WI.Current(st).changes), nil, "reset: changes cleared"); T.Eq(#st.list, 3, "and kept")
  WI.Delete(st); T.Eq(#st.list, 2); T.Ok(WI.Current(st).id ~= first, "another one current")
  for _ = 1, 20 do WI.Create(st) end
  T.Eq(#st.list, WI.MAX_SCENARIOS, "at most 8")
  T.Eq(select(2, WI.Create(st)), "at most 8 scenarios")
  while #st.list > 1 do WI.Delete(st) end
  WI.SetChange(st, nil, "STA", 10); WI.Delete(st)
  T.Eq(#st.list, 1, "the last one stays"); T.Eq(next(WI.Current(st).changes), nil, "cleared")
  -- from saved data: bad entries left out
  local loaded = WI.Store({ current = 2, list = { { id = 1, name = "A", changes = { STR = 10, BOGUS = 3, AGI = "x", STA = 0 } },
    { id = 2, name = "", changes = { SP = 9999 } }, "junk" } })
  T.Eq(#loaded.list, 2); T.Eq(loaded.list[1].changes.STR, 10); T.Eq(loaded.list[1].changes.BOGUS, nil); T.Eq(loaded.list[1].changes.AGI, nil)
  T.Eq(loaded.list[2].name, "What-If 2", "an empty name: a default"); T.Eq(loaded.list[2].changes.SP, WI.MAX_CHANGE)
  T.Eq(WI.Current(loaded).id, loaded.list[2].id, "the saved current one")
  T.Eq(#WI.Store("nonsense").list, 1)
end)

T.Test("MB M6: a scenario is Performance on Apply's copy; nothing of yours changes (level 42 Shaman)", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  ns.db.fightLog = ns.db.fightLog or {}
  local before = { Dump(ctx), Dump(ctx.profile), Dump(ns.db), Dump(ns.Cache.stats and ns.Cache.stats() or {}) }
  local changes = { STR = 20, CRIT_RATING = 14, STA = 10, ARMOR = 100 }
  local r = WI.Evaluate(ctx, changes)
  T.Eq(Dump(ctx), before[1], "context"); T.Eq(Dump(ctx.profile), before[2], "profile"); T.Eq(Dump(ns.db), before[3], "saved data")
  T.Eq(Dump(ns.Cache.stats and ns.Cache.stats() or {}), before[4], "evaluation cache")
  local p = Ev.Performance(ns.StatEngine.Apply(ctx.state, changes, ctx.talents), ctx)
  for _, m in ipairs(WI.METRICS) do
    local x = r.metrics[m]
    if type(ctx.base[m]) == "number" then
      T.Eq(x.state, "ok", m); T.Eq(x.before, ctx.base[m]); T.Near(x.after, p[m], 1e-9, m .. " = Performance after Apply")
      if ctx.base[m] ~= 0 then T.Near(x.pct, (p[m] / ctx.base[m] - 1) * 100, 1e-9) end
    end
  end
  -- the same as the gear verdicts' numbers for the same stats (Evaluate's % and score)
  T.Near(r.score, Ev.Score(ctx, { dps = r.metrics.dps.pct, ehp = r.metrics.ehp.pct, hps = r.metrics.hps.pct, tps = r.metrics.tps.pct }), 1e-12)
  -- each change alone, and the parts of what moved
  T.Eq(#r.alone, 4, "each change on its own")
  local sum = 0
  for _, a in ipairs(r.alone) do
    local _, p1 = Ev.StatChange(ctx, { [a.key] = a.amount })
    T.Near(a.metrics.dps.after, p1.dps, 1e-9, a.key .. " alone")
  end
  for _, x in ipairs(r.parts.dps) do sum = sum + x.diff end
  T.Near(sum, r.metrics.dps.diff, 0.01 * #r.parts.dps + 1e-6, "the abilities' changes add up to the DPS change")
  T.Ok(r.survival and r.survival.healthAfter > r.survival.healthBefore, "health up with Stamina")
  T.Ok(#r.converts > 0)
  -- no changes: the same as you
  local e = WI.Evaluate(ctx, {})
  T.Ok(e.empty); T.Eq(e.metrics.dps.diff, 0); T.Eq(e.metrics.ehp.diff, 0)
  -- a stat can't go below 0: cut to what you have, and said
  local c = WI.Evaluate(ctx, { STR = -100000 })
  T.Eq(c.changes.STR, -math.floor(ctx.state.STR)); T.Eq(c.cut.STR, -100000)
  -- a rating whose conversion wasn't read: said, not a silent 0
  local u = WI.Evaluate(ctx, { HIT_RATING = 10 })
  T.Eq(u.unknown[1], "HIT_RATING")
  T.Eq(Dump(ctx), before[1], "still unchanged")
end)

T.Test("MB M6: recommended stats: the stat weights' path, ranked by your build's weighing (and one tried)", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  ctx.mix = 0.25
  local before = Dump(ctx)
  local rec = WI.Recommend(ctx, {}, 10)
  T.Eq(Dump(ctx), before, "context unchanged")
  T.Ok(not rec.onScenario)
  local w = MI.Weights(ctx, 10)
  local byW = {}
  for _, r in ipairs(w.rows) do byW[r.key] = r end
  for _, r in ipairs(rec.rows) do
    if not r.unknown then
      for _, m in ipairs(WI.METRICS) do
        local x = byW[r.key].metrics[m]
        if x.state == "ok" and x.pct then T.Near(r.perPoint[m], x.pct / 10, 1e-9, r.key .. " " .. m .. " = the stat weights'") end
      end
    else T.Ok(byW[r.key].unknown, r.key .. ": unknown in both") end
  end
  local main = Ev.MainMetric(ctx)
  local function check(ranked, t)
    local last = math.huge
    for _, r in ipairs(ranked) do
      if r.score then
        T.Near(r.score, (1 - t) * (r.perPoint[main] or 0) + t * (r.perPoint.ehp or 0), 1e-12, r.key .. " score at " .. t)
        T.Ok(r.score <= last, "best first"); last = r.score
      end
    end
  end
  local mine = WI.Rank(ctx, rec)
  check(mine, 0.25)
  local tank = WI.Rank(ctx, rec, 1)
  check(tank, 1)
  T.Eq(tank[1].key == "STA" or tank[1].key == "AGI" or tank[1].key == "DEFENSE_RATING" or tank[1].key == "ARMOR" or tank[1].key == "DODGE_RATING", true,
    "all survivability: a defensive stat first (" .. tank[1].key .. ")")
  local dmg = WI.Rank(ctx, rec, 0)
  check(dmg, 0)
  T.Ok(dmg[1].key ~= "STA", "all damage: not Stamina first")
  T.Eq(ctx.mix, 0.25, "trying a weighing doesn't change the build's")
  OUT("    mine (25% survivability): " .. mine[1].key .. ", " .. mine[2].key .. ", " .. mine[3].key)
  -- on top of a scenario: from the scenario's stats
  local onSc = WI.Recommend(ctx, { STR = 50 }, 10)
  T.Ok(onSc.onScenario)
  local s2 = ns.StatEngine.Apply(ctx.state, { STR = 50 }, ctx.talents)
  local p2 = Ev.Performance(s2, ctx)
  local p3 = Ev.Performance(ns.StatEngine.Apply(s2, { AGI = 10 }, ctx.talents), ctx)
  for _, r in ipairs(onSc.rows) do if r.key == "AGI" then T.Near(r.perPoint.dps, (p3.dps / p2.dps - 1) * 10, 1e-9, "Agility on top of +50 Strength") end end
  T.Eq(Dump(ctx), before, "still unchanged")
end)

T.Test("MB M6: every class and spec: scenarios and recommendations work, nothing changes", function()
  local n = 0
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local ctx = Ev.Context(MakeClassProfile(ns, class, tree), { targetOffset = 3, maxLevel = 60 })
      local before = Dump(ctx)
      local ok, r = pcall(WI.Evaluate, ctx, { STR = 10, AGI = 10, STA = 10, INT = 10, SP = 10, HEAL = 10, AP = 20, ARMOR = 50, CRIT_RATING = 7 })
      T.Ok(ok, class .. " " .. tree .. ": " .. tostring(r))
      local ok2, rec = pcall(WI.Recommend, ctx, { STA = 10 }, 10)
      T.Ok(ok2, class .. " " .. tree .. " recommend: " .. tostring(rec))
      if ok and ok2 then
        for _, m in ipairs(WI.METRICS) do
          local x = r.metrics[m]
          if x.state == "ok" then T.Ok(x.after == x.after and x.after >= 0, class .. " " .. m) end
        end
        T.Ok(#WI.Rank(ctx, rec) == #Ev.WEIGHT_STATS)
        n = n + 1
      end
      T.Eq(Dump(ctx), before, class .. " " .. tree .. ": unchanged")
    end
  end
  OUT(string.format("    %d specs", n))
end)

T.Test("MB M6: its own cache, per context: by changes, and by changes and step", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  WI.Forget()
  local b0 = WI.builds
  local a = WI.Get(ctx, { STR = 10 })
  T.Eq(WI.Get(ctx, { STR = 10 }), a, "kept"); T.Eq(WI.builds, b0 + 1)
  local s0 = a.score
  T.Near(s0, Ev.Score(ctx, a.pcts), 1e-12, "your build's weighing")
  WI.Get(ctx, { STR = 10 }, 1)
  T.Near(a.score, a.pcts.ehp, 1e-12, "the score follows the weighing tried (all survivability)"); T.Eq(WI.builds, b0 + 1, "without working it out again")
  WI.Get(ctx, { STR = 20 }); T.Eq(WI.builds, b0 + 2)
  local r = WI.GetRecommend(ctx, {}, 10)
  T.Eq(WI.GetRecommend(ctx, {}, 10), r); T.Ok(WI.GetRecommend(ctx, {}, 5) ~= r)
  local ctx2 = Ev.Context(fixture(), { targetOffset = 3 })
  T.Ok(WI.Get(ctx2, { STR = 10 }) ~= a, "a new context: worked out again")
  T.Eq(WI.Get(nil, {}), nil, "no character: nothing made up")
end)
