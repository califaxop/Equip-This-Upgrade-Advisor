-- 6.0 M6 baseline (offline, tools/run_next_tests.py bench; not part of the test run). What a session
-- does over and over, timed and counted: hovering items, the character sheet's events (buffs coming
-- and going), Model Breakdown's refreshes, the fight recorder with a long history, and the size of the
-- saved data. Lua 5.1 (lupa), os.clock: the game's own numbers differ, the proportions shouldn't.
MOCK.Reset()
local ns = LoadAddon()
for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
local Ev, FR, I, Cache, CS, TT = ns.Evaluator, ns.FightRecorder, ns.Insights, ns.Cache, ns.CharacterScanner, ns.Tooltip
local out = {}
local function P(fmt, ...) out[#out + 1] = string.format(fmt, ...) end
local function clock(fn)
  local t0 = os.clock(); fn(); return (os.clock() - t0) * 1000
end
-- counters on the expensive calls
local count = {}
local function counted(tbl, name, label)
  local f = tbl[name]
  tbl[name] = function(...) count[label] = (count[label] or 0) + 1; return f(...) end
end
counted(Ev, "Context", "Context"); counted(Ev, "Performance", "Performance"); counted(Ev, "Compare", "Compare")
counted(CS, "Refresh", "Refresh")
local function reset() for k in pairs(count) do count[k] = 0 end; for k in pairs(Cache.hits) do Cache.hits[k], Cache.misses[k] = 0, 0 end end
local function counts(...)
  local t = {}
  for _, k in ipairs({ ... }) do t[#t + 1] = string.format("%s %d", k, count[k] or 0) end
  return table.concat(t, ", ")
end
local function hitrate(kind)
  local h, m = Cache.hits[kind] or 0, Cache.misses[kind] or 0
  return h + m > 0 and string.format("%d hits / %d misses", h, m) or "none"
end

-- the items a session hovers: every mock item the character could compare
local links = {}
for id in pairs(MOCK.ITEMS) do links[#links + 1] = "item:" .. id end
table.sort(links)
P("== 6.0 M6 baseline (%d items to hover)", #links)

-- 1. hovering: the first time, then again (cached), 5 rounds
reset()
local cold = clock(function() for _, l in ipairs(links) do pcall(TT.Evaluate, l) end end)
P("hover each item once (cold): %.2f ms total, %.3f ms an item; %s", cold, cold / #links, counts("Context", "Compare", "Performance"))
reset()
local warm = clock(function() for _ = 1, 5 do for _, l in ipairs(links) do pcall(TT.Evaluate, l) end end end)
P("hover them 5 more times: %.3f ms an item; %s; evaluation cache %s", warm / (5 * #links), counts("Context", "Compare", "Performance"), hitrate("evaluation"))

-- 2. the character sheet's events: a buff coming and going (UNIT_AURA), then hovering again
reset()
local churn = clock(function()
  for _ = 1, 20 do
    MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
    for _, l in ipairs(links) do pcall(TT.Evaluate, l) end
  end
end)
P("20 x (a buff changes, then hover all): %.2f ms; %s; rescans %d; evaluation cache %s", churn, counts("Context", "Compare", "Performance"),
  count.Refresh or 0, hitrate("evaluation"))
reset()
local tRescan = clock(function() for _ = 1, 20 do MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers() end end)
P("one rescan (buffs + stats): %.3f ms", tRescan / 20)

-- 3. fights: 60 single target, 20 small, 20 large; then Model Breakdown's reads
local ctx = ns.Context()
local key = Ev.RotationKey(ctx.profile)
local by = {}
for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p end
local function play()
  return { Attack = (by["auto attack"] and by["auto attack"].dps or 50) * 24, Stormstrike = 400, ["Lightning Bolt"] = 900, ["Flame Shock"] = 600 }
end
local casts = { Stormstrike = 2.4, ["Lightning Bolt"] = 1.2, ["Flame Shock"] = 0.6 }
ns.db.learn = true
reset()
local tAdd = {}
for i = 1, 100 do
  local enemies = i <= 60 and 1 or (i <= 80 and 3 or 5)
  tAdd[#tAdd + 1] = clock(function() FR.Add(ns.Context(), key, play(), {}, 30, enemies, casts, "high") end)
end
local sum, mx = 0, 0
for _, t in ipairs(tAdd) do sum = sum + t; mx = math.max(mx, t) end
P("fight recorder: %.3f ms a fight on average, %.3f ms the slowest (100 fights; learning included); %s", sum / #tAdd, mx, counts("Context", "Performance"))
-- 400 more: does it slow down as the history grows?
local late = clock(function() for _ = 1, 400 do FR.Add(ns.Context(), key, play(), {}, 30, 1, casts, "high") end end)
P("  after 500 fights: %.3f ms a fight", late / 400)

-- Model Breakdown: the reads behind one refresh of the Overview (health) and of DPS > Your fights
ctx = ns.Context()
local function mbFights(view)
  I.Profiles(ctx); I.Abilities(ctx, view); I.VsReference(ctx, view); pcall(I.Benchmark, ctx, view)
end
for _, view in ipairs({ "single", "small", "large" }) do
  reset()
  local t = clock(function() mbFights(view) end)
  P("Model Breakdown, Your fights (%s): %.2f ms; %s", view, t, counts("Performance"))
end
reset()
local tH = clock(function() I.Health(ctx) end)
P("Model Breakdown, Model health: %.2f ms; %s", tH, counts("Performance"))
reset()
local MI = ns.ModelInspector
MI.cache = nil
local tS = clock(function() MI.Get() end)
P("Model Breakdown, the model snapshot (MI.Get, first): %.2f ms; %s", tS, counts("Performance"))
reset()
local tS2 = clock(function() for _ = 1, 10 do MI.Get() end end)
P("  again (cached): %.3f ms; %s", tS2 / 10, counts("Performance"))

-- 4. saved data: its size as text (what SavedVariables writes), after 500 fights
local function size(v, seen)
  local t = type(v)
  if t == "table" then
    local n = 2
    for k, x in pairs(v) do n = n + size(k) + size(x) + 4 end
    return n
  elseif t == "string" then return #v + 2 end
  return #tostring(v)
end
P("saved data (ns.db) as text: ~%.1f KB; the fight store: ~%.1f KB; rotations: ~%.1f KB", size(ns.db) / 1024,
  size(ns.db.personal or {}) / 1024, size(ns.db.rotation or {}) / 1024)
local sp = FR.Spec(ns.db, key)
for _, name in ipairs({ "single", "small", "large" }) do
  local Pr = sp.profiles[name]
  local n = 0
  for _ in pairs(Pr.abilities or {}) do n = n + 1 end
  P("  %s: %d recent fights kept (fights counted: %.0f), %d abilities", name, #(Pr.recent or {}), Pr.fights, n)
end
collectgarbage("collect")
P("Lua memory now: %.0f KB", collectgarbage("count"))
local f = io.open(ROOT .. "Tests/bench6_report.txt", "w"); f:write(table.concat(out, "\n") .. "\n"); f:close()
print(table.concat(out, "\n"))
