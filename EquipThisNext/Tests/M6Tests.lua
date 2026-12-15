-- Milestone 6: mana, memory, benchmark command.
MOCK.Reset()
local ns = LoadAddon()
local Ev, SE = ns.Evaluator, ns.StatEngine

T.Test("M6: mana: a healer's rotation is cast as often as the mana allows; Intellect, Spirit and MP5 count then", function()
  local p = MakeClassProfile(ns, "PRIEST", "Holy")
  local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
  local mi = ctx.base.manaInfo
  T.Ok(mi and mi.cost > 0, "the rotation costs mana")
  local v = p.stats.values
  T.Near(mi.available, v["manaMax.value"] / 180 + v["regen.casting"], 1e-9, "pool / 180 s + regen while casting")
  T.Ok(mi.limit < 1, "a healer casting all the time runs short: " .. mi.limit)
  local w = Ev.Weights(ctx)
  T.Ok(w.INT.hps > 0 and w.MP5.hps > 0 and w.SPI.hps > 0, string.format("INT %.3f MP5 %.3f SPI %.3f", w.INT.hps, w.MP5.hps or 0, w.SPI.hps))
  T.Ok(w.HEAL.hps > 0, "healing still counts")
  -- 15 mana per Intellect (Forever's paper doll constant)
  local s = SE.Apply(ctx.state, { INT = 10 }, ctx.talents)
  T.Near(s.manaMax - ctx.state.manaMax, 150, 1e-9)
  -- a longer fight: the pool matters less, regen more
  local long = Ev.Context(p, { targetOffset = 3, maxLevel = 60, fightLength = 600 })
  local wl = Ev.Weights(long)
  T.Ok(wl.MP5.hps / wl.INT.hps > w.MP5.hps / w.INT.hps, "MP5 gains on Intellect in a long fight")
end)

T.Test("M6: mana doesn't touch a warrior; a melee shaman's spells only", function()
  local ctx = Ev.Context(MakeClassProfile(ns, "WARRIOR", "Fury"), { targetOffset = 3, maxLevel = 60 })
  T.Eq(ctx.base.manaInfo, nil)
  local w = Ev.Weights(ctx)
  T.Eq(w.INT.dps or 0, 0, "Intellect: nothing for a warrior")
end)

T.Test("M6: memory: only your class's spells are kept", function()
  MOCK.Reset()
  local n2 = LoadAddon()
  local before = 0
  for _ in pairs(n2.GENERATED.spells) do before = before + 1 end
  local dropped = n2.AbilityInterpreter.PruneToClass("SHAMAN")
  local after = 0
  for _, d in pairs(n2.GENERATED.spells) do after = after + 1; T.Ok(math.floor(d.classMask / 64) % 2 == 1, d.name) end
  T.Eq(before - after, dropped)
  T.Ok(after < before / 4, string.format("%d of %d spells kept", after, before))
  for _, d in pairs(n2.GENERATED.physical) do T.Ok(d.classes.SHAMAN, "physical: shaman only") end
  T.Eq(n2.AbilityInterpreter.PruneToClass("SHAMAN"), 0, "once")
end)

T.Test("M6 in game (mock): pruned at login; /eqn bench and /eqn fight", function()
  MOCK.Reset()
  local n3 = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  T.Eq(n3.GENERATED.prunedTo, "SHAMAN")
  PRINTS = {}; SlashCmdList.EQUIPTHISNEXT("bench")
  local out = table.concat(PRINTS, "\n")
  T.Ok(out:find("comparisons") and out:find("memory"), out)
  PRINTS = {}; SlashCmdList.EQUIPTHISNEXT("fight 300")
  T.Eq(n3.db.fightLength, 300)
  T.Eq(n3.errors.count, 0)
end)

T.Test("M6: a rotation measured in your fights isn't mana-limited (you cast that much there)", function()
  local p = MakeClassProfile(ns, "PRIEST", "Holy")
  local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
  local rec = { key = Ev.RotationKey(p), level = 60, duration = 100, parts = {}, other = {}, healing = {} }
  for name, r in pairs(ctx.rotation.rates) do
    rec.healing[name] = r * ns.SpellModel.PerCast(ctx.spells[name], ctx.state, ctx) * 100
  end
  local m = Ev.Context(p, { targetOffset = 3, maxLevel = 60, lastMeasurement = rec })
  T.Eq(m.rotation.source, "measured")
  T.Eq(m.base.manaInfo, nil, "no mana limit")
end)

T.Test("0.8.1: caches have a limit (every hovered item was kept all session); /eqn dump clear", function()
  local C = ns.Cache
  C.Invalidate("item")
  for i = 1, C.MAX.item + 5 do C.Set("item", "item:" .. i, { i = i }) end
  T.Ok(C.Count("item") <= C.MAX.item, "at most " .. C.MAX.item .. ": " .. C.Count("item"))
  C.Set("item", "x", 1); C.Set("item", "x", 2)
  T.Eq(C.Get("item", "x"), 2, "a key set twice counts once")
  MOCK.Reset()
  local n4 = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  SlashCmdList.EQUIPTHISNEXT("dump")
  local n = 0; for _ in pairs(n4.db.snapshots) do n = n + 1 end
  T.Eq(n, 1, "a snapshot")
  PRINTS = {}; SlashCmdList.EQUIPTHISNEXT("dump clear")
  T.Eq(next(n4.db.snapshots), nil, "cleared")
  PRINTS = {}; SlashCmdList.EQUIPTHISNEXT("bench")
  T.Ok(table.concat(PRINTS, " "):find("after a garbage collection"), table.concat(PRINTS, " "))
end)

T.Test("5.0: after each fight the rotation is learned from the damage meter; opt-in records are anonymous", function()
  MOCK.Reset()
  MOCK.windfury = true
  local n5 = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  T.Eq(n5.db.learn, true, "learning on by default"); T.Eq(n5.db.share, false, "sharing off by default")
  local ctx = n5.Context()
  local by = {}
  for _, part in ipairs(ctx.base.dpsInfo.parts) do by[part.name] = part.dps end
  local key = n5.Evaluator.RotationKey(n5.profile)
  local function fight(id)
    MOCK.meter = { id = id, duration = 20, enemies = { 500 }, spells = { [6603] = by["auto attack"] * 18, [17364] = by["Stormstrike"] * 12, [403] = 400 } }
    MOCK.Fight(); MOCK.RunTimers()
  end
  for i = 1, 9 do fight(100 + i) end
  T.Eq(n5.db.rotation[key], nil, "not yet: fewer than 10 fights")
  fight(110)
  local rot = n5.db.rotation[key]
  T.Ok(rot and rot.auto and rot.source == "measured", "learned after 10 fights")
  T.Ok(rot.rates["Lightning Bolt"], "Lightning Bolt learned")
  fight(110)
  T.Eq(n5.FightRecorder.Spec(n5.db, key).profiles.single.fights, 10, "the same fight isn't counted twice")
  T.Eq(#n5.db.shared, 0, "nothing kept to share unless opted in")
  SlashCmdList.EQUIPTHISNEXT("share")
  fight(111)
  T.Eq(#n5.db.shared, 1)
  local text, n = n5.FightRecorder.ReportText()
  T.Eq(n, 1)
  T.Ok(text:find("EQT5|") and text:find("SHAMAN") and text:find("Lightning Bolt="), text)
  T.Ok(not text:find(tostring(UnitName and UnitName("player") or "Mocky")) and not text:find("Player%-"), "no name or GUID")
  T.Eq(n5.errors.count, 0)
end)

T.Test("5.0: sharing: a summary, one line to copy, 'I reported this' clears, a reminder once a session", function()
  MOCK.Reset()
  local n6 = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  n6.db.share = true
  local FR = n6.FightRecorder
  local reminded = 0
  FR.OnRemind = function() reminded = reminded + 1 end
  for i = 1, FR.REMIND_AT + 2 do
    MOCK.meter = { id = 600 + i, duration = 30, spells = { [6603] = 3000, [17364] = 1200, [403] = 500 } }
    MOCK.Fight(); MOCK.RunTimers()
  end
  T.Eq(reminded, 1, "reminded once")
  local sum = FR.Summary()
  T.Eq(sum.fights, FR.REMIND_AT + 2); T.Near(sum.seconds, 30 * (FR.REMIND_AT + 2), 1e-9)
  T.Eq(sum.specs[1], "Enhancement Shaman"); T.Eq(sum.spells, 3); T.Eq(sum.levels[1], 42)
  local line, n = FR.ExportString()
  T.Eq(n, FR.REMIND_AT + 2)
  T.Ok(line:find("^EquipThis:Fights:1!") and line:find("!End:EquipThis:Fights:1$"), line:sub(1, 80))
  T.Ok(not line:find("\n") and not line:find("|", 1, true), "one line, nothing the game would read as a code")
  T.Ok(line:find("c=SHAMAN,t=Enhancement,l=42,d=30,dmg=Auto Attack:3000;Lightning Bolt:500;Stormstrike:1200,heal=,mdl=", 1, true), line:sub(1, 200))
  -- not again in the same window, even with more waiting (a new session)
  FR.reminded = nil
  for i = 1, 3 do
    MOCK.meter = { id = 700 + i, duration = 30, spells = { [6603] = 3000 } }
    MOCK.Fight(); MOCK.RunTimers()
  end
  T.Eq(reminded, 1, "once per window")
  -- the next window opens: a reminder again (once)
  local saved = MOCK.now
  MOCK.now = FR.WindowStart(saved) + 7 * 86400 + 60
  FR.reminded = nil
  FR.MaybeRemind()
  T.Eq(reminded, 2, "the next window")
  MOCK.now = saved
  T.Eq(FR.MarkReported(), FR.REMIND_AT + 5)
  T.Eq(FR.Summary().fights, 0); T.Eq(FR.Summary().sentBefore, FR.REMIND_AT + 5)
end)

T.Test("5.0: reminder windows: Wednesday 12:00 UTC (after maintenance) and Sunday midnight, twice a week", function()
  local n7 = LoadAddon()
  local FR = n7.FightRecorder
  local function at(y, m, d, h, mi) return os.time({ year = y, month = m, day = d, hour = h, min = mi or 0, sec = 0, isdst = false }) end
  -- (this test machine's clock is UTC) 2026-11-25 is a Wednesday
  T.Eq(FR.WindowStart(at(2026, 11, 25, 13)), at(2026, 11, 25, 12), "Wednesday after maintenance")
  T.Eq(FR.WindowStart(at(2026, 11, 25, 11)), at(2026, 11, 22, 0), "Wednesday morning: still Sunday's window")
  T.Eq(FR.WindowStart(at(2026, 11, 28, 20)), at(2026, 11, 25, 12), "Saturday: Wednesday's")
  T.Eq(FR.WindowStart(at(2026, 11, 29, 9)), at(2026, 11, 29, 0), "Sunday: Sunday's")
  T.Eq(FR.WindowStart(at(2026, 12, 1, 9)), at(2026, 11, 29, 0), "Tuesday: Sunday's")
end)

T.Test("5.0.3: a meter session longer than the fight is left out (the 4,277,495 s glitch); old bad records repaired", function()
  MOCK.Reset()
  local n6 = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  n6.db.share = true
  local FR = n6.FightRecorder
  local n0 = #n6.db.shared
  -- a 30 s fight, but the meter hands back a session 4,277,495 s long: not recorded
  MOCK.meter = { id = 801, duration = 4277495, spells = { [6603] = 1911 } }
  MOCK.Fight(30); MOCK.RunTimers()
  T.Eq(#n6.db.shared, n0, "the glitched session is left out")
  T.Ok((FR.rejected or 0) >= 1, "counted as rejected")
  -- a real one is recorded; the same session again (also after a /reload) isn't
  MOCK.meter = { id = 802, duration = 25, spells = { [6603] = 900 } }
  MOCK.Fight(26); MOCK.RunTimers()
  T.Eq(#n6.db.shared, n0 + 1, "a real fight")
  FR.lastID = nil -- (a /reload forgets this; the saved lastSession doesn't)
  MOCK.Fight(26); MOCK.RunTimers()
  T.Eq(#n6.db.shared, n0 + 1, "the same session isn't recorded twice")
  -- after a /reload in combat Holdfast's own timer has no start: not recorded
  MOCK.meter = { id = 803, duration = 20, spells = { [6603] = 800 } }
  MOCK.Fire("PLAYER_REGEN_ENABLED"); MOCK.RunTimers()
  T.Eq(#n6.db.shared, n0 + 1, "no start time: left out")
  -- saved data from before the fix: the bad record goes, the corrupted learned rotation is forgotten
  n6.db.shared[#n6.db.shared + 1] = { v = "0.9.0", c = "SHAMAN", t = "Enhancement", l = 43, d = 4277495, dmg = {}, heal = {}, mdl = {} }
  n6.db.fightLog["SHAMAN:Enhancement"] = { duration = 4277495 + 600, fights = 40, spells = { Attack = 50000 }, healing = {}, learnedAt = 39 }
  n6.db.rotation = n6.db.rotation or {}
  n6.db.rotation["SHAMAN:Enhancement"] = { source = "measured", auto = true }
  PRINTS = {}; MOCK.Fire("PLAYER_LOGIN")
  T.Eq(#n6.db.shared, n0 + 1, "the bad record dropped")
  T.Eq(n6.db.fightLog["SHAMAN:Enhancement"], nil, "the corrupted totals forgotten")
  T.Eq(n6.db.rotation["SHAMAN:Enhancement"], nil, "and the rotation learned from them")
  T.Ok(table.concat(PRINTS, " "):find("impossible length"), table.concat(PRINTS, " "))
  PRINTS = {}; MOCK.Fire("PLAYER_LOGIN"); T.Ok(not table.concat(PRINTS, " "):find("impossible length"), "nothing to repair the next time: no message")
end)

T.Test("5.0.4: unsent records last for their session: a new login clears them, a /reload keeps them", function()
  MOCK.Reset()
  local n8 = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD", true, false); MOCK.RunTimers()
  n8.db.share = true
  for i = 1, 3 do
    MOCK.meter = { id = 900 + i, duration = 30, spells = { [6603] = 3000 } }
    MOCK.Fight(); MOCK.RunTimers()
  end
  T.Eq(#n8.db.shared, 3)
  n8.db.reported = 7
  PRINTS = {}
  MOCK.Fire("PLAYER_ENTERING_WORLD", false, true)   -- a /reload
  MOCK.Fire("PLAYER_ENTERING_WORLD", false, false)  -- a loading screen
  T.Eq(#n8.db.shared, 3, "kept through a /reload and a loading screen")
  MOCK.Fire("PLAYER_ENTERING_WORLD", true, false)   -- logging in again
  T.Eq(#n8.db.shared, 0, "cleared on a new login")
  T.Eq(n8.FightRecorder.Summary().sentBefore, 7, "the sent count stays")
  T.Ok(table.concat(PRINTS, " "):find("3 fight record%(s%) from your last session"), table.concat(PRINTS, " "))
  PRINTS = {}; MOCK.Fire("PLAYER_ENTERING_WORLD", true, false)
  T.Eq(#PRINTS, 0, "nothing waiting: no message")
  -- the next fight is recorded as usual
  MOCK.meter = { id = 950, duration = 30, spells = { [6603] = 3000 } }
  MOCK.Fight(); MOCK.RunTimers()
  T.Eq(#n8.db.shared, 1)
end)
