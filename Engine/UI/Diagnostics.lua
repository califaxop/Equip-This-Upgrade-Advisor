-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Diagnostics: /eqt commands that print what the scanners collected, so Milestone 1 can be checked
-- in the real client, and /eqt dump to save it (with the API results) for offline tests.
local _, ns = ...; ns = ns.Engine
local Diag = ns.Module("Diagnostics")
local Compat = ns.Compat

local P = ns.Print
local out -- a list while Diag.StatusLines collects (the bug report), else printed
local function f(fmt, ...)
  local s = string.format(fmt, ...)
  if out then out[#out + 1] = (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) else P(s) end
end
local GOOD, BAD, NOTE, DIM = "|cff60ff60", "|cffff6060", "|cffffd200", "|cff9d9d9d"

local function profile(force)
  if force or not ns.profile then return ns.CharacterScanner.Refresh(true) end
  return ns.profile
end

local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end

function Diag.Status()
  local p = profile()
  local id = p.identity
  f("version %s, client %s (build %s, interface %s), locale %s", ns.version, tostring(id.client and id.client.version),
    tostring(id.client and id.client.build), tostring(id.client and id.client.interface), tostring(id.locale))
  local mods = {}
  for name in pairs(ns.modules) do mods[#mods + 1] = name end
  table.sort(mods)
  f("modules (%d): %s", #mods, table.concat(mods, ", "))
  f("scans: %d; last scan %ds ago%s; profile %s; pending items %d", ns.CharacterScanner.scans,
    (time and time() or 0) - (p.meta.time or 0), p.meta.inCombat and " (in combat)" or "",
    p.meta.complete and (GOOD .. "complete|r") or (NOTE .. "incomplete|r"), p.meta.pendingItems or 0)
  -- right now (not from the last scan): combat and what the game hides
  local hiddenStats = ns.CharacterAPI.StatsRestricted()
  local hiddenAuras = ns.AuraAPI.Restricted()
  local probe = Compat.Value("GetCritChance")
  f("now: in combat %s; stats hidden %s (crit reads %s); auras hidden %s; waiting for combat to end: %s",
    tostring(Compat.InCombat()), tostring(hiddenStats), probe and string.format("%.2f", probe) or "hidden", tostring(hiddenAuras),
    tostring(ns.CharacterScanner.waitingForCombat == true))
  local bad = ns.EquipmentAPI.VerifySlots()
  f("equipment slots vs the client: %s", #bad == 0 and (GOOD .. "all " .. #ns.EquipmentAPI.SLOTS .. " match|r") or (BAD .. table.concat(bad, "; ") .. "|r"))
  local failed = {}
  for e, err in pairs(ns.Events.failed) do failed[#failed + 1] = e .. " (" .. err .. ")" end
  f("events: %s", #failed == 0 and (GOOD .. "all registered|r") or (BAD .. "not registered: " .. table.concat(failed, ", ") .. "|r"))
  f("errors caught: %d%s", ns.errors.count, ns.errors.recent[1] and (" - last: " .. ns.errors.recent[1]) or "")
  if #p.issues == 0 then f("issues: %snone|r", GOOD) end
  for _, i in ipairs(p.issues) do f("%s%s|r [%s] %s", i.level == "warn" and BAD or NOTE, i.level, i.code, i.text) end
end

-- /eqt status as lines (no colours), for the bug report
function Diag.StatusLines()
  out = {}
  local ok, e = pcall(Diag.Status)
  local L = out; out = nil
  if not ok then L[#L + 1] = "status failed: " .. tostring(e) end
  return L
end

function Diag.Char()
  local p = profile()
  local id, t = p.identity, p.talents
  f("%s%s: level %s %s %s (race %s, class %s/%s), spec index %s", tostring(id.name), (id.realm and id.realm ~= "") and ("-" .. id.realm) or "", tostring(id.level),
    tostring(id.raceName), tostring(id.className), tostring(id.race), tostring(id.class), tostring(id.classID), tostring(id.specIndex))
  local trees = {}
  for _, tr in ipairs(t.trees) do trees[#trees + 1] = string.format("%s %d", tostring(tr.name), tr.points or 0) end
  f("talents: %s (%d points%s)", #trees > 0 and table.concat(trees, " / ") or "none read", t.totalPoints or 0,
    t.primaryTree and (", mostly " .. t.primaryTree) or "")
  f("stats: %d read, %d hidden, %d unavailable%s", count(p.stats.values), count(p.stats.hidden), count(p.stats.missing),
    p.stats.stale and " (last readable set: the game hides them now)" or "")
  f("spells known: %d; buffs %d, debuffs %d%s", p.spells.count or 0, #p.buffs.helpful, #p.buffs.harmful,
    p.buffs.restricted and " (hidden now)" or "")
  f("fingerprint: %s", tostring(p.meta.fingerprint):sub(1, 120))
end

function Diag.Stats(filter)
  local p = profile()
  local keys = {}
  for k in pairs(p.stats.values) do if not filter or k:lower():find(filter, 1, true) then keys[#keys + 1] = k end end
  table.sort(keys)
  local line = {}
  for _, k in ipairs(keys) do
    line[#line + 1] = string.format("%s=%s", k, string.format("%.4g", p.stats.values[k]))
    if #line == 4 then P(table.concat(line, "  ")); line = {} end
  end
  if #line > 0 then P(table.concat(line, "  ")) end
  for k, v in pairs(p.stats.text or {}) do if not filter or k:find(filter, 1, true) then f("%s = %s", k, v) end end
  local hidden, missing = {}, {}
  for k in pairs(p.stats.hidden) do if not filter or k:lower():find(filter, 1, true) then hidden[#hidden + 1] = k end end
  for k, why in pairs(p.stats.missing) do if not filter or k:lower():find(filter, 1, true) then missing[#missing + 1] = k .. " (" .. tostring(why) .. ")" end end
  table.sort(hidden); table.sort(missing)
  if #hidden > 0 then f("%shidden by the game:|r %s", NOTE, table.concat(hidden, ", ")) end
  if #missing > 0 then f("%snot available:|r %s", BAD, table.concat(missing, ", ")) end
  for slot, w in pairs(p.stats.weaponSkills) do
    f("weapon skill, slot %d: %s %s%s/%s (skill line %s)", slot, tostring(w.name), tostring(w.rank),
      (w.modifier and w.modifier ~= 0) and (" +" .. w.modifier) or "", tostring(w.maxRank), tostring(w.skillLineID))
  end
end

function Diag.Gear()
  local p = profile()
  for _, s in ipairs(ns.EquipmentAPI.SLOTS) do
    local it = p.equipment.slots[s.id]
    if not it or it.empty then
      f("%s%-14s empty|r", DIM, s.name)
    elseif not it.loaded then
      f("%-14s %sitem %s loading...|r", s.name, NOTE, tostring(it.itemID))
    else
      local extra = {}
      if it.enchantID then extra[#extra + 1] = "enchant " .. it.enchantID end
      if #(it.gemIDs or {}) > 0 then extra[#extra + 1] = "gems " .. table.concat(it.gemIDs, ",") end
      if (it.sockets or 0) > 0 then extra[#extra + 1] = it.sockets .. " sockets" end
      if it.setID then extra[#extra + 1] = "set " .. it.setID end
      if it.tempEnchants and #it.tempEnchants > 0 then extra[#extra + 1] = "temp enchant " .. it.tempEnchants[1].enchantID end
      if it.useSpell then extra[#extra + 1] = "use/equip spell " .. tostring(it.useSpell.spellID) end
      f("%-14s %s ilvl %s, %d stats%s", s.name, it.link or it.name, tostring(it.itemLevel), count(it.stats),
        #extra > 0 and (" - " .. table.concat(extra, ", ")) or "")
    end
  end
  for setID, set in pairs(p.sets) do f("set %d %s: %d piece(s) worn", setID, tostring(set.name), set.count) end
end

function Diag.Item(slotText)
  local p = profile()
  local slot = tonumber(slotText)
  local it = slot and p.equipment.slots[slot]
  if not it then return P("usage: /eqt slot <slot number> (1 head, 2 neck, 3 shoulders, 15 back, 5 chest, 9 wrists, 10 hands, 6 waist, 7 legs, 8 feet, 11-12 rings, 13-14 trinkets, 16 main hand, 17 off hand, 18 ranged)") end
  if it.empty then return f("slot %d is empty", slot) end
  f("slot %d: %s (item %s, %s)", slot, tostring(it.link), tostring(it.itemID), it.loaded and "loaded" or "loading")
  local keys = {}
  for k in pairs(it.stats or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do f("  %s = %s", k, tostring(it.stats[k])) end
  f("  equipLoc %s, class %s/%s, quality %s, req level %s", tostring(it.equipLoc), tostring(it.classID),
    tostring(it.subclassID), tostring(it.quality), tostring(it.minLevel))
end

function Diag.Talents(all)
  local p = profile()
  local t = p.talents
  if not t.readable then return P(BAD .. "talents not readable|r (see /eqt status)") end
  for _, tr in ipairs(t.trees) do
    local list = {}
    for _, n in ipairs(t.nodes) do
      if n.groupID == tr.groupID and (all or (n.rank or 0) > 0) then
        list[#list + 1] = string.format("%s %d/%s", n.name, n.rank or 0, tostring(n.maxRank))
      end
    end
    f("%s%s|r (%d): %s", NOTE, tostring(tr.name), tr.points or 0, #list > 0 and table.concat(list, ", ") or "-")
  end
  local loose = {}
  for _, n in ipairs(t.nodes) do
    if not n.groupID and (all or (n.rank or 0) > 0) then
      loose[#loose + 1] = string.format("%s %d/%s (groups %s)", n.name, n.rank or 0, tostring(n.maxRank), table.concat(n.groupIDs or {}, ","))
    end
  end
  if #loose > 0 then f("%snot matched to a tree:|r %s", BAD, table.concat(loose, ", ")) end
  local ids = {}
  for _, tr in ipairs(t.trees) do ids[#ids + 1] = string.format("%s=%s (game counts %s)", tostring(tr.name), tostring(tr.groupID), tostring(tr.spentByGame)) end
  f("%stree groups: %s; %d points in all|r", DIM, table.concat(ids, ", "), t.totalPoints or 0)
end

function Diag.Buffs()
  local p = profile()
  if p.buffs.restricted then return P("auras are hidden right now (combat?)") end
  for _, kind in ipairs({ "helpful", "harmful" }) do
    for _, a in ipairs(p.buffs[kind]) do
      f("%s %s (spell %s)%s%s", kind == "helpful" and "buff" or "debuff", tostring(a.name), tostring(a.spellId),
        (a.applications or 0) > 1 and (" x" .. a.applications) or "", a.isFromPlayerOrPlayerPet and " - yours" or "")
    end
  end
end

function Diag.Spells(filter)
  local p = profile()
  local list = {}
  for id, name in pairs(p.spells.known) do
    if not filter or name:lower():find(filter, 1, true) then list[#list + 1] = name .. " [" .. id .. "]" end
  end
  table.sort(list)
  f("%d spells known%s", p.spells.count or 0, filter and (", matching: " .. #list) or "")
  if filter then for i = 1, math.min(#list, 40) do P("  " .. list[i]) end end
end

function Diag.Api()
  local rows = {}
  for path, src in pairs(Compat.KNOWN) do
    local s = Compat.status[path]
    local runtime
    if not Compat.Has(path) then runtime = BAD .. "MISSING|r"
    elseif not s then runtime = DIM .. "present, not called yet|r"
    elseif s.error > 0 then runtime = BAD .. "errors " .. s.error .. "|r (" .. tostring(s.last) .. ")"
    elseif s.secret > 0 and s.ok == 0 then runtime = NOTE .. "hidden every time|r"
    else runtime = GOOD .. "ok " .. s.ok .. "|r" .. (s.secret > 0 and (", hidden " .. s.secret) or "") end
    rows[#rows + 1] = string.format("%s [%s]: %s", path, src, runtime)
  end
  table.sort(rows)
  local bad = 0
  for _, r in ipairs(rows) do if r:find("MISSING") or r:find("errors") then bad = bad + 1; P(r) end end
  f("%d APIs checked, %d missing or erroring (shown above). /eqt api all lists every one.", #rows, bad)
  return rows
end

function Diag.Dump()
  local p = profile(true)
  local realm = p.identity.realm
  local key = tostring(p.identity.name) .. ((realm and realm ~= "") and ("-" .. realm) or "")
  local api = {}
  for path, src in pairs(Compat.KNOWN) do
    local s = Compat.status[path]
    api[path] = { source = src, present = Compat.Has(path), ok = s and s.ok or 0, secret = s and s.secret or 0,
      error = s and s.error or 0, missing = s and s.missing or 0, last = s and s.last }
  end
  ns.db.snapshots[key] = { taken = time and time() or 0, version = ns.version, profile = ns.Database.Copy(p), api = api,
    events = { failed = ns.Database.Copy(ns.Events.failed), seen = ns.Database.Copy(ns.Events.seen) },
    errors = ns.Database.Copy(ns.errors) }
  f("saved a snapshot for %s. It's written to WTF/Account/<account>/SavedVariables/EquipThisNext.lua at /reload or logout.", key)
end


-- Milestone 2: the model, the sheet check, marginal values, comparisons
local function ctxOrSay()
  local ctx, why = ns.Context()
  if not ctx then P(BAD .. "can't evaluate yet:|r " .. tostring(why)) end
  return ctx
end
local function n1(x) return x and string.format("%.1f", x) or "-" end

function Diag.Model()
  local ctx = ctxOrSay(); if not ctx then return end
  local b, s = ctx.base, ctx.state
  f("target: %d level(s) above you (%s); spec: %s", ctx.offset, ns.db.targetOffset == "auto" and "auto" or "set",
    ctx.melee and "melee (DPS = auto attacks, weapon strikes, imbue, item procs, spells)" or (ctx.healer and "healer (HPS from your heals)" or "caster (DPS from your spells)"))
  if b.dps and b.dpsInfo and b.dpsInfo.table then
    local t = b.dpsInfo.table
    f("DPS %s; melee: swing %s every %.2fs; miss %.1f%% dodge %.1f%% parry %.1f%% glancing %.1f%% (-%d%%) crit %.1f%% hit %.1f%%%s; speed x%.3f%s",
      n1(b.dps), n1(s.swing), s.speed, t.miss, t.dodge, t.parry or 0, t.glance, t.glancePenalty * 100 + 0.5, t.crit, t.hit,
      t.assumedGlancing and " (glancing assumed)" or "", b.dpsInfo.speedMult,
      b.dpsInfo.flurryUptime > 0 and string.format(" (Flurry up %d%%)", b.dpsInfo.flurryUptime * 100 + 0.5) or "")
  elseif b.why.dps then f("DPS: %s", b.why.dps) end
  local asm = ns.Evaluator.Assumptions(ctx)
  if #asm > 0 then f("assumed: %s", table.concat(asm, "; ")) end
  if b.dps and b.dpsInfo.parts then
    local rows = {}
    for _, part in ipairs(b.dpsInfo.parts) do
      rows[#rows + 1] = string.format("%s %s (%d%%)%s%s", part.name, n1(part.dps), part.dps / b.dps * 100 + 0.5,
        part.procsPerMin and string.format(" [%.1f/min%s]", part.procsPerMin, part.rateSource == "assumed" and ", rate assumed" or "") or "",
        part.perMin and string.format(" [%.1f casts/min, %d a cast]", part.perMin, (part.perCast or (part.rate and part.dps / part.rate) or 0) + 0.5) or "")
    end
    P("  DPS parts: " .. table.concat(rows, ", "))
    if b.dpsInfo.procStats then
      local st = {}
      for k, v in pairs(b.dpsInfo.procStats) do st[#st + 1] = string.format("%s +%.1f", ns.StatDefs.NAMES[k] or k, v) end
      P("  procs and use effects, averaged: " .. table.concat(st, ", "))
    end
  end
  if b.hps then
    local rows = {}
    for _, part in ipairs(b.hpsInfo.parts) do rows[#rows + 1] = string.format("%s %s (%.1f/min, %d a cast)", part.name, n1(part.hps), part.perMin, part.perCast + 0.5) end
    f("HPS %s: %s%s", n1(b.hps), table.concat(rows, ", "),
      b.hpsInfo.manaPerSec > 0 and string.format("; %.2f healing per mana", b.hps / b.hpsInfo.manaPerSec) or "")
  end
  if b.tps then
    local src = {}
    for _, x in ipairs(ctx.threat or {}) do src[#src + 1] = string.format("%s %+g%%%s", x.name, x.pct, x.mask == 127 and "" or " (some schools)") end
    f("threat%s: %s a second%s", ctx.tank and " (you're tanking)" or "", n1(b.tps), #src > 0 and (" (" .. table.concat(src, ", ") .. ")") or " (no threat modifiers on you)")
  end
  local pv = ns.Evaluator.PvP(ctx.state, ctx)
  if pv.sustained or pv.ehp then
    f("PvP vs a player like you: burst %s in %ds, sustained %s DPS (armor cuts %d%%), survival %s EHP",
      pv.burst and string.format("%d", pv.burst + 0.5) or "-", ns.Evaluator.BURST, n1(pv.sustained), pv.armorReduction * 100 + 0.5,
      pv.ehp and string.format("%d", pv.ehp + 0.5) or "-")
  end
  local mi = b.manaInfo
  if mi then
    f("mana: the rotation costs %.1f a second; a %ds fight gives %.1f (pool / length + %.1f regen while casting)%s",
      mi.cost, mi.fight, mi.available, ctx.state.regenCast or 0,
      mi.limit < 1 and string.format(": spells cast %d%% as often", mi.limit * 100 + 0.5) or ": enough")
  end
  if ctx.resSick then P("Resurrection Sickness is on you: your stats are lowered, so these numbers are off until it wears off.") end
  local rot = ctx.rotation or {}
  f("rotation: %s", rot.source == "measured" and (rot.auto and "learned from your fights" or "learned from your fights (/eqt measure)")
    or rot.source == "none" and "your spells aren't counted until /eqt measure learns how you use them"
    or rot.source == "logs" and string.format("from Warcraft Logs (%s players of %s, %s): /eqt measure learns yours",
      tostring(rot.players), rot.borrowed and (rot.borrowed .. ", your class's closest logged spec") or "your spec",
      ns.Evaluator.LogsWhere(rot))
    or "assumed (/eqt measure learns yours)")
  local trail = ns.ModelInputs.TrailText(ctx.rotationTrail)
  if trail then f("  where from, in order tried: %s", trail) end
  if rot.source == "measured" and next(rot.scale or {}) then
    P("  (casts counted in your fights and damage a cast as seen there, so each ability keeps its share of your damage: Forever's spells can hit harder than Blizzard's data says, and the target's armor, which the model leaves out, cuts physical hits. DPS parts' casts a minute are a minute of auto-attacking as measured, which the target's armor shortens, so they read high; the counted line below is a minute of fighting)")
  elseif rot.source == "measured" and (ctx.melee or ctx.ranged) and next(rot.rates or {}) then
    P("  (spells' casts a minute read high by the target's armor, which the model leaves out; that keeps their share of your damage, which is what the verdicts use, as in your fights)")
  end
  -- (6.0 M4) how sure, and why not more
  if ctx.confidence then
    local why = {}
    for _, x in ipairs(ctx.confidence.factors) do if x.level ~= "high" then why[#why + 1] = x.what:lower() .. ": " .. x.why end end
    f("confidence: %s%s", ctx.confidence.level, #why > 0 and (" (" .. table.concat(why, "; ") .. ")") or "")
    -- (6.0 M5) the Warcraft Logs reference: when it was pulled, and where you sit among your spec
    local m, Ref = ns.Reference.Meta(), ns.Reference
    local age = Ref.AgeDays("raids")
    f("reference: %s, raid kills %s pulled %s%s (%d fights), dungeon pulls %s pulled %s (%d fights)", m.source or "?",
      Ref.Span("raids") or "", m.pulled or "?", age and string.format(", %d days ago", age) or "", m.raids and m.raids.fights or 0,
      Ref.Span("packs") or "", m.packs and m.packs.pulled or "none", m.packs and m.packs.fights or 0)
    local okB, b = pcall(ns.Insights.Benchmark, ctx, "single")
    if okB and b and b.tank and b.none then
      f("tanks' numbers: none logged for your spec (damage dealers' never used for a tank)")
    elseif okB and b and not b.none and b.enough then
      f((b.tank and "tanks'" or "raiders'") .. " %s: P25 %.0f / median %.0f / P75 %.0f%s (%d players)%s", b.metric, b.ref.p25, b.ref.p50, b.ref.p75,
        b.ref.p90 and string.format(" / P90 %.0f", b.ref.p90) or "", b.ref.n,
        b.you and b.band and string.format("; yours %.0f (%s, %s)", b.you, b.band, b.match or "?")
        or (b.you and string.format("; yours %.0f not placed (%s): %s", b.you, b.match or "?", b.why or ""))
        or (b.why and ("; yours not placed: " .. b.why) or ""))
    end
  end
  -- the fight recorder (6.0): fights by how many enemies, how sure each profile is, and what it left out
  local key = ns.Evaluator.RotationKey(ctx.profile)
  local log = ns.Personal.FightLog(ns.db, key)
  if log and log.skipped then
    local pr, parts = log.profiles or {}, {}
    for _, name in ipairs({ "single", "small", "large" }) do
      local x = pr[name]
      if x then
        parts[#parts + 1] = string.format("%s %d (confidence: %s%s%s)", ({ single = "single target", small = "small packs (2-3)", large = "large packs (4+)" })[name],
          x.fights, x.confidence, x.se and string.format(", +/-%.1f points on %s", x.se, x.top == "Attack" and "auto attack" or tostring(x.top)) or "",
          x.outliers > 0 and string.format("; %d unusual fight(s) weighted down", x.outliers) or "")
      end
    end
    f("your fights: %s; gear is judged on single target%s", table.concat(parts, ", "),
      log.fights < ns.FightRecorder.LEARN_AFTER and string.format(" (learns at %d)", ns.FightRecorder.LEARN_AFTER) or "")
    f("left out: %d auto-attacking under %d%% of the time, %d where enemies couldn't be counted%s",
      log.skipped.uptime, ns.FightRecorder.MIN_UPTIME * 100, log.skipped.unknown,
      log.restarts > 0 and string.format("; %d respec(s): each build learned apart", log.restarts) or "")
    -- (6.0.1) where they were (GetInstanceInfo + ENCOUNTER_START): "world 3, raid boss 2, unknown 5"
    local FR, sp = ns.FightRecorder, ns.FightRecorder.Spec(ns.db, key)
    local WHERE = { world = "world", dungeon = "dungeon", raid = "raid trash", boss = "raid boss", pvp = "PvP", unknown = "unknown (before 6.0.1)" }
    local seen = {}
    for _, name in ipairs({ "single", "small", "large" }) do
      for k, C in pairs(sp and sp.profiles[name] and sp.profiles[name].contexts or {}) do seen[k] = (seen[k] or 0) + (C.fights or 0) end
    end
    local wparts = {}
    for _, k in ipairs(FR.CONTEXTS) do if seen[k] then wparts[#wparts + 1] = string.format("%s %d", WHERE[k], seen[k]) end end
    if #wparts > 0 then f("where: %s (now: %s)", table.concat(wparts, ", "), WHERE[FR.Where()] or "?") end
    if FR.prepullAdded then f("last fight: %d cast(s) from the %.1f s before the pull counted with it", FR.prepullAdded, FR.PREPULL) end
    -- (6.0.1) how sure, each on its own (single target), with why
    local okP, pr = pcall(ns.Insights.Profiles, ctx)
    local okB2, bb = pcall(ns.Insights.Benchmark, ctx, "single")
    local dims = {}
    for k, d in pairs(okP and pr.list[1] and pr.list[1].dims or {}) do dims[k] = d end
    for k, d in pairs(okB2 and bb and bb.dims or {}) do dims[k] = d end
    local dparts = {}
    for _, k in ipairs({ "rotation", "damage", "healing", "placement", "reference" }) do
      local d = dims[k]
      if d then dparts[#dparts + 1] = string.format("%s %s (%s)", k, d.level, d.why or "") end
    end
    if #dparts > 0 then f("how sure (single target): %s", table.concat(dparts, "; ")) end
    local obs = ns.Personal.Observed(ns.db, key, "single")
    if obs then
      local model = {}
      for _, p in ipairs(b.dpsInfo and b.dpsInfo.parts or {}) do model[p.name] = p end
      local names, rows = {}, {}
      for n, o in pairs(obs) do if o.castsPerMin then names[#names + 1] = n end end
      table.sort(names, function(x, y) return obs[x].share > obs[y].share end)
      for _, n in ipairs(names) do
        local o, m = obs[n], model[n]
        local per = m and (m.modelPerCast or m.perCast or (m.rate and m.rate > 0 and m.dps / m.rate)) or nil
        rows[#rows + 1] = string.format("%s %.1f/min%s", n, o.castsPerMin,
          not m and " (not in the model)" or o.damagePerCast and string.format(", %d a cast%s", o.damagePerCast + 0.5, per and string.format(" (model %d)", per + 0.5) or "") or "")
      end
      if #rows > 0 then f("counted in your single-target fights, a minute of fighting: %s", table.concat(rows, "; ")) end
      local odd = {}
      for _, e in ipairs(log.unusual or {}) do odd[#odd + 1] = string.format("%.2f (limit %.2f)", e.d, e.limit) end
      if #odd > 0 then f("unusual single-target fights, how far each damage split was from your usual one (0 to 2): %s", table.concat(odd, ", ")) end
    end
    if log.counts and #log.counts > 0 then
      f("enemies in your latest fights, Blizzard's meter / nameplates (latest first; 1/1 is single target): %s", table.concat(log.counts, ", "))
    end
    if log.readings and #log.readings > 0 then
      f("auto attacks vs the model's, latest fight first: %s%% (target armor and the run-in count as not attacking)",
        table.concat(log.readings, ", "))
    end
  end
  if b.ehp then
    local e = b.ehpInfo
    f("EHP %d: %d health, you take %.1f%% of the damage (melee %.1f%%: armor cuts %.1f%%%s; spells %.1f%%)",
      b.ehp + 0.5, s.health, e.taken * 100, e.melee * 100, e.armorReduction * 100, e.assumedK and " (armor formula assumed)" or "",
      e.spell * 100)
  end
  for _, note in ipairs(ctx.talents.notes) do P("talent: " .. note) end
end

-- Milestone 4: abilities and imbues as the model reads them
function Diag.Abilities()
  local ctx = ctxOrSay(); if not ctx then return end
  local A = ctx.profile.abilities or {}
  for id, sp in pairs(A.spells or {}) do
    f("%s (%d): %s%s", ns.SpellAPI.Name(id) or "?", id, tostring(sp.desc), sp.cooldownText and (" [" .. sp.cooldownText .. "]") or "")
  end
  for slot, im in pairs(A.imbues or {}) do
    f("imbue on slot %d: enchant %s, your spell %s: %s", slot, tostring(im.enchantID), tostring(im.castSpell), tostring(im.desc or im.procDesc))
  end
  for _, n in ipairs(ctx.abilities.notes) do P("model: " .. n) end
  if #ctx.abilities.notes == 0 then P("no damage abilities or imbues modelled for you yet") end
  local fx = {}
  for _, e in ipairs(ctx.state.effects or {}) do fx[#fx + 1] = string.format("%s: %s", tostring(e.item), e.kind) end
  f("item effects counted: %s", #fx > 0 and table.concat(fx, "; ") or "none")
end

-- Milestone 4: the model against Blizzard's own damage meter, for your last fight. Compared as
-- shares of the damage the model covers (so downtime and spells it doesn't model don't skew it).
-- (Forever's damage meter calls auto attacks "Attack", spell 6603: seen in game 0.4.1)
local MATCH = { ["auto attack"] = { "^attack$", "auto attack", "^melee$" }, ["off-hand"] = { "off%-hand", "offhand" } }
local function matches(partName, spellName)
  local s, key = spellName:lower(), partName:lower()
  for _, w in ipairs(MATCH[key] or { (key:gsub(" %d+$", "")) }) do if s:find(w) then return true end end
  return false
end
-- /eqt measure [last|reset]: all fights since the meter's reset (default), or the last one
-- Milestone 6: how long the model takes in the game, and the addon's memory
function Diag.Bench()
  local C = ns.Compat
  local function now() local ok, t = C.Call("debugprofilestop"); return ok and type(t) == "number" and t or nil end
  local t0 = now()
  if not t0 then return P("no profiling timer here (debugprofilestop)") end
  ns.evalContext = nil
  local ctx = ns.Context()
  local tc = now() - t0
  if not ctx then return P("can't evaluate yet") end
  local items = {}
  for _, it in pairs(ctx.profile.equipment.slots) do if it.loaded and not it.empty then items[#items + 1] = it end end
  for _, it in ipairs(ctx.profile.bags or {}) do items[#items + 1] = it end
  local n, worst = 0, 0
  local t1 = now()
  for _, it in ipairs(items) do
    local a = now()
    ns.Evaluator.Compare(ctx, it)
    worst = math.max(worst, now() - a)
    n = n + 1
  end
  local total = now() - t1
  f("baseline (your character, rotation, models): %.2f ms; %d comparisons: %.2f ms each, slowest %.2f ms", tc, n, n > 0 and total / n or 0, worst)
  local function mem()
    C.Call("UpdateAddOnMemoryUsage")
    local ok, kb = C.Call("GetAddOnMemoryUsage", ns.name)
    return ok and type(kb) == "number" and kb or nil
  end
  local before = mem()
  pcall(collectgarbage, "collect")   -- (once, on request: the meter counts garbage not collected yet)
  local after = mem()
  if before then f("memory: %d KB, %s KB after a garbage collection", before + 0.5, after and string.format("%d", after + 0.5) or "?") end
  local snaps, meas = 0, #(ns.db.measurements or {})
  for _ in pairs(ns.db.snapshots or {}) do snaps = snaps + 1 end
  local kept = 0
  for _ in pairs(ns.GENERATED and ns.GENERATED.spells or {}) do kept = kept + 1 end
  f("of which: saved data (%d dump snapshot(s): /eqt dump clear removes them; %d measurements), caches (%d items, %d comparisons), spell data (%d spells%s)",
    snaps, meas, ns.Cache.Count("item"), ns.Cache.Count("evaluation"), kept,
    ns.GENERATED and ns.GENERATED.prunedTo and (", " .. ns.GENERATED.prunedTo .. " only") or ", every class")
end

function Diag.Measure(arg)
  local Meter = ns.MeterAPI
  local ok, why = Meter.Available()
  if not ok then return P("Blizzard's damage meter isn't available: " .. tostring(why)) end
  if ns.Compat.InCombat() then return P("after the fight: the damage meter is hidden in combat") end
  if arg == "reset" then
    Meter.Reset()
    return P("damage meter cleared (Blizzard's own meter too). Fight 15-20 mobs as you normally do, then /eqt measure.")
  end
  local sessions = Meter.Sessions()
  if #sessions == 0 then return P("no finished fight yet: fight 15-20 mobs as you normally do (/eqt measure reset first), then /eqt measure") end
  local guid = ns.Compat.Value("UnitGUID", "player")
  local m, why2, dur, label, fights
  if arg == "last" then
    local sess = Meter.LastSession()
    m, why2 = Meter.MySpells(sess.id, guid)
    dur, label, fights = sess.duration or 0, "last fight (" .. tostring(sess.name) .. ")", { sess }
  else
    m, why2 = Meter.MySpells("overall", guid)
    dur, label, fights = Meter.OverallDuration() or 0, #sessions .. " fight(s) since the meter's reset", sessions
  end
  if not m then return P(tostring(why2)) end
  local ctx = ctxOrSay(); if not ctx then return end
  local b = ctx.base
  local dparts = b.dpsInfo and b.dpsInfo.parts or {}
  f("%s: %ds in combat, %d damage%s", label, dur + 0.5, m.total, dur > 0 and string.format(", %.1f DPS", m.total / dur) or "")
  -- short fights: an ability used on cooldown is also used at each pull (floor(fight / cooldown) + 1
  -- times, not fight / cooldown): the model's share is adjusted to the fights' lengths
  local strikeFactor = {}
  local learned = ctx.rotation and ctx.rotation.strikes or {}
  for _, st in ipairs(ctx.abilities.strikes or {}) do
    if learned[st.name] then break end   -- (a learned rate already has the pulls in it)
    local real, steady = 0, 0
    for _, fgt in ipairs(fights) do
      if fgt.duration and fgt.duration > 0 then
        real = real + math.floor(fgt.duration / st.cooldown) + 1
        steady = steady + fgt.duration / st.cooldown
      end
    end
    if steady > 0 then strikeFactor[st.name] = real / steady end
  end
  -- which measured spells each model part is
  local measured, covered, modelTotal = {}, 0, 0
  local used = {}
  for _, part in ipairs(dparts) do
    local amt = 0
    for id, a in pairs(m.spells) do
      local name = ns.SpellAPI.Name(id) or tostring(id)
      if not used[id] and matches(part.name, name) then amt = amt + a; used[id] = true end
    end
    measured[part.name] = amt
    covered = covered + amt
    modelTotal = modelTotal + part.dps * (strikeFactor[part.name] or 1)
  end
  local rec = { time = time and time() or 0, duration = dur, total = m.total, level = ctx.state.level, offset = ctx.offset, fights = #fights,
    key = ns.Evaluator.RotationKey(ctx.profile), parts = {}, other = {}, healing = {} }
  local heal = Meter.MySpells(arg == "last" and fights[1].id or "overall", guid, Meter.HEALING_DONE)
  for id, a in pairs(heal and heal.spells or {}) do
    local name = ns.SpellAPI.Name(id) or tostring(id)
    rec.healing[name] = (rec.healing[name] or 0) + a
  end
  P("share of the damage the model covers (model vs measured):")
  for _, part in ipairs(dparts) do
    local ms = covered > 0 and measured[part.name] / covered or 0
    local mo = part.dps * (strikeFactor[part.name] or 1) / modelTotal
    local ratio = mo > 0 and ms / mo or 0
    local agree = covered > 0 and ms >= 0.05 and ratio > 0.85 and ratio < 1.15
    f("  %s: model %d%%, measured %d%%%s", part.name, mo * 100 + 0.5, ms * 100 + 0.5,
      covered > 0 and (agree and " - agrees" or (ms < 0.05 and mo >= 0.05 and " - not seen in the fight" or "")) or "")
    rec.parts[#rec.parts + 1] = { name = part.name, model = part.dps, measured = measured[part.name] }
    if agree and part.name ~= "auto attack" then ns.db.confirmed[part.name] = true end
  end
  local other = {}
  for id, a in pairs(m.spells) do
    if not used[id] then
      local name = ns.SpellAPI.Name(id) or tostring(id)
      other[#other + 1] = string.format("%s %d%%", name, a / m.total * 100 + 0.5)
      rec.other[#rec.other + 1] = { id = id, name = name, amount = a }
    end
  end
  if #other > 0 then f("  not modelled yet (spells): %s", table.concat(other, ", ")) end
  if dur > 0 and b.dps then
    f("model DPS %s (always attacking) vs measured %s for the same parts over the fight (lower with downtime)",
      n1(b.dps), n1(covered / dur))
  end
  ns.db.measurements = ns.db.measurements or {}
  table.insert(ns.db.measurements, 1, rec)
  while #ns.db.measurements > 5 do table.remove(ns.db.measurements) end
  -- how you fight, learned from this measurement: used for every comparison from now on
  local rot = ns.Evaluator.LearnRotation(ctx, rec)
  if rot.source == "measured" then
    ns.db.rotation = ns.db.rotation or {}
    ns.db.rotation[rec.key] = rot
    local rows = {}
    for name, r in pairs(rot.strikes) do rows[#rows + 1] = string.format("%s %.1f", name, r * 60) end
    for name, r in pairs(rot.rates) do rows[#rows + 1] = string.format("%s %.1f", name, r * 60) end
    table.sort(rows)
    f("learned how you fight (casts a minute of fighting; you were attacking %d%% of the time in combat): %s",
      (rot.uptime or 1) * 100 + 0.5, #rows > 0 and table.concat(rows, ", ") or "nothing to learn")
    P("comparisons use this from now on (each /eqt measure updates it)")
  end
  ns.evalContext = nil; ns.Cache.Invalidate("evaluation")
end

function Diag.Sheet()
  local ctx = ctxOrSay(); if not ctx then return end
  P("gear vs the character sheet (what the sheet has beyond your gear is buffs, talents and base):")
  local parts = {}
  for _, k in ipairs({ "STR", "AGI", "STA", "INT", "SPI" }) do
    local b = ctx.beyondGear[k]
    parts[#parts + 1] = string.format("%s gear %d, sheet +%s", k, ctx.gear[k] or 0, b and tostring(b + (ctx.gear[k] or 0)) or "?")
  end
  P(table.concat(parts, "; "))
  local v = ctx.profile.stats.values
  f("attack power from gear %d, sheet bonus %s; armor from gear %d, sheet bonus %s", ctx.gear.AP or 0, tostring(v["ap.pos"]),
    ctx.gear.ARMOR or 0, tostring(v["armor.bonus"]))
  local buffs = {}
  for _, a in ipairs(ctx.profile.buffs.helpful) do buffs[#buffs + 1] = tostring(a.name) end
  f("buffs on you now: %s", #buffs > 0 and table.concat(buffs, ", ") or "none")
  local calc = ctx.profile.calc or {}
  local r = {}
  for cr, x in pairs(calc.ratingPct or {}) do if cr:find("CRIT_MELEE") or cr:find("HIT_MELEE") or cr:find("HASTE_MELEE") or cr:find("DEFENSE") or cr:find("DODGE") then r[#r + 1] = cr == "CR_DEFENSE_SKILL" and string.format("DEFENSE %.3f skill/pt", x) or string.format("%s %.3f%%/pt", (cr:gsub("CR_", "")), x) end end
  table.sort(r)
  f("rating conversions (game): %s", #r > 0 and table.concat(r, ", ") or "none read")
  local g = calc.glancing and calc.glancing[ctx.offset]
  f("glancing vs this target (game): %s", g and string.format("%.1f%% chance, %.1f%% less damage", g.chance * 100, (g.penalty or 0) * 100) or "not read")
  local off, s = math.max(0, math.min(3, ctx.offset or 0)), ctx.state
  f("target's dodge / parry before your expertise (game tables): %s / %s; your expertise %.2f%%; %s",
    calc.enemyDodge and calc.enemyDodge[off] and string.format("%.1f%%", calc.enemyDodge[off]) or "not read",
    calc.enemyParry and calc.enemyParry[off] and string.format("%.1f%%", calc.enemyParry[off]) or "not read",
    s.expertise or 0, ctx.front and "you face it (a tank): parry counts" or "from behind: no parry")
  if s.armorForm or s.armorPerDefense then
    f("armor: %s +%d%% armor from items%s", tostring(s.armorForm or "no form"), s.itemArmorPct or 0,
      s.armorPerDefense and string.format("; Thick Hide %.2f armor per Defense point%s", s.armorPerDefense,
        s.armorPerDefenseAbove and " beyond 5 x level" or "") or "")
  end
  local e = calc.armorEffect and calc.armorEffect[ctx.state.level + ctx.offset]
  f("armor reduction vs this target (game): %s", e and string.format("%.1f%%", e * 100) or "not read")
end

function Diag.Weights()
  local ctx = ctxOrSay(); if not ctx then return end
  local w = ns.Evaluator.Weights(ctx)
  P("value of 10 points of each stat (% change):")
  local rows = {}
  for _, k in ipairs(ns.Evaluator.WEIGHT_STATS) do
    local x = w[k]
    local d = x.dps and string.format("DPS %+.2f%%", x.dps * 10) or nil
    local e = x.ehp and string.format("EHP %+.2f%%", x.ehp * 10) or nil
    if (x.dps and math.abs(x.dps) > 1e-6) or (x.ehp and math.abs(x.ehp) > 1e-6) then
      rows[#rows + 1] = string.format("%s: %s", ns.StatDefs.NAMES[k] or k, table.concat({ d or "", e or "" }, " "))
    end
  end
  for _, r in ipairs(rows) do P("  " .. r) end
end

function Diag.Compare(arg)
  if not arg or arg == "" then return P("usage: /eqt compare <shift-click an item> (or an item ID)") end
  local link = arg:match("|Hitem:[^|]+|h") and arg or (tonumber(arg) and ("item:" .. arg)) or nil
  if not link then return P("give an item link or ID") end
  ns.Cache.Invalidate("evaluation", link)
  -- (with PvP, whatever the tooltip setting)
  local ctx = ns.Context()
  local had = ctx and ctx.wantPvp
  if ctx and not had then ctx.wantPvp = true; ctx.pvpBase = ns.Evaluator.PvP(ctx.state, ctx) end
  local res = ns.Tooltip.Evaluate(link)
  if ctx and not had then ctx.wantPvp = nil; ns.Cache.Invalidate("evaluation", link) end
  for _, l in ipairs(ns.Tooltip.Lines(res)) do P(l) end
  for _, o in ipairs(res.options or {}) do
    if o.status == "ok" then
      f("%s%s|r: DPS %s, EHP %s%s%s", o == res.best and NOTE or DIM, o.slotName, ns.Tooltip.Pct(o.dps) or "-", ns.Tooltip.Pct(o.ehp) or "-",
        o.hps and (", HPS " .. ns.Tooltip.Pct(o.hps)) or "", o.tps and (", threat " .. ns.Tooltip.Pct(o.tps)) or "")
      if o.pvp then
        f("   PvP: burst %s, sustained %s, survival %s", ns.Tooltip.Pct(o.pvp.burst) or "-", ns.Tooltip.Pct(o.pvp.sustained) or "-", ns.Tooltip.Pct(o.pvp.ehp) or "-")
      end
      for _, n in ipairs(o.notes or {}) do f("   %s", n) end
      for i, part in ipairs(o.parts) do
        if i > 8 then break end
        local name = part.stat == "WEAPON" and "the weapon itself (damage, speed, skill)"
          or part.stat == "EFFECTS" and "item effects (procs, use effects, ability bonuses)"
          or string.format("%+g %s", part.amount, ns.StatDefs.NAMES[part.stat] or part.stat)
        f("   %s: DPS %s, EHP %s", name, ns.Tooltip.Pct(part.dps) or "-", ns.Tooltip.Pct(part.ehp) or "-")
      end
      if o.carry and #o.carry > 0 then f("   enchant carried over: %s", table.concat(o.carry, "; ")) end
      for _, t in ipairs(o.setGained or {}) do f("   set bonus gained: %s", t) end
      for _, t in ipairs(o.setLost or {}) do f("   set bonus lost: %s", t) end
      if o.lost and #o.lost > 0 then f("   %sthe replaced item's effects (not counted): %s|r", NOTE, table.concat(o.lost, " | ")) end
    else
      f("%s%s: %s%s|r", DIM, tostring(o.slotName), o.status, o.why and (" - " .. o.why) or "")
    end
  end
  local item = ns.EquipmentScanner.ReadItem(link)
  if item.effects and #item.effects > 0 then f("%snot counted on this item:|r %s", NOTE, table.concat(item.effects, " | ")) end
  if res.reasons and #res.reasons > 0 then f("%sconfidence %s:|r %s", DIM, tostring(res.confidence), table.concat(res.reasons, "; ")) end
end

function Diag.Target(arg)
  if arg == "auto" then ns.db.targetOffset = "auto"
  elseif tonumber(arg) and tonumber(arg) >= 0 and tonumber(arg) <= 3 then ns.db.targetOffset = tonumber(arg)
  elseif arg then return P("usage: /eqt target auto, 0, 1, 2 or 3 (levels above yours; auto: +3 at the level cap, +0 below)") end
  ns.evalContext = nil; ns.Cache.Invalidate("evaluation")
  f("target: %s", ns.db.targetOffset == "auto" and "auto" or ("+" .. ns.db.targetOffset .. " levels"))
end

local HELP = {   -- (Diag.HELP: /eqt help lists these too)
  "/eqt status (or /eqt diagnostics) - addon, client, scans, slot check, events, errors, issues",
  "/eqt char - who you are, talent points per tree, counts",
  "/eqt stats [text] - every character sheet value read (filter by text, e.g. /eqt stats crit)",
  "/eqt gear - each slot: item, item level, enchant, gems, set, loaded or loading",
  "/eqt slot <slot number> - one slot's item stats (/eqt item <link> is the full working for an item)",
  "/eqt talents [all] - talents with ranks per tree (all: also the ones at 0)",
  "/eqt buffs - your buffs and debuffs (out of combat)",
  "/eqt spells [text] - spells known (with text: list the matches)",
  "/eqt api [all] - which game functions exist and how calls went",
  "/eqt model - current DPS and EHP with the attack table and talents used",
  "/eqt sheet - your gear vs the character sheet (buffs), and Blizzard's conversions",
  "/eqt defense - your defense, and miss, dodge, parry, block, crit and crushing against each attacker level",
  "/eqt weights - what 10 points of each stat change, right now",
  "/eqt compare <item link or ID> - full comparison: each slot, each stat's part, effects not counted",
  "/eqt target auto, 0, 1, 2 or 3 - target level above yours",
  "/eqt abilities - your abilities, imbue and item effects as the model counts them",
  "/eqt pvp - PvP numbers on tooltips on/off (burst, sustained, survival vs players)",
  "/eqt fight <seconds> - how long a fight lasts, for mana (default 180)",
  "/eqt learn - learning how you fight after each fight (Blizzard's damage meter) on/off",
  "/eqt share - opt in: keep anonymous fight records to send the author (/eqt report) on/off",
  "/eqt bench - how long comparisons take, and the addon's memory",
  "/eqt probe heal - your last fight's healing per spell from Blizzard's meter (totalAmount and overkillAmount)",
  "/eqt probe meter - your last fight's damage per entry from Blizzard's meter, with pets and totems marked",
  "/eqt role auto, tank or notank - tank: threat on tooltips (auto: Protection, or a threat stance/form/aura)",
  "/eqt measure [last or reset] - the model's DPS parts vs Blizzard's damage meter (all fights since reset, or the last)",
  "/eqt tooltip - comparison on item tooltips on/off",
  "/eqt scan - read everything again now",
  "/eqt dump - save everything to the SavedVariables file (for bug reports and tests); /eqt dump clear removes the saved snapshots",
  "/eqt debug - print caught errors as they happen",
}
Diag.HELP = HELP

-- /eqt probe heal (6.0.1): your last fight's healing as Blizzard's meter keeps it, per spell: its
-- totalAmount and overkillAmount. Compare with the meter window's healing and overhealing: whether
-- totalAmount leaves out overhealing isn't confirmed (Equip This! counts totalAmount as your healing).
function Diag.ProbeHeal()
  local Meter = ns.MeterAPI
  local okA, why = Meter.Available()
  if not okA then return P("Blizzard's damage meter isn't available: " .. tostring(why)) end
  local sess = Meter.LastSession()
  if not sess then return P("no finished fight in Blizzard's meter yet") end
  local h, hwhy = Meter.MyHealing(sess.id, Compat.Value("UnitGUID", "player"))
  if not h then return P("last fight: " .. tostring(hwhy)) end
  P(string.format("last fight (%s, %.0f s): healing (totalAmount) %d, overkillAmount %d, the source's totalAmount %s",
    tostring(sess.name or "?"), sess.duration or 0, h.total, h.overkill, tostring(h.source)))
  table.sort(h.spells, function(a, b) return a.total > b.total end)
  for i, sp in ipairs(h.spells) do
    if i > 8 then break end
    P(string.format("  %s: %d, overkill %s", ns.SpellAPI.Name(sp.id) or ("spell " .. sp.id), sp.total, sp.overkill and tostring(sp.overkill) or "not given"))
  end
  P("Check: does the meter window's healing for that fight match totalAmount (overhealing left out) or totalAmount + overkillAmount?")
end

-- /eqt probe meter (6.0.1): your last fight's damage per entry as Blizzard's meter keeps it, with
-- each entry's creatureName (your pet's, totem's or summon's; empty: yours) and whose Equip This!
-- counts it as. To check in game that pets and totems are told apart from you.
function Diag.ProbeMeter()
  local Meter = ns.MeterAPI
  local okA, why = Meter.Available()
  if not okA then return P("Blizzard's damage meter isn't available: " .. tostring(why)) end
  local sess = Meter.LastSession()
  if not sess then return P("no finished fight in Blizzard's meter yet") end
  local ok, src = Compat.Call("C_DamageMeter.GetCombatSessionSourceFromID", sess.id, Meter.DAMAGE_DONE, Compat.Value("UnitGUID", "player"))
  local list = ok and type(src) == "table" and Compat.Field(src, "combatSpells")
  if type(list) ~= "table" then return P("last fight: no damage listed for you") end
  P(string.format("last fight (%s, %.0f s): your damage by entry", tostring(sess.name or "?"), sess.duration or 0))
  local rows = {}
  for _, sp in ipairs(list) do
    local id, amt = Compat.Field(sp, "spellID"), Compat.Field(sp, "totalAmount")
    if type(id) == "number" and type(amt) == "number" then rows[#rows + 1] = { id = id, amt = amt, sp = sp } end
  end
  table.sort(rows, function(a, b) return a.amt > b.amt end)
  for i, r in ipairs(rows) do
    if i > 12 then break end
    local c = Compat.Field(r.sp, "creatureName")
    local who = Meter.Creature(r.sp, r.id)
    P(string.format("  %s (spell %d): %d, creatureName %s -> counted as %s", ns.SpellAPI.Name(r.id) or "?", r.id, r.amt,
      type(c) == "string" and (c ~= "" and ('"' .. c .. '"') or "empty") or "not given", who and ("your summon " .. who) or "yours"))
  end
  P("Check: your pet's, totems' and summons' damage should say \"your summon\", never \"yours\".")
end

-- /eqt defense (5.3.0): your defense and what it does against each attacker level, to check in
-- game what the model can't read: that the sheet's dodge, parry and block include your defense
-- (MODEL_ASSUMPTIONS.md, "Defense")
function Diag.Defense()
  local ctx, why = ns.Context()
  if not ctx then return P("no evaluation yet: " .. tostring(why)) end
  local s = ctx.state
  P(string.format("defense %d (5 x your level: %d); the sheet: dodge %.2f%%, parry %.2f%%, block %.2f%%%s", s.defense, s.level * 5,
    s.dodge or 0, s.parry or 0, s.block or 0, s.hasShield and "" or " (no shield: block not counted)"))
  for off = 0, 3 do
    local _, info = ns.SurvivalModel.EHP(s, { offset = off, armorEffect = ctx.armorEffect, baselineArmor = ctx.baselineArmor,
      magicShare = ctx.magicShare, magicSchools = ctx.magicSchools, swingRaw = ctx.swingRaw, tank = ctx.tank })
    local t = type(info) == "table" and info.table
    if not t then return P("no EHP: " .. tostring(info)) end
    P(string.format("  vs level %d: miss %.2f, dodge %.2f, parry %.2f, block %.2f, crit %.2f, crushing %.2f", s.level + off,
      t.miss, t.dodge, t.parry, t.block, t.crit, t.crush))
  end
  P("To check: Blizzard's Defense tooltip (character sheet) lists miss, crit and crushing per attacker level: they should match. "
    .. "Then note your sheet's Dodge, put on an item with Defense but no Agility or dodge, /eqt scan, /eqt defense: "
    .. "dodge on the sheet should change by 0.04% per Defense point (if it doesn't, tell the author: the model assumes it does).")
end

-- 6.0.1: every engine command runs under /eqt too (Init.lua sends it the words /eqt doesn't know
-- itself); /eqn stays, so older notes still work. Returns false for a word it doesn't know.
function Diag.Run(cmd, rest)
  cmd = (cmd or ""):lower()
  rest = rest or ""
  local rawRest = rest
  rest = rest ~= "" and rest:lower() or nil
  local run = {
    status = Diag.Status, diagnostics = Diag.Status, diag = Diag.Status, char = Diag.Char, stats = function() Diag.Stats(rest) end, gear = Diag.Gear,
    item = function() Diag.Item(rest) end, talents = function() Diag.Talents(rest == "all") end, buffs = Diag.Buffs,
    spells = function() Diag.Spells(rest) end,
    api = function() local rows = Diag.Api(); if rest == "all" then for _, r in ipairs(rows) do P(r) end end end,
    scan = function() profile(true); P("scanned.") ; Diag.Char() end,
    slot = function() Diag.Item(rest) end,
    model = Diag.Model, sheet = Diag.Sheet, defense = Diag.Defense, weights = Diag.Weights, abilities = Diag.Abilities, measure = function() Diag.Measure(rest) end,
    fight = function()
      local n = tonumber(rest)
      if n and n >= 10 and n <= 3600 then
        if ns.SetSetting then ns.SetSetting("fightLength", n) else ns.db.fightLength = n end   -- (Equip This!'s "Mana needs to last": 60-600 s)
        ns.evalContext = nil; ns.Cache.Invalidate("evaluation")
      end
      P(string.format("fight length for mana: %ds", ns.db.fightLength or 180))
    end,
    bench = function() Diag.Bench() end,
    probe = function()
      if rest == "heal" then return Diag.ProbeHeal() end
      if rest == "meter" then return Diag.ProbeMeter() end
      P("/eqt probe heal - your last fight's healing per spell from Blizzard's meter")
      P("/eqt probe meter - your last fight's damage per entry from Blizzard's meter, with pets and totems marked")
    end,
    learn = function()
      ns.db.learn = not ns.db.learn
      P("learning how you fight after each fight: " .. (ns.db.learn and "on" or "off"))
    end,
    share = function()
      ns.db.share = not ns.db.share
      P("anonymous fight records to share: " .. (ns.db.share and "on (class, spec, level, damage per spell; /eqt report)" or "off"))
    end,
    report = function()
      local text, n = ns.FightRecorder.ReportText()
      if n == 0 then return P("no shared fight records yet (/eqt share turns them on)") end
      for line in text:gmatch("[^\n]+") do P(line) end
    end,
    pvp = function()
      if ns.SetSetting then ns.SetSetting("pvp", not ns.db.pvp) else ns.db.pvp = not ns.db.pvp end
      ns.evalContext = nil; ns.Cache.Invalidate("evaluation")
      P("PvP on tooltips " .. (ns.db.pvp and "on (a player of your level, armored like you; no glancing blows; half physical, half magic damage)" or "off"))
    end,
    role = function()
      if rest == "auto" or rest == "tank" or rest == "notank" then
        if ns.SetSetting then ns.SetSetting("role", rest) else ns.db.role = rest end   -- (Equip This!: its "I tank" setting)
      end
      ns.evalContext = nil; ns.Cache.Invalidate("evaluation")
      local ctx = ns.Context()
      P("role: " .. tostring(ns.db.role) .. (ctx and (ctx.tank and " (tanking: threat on tooltips)" or " (not tanking)") or ""))
    end,
    compare = function() Diag.Compare(rawRest) end, target = function() Diag.Target(rest) end,
    tooltip = function() ns.db.tooltip = not ns.db.tooltip; P("tooltip " .. (ns.db.tooltip and "on" or "off")) end,
    dump = function()
      if rest == "clear" then
        local n = 0
        for _ in pairs(ns.db.snapshots or {}) do n = n + 1 end
        ns.db.snapshots = {}
        return P(n .. " snapshot(s) removed (they leave the SavedVariables file at the next /reload or logout)")
      end
      Diag.Dump()
    end,
    debug = function() ns.db.debug = not ns.db.debug; P("debug " .. (ns.db.debug and "on" or "off")) end,
  }
  local fn = run[cmd]
  if not fn then return false end
  local ok, err = ns.Safe("/eqt " .. cmd, fn)
  if ok == false then P(BAD .. "error:|r " .. tostring(err)) end
  return true
end

SLASH_EQUIPTHISENGINE1 = "/eqn"
SlashCmdList.EQUIPTHISENGINE = function(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  if not Diag.Run(cmd, rest) then for _, h in ipairs(HELP) do P(h) end end
end

ns.Events.On("PLAYER_LOGIN", "hello", function()
  if ns.bundled then return end
  ns.Print("loaded (test build " .. ns.version .. ": compares gear by modelled DPS, HPS and EHP). /eqn for commands.")
end)
