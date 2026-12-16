-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- FightRecorder (Equip This! 5.0): after each fight, what the game's damage meter says you did.
--   learn (on by default; stays on your computer): each fight is turned into casts a second of
--     fighting (the same way /eqt measure does), with that fight's own character, so a fight from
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
-- melee and ranged: a fight whose auto-attack reading (measured auto-attack damage / the model's) is
-- under this isn't learned from: almost no melee (kiting, a mob dead before it reached you). The
-- model has no target armor and the run-in counts as not attacking, so normal fights read well
-- under 1 (5.3.0 test: 38 % and 59 %; 0.5, then 0.3, left out normal fights)
FR.MIN_UPTIME = 0.15
FR.READINGS = 10        -- the latest fights' readings, kept for /eqt model
FR.LOG_VERSION = 3      -- (5.3.0: per-fight rates; a log from before is replaced. 5.7.1: 3, enemies counted
                        -- from nameplates too: a version 2 log and its rotation are learned again, FR.Relearn)
FR.SHARE_MAX = 200
FR.REMIND_AT = 25       -- new records before the "time to share" reminder
-- ...and at most once per reminder window, twice a week: after the weekly maintenance (Wednesday,
-- Equip This!'s release time: 12:00 UTC) and on Sunday (midnight, your own time)
FR.MAINTENANCE = { wday = 3, hour = 12 }   -- (UTC; weekday 0 = Sunday ... 3 = Wednesday)

local function byName(spells, summons, set)
  local out = {}
  for id, a in pairs(spells or {}) do
    local n = ns.SpellAPI.Name(id) or tostring(id)
    out[n] = (out[n] or 0) + a
  end
  -- (6.0.1) your pets', totems' and summons' damage, by the creature's name (MeterAPI.MySpells)
  for n, a in pairs(summons or {}) do out[n] = (out[n] or 0) + a; if set then set[n] = true end end
  return out
end
FR.ByName = byName

-- (6.0.1) Builds. A short, stable fingerprint of a text (djb2, 8 hex digits): the same input always
-- gives the same one, whatever order the game listed things in (the parts are sorted first).
function FR.Hash(text)
  local h = 5381
  for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end
-- your talent points, every talent of every tree, by node and choice ("nodeID:entryID" -> rank),
-- with their fingerprint and total points; nil when the talents weren't read (then nothing is
-- compared: unknown, never "the same"). 6.0.0 kept them by talent name (spec.talents).
function FR.TalentBuild(profile)
  local t = profile and profile.talents
  if not (t and t.readable) then return nil end
  local ranks, parts, points = {}, {}, 0
  for _, n in ipairs(t.nodes or {}) do
    local r = n.rank or 0
    if r > 0 then
      local k = tostring(n.nodeID or n.name) .. ":" .. tostring(n.entryID or 0)
      ranks[k] = (ranks[k] or 0) + r
      points = points + r
    end
  end
  for k, r in pairs(ranks) do parts[#parts + 1] = k .. "=" .. r end
  table.sort(parts)
  return { fp = FR.Hash(table.concat(parts, ",")), ranks = ranks, points = points }
end
local function talentsByName(profile)
  local out = {}
  for _, n in ipairs(profile.talents and profile.talents.nodes or {}) do
    if (n.rank or 0) > 0 then out[n.name] = (out[n.name] or 0) + n.rank end
  end
  return out
end
-- how a build changed: "same", "grew" (points only added: leveling; the fights before are marked,
-- learning goes on) or "respec" (a point taken away or moved: a different build, learned apart)
function FR.BuildChange(before, now)
  if not before then return "same" end
  local grew = false
  for k, r in pairs(before) do if (now[k] or 0) < r then return "respec" end end
  for k, r in pairs(now) do if r > (before[k] or 0) then grew = true end end
  return grew and "grew" or "same"
end
-- your gear: the weapons (main hand, off hand, ranged item IDs) and a fingerprint of every worn
-- item and its enchant (set bonuses come with the items); nil when nothing was read
FR.WEAPON_SLOTS = { 16, 17, 18 }
function FR.GearBuild(profile)
  local slots = profile and profile.equipment and profile.equipment.slots
  if type(slots) ~= "table" then return nil end
  local parts, w = {}, {}
  for id, it in pairs(slots) do
    if type(it) == "table" and it.itemID and not it.empty then parts[#parts + 1] = tostring(id) .. ":" .. it.itemID .. ":" .. tostring(it.enchantID or 0) end
  end
  if #parts == 0 then return nil end
  table.sort(parts)
  for i, id in ipairs(FR.WEAPON_SLOTS) do local it = slots[id]; w[i] = it and not it.empty and it.itemID or 0 end
  return { fp = FR.Hash(table.concat(parts, ",")), weapons = table.concat(w, "/") }
end
-- (6.0.1) a respec keeps the build you leave (its three profiles and learned rotation) instead of
-- wiping it: the last ARCHIVE builds per spec. Coming back to one of them picks up where it was.
FR.ARCHIVE = 2
local function switchBuild(db, key, spec, build)
  spec.archive = spec.archive or {}
  local rot = db.rotation and db.rotation[key]
  table.insert(spec.archive, 1, { fp = spec.build and spec.build.fp, ranks = spec.build and spec.build.ranks or spec.talents,
    points = spec.build and spec.build.points, profiles = spec.profiles, rotation = rot and rot.auto and rot or nil, at = time and time() or 0 })
  local back
  for i = 2, #spec.archive do
    if spec.archive[i].fp == build.fp then back = table.remove(spec.archive, i); break end
  end
  while #spec.archive > FR.ARCHIVE do table.remove(spec.archive) end
  -- (the rotation in use stays until the new build's is learned, as since 5.3: it says which build
  -- it was learned with, rot.build, so Model Breakdown can tell; a build you come back to brings its own)
  if back then
    spec.profiles = back.profiles
    if back.rotation then db.rotation = db.rotation or {}; db.rotation[key] = back.rotation end
    spec.restored = (spec.restored or 0) + 1
  else
    spec.profiles = FR.NewSpec().profiles
  end
  spec.restarts = spec.restarts + 1
  ns.evalContext = nil
  ns.Cache.Invalidate("evaluation")
  return back ~= nil
end
-- (6.0) Context-aware learning: each spec's fights are kept in three profiles by how many enemies
-- took damage, single (1), small (2-3) and large (4+), in db.personal (Personal.lua reads it). A
-- profile keeps what was observed, untransformed (damage, healing and casts per ability), next to
-- the rates the evaluation uses. Older fights fade (each new fight weighs the profile's totals by
-- DECAY); fights the enemy count is less sure of, and fights far from your usual damage split, count
-- for less (and are listed, never dropped silently). Gear verdicts use the single-target profile.
FR.SCHEMA = 1
FR.PROFILES = { "single", "small", "large" }
FR.SMALL_MAX = 3          -- enemies: 2-3 is a small pack, 4 or more a large one
FR.DECAY = 0.97           -- each new fight in a profile: the totals before it x this (~ the last 30-60 count)
FR.RING = 20              -- recent fights kept per profile (spread, confidence, unusual fights)
FR.CONF_WEIGHT = { high = 1, medium = 1, low = 0.5 }   -- the enemy count's confidence (FR.EnemyCount)
FR.OUTLIER_WEIGHT = 0.25  -- an unusual fight's weight
FR.OUTLIER_MIN = 10       -- usual recent fights needed before any fight can be unusual (test12: 5 flagged 4 of
                          -- the next 5 leveling fights; short fights' splits vary a lot)
FR.OUTLIER_FLOOR = 0.3    -- a damage split this close to your usual one (summed share differences) is never unusual
-- confidence from the spread of your top ability's share over the recent fights (standard error, in
-- points of share): first match wins. (6.0 M3 starting points: tuned on real fights later.)
FR.CONFIDENCE = { { "learning", 10 }, { "developing", 5 }, { "established", 2.5 } }
FR.CONFIDENCE_MIN = 3     -- fights before any confidence
-- (6.0.1) few fights can't be sure however alike they are (3 identical fights read "high"): under 5
-- fights at most "developing", under 10 at most "established"
FR.CONFIDENCE_CAP = { { 5, "developing" }, { 10, "established" } }
FR.CONFIDENCE_RANK = { insufficient = 0, unrated = 0, learning = 1, developing = 2, established = 3, high = 4 }

-- (6.0.1) healSeconds: the (weighted) fight seconds whose healing was read, next to duration (all
-- of them): healing a second is the healing over those, never over seconds it wasn't read in
local function newProfile()
  return { fights = 0, weight = 0, duration = 0, active = 0, learnedAt = 0, rates = {}, strikes = {}, physical = {},
    abilities = {}, observedActive = 0, observedDuration = 0, totems = {}, recent = {}, healSeconds = 0, contexts = {},
    strikesRaw = true, physicalRaw = true, spellsBase = true }
end
FR.NewProfile = newProfile
local function newSpec()
  local sp = { profiles = {}, skipped = { uptime = 0, unknown = 0 }, unknownTargets = 0, restarts = 0 }
  for _, name in ipairs(FR.PROFILES) do sp.profiles[name] = newProfile() end
  return sp
end
FR.NewSpec = newSpec
local function decay(P, x)
  P.duration, P.active, P.weight, P.observedActive = P.duration * x, P.active * x, P.weight * x, P.observedActive * x
  P.observedDuration = (P.observedDuration or FR.ObservedDuration(P)) * x
  P.healSeconds = (P.healSeconds or 0) * x
  for n, a in pairs(P.rates) do P.rates[n] = a * x end
  for n, a in pairs(P.strikes) do P.strikes[n] = a * x end
  for _, ph in pairs(P.physical) do ph.k = ph.k * x end
  for n, u in pairs(P.totems or {}) do P.totems[n] = u * x end
  for _, ab in pairs(P.abilities) do ab.damage, ab.healing, ab.casts = ab.damage * x, ab.healing * x, ab.casts * x end
  for _, C in pairs(P.contexts or {}) do
    C.seconds, C.damage, C.healing, C.healSeconds = C.seconds * x, C.damage * x, C.healing * x, C.healSeconds * x
  end
end

-- the fight seconds a profile's casts were counted over (test13 kept only the auto-attacking seconds:
-- estimated from them)
function FR.ObservedDuration(P)
  if P.observedDuration then return P.observedDuration end
  return P.active > 0 and P.observedActive * P.duration / P.active or 0
end

-- (6.0 M7) the personal store's shape, checked at load (Database.CHECKS): a spec whose data isn't
-- what the recorder writes is started over (and a rotation learned from it with it); a store that
-- isn't one at all is dropped. Returns how many parts were started over.
local NUMS = { "fights", "weight", "duration", "active", "learnedAt", "observedActive", "healSeconds" }
local TABLES = { "rates", "strikes", "physical", "abilities", "recent", "contexts" }
local function goodProfile(P)
  if type(P) ~= "table" then return false end
  for _, k in ipairs(NUMS) do if P[k] ~= nil and type(P[k]) ~= "number" then return false end end
  for _, k in ipairs(TABLES) do if P[k] ~= nil and type(P[k]) ~= "table" then return false end end
  return type(P.fights) == "number" and type(P.abilities) == "table"
end
function FR.CheckStore(db)
  if db.personal == nil then return 0 end
  if type(db.personal) ~= "table" or type(db.personal.specs) ~= "table" then db.personal = nil; return 1 end
  local n = 0
  for key, spec in pairs(db.personal.specs) do
    local good = type(key) == "string" and type(spec) == "table" and type(spec.profiles) == "table"
    if good then
      for name, P in pairs(spec.profiles) do if not goodProfile(P) then good = false end end
    end
    if good and spec.archive ~= nil and type(spec.archive) ~= "table" then spec.archive = nil; n = n + 1 end
    if not good then
      db.personal.specs[key] = nil
      if type(db.rotation) == "table" and type(db.rotation[key]) == "table" and db.rotation[key].auto then db.rotation[key] = nil end
      n = n + 1
    end
  end
  return n
end
ns.Database.CHECKS[#ns.Database.CHECKS + 1] = FR.CheckStore

-- a fight's counted casts, kept in its ring entry (6.0.1: how steady your casting is, fight to fight)
function FR.CopyCounts(t)
  local out = {}
  for n, c in pairs(t) do if type(c) == "number" and c > 0 then out[n] = c end end
  return out
end

-- (6.0.1) where a fight was: "world", "dungeon", "raid" (not a boss), "boss" (a raid boss: an encounter
-- began while in a raid), "pvp", or "unknown" (not read, or from before 6.0.1). GetInstanceInfo's
-- instanceType (Forever's API docs: Blizzard_APIDocumentationGenerated/InstanceDocumentation.lua) and
-- ENCOUNTER_START (EncounterInfoDocumentation.lua); neither is checked in game yet (/eqt status shows
-- what was read).
FR.CONTEXTS = { "world", "dungeon", "raid", "boss", "pvp", "unknown" }
FR.INSTANCE_KIND = { none = "world", party = "dungeon", raid = "raid", pvp = "pvp", arena = "pvp" }
function FR.Where()
  local ok, _, itype = Compat.Call("GetInstanceInfo")
  if not ok or type(itype) ~= "string" then return "unknown" end
  return FR.INSTANCE_KIND[itype] or "unknown"
end
-- the context a fight is kept under: where = { cx, boss } (nil: unknown)
function FR.ContextKey(where)
  local cx = where and where.cx
  if cx == "raid" and where.boss then return "boss" end
  for _, k in ipairs(FR.CONTEXTS) do if k == cx then return cx end end
  return "unknown"
end
-- a profile's fights in some contexts: { seconds, damage, healing, healSeconds, fights, dps, hps }
-- (kinds: a list of context keys, or nil for all)
function FR.ContextTotals(P, kinds)
  local out = { seconds = 0, damage = 0, healing = 0, healSeconds = 0, fights = 0 }
  local want
  if kinds then want = {}; for _, k in ipairs(kinds) do want[k] = true end end
  for k, C in pairs(P and P.contexts or {}) do
    if not want or want[k] then
      out.seconds, out.damage, out.fights = out.seconds + C.seconds, out.damage + C.damage, out.fights + (C.fights or 0)
      out.healing, out.healSeconds = out.healing + C.healing, out.healSeconds + C.healSeconds
    end
  end
  if out.seconds > 0 then out.dps = out.damage / out.seconds end
  if out.healSeconds > 0 then out.hps = out.healing / out.healSeconds end
  return out
end

-- your spec's learned data (db.personal), made when create
function FR.Spec(db, key, create)
  if not db then return nil end
  if not db.personal and create then db.personal = { schema = FR.SCHEMA, specs = {} } end
  local specs = db.personal and db.personal.specs
  if not specs then return nil end
  if not specs[key] and create then specs[key] = newSpec() end
  return specs[key]
end

-- how many enemies, and how sure: Blizzard's meter can list a pack as one enemy (5.7.1), nameplates
-- miss enemies off screen or with nameplates turned off.
--   both agree: high; they differ: the larger, medium; nameplates only: medium;
--   the meter only: low (a pack may read as one); neither: nil (the fight isn't learned)
function FR.EnemyCount(meterN, platesN)
  if meterN and platesN then
    if meterN == platesN then return meterN, "high" end
    return math.max(meterN, platesN), "medium"
  end
  if platesN then return platesN, "medium" end
  if meterN then return meterN, "low" end
  return nil, nil
end
function FR.ProfileOf(enemies)
  if not enemies or enemies < 1 then return nil end
  if enemies == 1 then return "single" end
  return enemies <= FR.SMALL_MAX and "small" or "large"
end

-- each ability's share of ONE table, a fight's damage or its healing (1% and up, to 3 decimals), and
-- the table's total. (6.0.1: 6.0.0 divided by damage + healing together, so a damage dealer's
-- off-healing shrank every damage share, and a healer's damage every healing share.)
local function shares(t)
  local total = 0
  for _, a in pairs(t or {}) do total = total + a end
  local out = {}
  if total <= 0 then return out, 0 end
  for n, a in pairs(t) do
    local x = a / total
    if x >= 0.01 then out[n] = math.floor(x * 1000 + 0.5) / 1000 end
  end
  return out, total
end
FR.Shares = shares

-- (6.0.1) A recent fight (P.recent) keeps its damage shares (ds) and healing shares (hs) apart, and
-- each is checked for being unusual on its own (outD, outH). A fight from 6.0.0 kept one mixed list
-- (shares): it can't be split again, so it takes part in neither check (it still counts as a fight,
-- in the totals and the DPS seen; its abilities' damage and healing totals were always kept apart).
FR.OUT_FLAG = { ds = "outD", hs = "outH" }
-- which a profile is about: "hs" when it holds more healing than damage (a healer's), else "ds"
function FR.Primary(P)
  local d, h = 0, 0
  for _, ab in pairs(P and P.abilities or {}) do d = d + (ab.damage or 0); h = h + (ab.healing or 0) end
  return h > d and "hs" or "ds"
end
-- the profile's totals, damage and healing apart: { damage, healing, seconds, healSeconds, dps, hps }.
-- Each fight in them weighs its own length (and its weight, faded like the rest): damage a second
-- is all the damage over all the time, so a 10 s fight can't count as much as a 5-minute one.
-- hps is nil when no healing was read (unavailable, not 0).
function FR.Totals(P)
  local d, h = 0, 0
  for _, ab in pairs(P and P.abilities or {}) do d = d + (ab.damage or 0); h = h + (ab.healing or 0) end
  local out = { damage = d, healing = h, seconds = P and P.duration or 0, healSeconds = P and P.healSeconds or 0 }
  if out.seconds > 0 then out.dps = d / out.seconds end
  if out.healSeconds > 0 then out.hps = h / out.healSeconds end
  return out
end
-- the median fight's damage (field "dps") or healing ("hps") a second over the recent fights that
-- have it, and how many; nil when none
function FR.MedianOf(P, field)
  local list = {}
  for _, e in ipairs(P and P.recent or {}) do if type(e[field]) == "number" then list[#list + 1] = e[field] end end
  if #list == 0 then return nil, 0 end
  table.sort(list)
  local m = (#list + 1) / 2
  return (list[math.floor(m)] + list[math.ceil(m)]) / 2, #list
end

local function sortedNames(...)
  local seen, out = {}, {}
  for i = 1, select("#", ...) do for n in pairs(select(i, ...) or {}) do if not seen[n] then seen[n] = true; out[#out + 1] = n end end end
  table.sort(out)
  return out
end
local function median(list)
  if #list == 0 then return 0 end
  local t = {}
  for i, x in ipairs(list) do t[i] = x end
  table.sort(t)
  local m = (#t + 1) / 2
  return (t[math.floor(m)] + t[math.ceil(m)]) / 2
end
local function distance(a, b)
  local d = 0
  for _, n in ipairs(sortedNames(a, b)) do d = d + math.abs((a[n] or 0) - (b[n] or 0)) end
  return d
end

-- a fight whose damage split (field "ds", the default) or healing split ("hs") is far from your
-- recent usual one (more than 3 robust deviations from the recent fights' median split, and at
-- least OUTLIER_FLOOR): unusual, distance, limit. Only fights with that split take part.
function FR.IsOutlier(recent, sh, field)
  field = field or "ds"
  local flag = FR.OUT_FLAG[field]
  local base = {}
  for _, e in ipairs(recent or {}) do if type(e[field]) == "table" and not e[flag] then base[#base + 1] = e end end
  if #base < FR.OUTLIER_MIN then return false end
  local seen, names, med = {}, {}, {}
  for _, e in ipairs(base) do for n in pairs(e[field]) do if not seen[n] then seen[n] = true; names[#names + 1] = n end end end
  table.sort(names)
  for _, n in ipairs(names) do
    local col = {}
    for i, e in ipairs(base) do col[i] = e[field][n] or 0 end
    med[n] = median(col)
  end
  local ds = {}
  for i, e in ipairs(base) do ds[i] = distance(e[field], med) end
  local dmed = median(ds)
  local dev = {}
  for i, d in ipairs(ds) do dev[i] = math.abs(d - dmed) end
  local mad = median(dev) * 1.4826
  local d = distance(sh, med)
  local limit = math.max(FR.OUTLIER_FLOOR, dmed + 3 * mad)
  return d > limit, d, limit
end

-- how sure a profile is: state, standard error (points of share), the ability it's measured on.
-- state: "insufficient" (under CONFIDENCE_MIN fights), "unrated" (too few recent fights with the
-- split: fights from before 6.0, or 6.0.0's mixed splits), "learning", "developing", "established",
-- "high". field: "ds" (damage split) or "hs" (healing); default: what the profile is about.
function FR.Confidence(P, field)
  if not P or (P.fights or 0) < FR.CONFIDENCE_MIN then return "insufficient" end
  field = field or FR.Primary(P)
  local ring = {}
  for _, e in ipairs(P.recent or {}) do if type(e[field]) == "table" then ring[#ring + 1] = e end end
  if #ring < FR.CONFIDENCE_MIN then return "unrated" end
  local sum, wsum = {}, 0
  for _, e in ipairs(ring) do
    wsum = wsum + (e.w or 1)
    for n, x in pairs(e[field]) do sum[n] = (sum[n] or 0) + x * (e.w or 1) end
  end
  local top, topMean
  for _, n in ipairs(sortedNames(sum)) do
    local m = sum[n] / wsum
    if not topMean or m > topMean then top, topMean = n, m end
  end
  if not top then return "unrated" end
  local var, w2 = 0, 0
  for _, e in ipairs(ring) do
    local w = e.w or 1
    var = var + w * ((e[field][top] or 0) - topMean) ^ 2
    w2 = w2 + w * w
  end
  var = var / wsum
  local nEff = wsum * wsum / w2      -- (effective number of fights: weighted-down ones count less)
  local se = math.sqrt(var / nEff) * 100
  local level = "high"
  for _, c in ipairs(FR.CONFIDENCE) do if se > c[2] then level = c[1]; break end end
  for _, cap in ipairs(FR.CONFIDENCE_CAP) do
    if P.fights < cap[1] and FR.CONFIDENCE_RANK[level] > FR.CONFIDENCE_RANK[cap[2]] then level = cap[2]; break end
  end
  return level, se, top
end

-- the rotation a profile gives: casts a second of fighting. Your counted casts when there are some
-- (observed, 6.0), else worked out from the damage (damage / the model's damage a cast). With counted
-- casts, scale[name] = the damage seen / the model's at that many casts (test12: without it, spells
-- that hit harder on Forever than Blizzard's data says lost their share of your damage; physical
-- hits carry the target's armor, as auto attacks do), so each ability keeps its share of your damage.
function FR.RotationFrom(P, name)
  local rot = { rates = {}, strikes = {}, physical = {}, source = "measured", auto = true, fights = P.fights,
    uptime = P.duration > 0 and P.active / P.duration or 1, profile = name or "single", observed = {}, scale = {} }
  if P.active <= 0 then return rot end
  for n, a in pairs(P.rates) do rot.rates[n] = a / P.active end
  for n, a in pairs(P.strikes) do rot.strikes[n] = a / P.active end
  for n, ph in pairs(P.physical) do rot.physical[n] = { k = ph.k / P.active, ranged = ph.ranged } end
  -- Windfury Totem: its damage a second of attacking, from the fights' own totals; the melee model
  -- works out the uptime (and any damage above Blizzard's data) from it with the rotation in use
  -- (test22: the per-fight uptimes saved by test17-20 were capped at 1, so a totem that did ~4x stayed
  -- at 2% of the model against 7% seen). Those uptimes only when the fights have no totem damage.
  local wt = P.abilities and P.abilities["Windfury Totem"]
  if wt and wt.damage > 0 then
    rot.totemDps = { ["Windfury Totem"] = wt.damage / P.active }
  else
    for n, u in pairs(P.totems or {}) do rot.totems = rot.totems or {}; rot.totems[n] = math.min(10, u / P.active) end
  end
  -- (6.0.1) your pets', totems' and summons' damage the model has no spell or ability for (a hunter's
  -- or warlock's pet, Searing Totem without its spell): its damage a second of fighting, as your
  -- fights show it, the same whatever gear you wear. One that is your spell (Searing Totem, Magma
  -- Totem) is learned as that spell, its damage a cast (a totem's damage over its life) from your fights.
  for n in pairs(P.summons or {}) do
    local ab = P.abilities[n]
    if ab and (ab.damage or 0) > 0 and not P.rates[n] and not P.strikes[n] and n ~= "Windfury Totem" then
      rot.fixed = rot.fixed or {}; rot.fixed[n] = ab.damage / P.active
    end
  end
  if P.observedActive > 0 then
    for n, ab in pairs(P.abilities) do
      if ab.casts > 0 then
        local list = rot.rates[n] and rot.rates or rot.strikes[n] and rot.strikes
        if list then
          local counted = ab.casts / P.observedActive
          rot.scale[n] = list[n] / counted
          list[n] = counted; rot.observed[n] = true
        end
      end
    end
  end
  return rot
end

-- why a fight isn't learned from ("uptime"), or nil. (6.0: fights against more than one enemy are
-- learned, into the small or large profile; enemies is kept for callers from before)
function FR.Skip(ctx, rec, enemies)
  local up = ns.Evaluator.Uptime(ctx, rec)
  if up and up < FR.MIN_UPTIME then return "uptime" end
end

-- add one fight; learn again when it's time. Pure apart from ns.db. Returns the rotation when it
-- was learned, and why the fight wasn't learned into the single-target profile when it wasn't
-- ("uptime", "unknown": no enemy count, or the profile it went to: "small", "large").
--   casts: { [name] = casts } counted in the fight (nil: not counted); conf: the enemy count's
--   confidence (FR.EnemyCount; nil: high); where: { cx = FR.Where()'s kind, boss = an encounter was
--   on } (nil: unknown)
-- summons (6.0.1, optional): { [name] = true }, the names in dmg and heal that are your pets', totems'
-- or summons' (MeterAPI.MySpells), never matched to your own abilities
function FR.Add(ctx, key, dmg, heal, duration, enemies, casts, conf, where, summons)
  local db = ns.db
  local Ev = ns.Evaluator
  local spec = FR.Spec(db, key, true)
  -- (6.0.1) the build: a respec (a point taken away or moved) keeps the old build's learning apart
  -- (switchBuild); points only added (leveling) go on learning, the fights before them marked
  local build = FR.TalentBuild(ctx.profile)
  if build then
    local change
    if spec.build then change = FR.BuildChange(spec.build.ranks, build.ranks)
    elseif spec.talents then change = FR.BuildChange(spec.talents, talentsByName(ctx.profile))   -- (6.0.0's, by name)
    else change = "same" end
    if change == "respec" then switchBuild(db, key, spec, build) end
    if change ~= "same" or not spec.build or spec.build.fp ~= build.fp then
      spec.build = { fp = build.fp, ranks = build.ranks, points = build.points, since = time and time() or 0 }
    end
    spec.talents = nil
  end
  local gear = FR.GearBuild(ctx.profile)
  -- (5.7.1) the latest fights' enemy counts, for /eqt model: "1/1, 1/3, ?/2" (meter / nameplates)
  if FR.counts then
    spec.counts = spec.counts or {}
    table.insert(spec.counts, 1, tostring(FR.counts.meter or "?") .. "/" .. tostring(FR.counts.plates or "?"))
    while #spec.counts > FR.READINGS do table.remove(spec.counts) end
  end
  local single = spec.profiles.single
  local learning = single.learnedAt == 0
  local function tell(reason)
    if learning and FR.OnFight then pcall(FR.OnFight, { fights = math.floor(single.fights), need = FR.LEARN_AFTER, why = reason }) end
  end
  local rec = Ev.RecordFrom(ctx, dmg, heal, duration, 1, summons)
  local up = Ev.Uptime(ctx, rec)
  if up then
    spec.readings = spec.readings or {}
    table.insert(spec.readings, 1, math.floor(up * 100 + 0.5))
    while #spec.readings > FR.READINGS do table.remove(spec.readings) end
  end
  local pname = FR.ProfileOf(enemies)
  if not pname then
    spec.unknownTargets = spec.unknownTargets + 1
    spec.skipped.unknown = spec.skipped.unknown + 1
    tell("unknown")
    return nil, "unknown"
  end
  local why = FR.Skip(ctx, rec)
  if why then
    spec.skipped[why] = (spec.skipped[why] or 0) + 1
    tell(why)
    return nil, why
  end
  local P = spec.profiles[pname]
  for n in pairs(summons or {}) do P.summons = P.summons or {}; P.summons[n] = true end
  local one = Ev.LearnRotation(ctx, rec)
  local active = duration * (one.uptime or 1)
  -- (6.0.1) damage and healing each checked on its own split; the fight's weight follows the one
  -- the profile is about (a healer's healing, everyone else's damage). heal: nil when it wasn't read.
  local ds, dTotal = shares(dmg)
  local hs, hTotal
  if heal then
    hs, hTotal = shares(heal)
    if hTotal <= 0 then hs = nil end
  end
  local outD, dD, limD = FR.IsOutlier(P.recent, ds, "ds")
  local outH, dH, limH
  if hs then outH, dH, limH = FR.IsOutlier(P.recent, hs, "hs") end
  local primary = FR.Primary(P)
  local outlier, dist, limit = outD, dD, limD
  if primary == "hs" then outlier, dist, limit = outH, dH, limH end
  local w = (FR.CONF_WEIGHT[conf or "high"] or 1) * (outlier and FR.OUTLIER_WEIGHT or 1)
  decay(P, FR.DECAY)
  P.fights, P.weight = P.fights + 1, P.weight + w
  P.duration, P.active = P.duration + duration * w, P.active + active * w
  if heal then P.healSeconds = (P.healSeconds or 0) + duration * w end
  -- (6.0.1) where: each context's damage and healing over its own seconds (fights: a plain count)
  local cxKey = FR.ContextKey(where)
  P.contexts = P.contexts or {}
  local C = P.contexts[cxKey] or { seconds = 0, damage = 0, healing = 0, healSeconds = 0, fights = 0 }
  P.contexts[cxKey] = C
  C.seconds, C.damage, C.fights = C.seconds + duration * w, C.damage + dTotal * w, C.fights + 1
  if heal then C.healing, C.healSeconds = C.healing + (hTotal or 0) * w, C.healSeconds + duration * w end
  for n, r in pairs(one.rates) do P.rates[n] = (P.rates[n] or 0) + r * active * w end
  for n, r in pairs(one.strikes) do P.strikes[n] = (P.strikes[n] or 0) + r * active * w end
  P.totems = P.totems or {}
  for n, u in pairs(one.totems or {}) do P.totems[n] = (P.totems[n] or 0) + u * active * w end
  for n, ph in pairs(one.physical or {}) do
    local t = P.physical[n] or { k = 0, ranged = ph.ranged }
    t.k = t.k + ph.k * active * w
    P.physical[n] = t
  end
  local function ability(n)
    local ab = P.abilities[n] or { damage = 0, healing = 0, casts = 0, castsSeen = 0 }
    P.abilities[n] = ab
    return ab
  end
  for n, a in pairs(dmg or {}) do local ab = ability(n); ab.damage = ab.damage + a * w end
  for n, a in pairs(heal or {}) do local ab = ability(n); ab.healing = ab.healing + a * w end
  if casts then
    P.observedActive = P.observedActive + active * w
    P.observedDuration = P.observedDuration + duration * w
    for n, c in pairs(casts) do
      if (dmg and dmg[n]) or (heal and heal[n]) or one.rates[n] or one.strikes[n] or P.abilities[n] then
        local ab = ability(n); ab.casts = ab.casts + c * w; ab.castsSeen = ab.castsSeen + 1
      end
    end
  end
  local function r2(x) return x and math.floor(x * 100 + 0.5) / 100 end
  table.insert(P.recent, 1, { v = 2, n = P.fights, seconds = math.floor(duration * 10 + 0.5) / 10,
    dps = math.floor(dTotal / duration + 0.5), hps = hTotal and math.floor(hTotal / duration + 0.5) or nil,
    enemies = enemies, conf = conf or "high", outlier = outlier or nil, outD = outD or nil, outH = outH or nil, w = w,
    ds = ds, hs = hs, level = ctx.state and ctx.state.level,
    tf = build and build.fp, tp = build and build.points, gf = gear and gear.fp, gw = gear and gear.weapons,
    d = r2(dist), limit = r2(limit), dH = primary ~= "hs" and r2(dH) or nil,
    cx = cxKey, boss = where and where.boss or nil, c = casts and FR.CopyCounts(casts) or nil })
  while #P.recent > FR.RING do table.remove(P.recent) end
  if pname ~= "single" then
    tell(pname)
    return nil, pname
  end
  if P.fights >= FR.LEARN_AFTER and P.fights - P.learnedAt >= FR.RELEARN_EVERY and P.active > 0 then
    local first = P.learnedAt == 0   -- (the first time since the profile started: FR.OnLearned says so)
    local rot = FR.RotationFrom(P, "single")
    rot.build = spec.build and spec.build.fp
    db.rotation = db.rotation or {}
    db.rotation[key] = rot
    P.learnedAt = P.fights
    ns.evalContext = nil
    ns.Cache.Invalidate("evaluation")
    if first and FR.OnLearned then pcall(FR.OnLearned, rot) end
    return rot
  end
  tell(nil)
end

-- (6.0.1) strikes and physical abilities learned before the fixes in Evaluator.LearnRotation (see
-- there) were off. Strikes were worked out against the
-- model with the learned damage a use already in it, so their saved rates (P.strikes) are off. Each
-- is made again from the strike's own damage in those fights over the model's damage a use alone,
-- now (the character's current numbers: close enough, and later fights take over); the learned
-- rotation is made again from it. Once per profile; needs the strike in the current model (ctx).
-- Returns true when something changed.
function FR.RepairStrikes(db, ctx)
  local key = ctx and ctx.profile and ns.Evaluator.RotationKey(ctx.profile)
  local spec = key and FR.Spec(db, key)
  if not spec then return false end
  local raw = {}
  for _, p in ipairs(ctx.base and ctx.base.dpsInfo and ctx.base.dpsInfo.parts or {}) do
    if p.rawPerCast and p.rawPerCast > 0 then raw[p.name] = p.rawPerCast end
  end
  local changed = false
  for _, P in pairs(spec.profiles or {}) do
    -- (6.0.1) a summon saved under its rank's name (m6k: "Searing Totem V") goes under its base name
    for n in pairs(type(P) == "table" and P.summons or {}) do
      local b = ns.MeterAPI.BaseName(n)
      if b ~= n then
        local from, to = P.abilities and P.abilities[n], nil
        if from then
          to = P.abilities[b] or { damage = 0, healing = 0, casts = 0, castsSeen = 0 }
          P.abilities[b] = to
          for _, f in ipairs({ "damage", "healing", "casts", "castsSeen" }) do to[f] = (to[f] or 0) + (from[f] or 0) end
          P.abilities[n] = nil
        end
        P.summons[n], P.summons[b] = nil, true
        changed = true
      end
    end
    if type(P) == "table" and not P.strikesRaw then
      -- (strikes the current model doesn't have aren't used by it: left as they were)
      local any = next(raw) ~= nil or next(P.strikes or {}) == nil
      for n in pairs(P.strikes or {}) do
        local ab = P.abilities and P.abilities[n]
        if raw[n] and ab and (ab.damage or 0) > 0 then P.strikes[n] = ab.damage / raw[n]; changed = true end
      end
      if any then P.strikesRaw = true end
    end
    -- physical abilities (Mortal Strike, Sinister Strike, Multi-Shot...): learned only in the
    -- fights whose rotation didn't have them yet. Each is made again from its own damage in all of
    -- the fights over its scale now (k sums damage / scale, the same way)
    if type(P) == "table" and not P.physicalRaw then
      for n, ph in pairs(P.physical or {}) do
        local ab = P.abilities and P.abilities[n]
        local sc = ns.Evaluator.PhysicalScale(ctx.state, ctx, ph.ranged, n)
        if ab and (ab.damage or 0) > 0 and sc and sc > 0 then ph.k = ab.damage / sc; changed = true end
      end
      P.physicalRaw = true
    end
    -- spells: a fight's casts were worked out against the spell's tooltip as last read, and a
    -- temporary buff in it then (a Lightning Bolt read at 1 Maelstrom Weapon stack: +15%) made its
    -- damage a cast look higher than its spell data, and every fight learned with it too few casts:
    -- 745 a cast shown for 803 seen. Each made again from all of its damage over its spell data now
    local held = ctx.profile and ctx.profile.abilities and ctx.profile.abilities.heldBack
    if type(P) == "table" and not P.spellsBase and not held then
      local S = ns.SpellModel
      local any = false
      for n in pairs(P.rates or {}) do
        local sp = ctx.spells and ctx.spells[n]
        local ab = P.abilities and P.abilities[n]
        local amt = ab and (sp and sp.kind == "heal" and ab.healing or ab.damage) or 0
        local per = sp and S and S.PerCast(sp, ctx.state, ctx, nil, true) or 0
        if amt > 0 and per > 0 then P.rates[n] = amt / per; changed = true end
        any = any or sp ~= nil
      end
      -- (spells the current model doesn't have aren't used by it: left as they were, until it does)
      if any or next(P.rates or {}) == nil then P.spellsBase = true end
    end
  end
  local single = spec.profiles and spec.profiles.single
  local old = db.rotation and db.rotation[key]
  if changed and single and (single.learnedAt or 0) > 0 and single.active > 0 and old and old.auto then
    local rot = FR.RotationFrom(single, "single")
    rot.build = old.build
    db.rotation[key] = rot
  end
  return changed
end

-- (6.0 migration 1) a version 3 fight log (5.7.1: single-target fights only) becomes the single
-- target profile, its casts "inferred" (worked out from damage) until counted ones arrive. The old
-- log stays where it was for one version (to go back to 5.7.1). Version 2 logs are left to FR.Relearn.
function FR.MigrateLogs(db)
  local n = 0
  for key, log in pairs(db.fightLog or {}) do
    if type(log) == "table" and log.v == 3 and not FR.Spec(db, key) then
      local spec = FR.Spec(db, key, true)
      spec.talents, spec.restarts, spec.unknownTargets = log.talents, log.restarts or 0, log.unknownTargets or 0
      spec.skipped = { uptime = log.skipped and log.skipped.uptime or 0, unknown = 0 }
      spec.counts, spec.readings = log.counts, log.readings
      local P = spec.profiles.single
      P.fights, P.weight, P.duration, P.active = log.fights or 0, log.fights or 0, log.duration or 0, log.active or 0
      P.learnedAt, P.inferred = log.learnedAt or 0, true
      for k, a in pairs(log.rates or {}) do P.rates[k] = a end
      for k, a in pairs(log.strikes or {}) do P.strikes[k] = a end
      for k, ph in pairs(log.physical or {}) do P.physical[k] = { k = ph.k, ranged = ph.ranged } end
      n = n + 1
    end
  end
  return n
end
ns.Database.MIGRATIONS = ns.Database.MIGRATIONS or {}
ns.Database.MIGRATIONS[1] = FR.MigrateLogs

-- migration 2: rotations learned by 6.0's first test build (counted casts, no damage scale) are made
-- again from their single-target profile, with the scale. Returns how many.
function FR.RescaleRotations(db)
  local n = 0
  for key, rot in pairs(db.rotation or {}) do
    local sp = rot.auto and rot.observed and not rot.scale and FR.Spec(db, key)
    local P = sp and sp.profiles.single
    if P and P.learnedAt and P.active > 0 then db.rotation[key] = FR.RotationFrom(P, "single"); n = n + 1 end
  end
  return n
end
ns.Database.MIGRATIONS[2] = FR.RescaleRotations

-- migration 3 (test20): learned rotations made again from their single-target profile, so Windfury
-- Totem's damage in fights from before its model counts (rot.totemDps). Returns how many.
function FR.RemakeRotations(db)
  local n = 0
  for key, rot in pairs(db.rotation or {}) do
    local sp = rot.auto and FR.Spec(db, key)
    local P = sp and sp.profiles.single
    if P and P.learnedAt and P.learnedAt > 0 and P.active > 0 then db.rotation[key] = FR.RotationFrom(P, "single"); n = n + 1 end
  end
  return n
end
ns.Database.MIGRATIONS[3] = FR.RemakeRotations
-- migration 4 (test22): again, so the totem's uptime comes from its damage, not test17-20's capped uptimes
ns.Database.MIGRATIONS[4] = FR.RemakeRotations

-- migration 5 (6.0.1): healing a second needs the seconds healing was read in (healSeconds). 6.0.0
-- read healing with every fight it kept (a missing healing list was no healing, as now), so a
-- profile's seconds so far are those. Nothing else changes: 6.0.0's recent fights keep their mixed
-- split (shares), which no check uses any more. Returns how many profiles.
function FR.AddHealSeconds(db)
  local n = 0
  for _, spec in pairs(db.personal and db.personal.specs or {}) do
    for _, P in pairs(spec.profiles or {}) do
      if type(P) == "table" and P.healSeconds == nil then P.healSeconds = P.duration or 0; n = n + 1 end
    end
  end
  return n
end
ns.Database.MIGRATIONS[5] = FR.AddHealSeconds

-- migration 6 (6.0.1): profiles from before contexts were kept get them, all "unknown" (where those
-- fights were wasn't recorded), so they're never taken for raid bosses or dungeons. Once.
function FR.AddContexts(db)
  local n = 0
  for _, spec in pairs(db.personal and db.personal.specs or {}) do
    for _, P in pairs(spec.profiles or {}) do
      if type(P) == "table" and P.contexts == nil then
        P.contexts = {}
        if (P.fights or 0) > 0 and (P.duration or 0) > 0 then
          local t = FR.Totals(P)
          P.contexts.unknown = { seconds = P.duration, damage = t.damage, healing = t.healing,
            healSeconds = P.healSeconds or P.duration, fights = P.fights }
        end
        n = n + 1
      end
    end
  end
  return n
end
ns.Database.MIGRATIONS[6] = FR.AddContexts

-- Retrain (5.3.2): forget what was learned for this class and spec (the fight log, the rotation,
-- and /eqt measure's measurements of it), to learn again from the next fights. Until then the
-- rotation is the default one again (Warcraft Logs, assumed, or none). Returns true if anything went.
function FR.Forget(key)
  local db = ns.db
  if not db then return false end
  local gone = (db.fightLog and db.fightLog[key] ~= nil) or (db.rotation and db.rotation[key] ~= nil)
    or FR.Spec(db, key) ~= nil or false
  if db.fightLog then db.fightLog[key] = nil end
  if db.personal and db.personal.specs then db.personal.specs[key] = nil end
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
  for n, a in pairs(heal or {}) do rec.heal[n] = math.floor(a + 0.5) end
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
  -- (6.0.1) healing: read (a table, {} when you healed nothing: the meter then has no entry for
  -- you), or nil when it couldn't be read (hidden): unavailable, never counted as 0
  local h, hwhy = Meter.MySpells(sess.id, guid, Meter.HEALING_DONE)
  local ctx = ns.Context and ns.Context()
  if not ctx then return end
  local summons = {}
  local dmg = byName(m.spells, m.summons, summons)
  local heal = h and byName(h.spells, h.summons, summons) or nil
  if not h and not tostring(hwhy or ""):find("hidden") then heal = {} end
  local key = ns.Evaluator.RotationKey(ctx.profile)
  FR.fights = (FR.fights or 0) + 1
  -- (5.7.1) enemies: the meter's count, or the nameplates' when they saw more. Blizzard's meter can
  -- list several enemies as one (fights against a pack were learned as single-target fights: Fire
  -- Nova and Magma Totem in an Enhancement shaman's), so both must say one.
  local meterN = Meter.Enemies(sess.id)
  local platesN = FR.plateEnemies
  FR.plateEnemies = nil
  local enemies, conf = FR.EnemyCount(meterN, platesN)
  FR.counts = { meter = meterN, plates = platesN }
  local casts = FR.lastCasts
  FR.lastCasts = nil
  casts, FR.prepullAdded = FR.MergePrepull(casts, FR.lastPrepull, dmg, heal)
  FR.lastPrepull = nil
  local where = FR.lastWhere
  FR.lastWhere = nil
  if db.learn then FR.Add(ctx, key, dmg, heal, sess.duration, enemies, casts, conf, where, next(summons) and summons or nil) end
  FR.counts = nil
  if db.share then
    -- (6.0.1) anonymous: a pet's own name (a hunter names theirs) never goes in, only "summon"
    local function anon(t)
      if not t or not next(summons) then return t end
      local out = {}
      for n, a in pairs(t) do local k = summons[n] and "summon" or n; out[k] = (out[k] or 0) + a end
      return out
    end
    FR.Share(ctx, anon(dmg), anon(heal), sess.duration)
  end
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

-- (6.0) Your casts in this combat, counted: UNIT_SPELLCAST_SUCCEEDED (unit, castGUID, spellID) for
-- you (Proc This! reads it on Forever). By the spell's name, as Blizzard's meter names damage. A
-- hidden spell ID makes the whole fight's count incomplete: then it isn't used (nil), never a guess.
-- (6.0.1) Casts just before combat (an opener: a Lightning Bolt cast before the pull, whose damage
-- lands in the fight; and the instant that starts combat, which can succeed before PLAYER_REGEN_DISABLED)
-- are kept a moment and counted with the fight when: cast within FR.PREPULL seconds of combat
-- starting, after the last fight ended (casts in a fight are counted in it), and the fight has
-- damage or healing from that spell (a buff cast before the pull isn't the fight's). Out of combat
-- a hidden spell ID is left out, never guessed. (6.0.1 fix: a fight starting under 2.5 s after the
-- last one ended dropped them all: chain pulling, the opener's damage counted without its cast, so
-- a Flame Shock opener read 741 a cast for about 580.)
FR.PREPULL = 2.5
FR.PREPULL_KEEP = 8
local counting
local before = {}
function FR.CastSeen(unit, spellID)
  if unit ~= "player" then return end
  if not counting then
    if Compat.IsSecret(spellID) or type(spellID) ~= "number" then return end
    local name = ns.SpellAPI.Name(spellID)
    if not name then return end
    before[#before + 1] = { name = name, t = GetTime() }
    while #before > FR.PREPULL_KEEP do table.remove(before, 1) end
    return
  end
  if Compat.IsSecret(spellID) or type(spellID) ~= "number" then counting.hidden = counting.hidden + 1; return end
  local name = ns.SpellAPI.Name(spellID)
  if not name then counting.hidden = counting.hidden + 1; return end
  counting.byName[name] = (counting.byName[name] or 0) + 1
end
Events.On("UNIT_SPELLCAST_SUCCEEDED", "fightCasts", function(_, unit, _, spellID) FR.CastSeen(unit, spellID) end)
-- the casts kept from just before now: { [name] = casts } or nil (none, or a fight ended in that time)
function FR.Prepull(now, lastEnd)
  local list = before
  before = {}
  local out
  for _, c in ipairs(list) do
    if c.t <= now and now - c.t <= FR.PREPULL and not (lastEnd and c.t < lastEnd) then
      out = out or {}; out[c.name] = (out[c.name] or 0) + 1
    end
  end
  return out
end
-- a fight's counted casts with the ones from just before it whose spell is in the fight's damage or
-- healing: the merged copy, and how many were added
function FR.MergePrepull(casts, pre, dmg, heal)
  if not casts then return nil, 0 end
  local out, added = {}, 0
  for n, c in pairs(casts) do out[n] = c end
  for n, c in pairs(pre or {}) do
    if (dmg and (dmg[n] or 0) > 0) or (heal and (heal[n] or 0) > 0) then out[n] = (out[n] or 0) + c; added = added + c end
  end
  return out, added
end

-- your own combat timer: a meter session longer than the combat that just ended isn't that fight
local combatStart
-- (6.0.1) where this combat is, read as it starts; a boss when an encounter was on during it
local fightWhere, encounterOn, lastCombatEnd
Events.On("ENCOUNTER_START", "fights", function()
  encounterOn = true
  if fightWhere then fightWhere.boss = true end
end)
Events.On("ENCOUNTER_END", "fights", function() encounterOn = nil end)
Events.On("PLAYER_REGEN_DISABLED", "fights", function()
  combatStart = GetTime(); hit = {}; FR.plateEnemies = nil
  counting = { byName = {}, hidden = 0, prepull = FR.Prepull(GetTime(), lastCombatEnd) }; FR.lastCasts, FR.lastPrepull = nil, nil
  fightWhere = { cx = FR.Where(), boss = encounterOn or nil }
end)
Events.On("PLAYER_REGEN_ENABLED", "fights", function()
  FR.combatLength = combatStart and (GetTime() - combatStart) or nil
  combatStart = nil
  FR.lastWhere, fightWhere = fightWhere, nil
  FR.plateEnemies = FR.PlateCount()
  hit = nil
  FR.lastCasts = counting and counting.hidden == 0 and counting.byName or nil
  FR.lastPrepull = counting and counting.prepull or nil
  counting = nil
  lastCombatEnd = GetTime()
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
  for key, spec in pairs(db.personal and db.personal.specs or {}) do
    local bad = false
    for _, P in pairs(spec.profiles or {}) do
      if type(P.duration) ~= "number" or ((P.weight or 0) > 0 and P.duration / P.weight > FR.MAX_FIGHT) then bad = true end
    end
    if bad then
      db.personal.specs[key] = nil
      if db.rotation and db.rotation[key] and db.rotation[key].auto then db.rotation[key] = nil end
      rots = rots + 1
    end
  end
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
  local fixed = ns.Database.repaired or 0
  ns.Database.repaired = 0
  if fixed > 0 then
    ns.Print(string.format("%d part(s) of your saved data couldn't be read and were started over (your settings and other fights are kept).", fixed))
  end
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
  else ns.Print(string.format("%d fight records are waiting to be shared (optional): /eqt report", #db.shared)) end
end
