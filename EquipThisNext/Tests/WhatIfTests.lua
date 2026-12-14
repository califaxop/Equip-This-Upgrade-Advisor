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

T.Test("MB M6: recommended stats: the stat weights ranked by your build's weighing (and one tried)", function()
  local ctx = Ev.Context(fixture(), { targetOffset = 3 })
  ctx.mix = 0.25
  local before = Dump(ctx)
  local w = MI.Weights(ctx, 10)
  local main = Ev.MainMetric(ctx)
  local function check(ranked, t)
    T.Eq(ranked.mix, t); T.Eq(ranked.step, 10)
    local last, best = math.huge, ranked.rows[1].score
    local byW = {}
    for _, r in ipairs(w.rows) do byW[r.key] = r end
    for _, r in ipairs(ranked.rows) do
      if r.unknown then
        T.Ok(byW[r.key].unknown and r.score == nil and r.tier == nil, r.key .. ": not known, not ranked")
      else
        local m, e = byW[r.key].metrics[main].pct or 0, byW[r.key].metrics.ehp.pct or 0
        T.Near(r.score, (1 - t) * m + t * e, 1e-12, r.key .. " score at " .. t .. " = the stat weights' %, weighed")
        T.Near(r.score, Ev.Score(setmetatable({ mix = t }, { __index = ctx }), { [main] = m, ehp = e }), 1e-12, "= Evaluator.Score")
        T.Ok(r.score <= last, "best first"); last = r.score
        if r.tier ~= "None" then
          T.Near(r.frac, r.score / best, 1e-12)
          T.Eq(r.tier, r.frac >= 2 / 3 and "Best" or (r.frac >= 1 / 3 and "Good" or "Some"), r.key .. " tier")
        end
      end
    end
    T.Eq(ranked.rows[1].tier, "Best")
  end
  local mine = MI.Rank(ctx, w)
  check(mine, 0.25)
  local tank = MI.Rank(ctx, w, 1)
  check(tank, 1)
  local k = tank.rows[1].key
  T.Ok(k == "STA" or k == "AGI" or k == "DEFENSE_RATING" or k == "ARMOR" or k == "DODGE_RATING", "all survivability: a defensive stat first (" .. k .. ")")
  local dmg = MI.Rank(ctx, w, 0)
  check(dmg, 0)
  T.Ok(dmg.rows[1].key ~= "STA", "all damage: not Stamina first")
  for _, r in ipairs(dmg.rows) do if r.key == "STA" then T.Eq(r.tier, "None", "Stamina adds no damage") end end
  T.Eq(ctx.mix, 0.25, "trying a weighing doesn't change the build's")
  T.Eq(Dump(ctx), before, "context unchanged")
  OUT("    yours (25% survivability): " .. mine.rows[1].key .. ", " .. mine.rows[2].key .. ", " .. mine.rows[3].key)
end)

T.Test("MB M6: every class and spec: scenarios and recommendations work, nothing changes", function()
  local n = 0
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local ctx = Ev.Context(MakeClassProfile(ns, class, tree), { targetOffset = 3, maxLevel = 60 })
      local before = Dump(ctx)
      local ok, r = pcall(WI.Evaluate, ctx, { STR = 10, AGI = 10, STA = 10, INT = 10, SP = 10, HEAL = 10, AP = 20, ARMOR = 50, CRIT_RATING = 7 })
      T.Ok(ok, class .. " " .. tree .. ": " .. tostring(r))
      local ok2, rec = pcall(function() return MI.Rank(ctx, MI.Weights(ctx, 10)) end)
      T.Ok(ok2, class .. " " .. tree .. " recommend: " .. tostring(rec))
      if ok and ok2 then
        for _, m in ipairs(WI.METRICS) do
          local x = r.metrics[m]
          if x.state == "ok" then T.Ok(x.after == x.after and x.after >= 0, class .. " " .. m) end
        end
        T.Ok(#rec.rows == #Ev.WEIGHT_STATS)
        n = n + 1
      end
      T.Eq(Dump(ctx), before, class .. " " .. tree .. ": unchanged")
    end
  end
  OUT(string.format("    %d specs", n))
end)

T.Test("MB M6: its own cache, per context, by changes", function()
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
  local ctx2 = Ev.Context(fixture(), { targetOffset = 3 })
  T.Ok(WI.Get(ctx2, { STR = 10 }) ~= a, "a new context: worked out again")
  T.Eq(WI.Get(nil, {}), nil, "no character: nothing made up")
end)

-- milestone 7: equipment in a scenario
local RING = "|cff1eff00|Hitem:9101::::::::42|h[Ring of Trying]|h|r"
local RING2 = "|cff1eff00|Hitem:9103::::::::42|h[Band of Trying]|h|r"
local LATER = "|cff1eff00|Hitem:9102::::::::42|h[Ring of Later]|h|r"
local AXE = "|cff0070dd|Hitem:1002::::::::42|h[Axe of Testing]|h|r"
local SHIELD = "|cff0070dd|Hitem:1011::::::::42|h[Shield of Bags]|h|r"
local function items()
  MOCK.ITEMS[9101] = { "Ring of Trying", "INVTYPE_FINGER", 4, 0, 3, 45, nil, { ITEM_MOD_STAMINA_SHORT = 10, ITEM_MOD_STRENGTH_SHORT = 8 } }
  MOCK.ITEMS[9103] = { "Band of Trying", "INVTYPE_FINGER", 4, 0, 3, 45, nil, { ITEM_MOD_AGILITY_SHORT = 4 } }
  MOCK.ITEMS[9102] = { "Ring of Later", "INVTYPE_FINGER", 4, 0, 3, 45, nil, { ITEM_MOD_STAMINA_SHORT = 1 } }
  MOCK.cached[9101], MOCK.cached[9103], MOCK.cached[9102] = true, true, nil
  MOCK.cached[1002], MOCK.cached[1011] = true, true
end

T.Test("MB M7: an item goes where its tooltip would put it; a second ring to the free slot; loading waits", function()
  items()
  local ctx = Ev.Context(fixture(), { targetOffset = 0 })
  local res = Ev.Compare(ctx, WI.Item(RING))
  local st = WI.Store(nil)
  local ok, pick = WI.Place(ctx, st, nil, RING)
  T.Ok(ok, tostring(pick)); T.Eq(pick.slot, res.best.slot, "the tooltip verdict's slot")
  local first = pick.slot
  local ok2, pick2 = WI.Place(ctx, st, nil, RING2)
  T.Ok(ok2); T.Eq(pick2.slot, first == 11 and 12 or 11, "the other ring slot, the scenario's first ring kept")
  T.Eq(WI.Current(st).items[first], RING)
  -- the item's data not in yet: asked for, and nothing changed
  local before = WI.Key({}, WI.Current(st).items)
  local ok3, why = WI.Place(ctx, st, nil, LATER)
  T.Ok(not ok3); T.Eq(why, "loading"); T.Ok((MOCK.requested[9102] or 0) > 0, "its data asked for")
  T.Eq(WI.Key({}, WI.Current(st).items), before, "nothing changed")
  T.Eq(select(2, WI.Place(ctx, st, nil, "not a link")), "that isn't an item")
  -- swap and remove
  T.Ok(WI.SwapSlot(st, nil, 11)); T.Eq(WI.Current(st).items[first == 11 and 12 or 11], RING, "swapped")
  T.Ok(not WI.SwapSlot(st, nil, 1), "only rings and trinkets")
  T.Ok(WI.RemoveItem(st, nil, 11)); T.Eq(WI.Current(st).items[11], nil)
  -- a two-hander the scenario put in gives back the off-hand when it's taken out
  WI.Current(st).items[16], WI.Current(st).items[17] = AXE, false
  WI.RemoveItem(st, nil, 16)
  T.Eq(WI.Current(st).items[16], nil); T.Eq(WI.Current(st).items[17], nil, "the off-hand back to yours")
end)

T.Test("MB M7: a scenario's equipment is the tooltips' own evaluation (and its % and score the verdict's)", function()
  items()
  local ctx = Ev.Context(fixture(), { targetOffset = 0 })
  local st = WI.Store(nil)
  local _, pick = WI.Place(ctx, st, nil, RING)
  local r = WI.Get(ctx, {}, nil, WI.Current(st).items)
  T.Eq(r.status, "ok"); T.Ok(not r.empty)
  for _, m in ipairs({ "dps", "ehp" }) do
    if pick[m] then T.Near(r.pcts[m], pick[m], 1e-6, m .. " %: the tooltip's") end
  end
  T.Near(r.score, Ev.Score(ctx, pick), 1e-6, "score: the verdict's")
  T.Near(WI.SlotVerdict(ctx, pick.slot, RING), Ev.Score(ctx, pick), 1e-9, "its own verdict in that slot")
  T.Eq(r.gear.added[1].link, RING); T.Ok(#r.gear.removed == 1, "the worn ring taken out")
  -- stat changes on top: the setup with both, and each alone
  local r2 = WI.Get(ctx, { STR = 20 }, nil, WI.Current(st).items)
  local opt = Ev.Evaluate(ctx, { [pick.slot] = WI.Item(RING, pick.slot) }, nil, nil, { STR = 20 })
  T.Near(r2.metrics.dps.after, opt.perf.dps, 1e-6, "Ev.Evaluate with the extra stats")
  T.Ok(r2.metrics.dps.after > r.metrics.dps.after, "Strength on top adds DPS")
  T.Ok(r2.gearAlone and r2.statsAlone, "each alone too")
  T.Near(r2.gearAlone.dps.after, r.metrics.dps.after, 1e-6)
  -- an item loading: not kept, asked again later
  local w = WI.Get(ctx, {}, nil, { [12] = LATER })
  T.Eq(w.status, "loading")
  MOCK.cached[9102] = true
  T.Eq(WI.Get(ctx, {}, nil, { [12] = LATER }).status, "ok", "worked out once its data is in")
  -- never a two-hander with something in the off-hand
  local g, status = WI.Gear(ctx, { [16] = AXE, [17] = SHIELD })
  T.Eq(g, nil); T.Eq(status, "unknown")
end)

T.Test("MB M7: the saved equipment is checked; nothing of yours changes; gear in your bags", function()
  items()
  local st = WI.Store({ list = { { id = 1, name = "x", changes = {}, items = { [11] = RING, [99] = RING, [12] = "junk", [13] = false, [5] = 3 } } }, current = 1 })
  local it = WI.Current(st).items
  T.Eq(it[11], RING); T.Eq(it[99], nil, "no such slot"); T.Eq(it[12], nil, "not a link"); T.Eq(it[13], false, "an emptied slot"); T.Eq(it[5], nil)
  local copy = WI.Duplicate(st)
  T.Eq(copy.items[11], RING); copy.items[11] = nil; T.Eq(st.list[1].items[11], RING, "a copy: its own items")
  WI.Reset(st, 1); T.Eq(next(st.list[1].items), nil, "reset: equipment cleared too")
  local p = fixture()
  p.bags = { WI.Item(RING), WI.Item(RING2) }
  local ctx = Ev.Context(p, { targetOffset = 0 })
  local before = Dump(ctx.profile) .. Dump(ctx.state) .. Dump(ctx.base)
  local bag = WI.BagGear(ctx)
  T.Eq(#bag, 2); T.Ok(bag[1].score >= bag[2].score, "best first")
  for _, b in ipairs(bag) do T.Near(b.score, Ev.Score(ctx, Ev.Compare(ctx, WI.Item(b.link)).best), 1e-9, b.name .. ": its tooltip verdict") end
  T.Eq(WI.BagGear(ctx), bag, "kept per context")
  WI.Get(ctx, { STA = 10 }, nil, { [11] = RING, [12] = RING2 })
  T.Eq(Dump(ctx.profile) .. Dump(ctx.state) .. Dump(ctx.base), before, "your character, state and numbers untouched")
end)

-- milestone 8: an item's verdict, step by step (Methodology)
T.Test("MB M8: an item's verdict read out from the tooltip's own comparison; nothing worked out anew", function()
  items()
  local ctx = Ev.Context(fixture(), { targetOffset = 0, mix = 0.25 })
  local item = WI.Item(RING)
  local res = Ev.Compare(ctx, item)
  local before = Dump(ctx.profile) .. Dump(ctx.state) .. Dump(ctx.base) .. Dump(res)
  local v = MI.Verdict(ctx, res)
  T.Eq(v.status, "ok"); T.Eq(v.slot, res.best.slot)
  T.Near(v.score, Ev.Score(ctx, res.best), 1e-12, "the verdict's score")
  T.Eq(v.main, Ev.MainMetric(ctx)); T.Eq(v.mix, 0.25)
  for _, m in ipairs(v.metrics) do
    T.Eq(m.pct, res.best[m.key], m.key .. " %"); T.Eq(m.before, ctx.base[m.key]); T.Eq(m.after, res.best.perf[m.key])
  end
  T.Ok(#v.metrics >= 2, "damage and effective health at least")
  -- the stats that change: the comparison's own delta
  local n = 0
  for _, d in pairs(res.best.delta) do if d ~= 0 then n = n + 1 end end
  T.Eq(#v.stats, n)
  for _, s in ipairs(v.stats) do T.Eq(s.amount, res.best.delta[s.key]) end
  T.Eq(v.stats[1].key, "STR", "the weights' order: Strength before Stamina")
  -- each factor: Evaluator.Score of the comparison's own part, largest first
  T.Eq(#v.factors, #res.best.parts)
  for i, f in ipairs(v.factors) do
    if i > 1 then T.Ok(math.abs(f.score) <= math.abs(v.factors[i - 1].score) + 1e-12, "largest first") end
    local found
    for _, p in ipairs(res.best.parts) do if p.stat == f.stat then found = Ev.Score(ctx, p) end end
    T.Near(f.score, found, 1e-12, f.stat)
  end
  T.Eq(#v.others, #res.options - 1, "the other ring slot")
  T.Eq(#v.removed, 1); T.Eq(v.added[1].link, RING)
  T.Eq(Dump(ctx.profile) .. Dump(ctx.state) .. Dump(ctx.base) .. Dump(res), before, "nothing changed")
  -- not comparable: said as the comparison says it
  local worn = Ev.Compare(ctx, ctx.profile.equipment.slots[11])
  local w = MI.Verdict(ctx, worn)
  T.Eq(w.status, "equipped")
  T.Eq(MI.Verdict(ctx, nil).status, "unknown")
  T.Eq(MI.Verdict(nil, res).status, "unknown")
end)
