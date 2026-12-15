-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- FightRecorder (Equip This! 5.0): after each fight, what the game's damage meter says you did.
--   learn (on by default; stays on your computer): each fight is turned into casts a second of
--     fighting (the same way /eqn measure does), with that fight's own character, so a fight from
--     an earlier level counts the same as today's (5.3.0: the damage was added up and divided by
--     today's damage per cast, so leveling made the rates come out low). Those are averaged per
--     class and spec, weighted by the time you were fighting, and every few fights the rotation is
--     learned from them again, so comparisons follow how you really play. Older fights count less
--     (the totals halve past 60 fights). Left out (5.3.0): fights where more than one enemy took
--     damage (area spells hit each), and melee or ranged fights with little auto-attacking. A respec (a talent with fewer points than before) starts the averages over; the
--     rotation learned before is used until the new one is learned.
--   share (opt in, off by default): each fight is also kept as an anonymous record (no name, realm
--     or IDs: class, spec, level, fight length, damage and healing per spell, the model's split) for
--     /eqt report, to paste to the author. Nothing leaves the game on its own: addons can't send
--     anything. The records last for the session they were recorded in (5.0.4): logging in again
--     clears what wasn't sent, so they never pile up and an export always holds your latest fights.
local _, ns = ...; ns = ns.Engine
local FR = ns.Module("FightRecorder")
local Events, Compat = ns.Events, ns.Compat
FR.MIN_FIGHT = 6        -- seconds: shorter fights are left out
FR.SLACK = 5            -- seconds the meter's session may run past your own combat timer
FR.MAX_FIGHT = 3600     -- seconds: no single fight is longer (anything above is a meter glitch)
FR.LEARN_AFTER = 10     -- fights before the first learning (5.3.2: 8 before; a better sample)
FR.RELEARN_EVERY = 3    -- fights between learnings
FR.HALVE_AFTER = 60     -- fights: then the totals halve
-- melee and ranged: a fight whose auto-attack reading (measured auto-attack damage / the model's) is
-- under this isn't learned from: almost no melee (kiting, a mob dead before it reached you). The
-- model has no target armor and the run-in counts as not attacking, so normal fights read well
-- under 1 (5.3.0 test: 38 % and 59 %; 0.5, then 0.3, left out normal fights)
FR.MIN_UPTIME = 0.15
FR.READINGS = 10        -- the latest fights' readings, kept for /eqn model
FR.LOG_VERSION = 3      -- (5.3.0: per-fight rates; a log from before is replaced. 5.7.1: 3, enemies counted
                        -- from nameplates too: a version 2 log and its rotation are learned again, FR.Relearn)
FR.SHARE_MAX = 200
FR.REMIND_AT = 25       -- new records before the "time to share" reminder
-- ...and at most once per reminder window, twice a week: after the weekly maintenance (Wednesday,
-- Equip This!'s release time: 12:00 UTC) and on Sunday (midnight, your own time)
FR.MAINTENANCE = { wday = 3, hour = 12 }   -- (UTC; weekday 0 = Sunday ... 3 = Wednesday)

local function byName(spells)
  local out = {}
  for id, a in pairs(spells or {}) do
    local n = ns.SpellAPI.Name(id) or tostring(id)
    out[n] = (out[n] or 0) + a
  end
  return out
end

-- your talent points by talent name (to see a respec); nil when the talents weren't read
local function ranks(profile)
  local t = profile.talents
  if not (t and t.readable) then return nil end
  local out = {}
  for _, n in ipairs(t.nodes or {}) do
    if (n.rank or 0) > 0 then out[n.name] = (out[n.name] or 0) + n.rank end
  end
  return out
end
local function respecced(before, now)
  for name, r in pairs(before or {}) do if (now[name] or 0) < r then return true end end
  return false
end
local function newLog()
  return { v = FR.LOG_VERSION, duration = 0, active = 0, fights = 0, learnedAt = 0, rates = {}, strikes = {}, physical = {},
    skipped = { targets = 0, uptime = 0 }, unknownTargets = 0, restarts = 0 }
end
local function scale(log, x)
  log.duration, log.active, log.fights, log.learnedAt = log.duration * x, log.active * x, log.fights * x, log.learnedAt * x
  for n, a in pairs(log.rates) do log.rates[n] = a * x end
  for n, a in pairs(log.strikes) do log.strikes[n] = a * x end
  for _, ph in pairs(log.physical) do ph.k = ph.k * x end
end

-- why a fight isn't learned from ("targets", "uptime"), or nil. enemies: Meter.Enemies (nil: unread)
function FR.Skip(ctx, rec, enemies)
  if enemies and enemies > 1 then return "targets" end
  local up = ns.Evaluator.Uptime(ctx, rec)
  if up and up < FR.MIN_UPTIME then return "uptime" end
end

-- add one fight; learn again when it's time. Pure apart from ns.db. Returns the rotation when it
-- was learned, and why the fight was left out when it was.
function FR.Add(ctx, key, dmg, heal, duration, enemies)
  local db = ns.db
  local Ev = ns.Evaluator
  db.fightLog = db.fightLog or {}
  local log = db.fightLog[key]
  if not (log and log.v == FR.LOG_VERSION) then log = newLog(); db.fightLog[key] = log end
  local now = ranks(ctx.profile)
  if now then
    if respecced(log.talents, now) then
      local keep = { skipped = log.skipped, unknownTargets = log.unknownTargets, restarts = log.restarts + 1 }
      log = newLog()
      for k, x in pairs(keep) do log[k] = x end
      db.fightLog[key] = log
    end
    log.talents = now
  end
  if not enemies then log.unknownTargets = log.unknownTargets + 1 end
  -- (5.7.1) the latest fights' enemy counts, for /eqn model: "1/1, 1/3, ?/2" (meter / nameplates)
  if FR.counts then
    log.counts = log.counts or {}
    table.insert(log.counts, 1, tostring(FR.counts.meter or "?") .. "/" .. tostring(FR.counts.plates or "?"))
    while #log.counts > FR.READINGS do table.remove(log.counts) end
  end
  local rec = Ev.RecordFrom(ctx, dmg, heal, duration, 1)
  local up = Ev.Uptime(ctx, rec)
  if up then
    log.readings = log.readings or {}
    table.insert(log.readings, 1, math.floor(up * 100 + 0.5))
    while #log.readings > FR.READINGS do table.remove(log.readings) end
  end
  local why = FR.Skip(ctx, rec, enemies)
  -- (5.3.2) while it's still learning (before the first learning, or again after a respec or a
  -- Retrain), each fight is told: counted, or left out and why (FR.OnFight)
  local learning = log.learnedAt == 0
  local function tell(reason)
    if learning and FR.OnFight then pcall(FR.OnFight, { fights = math.floor(log.fights), need = FR.LEARN_AFTER, why = reason }) end
  end
  if why then
    log.skipped[why] = log.skipped[why] + 1
    tell(why)
    return nil, why
  end
  local one = Ev.LearnRotation(ctx, rec)
  local active = duration * (one.uptime or 1)
  log.duration, log.active, log.fights = log.duration + duration, log.active + active, log.fights + 1
  for n, r in pairs(one.rates) do log.rates[n] = (log.rates[n] or 0) + r * active end
  for n, r in pairs(one.strikes) do log.strikes[n] = (log.strikes[n] or 0) + r * active end
  for n, ph in pairs(one.physical or {}) do
    local t = log.physical[n] or { k = 0, ranged = ph.ranged }
    t.k = t.k + ph.k * active
    log.physical[n] = t
  end
  if log.fights > FR.HALVE_AFTER then scale(log, 0.5) end
  if log.fights >= FR.LEARN_AFTER and log.fights - log.learnedAt >= FR.RELEARN_EVERY and log.active > 0 then
    local first = log.learnedAt == 0   -- (the first time since the log started: FR.OnLearned says so)
    local rot = { rates = {}, strikes = {}, physical = {}, source = "measured", auto = true, fights = log.fights,
      uptime = log.active / log.duration }
    for n, a in pairs(log.rates) do rot.rates[n] = a / log.active end
    for n, a in pairs(log.strikes) do rot.strikes[n] = a / log.active end
    for n, ph in pairs(log.physical) do rot.physical[n] = { k = ph.k / log.active, ranged = ph.ranged } end
    db.rotation = db.rotation or {}
    db.rotation[key] = rot
    log.learnedAt = log.fights
    ns.evalContext = nil
    ns.Cache.Invalidate("evaluation")
    if first and FR.OnLearned then pcall(FR.OnLearned, rot) end
    return rot
  end
  tell(nil)
end

-- Retrain (5.3.2): forget what was learned for this class and spec (the fight log, the rotation,
-- and /eqn measure's measurements of it), to learn again from the next fights. Until then the
-- rotation is the default one again (Warcraft Logs, assumed, or none). Returns true if anything went.
function FR.Forget(key)
  local db = ns.db
  if not db then return false end
  local gone = (db.fightLog and db.fightLog[key] ~= nil) or (db.rotation and db.rotation[key] ~= nil) or false
  if db.fightLog then db.fightLog[key] = nil end
  if db.rotation then db.rotation[key] = nil end
  local kept = {}
  for _, m in ipairs(db.measurements or {}) do
    if m.key == key or m.key == nil then gone = true else kept[#kept + 1] = m end
  end
  db.measurements = kept
  ns.evalContext = nil
  ns.Cache.Invalidate("evaluation")
  return gone
end

-- an anonymous record for sharing
function FR.Share(ctx, dmg, heal, duration)
  local db = ns.db
  db.shared = db.shared or {}
  local class = ctx.profile.identity and ctx.profile.identity.class
  local rec = { v = ns.version, c = class, t = ctx.profile.talents and ctx.profile.talents.primaryTree,
    l = ctx.state.level, d = math.floor(duration * 10 + 0.5) / 10, dmg = {}, heal = {}, mdl = {} }
  for n, a in pairs(dmg) do rec.dmg[n] = math.floor(a + 0.5) end
  for n, a in pairs(heal) do rec.heal[n] = math.floor(a + 0.5) end
  local tot = ctx.base.dps or 0
  for _, p in ipairs(ctx.base.dpsInfo and ctx.base.dpsInfo.parts or {}) do
    if tot > 0 then rec.mdl[p.name] = math.floor(p.dps / tot * 1000 + 0.5) / 10 end
  end
  table.insert(db.shared, rec)
  while #db.shared > FR.SHARE_MAX do table.remove(db.shared, 1) end
  FR.MaybeRemind()
  return rec
end

function FR.OnCombatEnd()
  local db = ns.db
  if not db or not (db.learn or db.share) then return end
  local Meter = ns.MeterAPI
  if not Meter.Available() or Compat.InCombat() then return end
  local sess = Meter.LastSession()
  local own = FR.combatLength -- (this combat, by Equip This!'s own timer; nil after a /reload in combat)
  FR.combatLength = nil
  if not sess or type(sess.duration) ~= "number" or sess.duration < FR.MIN_FIGHT then return end
  if sess.id == FR.lastID or sess.id == db.lastSession then return end -- (recorded already, also before a /reload)
  -- The meter can hand back a session that isn't this fight (seen on Forever: one 4,277,495 s
  -- long, which then wrecked the learned rotation): it must fit inside the combat that just ended.
  if not own or sess.duration > own + FR.SLACK or sess.duration > FR.MAX_FIGHT then
    FR.rejected = (FR.rejected or 0) + 1
    return
  end
  FR.lastID, db.lastSession = sess.id, sess.id
  local guid = Compat.Value("UnitGUID", "player")
  local m = Meter.MySpells(sess.id, guid)
  if not m or m.total <= 0 then return end
  local h = Meter.MySpells(sess.id, guid, Meter.HEALING_DONE)
  local ctx = ns.Context and ns.Context()
  if not ctx then return end
  local dmg, heal = byName(m.spells), byName(h and h.spells)
  local key = ns.Evaluator.RotationKey(ctx.profile)
  FR.fights = (FR.fights or 0) + 1
  -- (5.7.1) enemies: the meter's count, or the nameplates' when they saw more. Blizzard's meter can
  -- list several enemies as one (fights against a pack were learned as single-target fights: Fire
  -- Nova and Magma Totem in an Enhancement shaman's), so both must say one.
  local meterN = Meter.Enemies(sess.id)
  local platesN = FR.plateEnemies
  FR.plateEnemies = nil
  local enemies = meterN
  if platesN and platesN > (enemies or 0) then enemies = platesN end
  FR.counts = { meter = meterN, plates = platesN }
  if db.learn then FR.Add(ctx, key, dmg, heal, sess.duration, enemies) end
  FR.counts = nil
  if db.share then FR.Share(ctx, dmg, heal, sess.duration) end
end

-- The opt-in records as text to copy: one line a fight.
--   EQT5|<version>|<CLASS>|<Tree>|<level>|<seconds>|dmg:<spell>=<amount>;...|heal:...|model:<part>=<%>;...
function FR.ReportText()
  local out = { "Equip This! fight records (anonymous: class, spec, level, damage and healing per spell). Thank you!" }
  local function list(t)
    local keys = {}
    for k in pairs(t or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k):gsub("[|;=]", " ") .. "=" .. tostring(t[k]) end
    return table.concat(parts, ";")
  end
  for _, r in ipairs(ns.db and ns.db.shared or {}) do
    out[#out + 1] = table.concat({ "EQT5", tostring(r.v), tostring(r.c), tostring(r.t), tostring(r.l), tostring(r.d),
      "dmg:" .. list(r.dmg), "heal:" .. list(r.heal), "model:" .. list(r.mdl) }, "|")
  end
  return table.concat(out, "\n"), #out - 1
end

-- (5.7.1) Enemies hit in this combat, counted from nameplates: the combat log is closed to addons on
-- Forever, but UNIT_COMBAT reaches them for every nameplate (Siobi Combat Text's probe, client
-- 1.60.1.71346), with its event ("WOUND": it took damage) readable. An enemy counts when it took
-- damage while you were in combat and has you on its threat table (UnitThreatSituation: readable,
-- Holdfast); a hidden answer counts too (leaving a fight out is the safe side), a friendly plate
-- doesn't. Each enemy once: by its GUID when readable, else by its plate (a token is handed to the
-- next unit that gets a plate, so each new plate is a new one). nil: no nameplate saw a hit.
local plateGen, hit = {}, nil
function FR.PlateHit(unit, event)
  if not hit or type(unit) ~= "string" or not unit:find("^nameplate%d+$") then return end
  if Compat.IsSecret(event) or event ~= "WOUND" then return end
  if Compat.Value("UnitCanAttack", "player", unit) == false then return end
  local threat, why = Compat.Value("UnitThreatSituation", "player", unit)
  if threat == nil and why ~= "secret" then return end   -- (not fighting you: someone else's mob)
  local g = Compat.Value("UnitGUID", unit)
  hit[type(g) == "string" and g or (unit .. "#" .. (plateGen[unit] or 0))] = true
end
function FR.PlateCount()
  if not hit then return nil end
  local n = 0
  for _ in pairs(hit) do n = n + 1 end
  return n > 0 and n or nil
end
Events.On("NAME_PLATE_UNIT_ADDED", "fightPlates", function(_, unit)
  if type(unit) == "string" then plateGen[unit] = (plateGen[unit] or 0) + 1 end
end)
Events.On("UNIT_COMBAT", "fightPlates", function(_, unit, event) FR.PlateHit(unit, event) end)

-- your own combat timer: a meter session longer than the combat that just ended isn't that fight
local combatStart
Events.On("PLAYER_REGEN_DISABLED", "fights", function() combatStart = GetTime(); hit = {}; FR.plateEnemies = nil end)
Events.On("PLAYER_REGEN_ENABLED", "fights", function()
  FR.combatLength = combatStart and (GetTime() - combatStart) or nil
  combatStart = nil
  FR.plateEnemies = FR.PlateCount()
  hit = nil
  -- (the meter's session closes a moment after combat ends)
  Events.Debounce("fightRecord", 2, function() ns.Safe("fight recorder", FR.OnCombatEnd) end)
end)

-- Saved records and learned totals from before 5.0.3 may hold a fight with an impossible length
-- (the meter glitch above): those records are dropped, and a learned rotation built on them is
-- forgotten, to be learned again from new fights. Returns how many records and rotations went.
function FR.Repair()
  local db = ns.db
  if not db then return 0, 0 end
  local recs, rots = 0, 0
  local kept = {}
  for _, r in ipairs(db.shared or {}) do
    if type(r.d) == "number" and r.d > 0 and r.d <= FR.MAX_FIGHT then kept[#kept + 1] = r else recs = recs + 1 end
  end
  db.shared = kept
  for key, log in pairs(db.fightLog or {}) do
    -- (5.3.0: a log may hold no fights yet, every one left out so far: that's not a glitch)
    if type(log.duration) ~= "number" or ((log.fights or 0) > 0 and log.duration / log.fights > FR.MAX_FIGHT) then
      db.fightLog[key] = nil
      if db.rotation and db.rotation[key] and db.rotation[key].auto then db.rotation[key] = nil end
      rots = rots + 1
    end
  end
  if recs + rots > 0 then
    ns.evalContext = nil
    ns.Cache.Invalidate("evaluation")
  end
  return recs, rots
end
-- (5.7.1) What was learned before the nameplate count (a version 2 log) may hold fights against a
-- pack: the log and the rotation learned from it are forgotten, to be learned again (the default
-- from Warcraft Logs until then). Returns how many specs.
function FR.Relearn()
  local db = ns.db
  if not db then return 0 end
  local n = 0
  for key, log in pairs(db.fightLog or {}) do
    if type(log) == "table" and log.v == 2 then
      db.fightLog[key] = nil
      if db.rotation and db.rotation[key] and db.rotation[key].auto then db.rotation[key] = nil; n = n + 1 end
    end
  end
  if n > 0 then
    ns.evalContext = nil
    ns.Cache.Invalidate("evaluation")
  end
  return n
end
Events.On("PLAYER_LOGIN", "fightRelearn", function()
  if FR.Relearn() > 0 then
    ns.Print("fights against several enemies could be learned as single-target fights, so your rotation will be learned again from your next 10 single-target fights (Warcraft Logs' until then).")
  end
end)
Events.On("PLAYER_LOGIN", "fightRepair", function()
  local recs, rots = FR.Repair()
  if recs + rots > 0 then
    ns.Print(string.format("fixed %d fight record(s) with an impossible length (a damage meter glitch)%s.", recs,
      rots > 0 and "; your rotation will be learned again from your next fights" or ""))
  end
end)

-- A new session: the records not sent last session are cleared (5.0.4). Only on a real login
-- (PLAYER_ENTERING_WORLD's isInitialLogin): a /reload or a loading screen keeps them. Returns how
-- many went.
function FR.NewSession()
  local db = ns.db
  local n = #(db and db.shared or {})
  if n > 0 then db.shared = {}; FR.reminded = nil end
  return n
end
Events.On("PLAYER_ENTERING_WORLD", "fightSession", function(_, isInitialLogin)
  if isInitialLogin ~= true then return end
  local n = FR.NewSession()
  if n > 0 then
    ns.Print(string.format("%d fight record(s) from your last session weren't shared and were cleared: records are kept for the session they're recorded in.", n))
  end
end)

---------------------------------------------------------------------------
-- Sharing (5.0, like Questie's trace export): what's waiting, one line to copy, and a reminder.
---------------------------------------------------------------------------
-- what the records hold, for the export window: { fights, seconds, specs = { "Enhancement Shaman" },
-- spells (distinct), levels = { min, max }, sentBefore }
function FR.Summary()
  local db = ns.db or {}
  local out = { fights = 0, seconds = 0, specs = {}, spells = 0, sentBefore = db.reported or 0 }
  local specSeen, spellSeen = {}, {}
  for _, r in ipairs(db.shared or {}) do
    out.fights = out.fights + 1
    out.seconds = out.seconds + (r.d or 0)
    local spec = tostring(r.t) .. " " .. tostring(r.c):sub(1, 1) .. tostring(r.c):sub(2):lower()
    if not specSeen[spec] then specSeen[spec] = true; out.specs[#out.specs + 1] = spec end
    for n in pairs(r.dmg or {}) do spellSeen[n] = true end
    for n in pairs(r.heal or {}) do spellSeen[n] = true end
    if r.l then
      out.levels = out.levels or { r.l, r.l }
      out.levels[1], out.levels[2] = math.min(out.levels[1], r.l), math.max(out.levels[2], r.l)
    end
  end
  for _ in pairs(spellSeen) do out.spells = out.spells + 1 end
  return out
end

-- everything waiting, as one line to copy (readable on purpose: what you send is what you see):
--   EquipThis:Fights:1!v=5.0.0,c=SHAMAN,t=Enhancement,l=42,d=34.2,dmg=Attack:1234;Stormstrike:2000,heal=,mdl=auto attack:24.3!...!End:EquipThis:Fights:1
local function clean(x) return (tostring(x):gsub("[!,;:=|]", " ")) end
local function pairsText(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = clean(k) .. ":" .. tostring(t[k]) end
  return table.concat(out, ";")
end
function FR.ExportString()
  local parts = { "EquipThis:Fights:1" }
  for _, r in ipairs(ns.db and ns.db.shared or {}) do
    parts[#parts + 1] = string.format("v=%s,c=%s,t=%s,l=%s,d=%s,dmg=%s,heal=%s,mdl=%s", clean(r.v), clean(r.c), clean(r.t),
      clean(r.l), clean(r.d), pairsText(r.dmg), pairsText(r.heal), pairsText(r.mdl))
  end
  parts[#parts + 1] = "End:EquipThis:Fights:1"
  return table.concat(parts, "!"), #parts - 2
end

-- you've sent them: they're cleared (the next export is only what's new)
function FR.MarkReported()
  local db = ns.db
  local n = #(db.shared or {})
  db.reported = (db.reported or 0) + n
  db.shared = {}
  db.lastReported = time and time() or 0
  FR.reminded = nil
  return n
end

-- the start of the latest reminder window at or before `now` (seconds since 1970, UTC)
function FR.WindowStart(now)
  -- after maintenance: the latest Wednesday 12:00 UTC (1 Jan 1970 was a Thursday: weekday 4)
  local day = math.floor(now / 86400)
  local back = ((day + 4) % 7 - FR.MAINTENANCE.wday) % 7
  local maint = (day - back) * 86400 + FR.MAINTENANCE.hour * 3600
  if maint > now then maint = maint - 7 * 86400 end
  -- Sunday: the latest Sunday midnight, your own time
  local sun = 0
  if date then
    local t = date("*t", now)
    sun = time({ year = t.year, month = t.month, day = t.day - (t.wday - 1), hour = 0, min = 0, sec = 0 })
  end
  return math.max(maint, sun)
end

-- once per reminder window (twice a week) and once a session, with enough new records, out of combat
function FR.MaybeRemind()
  local db = ns.db
  if not (db and db.share) or FR.reminded or Compat.InCombat() then return end
  if #(db.shared or {}) < FR.REMIND_AT then return end
  local now = time and time() or 0
  if db.lastReminded and db.lastReminded >= FR.WindowStart(now) then return end
  FR.reminded = true
  db.lastReminded = now
  if FR.OnRemind then FR.OnRemind(#db.shared)
  else ns.Print(string.format("%d fight records are waiting to be shared (optional): /eqn report", #db.shared)) end
end
