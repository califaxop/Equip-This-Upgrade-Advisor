-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Insights (6.0 M4): what Model Breakdown and /eqt model explain beyond the numbers themselves.
--   Profiles: your single-target, small-pack and large-pack fights side by side (fights, how long,
--     how many enemies, the DPS seen there, the model's DPS with that profile's rotation).
--   Abilities: per ability, what the model works out next to what was seen in your fights.
--   VsReference: how you use your abilities next to raiders on Warcraft Logs (or, for packs, players
--     in level 55-60 dungeon pulls), and whether a difference means anything (never a mistake).
--   Benchmark: where your damage a second sits among players of your spec (P25-P90), as context.
--   Confidence: one confidence for the evaluation (source, sample, freshness, completeness,
--     agreement), and per comparison (close calls, effects that aren't counted).
--   Health: what was read, what's learned, what's missing.
-- Pure: reads the context, the saved fight data (through Personal) and the reference data; writes
-- nothing. Each result is a new table.
local _, ns = ...; ns = ns.Engine
local I = ns.Module("Insights")

I.PROFILE_LABELS = { single = "Single target", small = "Small packs (2-3)", large = "Large packs (4+)" }
I.PROFILE_MIN = 3        -- fights before a profile's numbers are shown
I.MAX_LEVEL = 60

local function db() return ns.db or {} end
local function specOf(ctx)
  local FR = ns.FightRecorder
  local key = ns.Evaluator.RotationKey(ctx.profile)
  return FR and FR.Spec and FR.Spec(db(), key), key
end

-- the model's numbers with another rotation, on the same character (a proxy over ctx: nothing in
-- ctx changes)
function I.PerformanceWith(ctx, rot)
  local proxy = setmetatable({ rotation = rot }, { __index = ctx })
  return ns.Evaluator.Performance(ctx.state, proxy)
end

-- (6.0 M6) a fight profile's own model, kept per evaluation context until that profile learns
-- another fight: one Model Breakdown refresh asked for the same packs' model 4-7 times (bench6)
local profileMemo = setmetatable({}, { __mode = "k" })
I.profileRuns = 0
function I.ProfilePerformance(ctx, P, name)
  local m = profileMemo[ctx]
  if not m then m = {}; profileMemo[ctx] = m end
  local stamp = string.format("%.6f|%.6f|%.6f", P.fights or 0, P.weight or 0, P.active or 0)
  local e = m[name]
  if not (e and e.stamp == stamp and e.P == P) then
    I.profileRuns = I.profileRuns + 1
    e = { stamp = stamp, P = P, perf = I.PerformanceWith(ctx, ns.FightRecorder.RotationFrom(P, name)) }
    m[name] = e
  end
  return e.perf
end

-- the name of a model part as your fights name it: "auto attack" for "Attack", the imbue for
-- "Windfury Attack"/"Windfury Weapon" (never a totem)
function I.PartFor(parts, seenName)
  for _, p in ipairs(parts) do if p.name == seenName then return p end end
  if tostring(seenName):find("Totem") then return nil end
  for _, p in ipairs(parts) do if ns.Evaluator.PartMatches(p.name, seenName) then return p end end
  return nil
end

---------------------------------------------------------------------------
-- (6.0.1) Builds and gear behind your recent fights
---------------------------------------------------------------------------
-- your build and gear now (FightRecorder.TalentBuild / GearBuild), worked out once per character read
local nowMemo = setmetatable({}, { __mode = "k" })
function I.Now(ctx)
  local p = ctx.profile or {}
  local m = nowMemo[p]
  if not m then
    local FR = ns.FightRecorder
    m = { talents = FR.TalentBuild(p), gear = FR.GearBuild(p) }
    nowMemo[p] = m
  end
  return m
end
-- what the recent fights of a profile were played with, next to now: { recent, fewerPoints (same
-- talents, fewer points: before your latest points), otherBuild (another build), unknownBuild (not
-- recorded: before 6.0.1, or talents unread), otherGear, otherWeapons (of those), unknownGear }
function I.History(ctx, P)
  local now = I.Now(ctx)
  local out = { recent = 0, fewerPoints = 0, otherBuild = 0, unknownBuild = 0, otherGear = 0, otherWeapons = 0, unknownGear = 0 }
  for _, e in ipairs(P and P.recent or {}) do
    out.recent = out.recent + 1
    if not e.tf or not now.talents then out.unknownBuild = out.unknownBuild + 1
    elseif e.tf ~= now.talents.fp then
      if (e.tp or 0) < now.talents.points then out.fewerPoints = out.fewerPoints + 1 else out.otherBuild = out.otherBuild + 1 end
    end
    if not e.gf or not now.gear then out.unknownGear = out.unknownGear + 1
    elseif e.gf ~= now.gear.fp then
      out.otherGear = out.otherGear + 1
      if e.gw ~= now.gear.weapons then out.otherWeapons = out.otherWeapons + 1 end
    end
  end
  return out
end
-- that, in words (nil when every recent fight was with today's build and gear)
function I.HistoryText(h)
  if not h or h.recent == 0 then return nil end
  local parts = {}
  if h.fewerPoints > 0 then parts[#parts + 1] = string.format("%d before your latest talent points", h.fewerPoints) end
  if h.otherBuild > 0 then parts[#parts + 1] = string.format("%d with other talents", h.otherBuild) end
  if h.otherGear > 0 then
    parts[#parts + 1] = string.format("%d in other gear%s", h.otherGear, h.otherWeapons > 0 and string.format(" (%d with other weapons)", h.otherWeapons) or "")
  end
  local unknown = math.max(h.unknownBuild, h.unknownGear)
  if unknown > 0 then parts[#parts + 1] = string.format("%d without a record of talents or gear (from before 6.0.1)", unknown) end
  if #parts == 0 then return nil end
  return string.format("Of your last %d fights: %s.", h.recent, table.concat(parts, ", "))
end

---------------------------------------------------------------------------
-- Profiles
---------------------------------------------------------------------------
-- { list = { { name, label, fights, confidence, se, top, seconds, enemies, seenDps, seenHps,
--   medianDps, medianHps, medianOf, totalSeconds, modelDps, ready, gear } }, gear = { profile, source, why } }
-- (6.0.1) seenDps / seenHps: all the profile's damage (healing) over all its time, each fight weighing
-- its length (FightRecorder.Totals; healing only over the seconds it was read in, nil when none);
-- medianDps / medianHps: the median recent fight's, apart (medianOf: how many fights). 6.0.0 averaged
-- the fights' DPS, so a 10 s burst counted as much as a 5-minute fight.
function I.Profiles(ctx)
  local FR = ns.FightRecorder or {}
  local sp, key = specOf(ctx)
  local log = ns.Personal.FightLog(db(), key)
  local out = { list = {}, key = key, healer = (ctx.healer and not ctx.tank) or nil }
  for _, name in ipairs(FR.PROFILES or { "single", "small", "large" }) do
    local P = sp and sp.profiles[name]
    local x = { name = name, label = I.PROFILE_LABELS[name], fights = 0, gear = name == "single" }
    if P then
      local pr = log and log.profiles and log.profiles[name] or {}
      x.fights, x.confidence, x.se, x.top = math.floor(P.fights + 0.5), pr.confidence, pr.se, pr.top
      local w, secs, foes = 0, 0, 0
      for _, e in ipairs(P.recent or {}) do
        local ew = e.w or 1
        w = w + ew; secs = secs + (e.seconds or 0) * ew; foes = foes + (e.enemies or 1) * ew
      end
      if w > 0 then x.seconds, x.enemies, x.recent = secs / w, foes / w, #P.recent end
      local tot = FR.Totals(P)
      x.totalSeconds = tot.seconds
      if tot.dps and tot.damage > 0 then x.seenDps = tot.dps end
      if tot.hps and tot.healing > 0 then x.seenHps = tot.hps end
      x.medianDps, x.medianOf = FR.MedianOf(P, "dps")
      x.medianHps = FR.MedianOf(P, "hps")
      x.history = I.History(ctx, P)
      -- (6.0.1) where the fights were: { [context] = { seconds, damage, healing, healSeconds, fights, dps, hps } }
      x.contexts = {}
      for k in pairs(P.contexts or {}) do x.contexts[k] = FR.ContextTotals(P, { k }) end
      x.dims = { rotation = I.RotationSureness(P), damage = I.OutputSureness(P, "dps", "damage"),
        healing = I.OutputSureness(P, "hps", "healing") }
      x.ready = P.fights >= I.PROFILE_MIN and P.active > 0
      if x.ready then
        local perf = I.ProfilePerformance(ctx, P, name)
        x.modelDps = perf and perf.dps
        -- (test20) the share of the fights you were attacking: the model's number over the whole fight
        if P.duration > 0 then x.attacking = math.min(1, P.active / P.duration) end
      end
    end
    out.list[#out.list + 1] = x
  end
  -- what gear is judged on, and why
  local rot, trail = ctx.rotation or {}, ctx.rotationTrail or {}
  local single = out.list[1]
  if rot.source == "measured" and rot.auto then
    local now = I.Now(ctx).talents
    local before = rot.build and now and rot.build ~= now.fp and sp and sp.build and sp.build.fp == now.fp
      and sp.profiles.single.learnedAt == 0
    out.gear = { profile = "single", source = "yours", why = before and "learned from your single-target fights with your previous talents, until your new ones are learned"
      or "learned from your single-target fights", previousBuild = before or nil }
  elseif rot.source == "measured" then
    out.gear = { profile = "single", source = "yours", why = "your own measurement (/eqt measure)" }
  else
    local need = FR.LEARN_AFTER or 10
    out.gear = { profile = "single", source = trail.chosen == "reference" and "Warcraft Logs" or "default",
      why = string.format("%d of the %d single-target fights it needs to learn yours", single.fights, need) }
  end
  return out
end

---------------------------------------------------------------------------
-- Abilities: modelled next to seen
---------------------------------------------------------------------------
-- rows = { { name, model = { share, perMin, perCast, basePerCast }, seen = { share, perMin, perCast } } },
-- sorted by the larger share. profile: "single" (default) | "small" | "large". For single the model
-- is the one gear is judged with; for packs, that profile's own rotation.
function I.Abilities(ctx, profile)
  profile = profile or "single"
  local FR = ns.FightRecorder or {}
  local sp, key = specOf(ctx)
  local P = sp and sp.profiles[profile]
  local perf, notReady = ctx.base, nil
  if profile ~= "single" then
    -- (what you did shows from the first fight; the model's numbers from PROFILE_MIN: test15)
    if P and P.fights >= I.PROFILE_MIN and P.active > 0 then perf = I.ProfilePerformance(ctx, P, profile)
    else perf, notReady = nil, true end
  end
  local parts = perf and perf.dpsInfo and perf.dpsInfo.parts or {}
  local total = perf and perf.dps or 0
  local rows, byPart = {}, {}
  -- (6.0.2) the share of the fights' time you were auto-attacking: the model's numbers a minute are
  -- while attacking; times this, a minute of fighting, as your counted casts are
  local attacking = P and (P.duration or 0) > 0 and math.min(1, (P.active or 0) / P.duration) or 1
  for _, p in ipairs(parts) do
    -- (6.0.1: spell: a spell, which armor and dodges don't touch; dot: with damage over time, which a
    -- target dying or a cast again cuts short; for the reasons the seen damage a cast can be lower)
    local spl = ctx.spells and ctx.spells[p.name]
    local r = { name = p.name, model = { share = total > 0 and p.dps / total or 0, perMin = p.perMin or p.procsPerMin,
      perCast = p.perCast, basePerCast = p.modelPerCast or p.perCast, dps = p.dps,
      spell = spl ~= nil or nil, dot = spl and spl.dot ~= nil or nil } }
    -- (6.0.2) the model's own times a minute (of fighting) and damage each time, for rows your fights
    -- can't count (Blizzard's meter has no hits): auto attacks a swing, procs a hit (Windfury Weapon's
    -- 2 extra attacks each count), the rest a cast. Before the target's armor.
    local c = p.calc or {}
    if c.kind == "auto" or c.kind == "offhand" or c.kind == "autoShot" then
      r.model.unit, r.model.unitPerMin, r.model.unitDamage = "swing", c.perMin and c.perMin * attacking, c.perHit
    elseif p.procsPerMin and c.perHit then
      r.model.unit, r.model.unitPerMin, r.model.unitDamage = "hit", p.procsPerMin * (c.attacks or 1) * attacking, c.perProc and c.perProc / (c.attacks or 1) or c.perHit
    elseif p.perMin and p.perCast then
      r.model.unit, r.model.unitPerMin, r.model.unitDamage = "cast", p.perMin * attacking, p.perCast
    end
    rows[#rows + 1] = r; byPart[p] = r
  end
  local seen = ns.Personal.Observed(db(), key, profile)
  -- (6.0.2) each row's damage a second in your fights: its share of their damage x their damage a
  -- second (all of it over all their time, as the Observed line has it). The meter gives each
  -- ability's total only, not its hits, so auto attacks and procs get this, not a damage a hit.
  local totals = P and FR.Totals and FR.Totals(P)
  local seenDps = totals and totals.damage > 0 and totals.dps or nil
  -- (test20) before a pack profile has its own model, names as the single-target model has them
  -- ("Attack" is auto attack, "Windfury Weapon" your imbue's part), and one row each
  local named = {}
  local baseParts = notReady and ctx.base and ctx.base.dpsInfo and ctx.base.dpsInfo.parts or {}
  for n, o in pairs(seen or {}) do
    if (o.share or 0) >= 0.005 then
      local p = I.PartFor(parts, n)
      local r = p and byPart[p]
      local bp = not r and notReady and I.PartFor(baseParts, n)
      if bp then r = named[bp.name] end
      if not r then
        r = { name = bp and bp.name or n, notModelled = not notReady or nil }; rows[#rows + 1] = r
        if bp then named[bp.name] = r end
      end
      local s = r.seen or { share = 0 }
      s.share = s.share + o.share
      if seenDps then s.dps = (s.dps or 0) + o.share * seenDps end
      s.perMin = o.castsPerMin or s.perMin
      s.perCast = o.damagePerCast or s.perCast
      r.seen = s
    end
  end
  local function size(r) return math.max(r.model and r.model.share or 0, r.seen and r.seen.share or 0) end
  table.sort(rows, function(a, b)
    local x, y = size(a), size(b)
    if x ~= y then return x > y end
    return a.name < b.name
  end)
  return { rows = rows, profile = profile, dps = total, seenFights = P and P.fights or 0, notReady = notReady }
end

---------------------------------------------------------------------------
-- You next to Warcraft Logs
---------------------------------------------------------------------------
-- what raiders (the reference) do with an ability next to you, and what it means:
-- verdict = "few" (not enough of your fights), "missing" (you don't have it), "context" (raiders are
-- level 60 on raid bosses; you aren't), "similar", "more" (you use it more), "less" (a possible
-- opportunity: you use it clearly less, it's a real part of raiders' damage, same setting)
I.MIN_DIFF = 0.25        -- a relative difference in casts a minute below this is normal variation
I.MIN_SHARE = 0.05       -- raiders' share of damage below this: not worth pointing out
I.MIN_CASTS = 10         -- your casts of it (faded) before a difference can mean anything

local function knows(ctx, name)
  if ctx.spells and ctx.spells[name] then return true end
  for _, st in ipairs(ctx.abilities and ctx.abilities.strikes or {}) do if st.name == name then return true end end
  for _, n in pairs(ctx.profile.spells and ctx.profile.spells.known or {}) do
    if tostring(n):gsub(" %(.*%)$", "") == name then return true end
  end
  return false
end

-- profile: "single" (raiders on raid bosses, the default) or "small" / "large" (6.0 M5: players of
-- your spec in pulls of 2-3 or 4+ enemies, level 55-60 dungeons; damage dealers only)
function I.VsReference(ctx, profile)
  profile = profile or "single"
  local Ev = ns.Evaluator
  local logs, borrowed
  if profile == "single" then
    logs, borrowed = Ev.LogsFor(ctx)
  elseif not ctx.healer then
    logs = ns.Reference.PackRotation(Ev.RotationKey(ctx.profile), profile)
  end
  if not logs then return { none = true, profile = profile } end
  local sp, key = specOf(ctx)
  local P = sp and sp.profiles[profile]
  local seen = ns.Personal.Observed(db(), key, profile) or {}
  local log = ns.Personal.FightLog(db(), key)
  local conf = log and log.profiles and log.profiles[profile] and log.profiles[profile].confidence
  local level = ctx.state and ctx.state.level or 0
  local out = { players = logs.players, fights = logs.fights, borrowed = borrowed, classic = logs.classic, rows = {},
    level = level, yourFights = P and math.floor(P.fights + 0.5) or 0, confidence = conf, profile = profile,
    packs = profile ~= "single", context = level < I.MAX_LEVEL or borrowed ~= nil or logs.classic == true }
  local list = ctx.healer and logs.healing or logs.damage
  local seconds = P and ns.FightRecorder.ObservedDuration and ns.FightRecorder.ObservedDuration(P) or 0
  for _, a in ipairs(list or {}) do
    local mine
    for n, o in pairs(seen) do
      if n == a.name or (a.name == "auto attack" and Ev.PartMatches("auto attack", n)) or (a.name == "auto shot" and Ev.PartMatches("auto shot", n))
        or (a.name:find(" Weapon$") and Ev.IsImbueDamage(n) and n:match("^%a+") == a.name:match("^%a+")) then
        mine = mine or { share = 0 }
        -- (6.0.1) a healer's next to raiders' healing split, everyone else's damage split: each over its own total
        mine.share = mine.share + ((ctx.healer and o.healingShare or o.damageShare or o.share) or 0)
        mine.perMin = o.castsPerMin or mine.perMin
      end
    end
    local r = { name = a.name, ref = { share = a.share, perMin = a.cpm }, you = mine }
    local ab = P and P.abilities[a.name]
    local casts = ab and ab.casts or 0
    if a.cpm and mine and mine.perMin and a.cpm > 0 then r.diff = (mine.perMin - a.cpm) / a.cpm end
    if a.name ~= "auto attack" and a.name ~= "auto shot" and not a.name:find(" Weapon$") and not knows(ctx, a.name) then
      r.verdict = "missing"
    elseif not P or (conf ~= "established" and conf ~= "high" and conf ~= "developing") then
      r.verdict = "few"
    elseif out.context then
      r.verdict = "context"
    elseif not r.diff then
      r.verdict = "similar"
    else
      -- your rate's own noise (casts counted: Poisson) against the difference
      local se = seconds > 0 and math.sqrt(math.max(casts, 1)) / seconds * 60 or math.huge
      local big = math.abs(r.diff) >= I.MIN_DIFF and math.abs(mine.perMin - a.cpm) > 2 * se and casts >= I.MIN_CASTS
      if not big then r.verdict = "similar"
      elseif r.diff > 0 then r.verdict = "more"
      elseif a.share >= I.MIN_SHARE then r.verdict = "less"
      else r.verdict = "similar" end
    end
    out.rows[#out.rows + 1] = r
  end
  return out
end

---------------------------------------------------------------------------
-- Benchmarks (6.0 M5)
---------------------------------------------------------------------------
-- where your damage a second sits among players of your spec on Warcraft Logs, for a profile:
-- single target next to raid boss kills, small/large packs next to pulls of 2-3 / 4+ enemies.
-- { context, metric, ref = { n, fights, p25, p50, p75, p90 }, enough (P25-P75 known), you (the damage
-- a second seen in your fights, damage dealers at level 60 with 3+ fights only), band, why (why no
-- band) } or { none = true }. Context only: raiders have raid buffs, other gear and other fights.
I.BANDS = { { "p90", "above P90" }, { "p75", "P75 to P90" }, { "p50", "the median to P75" }, { "p25", "P25 to the median" } }
---------------------------------------------------------------------------
-- (6.0.1) How sure, apart
---------------------------------------------------------------------------
-- each of these on its own: "insufficient", "low", "moderate", "high" { level, why }
--   rotation: how sure your casts a minute are (the standard error of their mean over your fights'
--     counted casts; test: short fights vary a lot fight to fight, and more fights still make it surer)
--   damage / healing: how steady your damage (healing) a second is (the standard error of its mean)
--   placement: where you sit among the logged players: how alike your fights are to theirs, and how many
--   reference: how many logged players are behind their numbers
I.DIM_MIN = 3                       -- fights with the number before any level
I.ROTATION_SE = { 0.08, 0.15 }      -- casts a minute: standard error over mean at or under: high, moderate (else low)
I.OUTPUT_SE = { 0.05, 0.10 }        -- damage/healing a second: standard error over mean at or under: high, moderate
I.PLACEMENT_FIGHTS = { 10, 3 }      -- your fights like theirs from: high, moderate (other places: low)
I.REFERENCE_N = { 20, 10 }          -- logged players from: high, moderate (fewer: low)
local function byLimits(x, lim, lowerIsBetter)
  if lowerIsBetter then return x <= lim[1] and "high" or (x <= lim[2] and "moderate" or "low") end
  return x >= lim[1] and "high" or (x >= lim[2] and "moderate" or "low")
end
local function meanSd(list)
  local n, sum = #list, 0
  for _, v in ipairs(list) do sum = sum + v end
  local mean = sum / n
  local var = 0
  for _, v in ipairs(list) do var = var + (v - mean) ^ 2 end
  return mean, math.sqrt(n > 1 and var / (n - 1) or 0)
end
function I.OutputSureness(P, field, what)
  local list = {}
  for _, e in ipairs(P and P.recent or {}) do if type(e[field]) == "number" and e[field] > 0 then list[#list + 1] = e[field] end end
  if #list < I.DIM_MIN then return { level = "insufficient", why = string.format("%s read in %d fight(s)", what, #list) } end
  local mean, sd = meanSd(list)
  local rel = mean > 0 and sd / math.sqrt(#list) / mean or 1
  return { level = byLimits(rel, I.OUTPUT_SE, true), why = string.format("+/-%d%% over your last %d fights", math.floor(rel * 100 + 0.5), #list) }
end
function I.RotationSureness(P)
  local fights, total = {}, {}
  for _, e in ipairs(P and P.recent or {}) do
    if type(e.c) == "table" and (e.seconds or 0) > 0 then
      fights[#fights + 1] = e
      for n, c in pairs(e.c) do total[n] = (total[n] or 0) + c end
    end
  end
  if #fights < I.DIM_MIN then return { level = "insufficient", why = string.format("casts counted in %d fight(s)", #fights) } end
  local names = {}
  for n in pairs(total) do names[#names + 1] = n end
  table.sort(names, function(a, b) if total[a] ~= total[b] then return total[a] > total[b] end return a < b end)
  local cvSum, wSum = 0, 0
  for i = 1, math.min(3, #names) do
    local n, list = names[i], {}
    for _, e in ipairs(fights) do list[#list + 1] = (e.c[n] or 0) / e.seconds * 60 end
    local mean, sd = meanSd(list)
    if mean > 0 then cvSum, wSum = cvSum + sd / mean * total[n], wSum + total[n] end
  end
  if wSum <= 0 then return { level = "insufficient", why = "no casts counted" } end
  local cv = cvSum / wSum
  local se = cv / math.sqrt(#fights)
  return { level = byLimits(se, I.ROTATION_SE, true), why = string.format("your top spells' casts a minute: +/-%d%% over %d fights (one fight to the next: +/-%d%%)",
    math.floor(se * 100 + 0.5), #fights, math.floor(cv * 100 + 0.5)) }
end

-- (6.0.1) a tank (ctx.tank: a Protection spec, Bear Form, Defensive Stance, Righteous Fury, or the
-- setting) is only ever placed among tanks: Warcraft Logs' tanks of the spec on raid bosses
-- (Reference.TankBenchmark), never the spec's damage dealers (a bear among cats). Adds tank = true,
-- avoid / block (the tanks' shares of melee swings avoided / blocked) and sheet = { avoid, block, attacker }
-- (yours, estimated from your character sheet against that attacker). No tank numbers for the spec (or for
-- packs: tanks were left out of the dungeon pulls) gives { none = true, tank = true }.
function I.TankBenchmark(ctx, profile, key)
  local out = { context = profile == "single" and "raid" or profile, profile = profile, metric = "dps", tank = true, key = key }
  local t = profile == "single" and ns.Reference.TankBenchmark(key) or nil
  if not t or not t.dps then
    -- (a class Warcraft Logs never lists as a tank: shamans tank on Forever, but are logged as damage
    -- dealers or healers, so no tank numbers will come for them)
    local class = tostring(key):match("^(.-):")
    out.none, out.notTankClass = true, true
    for k in pairs(ns.TANK_BENCHMARKS or {}) do if k:sub(1, #class + 1) == class .. ":" then out.notTankClass = nil end end
    return out
  end
  local d = t.dps
  out.ref = { n = d.n, fights = t.fights, p25 = d.p25, p50 = d.p50, p75 = d.p75, p90 = d.p90 }
  out.avoid, out.block = t.avoid, t.block
  local info = ctx.base and ctx.base.ehpInfo
  local tb = info and info.table
  if tb then
    -- (Survival's attack table is in percent)
    out.sheet = { avoid = ((tb.miss or 0) + (tb.dodge or 0) + (tb.parry or 0)) / 100, block = (tb.block or 0) / 100, attacker = info.attacker }
  end
  return out
end

function I.Benchmark(ctx, profile)
  profile = profile or "single"
  local context = profile == "single" and "raid" or profile
  local key = ns.Evaluator.RotationKey(ctx.profile)
  local out
  if ctx.tank then
    out = I.TankBenchmark(ctx, profile, key)
    if out.none then return out end
  else
    local b = ns.Reference.Benchmark(key, context)
    out = { context = context, profile = profile, metric = ctx.healer and "hps" or "dps", ref = b, key = key }
    if not b then out.none = true; return out end
  end
  local b = out.ref
  out.enough = b.p50 ~= nil
  local level = ctx.state and ctx.state.level or 0
  local row
  for _, x in ipairs(I.Profiles(ctx).list) do if x.name == profile then row = x end end
  -- (6.0.1) a healer: your healing a second (all of it over the seconds it was read in) next to
  -- healers' on raid bosses; Warcraft Logs' leaves out overhealing (out.healNote: whether Blizzard's
  -- meter does isn't confirmed)
  local metric = out.metric
  local seen
  if row then if metric == "hps" then seen = row.seenHps else seen = row.seenDps end end
  if metric == "hps" then out.healNote = true end
  if level < I.MAX_LEVEL then out.why = string.format("you're level %d: these players are 60", level)
  elseif not row or row.fights < I.PROFILE_MIN or not seen then
    out.why = string.format(metric == "hps" and "fewer than %d of your fights with healing read" or "fewer than %d of your fights", I.PROFILE_MIN)
  elseif not out.enough then out.why = ctx.tank and "too few tanks logged" or "too few players logged"
  else
    -- (6.0.1) placed only on fights like theirs (direct): raid bosses for raid kills, dungeons for
    -- dungeon pulls. Otherwise your number is shown, not placed: "contextual" when most of your
    -- seconds were in other instances, "approximate" when out in the world (or not recorded: before 6.0.1).
    local FR = ns.FightRecorder
    local sp = specOf(ctx)
    local P = sp and sp.profiles[profile]
    local direct = FR.ContextTotals(P, I.DIRECT[context])
    if direct.fights >= I.PROFILE_MIN and direct[metric] and (metric ~= "hps" or direct.healing > 0) then
      out.match, out.you, out.youFights = "direct", direct[metric], direct.fights
      out.band = "below P25"
      for _, bd in ipairs(I.BANDS) do
        if b[bd[1]] and out.you >= b[bd[1]] then out.band = bd[2]; break end
      end
    else
      local near = FR.ContextTotals(P, I.CONTEXTUAL[context])
      out.match = (row.totalSeconds or 0) > 0 and near.seconds >= 0.5 * row.totalSeconds and "contextual" or "approximate"
      out.you, out.youFights = seen, row.fights
      out.why = string.format("fewer than %d of your fights were %s, as theirs are", I.PROFILE_MIN, I.WHERE[context])
    end
  end
  out.dims = {
    reference = { level = byLimits(b.n or 0, I.REFERENCE_N), why = string.format("%d %s logged", b.n or 0, ctx.tank and "tanks" or "players") },
    placement = out.match == "direct" and { level = byLimits(out.youFights or 0, I.PLACEMENT_FIGHTS), why = string.format("%d of your fights %s", out.youFights or 0, I.WHERE[context]) }
      or out.match and { level = "low", why = out.match == "contextual" and "your fights were in other instances" or "your fights were out in the world (or from before 6.0.1)" }
      or { level = "insufficient", why = out.why or "not placed" },
  }
  return out
end
-- (6.0.1) which of your fights are like the reference's (direct), or near them (contextual)
I.DIRECT = { raid = { "boss" }, small = { "dungeon" }, large = { "dungeon" } }
I.CONTEXTUAL = { raid = { "raid", "dungeon" }, small = { "raid", "boss" }, large = { "raid", "boss" } }
I.WHERE = { raid = "on raid bosses", small = "in dungeons", large = "in dungeons" }

I.VERDICT_TEXT = {
  few = "not enough of your fights yet",
  missing = "you don't have it (talent or level)",
  context = "different setting: raiders are level 60 on raid bosses",
  similar = "about the same, or within normal variation",
  more = "you use it more: fine if it fits your talents and fights",
  less = "possible opportunity: raiders use it clearly more",
}

---------------------------------------------------------------------------
-- Confidence
---------------------------------------------------------------------------
-- the evaluation's confidence: { level = "high" | "medium" | "low", factors = { { what, level, why } } }.
-- The lowest factor decides; a factor that's only informational is "high".
local RANK = { high = 3, medium = 2, low = 1 }

function I.Confidence(ctx)
  local Ev = ns.Evaluator
  local f = {}
  local function add(what, level, why) f[#f + 1] = { what = what, level = level, why = why } end
  local rot = ctx.rotation or {}
  local sp, key = specOf(ctx)
  local log = ns.Personal.FightLog(db(), key)
  local single = log and log.profiles and log.profiles.single
  -- where the rotation is from, and how much it rests on
  if rot.source == "measured" and rot.auto then
    local c = single and single.confidence
    local lvl = (c == "high" or c == "established") and "high" or ((c == "developing" or c == "unrated") and "medium" or "low")
    add("Source", "high", "your own fights")
    add("Sample", lvl, string.format("%d single-target fights (confidence: %s)", single and single.fights or rot.fights or 0, c or "not rated"))
  elseif rot.source == "measured" then
    add("Source", "high", "your own measurement")
  elseif rot.source == "logs" then
    add("Source", rot.borrowed and "low" or "medium", rot.borrowed and ("Warcraft Logs, borrowed from " .. rot.borrowed)
      or string.format("Warcraft Logs (%d raiders), until yours is learned", rot.players or 0))
  elseif rot.source == "none" then
    add("Source", "low", "your spells aren't counted until Equip This! learns how you use them")
  else
    add("Source", "medium", "a default rotation")
  end
  -- freshness: the reference's age; your fights' level
  if rot.source == "logs" then
    -- (6.0 M5: the date the data was pulled, Data/Benchmarks.lua's REFERENCE_META)
    local age = ns.Reference.AgeDays("raids")
    add("Freshness", age and age > ns.Reference.STALE_DAYS and "medium" or "high", string.format("Warcraft Logs data from %s%s",
      ns.Reference.PULLED or "?", age and string.format(" (%d days old)", age) or ""))
  elseif rot.auto and sp then
    local last = sp.profiles.single.recent and sp.profiles.single.recent[1]
    local lvl = ctx.state and ctx.state.level or 0
    if last and last.level and lvl - last.level >= 3 then
      add("Freshness", "medium", string.format("your latest fights were at level %d; you're %d", last.level, lvl))
    else
      add("Freshness", "high", "your recent fights")
    end
  end
  -- completeness
  local p = ctx.profile or {}
  local missing = {}
  if (p.meta and p.meta.pendingItems or 0) > 0 then missing[#missing + 1] = "items still loading" end
  if p.stats and p.stats.stale then missing[#missing + 1] = "stats are from before combat" end
  if ctx.talents and ctx.talents.unchecked > 0 then missing[#missing + 1] = "a talent's number isn't confirmed" end
  if ctx.abilities and ctx.abilities.unchecked > 0 then missing[#missing + 1] = "an ability or imbue number isn't confirmed" end
  if ctx.state and ctx.state.missingRating and next(ctx.state.missingRating) then missing[#missing + 1] = "a rating conversion is unknown" end
  if ctx.resSick then missing[#missing + 1] = "Resurrection Sickness lowers your stats right now" end
  add("Completeness", #missing == 0 and "high" or (ctx.resSick and "low" or "medium"), #missing == 0 and "everything read" or table.concat(missing, "; "))
  -- agreement: your first fights next to the Warcraft Logs rotation in use (only while it's in use)
  if rot.source == "logs" and single and single.fights >= I.PROFILE_MIN then
    local logs = Ev.LogsFor(ctx)
    local seen = ns.Personal.Observed(db(), key, "single") or {}
    local d = 0
    for _, a in ipairs(logs and logs.damage or {}) do
      local s = 0
      for n, o in pairs(seen) do if n == a.name or (a.name == "auto attack" and Ev.PartMatches("auto attack", n)) then s = s + o.share end end
      d = d + math.abs(s - a.share)
    end
    add("Agreement", d > 0.6 and "medium" or "high", d > 0.6 and "your first fights' damage split differs a lot from Warcraft Logs'"
      or "your first fights look like Warcraft Logs'")
  end
  local level = "high"
  for _, x in ipairs(f) do if RANK[x.level] < RANK[level] then level = x.level end end
  return { level = level, factors = f }
end

-- a comparison's confidence: the evaluation's (ctx.confidence), lowered by what's particular to the
-- item: serious = reasons it can't be judged well (effects that aren't counted, a set bonus that
-- isn't plain stats: low), and a close call (medium). -> level, why (the factors that lowered it)
I.CLOSE_CALL = 0.4       -- score points: within twice the sidegrade band (0.2%), small assumptions could flip it
function I.ForComparison(ctx, serious, score)
  local c = ctx.confidence or I.Confidence(ctx)
  local level, why = c.level, {}
  for _, x in ipairs(c.factors) do if x.level ~= "high" then why[#why + 1] = x.why end end
  local function lower(to, text)
    why[#why + 1] = text
    if RANK[to] < RANK[level] then level = to end
  end
  for _, s in ipairs(serious or {}) do lower("low", s) end
  if score and math.abs(score) < I.CLOSE_CALL then lower("medium", "a close call") end
  return level, why
end

---------------------------------------------------------------------------
-- Model health
---------------------------------------------------------------------------
-- { { what, state = "ok" | "warn" | "missing", text } }
-- the buffs on you that wear off (longer than a minute: not procs like Flurry), by name; [] when
-- they weren't read
I.BUFF_MIN_SECONDS = 60
function I.TemporaryBuffs(p)
  local out, seen = {}, {}
  for _, a in ipairs(p and p.buffs and p.buffs.helpful or {}) do
    local d = tonumber(a.duration)
    if a.name and d and d > I.BUFF_MIN_SECONDS and not seen[a.name] then seen[a.name] = true; out[#out + 1] = a.name end
  end
  return out
end

function I.Health(ctx)
  local out = {}
  local function add(what, state, text) out[#out + 1] = { what = what, state = state, text = text } end
  local p = ctx.profile or {}
  local meta = p.meta or {}
  if (meta.pendingItems or 0) > 0 then add("Character", "warn", string.format("%d item(s) still loading", meta.pendingItems))
  elseif p.stats and p.stats.restricted then add("Character", "warn", "stats hidden in combat: read again after it")
  elseif meta.complete == false then add("Character", "warn", "not everything read yet")
  else add("Character", "ok", string.format("level %d, stats read", ctx.state and ctx.state.level or 0)) end
  local nodes, points = 0, 0
  for _, n in ipairs(p.talents and p.talents.nodes or {}) do if (n.rank or 0) > 0 then nodes = nodes + 1; points = points + n.rank end end
  local tree = p.talents and p.talents.primaryTree
  add("Talents", (ctx.talents and ctx.talents.unchecked or 0) > 0 and "warn" or "ok",
    string.format("%d points%s%s", points, tree and (", " .. tree) or "",
      (ctx.talents and ctx.talents.unchecked or 0) > 0 and string.format("; %d number(s) not confirmed", ctx.talents.unchecked) or ""))
  local worn = 0
  for _, it in pairs(p.equipment and p.equipment.slots or {}) do if it and not it.empty then worn = worn + 1 end end
  add("Equipment", (meta.pendingItems or 0) > 0 and "warn" or "ok", string.format("%d item(s) worn", worn))
  -- (6.0, user's call) temporary buffs stay in the numbers (the character sheet includes them): said here
  local tb = I.TemporaryBuffs(p)
  if #tb > 0 then
    add("Buffs", "warn", string.format("%d temporary buff(s) on you (%s%s): your numbers include them and change when they wear off",
      #tb, table.concat(tb, ", ", 1, math.min(3, #tb)), #tb > 3 and ", ..." or ""))
  else
    add("Buffs", "ok", "none now: temporary buffs (world buffs, flasks, food, blessings) are counted while they're on")
  end
  local Pr = I.Profiles(ctx)
  local single = Pr.list[1]
  local need = ns.FightRecorder and ns.FightRecorder.LEARN_AFTER or 10
  add("Your fights", single.fights >= need and "ok" or (single.fights > 0 and "warn" or "missing"),
    string.format("%d single target (%s), %d small packs, %d large packs", single.fights,
      ns.ModelInspector.CONFIDENCE_WORDS[single.confidence or "insufficient"] or "not rated",
      Pr.list[2].fights, Pr.list[3].fights))
  local logs, borrowed = ns.Evaluator.LogsFor(ctx)
  if logs then
    local age = ns.Reference.AgeDays("raids")
    local stale = age and age > ns.Reference.STALE_DAYS
    local m = ns.Reference.Meta()
    local pspan, rspan = ns.Reference.Span("packs"), ns.Reference.Span("raids")
    local packs = m.packs and m.packs.fights and m.packs.fights > 0 and string.format("; %d dungeon pulls%s", m.packs.fights, pspan and (", " .. pspan) or "") or ""
    add("Warcraft Logs", (borrowed or logs.classic or stale) and "warn" or "ok", string.format("%d raiders of %s, %s%s%s", logs.players or 0,
      borrowed and (borrowed .. " (your spec isn't logged)") or "your spec", logs.classic and "Classic Era raids" or (rspan and ("kills " .. rspan) or ("pulled " .. (ns.Reference.PULLED or "?"))),
      stale and string.format(" (%d days old: Forever may have changed since)", age) or "", packs))
  else
    add("Warcraft Logs", "missing", "no logged spec for your class")
  end
  add("Judged with", "ok", Pr.gear.source .. ": " .. Pr.gear.why)
  local c = I.Confidence(ctx)
  local why = {}
  for _, x in ipairs(c.factors) do if x.level ~= "high" then why[#why + 1] = x.why end end
  add("Confidence", c.level == "high" and "ok" or (c.level == "medium" and "warn" or "missing"),
    c.level .. (#why > 0 and (": " .. table.concat(why, "; ")) or ""))
  return out, c
end
