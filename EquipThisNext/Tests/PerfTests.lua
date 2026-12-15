-- 6.0 M6: performance work that must never cost correctness. A rescan that changed nothing the
-- evaluation reads keeps the comparisons; anything that did change throws them away. Pack profiles'
-- models are reused within a refresh and made again after the next fight.
MOCK.Reset()
local ns = LoadAddon()
for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
local Ev, FR, I, Cache, CS, TT = ns.Evaluator, ns.FightRecorder, ns.Insights, ns.Cache, ns.CharacterScanner, ns.Tooltip

local link
for id in pairs(MOCK.ITEMS) do
  local l = "item:" .. id
  local r = TT.Evaluate(l)
  if r and r.best then link = l; break end
end

local function kept()
  local h = Cache.hits.evaluation
  TT.Evaluate(link)
  return Cache.hits.evaluation > h
end

T.Test("6.0 M6: a rescan that changed nothing the evaluation reads keeps the comparisons; any change throws them away", function()
  T.Ok(link, "an item that compares")
  TT.Evaluate(link)
  local ctx = ns.Context()
  -- a buff's timer refreshed: the same buff, nothing changed
  MOCK.BUFFS[1].expirationTime, MOCK.BUFFS[1].duration = 1234, 600
  MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
  T.Ok(kept(), "a buff's time left isn't something the evaluation reads")
  T.Eq(ns.Context(), ctx, "the same evaluation context")
  -- a buff added: thrown away (the stat engine and talents read buffs)
  table.insert(MOCK.BUFFS, { name = "Warchief's Blessing", spellId = 16609, applications = 0, duration = 3600 })
  MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
  T.Ok(not kept(), "a new buff: compared again")
  T.Ok(ns.Context() ~= ctx, "a new context")
  table.remove(MOCK.BUFFS)
  MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
  TT.Evaluate(link)
  -- a stat changed
  local us = UnitStat
  UnitStat = function(u, i) local a, b, c, d = us(u, i); if i == 1 then return a, b + 7, c, d end return a, b, c, d end
  MOCK.Fire("UNIT_STATS", "player"); MOCK.RunTimers()
  T.Ok(not kept(), "a stat changed: compared again")
  UnitStat = us
  MOCK.Fire("UNIT_STATS", "player"); MOCK.RunTimers()
  TT.Evaluate(link)
  -- the same stats read again (UNIT_STATS fires often): kept
  MOCK.Fire("UNIT_STATS", "player"); MOCK.RunTimers()
  T.Ok(kept(), "the same stats: kept")
  -- a forced rescan always starts over
  CS.Refresh(true)
  T.Ok(not kept(), "forced: compared again")
  -- the comparison right after a kept rescan is the one made fresh
  local a = TT.Evaluate(link)
  MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
  Cache.Invalidate("evaluation"); ns.evalContext = nil
  local b = TT.Evaluate(link)
  T.Near(a.best.score or 0, b.best.score or 0, 1e-9, "same result as made from scratch")
end)

T.Test("6.0 M6: part comparison: numbers, nesting, buffs' timers left out", function()
  T.Ok(CS.SamePart("stats", { a = 1, b = { c = 2 } }, { a = 1, b = { c = 2 } }))
  T.Ok(not CS.SamePart("stats", { a = 1, b = { c = 2 } }, { a = 1, b = { c = 3 } }))
  T.Ok(not CS.SamePart("stats", { a = 1 }, { a = 1, b = 2 }), "a key more")
  T.Ok(not CS.SamePart("stats", { a = 1, b = 2 }, { a = 1 }), "a key fewer")
  T.Ok(CS.SamePart("buffs", { helpful = { { name = "X", expirationTime = 5 } } }, { helpful = { { name = "X", expirationTime = 9 } } }))
  T.Ok(not CS.SamePart("stats", { t = 5 }, { t = 9 }), "only buffs leave out times")
end)

T.Test("6.0 M6: a pack profile's model is made once per refresh, and again after its next fight", function()
  ns.db.learn = true
  local ctx = ns.Context()
  local key = Ev.RotationKey(ctx.profile)
  local function fight(enemies)
    FR.Add(ns.Context(), key, { Attack = 3000, Stormstrike = 400, ["Lightning Bolt"] = 900 }, {}, 30, enemies, { Stormstrike = 2, ["Lightning Bolt"] = 1 }, "high")
  end
  for _ = 1, 3 do fight(3) end
  ctx = ns.Context()
  local n0 = I.profileRuns
  local a = I.Profiles(ctx)
  local n1 = I.profileRuns
  I.Profiles(ctx); I.Abilities(ctx, "small"); I.Health(ctx); pcall(I.Benchmark, ctx, "small")
  T.Eq(I.profileRuns, n1, "reused within the refresh")
  T.Ok(n1 > n0, "made the first time")
  fight(3)
  ctx = ns.Context()
  local b = I.Profiles(ctx)
  T.Ok(I.profileRuns > n1, "made again after another fight")
  T.Eq(b.list[2].fights, a.list[2].fights + 1)
  -- the same numbers as made without the memo
  local P = FR.Spec(ns.db, key).profiles.small
  local direct = I.PerformanceWith(ctx, FR.RotationFrom(P, "small"))
  T.Near(b.list[2].modelDps, direct.dps, 1e-9, "same as made directly")
end)
