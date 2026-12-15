-- 6.0 M7: release validation. The Phase 7 items no earlier file covers: fights too short or with
-- nothing from the meter, gear changes keeping what was learned, profiles kept apart, migrations
-- run twice, damaged saved data, and the layers' boundaries in the source itself.
local function deepEq(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not deepEq(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function fresh()
  MOCK.Reset()
  local ns = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  ns.db.learn = true
  return ns
end

local DMG = { Attack = 3000, Stormstrike = 400, ["Lightning Bolt"] = 900 }
local CASTS = { Stormstrike = 2, ["Lightning Bolt"] = 1 }

T.Test("6.0 M7: a fight under 6 s, or one the meter has nothing for, isn't learned", function()
  local ns = fresh()
  local FR = ns.FightRecorder
  local before = FR.fights or 0
  MOCK.meter = { id = 9001, duration = 5, spells = { [6603] = 900 } }
  MOCK.Fight(5); MOCK.RunTimers()
  T.Eq(FR.fights or 0, before, "5 s: too short")
  MOCK.meter = nil
  MOCK.Fight(20); MOCK.RunTimers()
  T.Eq(FR.fights or 0, before, "no session from the meter")
  MOCK.meter = { id = 9002, duration = 20, spells = {} }
  MOCK.Fight(20); MOCK.RunTimers()
  T.Eq(FR.fights or 0, before, "a session with none of your damage")
  MOCK.meter = { id = 9003, duration = 20, spells = { [6603] = 900 } }
  MOCK.Fight(20); MOCK.RunTimers()
  T.Eq(FR.fights or 0, before + 1, "a real one is")
end)

T.Test("6.0 M7: changing gear keeps what was learned; each profile keeps its own fights", function()
  local ns = fresh()
  local FR, Ev = ns.FightRecorder, ns.Evaluator
  local key = Ev.RotationKey(ns.Context().profile)
  for _ = 1, 3 do FR.Add(ns.Context(), key, DMG, {}, 30, 1, CASTS, "high") end
  for _ = 1, 2 do FR.Add(ns.Context(), key, DMG, {}, 30, 3, CASTS, "high") end
  local spec = FR.Spec(ns.db, key)
  local single, small = ns.Database.Copy(spec.profiles.single), ns.Database.Copy(spec.profiles.small)
  -- a large pack: the other two untouched
  FR.Add(ns.Context(), key, DMG, {}, 30, 6, CASTS, "high")
  T.Ok(deepEq(spec.profiles.single, single), "single target unchanged by a large pack")
  T.Ok(deepEq(spec.profiles.small, small), "small packs unchanged by a large pack")
  T.Eq(spec.profiles.large.fights, 1)
  -- new gear: rescanned, nothing learned is lost
  local slot, link = next(MOCK.WORN)
  MOCK.WORN[slot] = nil
  MOCK.Fire("PLAYER_EQUIPMENT_CHANGED", slot, true); MOCK.RunTimers()
  T.Eq(FR.Spec(ns.db, key), spec, "the same spec data")
  T.Ok(deepEq(spec.profiles.single, single), "single target kept after a gear change")
  T.Eq(spec.profiles.large.fights, 1)
  MOCK.WORN[slot] = link
  MOCK.Fire("PLAYER_EQUIPMENT_CHANGED", slot, false); MOCK.RunTimers()
end)

T.Test("6.0 M7: every migration runs once: run again, nothing changes", function()
  local ns = fresh()
  local DB = ns.Database
  T.Eq(ns.db.migrated, #DB.MIGRATIONS, "all run at login")
  local key = ns.Evaluator.RotationKey(ns.Context().profile)
  for _ = 1, 4 do ns.FightRecorder.Add(ns.Context(), key, DMG, {}, 30, 1, CASTS, "high") end
  local snap = DB.Copy(ns.db)
  T.Eq(DB.Migrate(ns.db), #DB.MIGRATIONS)
  T.Ok(deepEq(ns.db, snap), "nothing changed the second time")
  -- a later login: still the same
  MOCK.Fire("PLAYER_LOGIN"); MOCK.RunTimers()
  T.Ok(deepEq(ns.db.personal, snap.personal), "nor at the next login")
end)

T.Test("6.0 M7: damaged saved data: the addon loads, evaluates, and starts the damaged part over", function()
  for _, bad in ipairs({ 5, "junk", { specs = 7 }, { specs = { ["SHAMAN:Enhancement"] = 3 } },
      { specs = { ["SHAMAN:Enhancement"] = { profiles = { single = "x" } } } } }) do
    MOCK.Reset()
    EquipThisNextDB = { personal = bad, migrated = 99 }
    local ns = LoadAddon()
    for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
    local ok, err = pcall(function()
      MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
    end)
    T.Ok(ok, "loads with personal = " .. tostring(type(bad) == "table" and "a damaged table" or bad) .. ": " .. tostring(err))
    T.Ok(table.concat(PRINTS, " "):find("couldn't be read and were started over", 1, true), "and says so: " .. table.concat(PRINTS, " / "))
    local ctx = ns.Context and ns.Context()
    T.Ok(ctx and ctx.base and ctx.base.dps and ctx.base.dps > 0, "and evaluates")
    ns.db.learn = true
    local key = ns.Evaluator.RotationKey(ctx.profile)
    ok, err = pcall(ns.FightRecorder.Add, ctx, key, DMG, {}, 30, 1, CASTS, "high")
    T.Ok(ok, "and learns again: " .. tostring(err))
    local spec = ns.FightRecorder.Spec(ns.db, key)
    T.Ok(spec and spec.profiles.single.fights >= 1, "the damaged part started over")
    ok, err = pcall(ns.Insights.Profiles, ns.Context())
    T.Ok(ok, "Model Breakdown's profiles read it: " .. tostring(err))
  end
  EquipThisNextDB = nil
end)

-- the source itself: the layers only reach the way ARCHITECTURE.md says (M2)
local function read(path)
  local f = assert(io.open(ROOT .. path, "r"))
  local s = f:read("*a"); f:close()
  return s
end
local function code(path)   -- (comments left out)
  return (read(path):gsub("%-%-%[%[.-%]%]", ""):gsub("%-%-[^\n]*", ""))
end

T.Test("6.0 M7: layers: Reference never reads your data; Personal never reads Warcraft Logs; nothing below the UI reaches into it", function()
  local ref, per = code("Engine/Reference.lua"), code("Engine/Personal.lua")
  T.Ok(not ref:find("ns%.db") and not ref:find("FightRecorder") and not ref:find("Personal"), "Reference: no saved data, no recorder")
  T.Ok(not per:find("Reference") and not per:find("Benchmarks") and not per:find("Rotations"), "Personal: no Warcraft Logs data")
  local toc = read("EquipThisNext.toc")
  for path in toc:gmatch("([%w_/\\]+%.lua)") do
    path = path:gsub("\\", "/")
    if not path:find("^UI/") then
      local c = code(path)
      T.Ok(not c:find("ns%.Tooltip") and not c:find("ns%.Diagnostics"), path .. " doesn't reach into the UI")
    end
    if path:find("^Data/") and path ~= "Data/ItemEffects.lua" and path ~= "Data/ItemText.lua" then
      T.Ok(not code(path):find("ns%.db"), path .. ": data, never your saved data")
    end
  end
end)

T.Test("6.0 M7: every game function called through Compat is listed with where it was verified", function()
  local ns = fresh()
  local KNOWN = ns.Compat.KNOWN
  local toc, n = read("EquipThisNext.toc"), 0
  for path in toc:gmatch("([%w_/\\]+%.lua)") do
    path = path:gsub("\\", "/")
    for name in code(path):gmatch('Compat%.%a+%(%s*"([%a_][%w_%.]*)"') do
      n = n + 1
      T.Ok(KNOWN[name], path .. ": " .. name .. " is in Compat.KNOWN")
    end
  end
  T.Ok(n > 50, "found the calls (" .. n .. ")")
  T.Eq(GetInventorySlotInfo, nil, "the mock is Forever: no global GetInventorySlotInfo")
  T.Eq(#ns.EquipmentAPI.VerifySlots(), 0, "slots checked through C_PaperDollInfo")
end)

T.Test("6.0 M7: upgrading from 5.7.0's own saved data (written by running 5.7.0's code): settings and records kept, learning starts over once", function()
  assert(loadfile(ROOT .. "Tests/Fixture570DB.lua"))()
  MOCK.Reset()
  EquipThisNextDB = FIXTURE_570_DB
  local ns = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  local ok, err = pcall(function()
    MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  end)
  T.Ok(ok, "loads: " .. tostring(err))
  local db = ns.db
  T.Eq(db.migrated, #ns.Database.MIGRATIONS, "every migration ran")
  T.Eq(db.tooltip, false); T.Eq(db.role, "tank"); T.Eq(db.targetOffset, 2); T.Eq(db.pvp, true); T.Eq(db.share, true)
  T.Eq(#db.shared, 12, "the opt-in records kept")
  T.Eq(db.lastSession, 7012, "the last fight isn't recorded again")
  local key = ns.Evaluator.RotationKey(ns.Context().profile)
  -- 5.7.0's log could hold pack fights learned as single target (5.7.1's fix): learned again, said once
  T.Eq(db.fightLog[key], nil, "the version 2 log forgotten")
  T.Ok(not (db.rotation[key] and db.rotation[key].auto), "and the rotation learned from it")
  T.Ok(table.concat(PRINTS, " "):find("learned again", 1, true), table.concat(PRINTS, " / "))
  T.Eq(ns.Context().rotation.source, "logs", "Warcraft Logs' until then")
  for i = 1, 10 do
    MOCK.meter = { id = 8000 + i, duration = 30, enemies = { 5000 }, spells = { [6603] = 3000, [17364] = 1200, [403] = 500 } }
    MOCK.Fight(30); MOCK.RunTimers()
  end
  T.Eq(ns.FightRecorder.Spec(db, key).profiles.single.fights, 10, "learning from new fights")
  T.Eq(#db.shared, 22)
  PRINTS = {}; MOCK.Fire("PLAYER_LOGIN"); MOCK.RunTimers()
  T.Ok(not table.concat(PRINTS, " "):find("learned again", 1, true), "said once: " .. table.concat(PRINTS, " / "))
  EquipThisNextDB = nil
end)

T.Test("6.0 M7: /eqn's help and usage lines have no stray | (chat reads |t, |n, |r as codes: test25's help was garbled); /eqn diagnostics is /eqn status", function()
  local ns = fresh()
  PRINTS = {}
  SlashCmdList.EQUIPTHISNEXT("help")
  T.Ok(#PRINTS > 10, "help printed")
  for _, line in ipairs(PRINTS) do
    local t = tostring(line):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "\0")
    T.Ok(not t:find("|", 1, true), "no raw | in: " .. tostring(line))
  end
  PRINTS = {}; SlashCmdList.EQUIPTHISNEXT("diagnostics")
  local all = table.concat(PRINTS, " ")
  T.Ok(all:find("equipment slots vs the client", 1, true) and all:find("all 17 match", 1, true), all)
end)
