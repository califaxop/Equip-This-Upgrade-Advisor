-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Personal (6.0 M2): the Personal model layer, read side. What Equip This! has seen of you:
-- your /eqt measure results and rotations learned from your own fights (db.rotation), the last
-- measurement, and the fight recorder's log (db.fightLog). The fight recorder and /eqt measure are
-- the only writers; everything here reads, and what it hands out about the log is a copy.
-- Personal data always comes first: a benchmark (Reference) never replaces it (ModelInputs).
local _, ns = ...; ns = ns.Engine
local P = ns.Module("Personal")

-- your saved rotation for a spec key (measured or learned), or nil. The saved table itself:
-- callers don't change it.
function P.Rotation(settings, key)
  return settings and settings.rotation and settings.rotation[key]
end

-- your last /eqt measure, when it's for this spec (records from 0.4.x have no key: taken when
-- the level matches), or nil
function P.LastMeasurement(settings, key, level)
  local last = settings and settings.lastMeasurement
  if last and (last.key == key or (last.key == nil and last.level == level)) then return last end
end

-- what the fight recorder has for a spec key, copied: { fights (single target), current, skipped =
-- { uptime, unknown }, readings, counts, unknownTargets, restarts, profiles = { single, small, large =
-- { fights, confidence, se, top, outliers, inferred } } } or nil. (6.0: from db.personal; a log from
-- before 6.0 that wasn't migrated reads as not current)
function P.FightLog(db, key)
  local FR = ns.FightRecorder or {}
  local copy = ns.ModelInspector and ns.ModelInspector.Copy or function(v) return v end
  local spec = FR.Spec and FR.Spec(db, key)
  if not spec then
    local log = db and db.fightLog and db.fightLog[key]
    if not log then return nil end
    return { fights = log.fights or 0, current = false, skipped = { uptime = 0, unknown = 0 }, readings = copy(log.readings),
      counts = copy(log.counts), unknownTargets = log.unknownTargets or 0, restarts = log.restarts or 0, profiles = {} }
  end
  local out = { fights = spec.profiles.single.fights or 0, current = true,
    skipped = { uptime = spec.skipped.uptime or 0, unknown = spec.skipped.unknown or 0 },
    readings = copy(spec.readings), counts = copy(spec.counts), unknownTargets = spec.unknownTargets or 0,
    restarts = spec.restarts or 0, profiles = {} }
  for _, name in ipairs(FR.PROFILES) do
    local Pr = spec.profiles[name]
    local state, se, top = FR.Confidence(Pr)
    local outliers = 0
    for _, e in ipairs(Pr.recent or {}) do
      if e.outlier then
        outliers = outliers + 1
        if name == "single" and e.d then out.unusual = out.unusual or {}; out.unusual[#out.unusual + 1] = { d = e.d, limit = e.limit } end
      end
    end
    out.profiles[name] = { fights = Pr.fights or 0, confidence = state, se = se, top = top, outliers = outliers, inferred = Pr.inferred or false }
  end
  return out
end

-- what you were seen doing in a profile, per ability, copied: { [name] = { damageShare (of the
-- profile's damage), healingShare (of its healing; nil when it holds no healing), share (= damageShare,
-- for callers about damage), castsPerMin (a minute of fighting), damagePerCast, healingPerCast } }
-- (casts only where counted), and the profile's fights. nil when there's none. (6.0.1: damage and
-- healing shares each over their own total; 6.0.0 divided both by damage + healing.)
function P.Observed(db, key, profile)
  local FR = ns.FightRecorder or {}
  local spec = FR.Spec and FR.Spec(db, key)
  local Pr = spec and spec.profiles[profile or "single"]
  if not Pr or (Pr.fights or 0) == 0 then return nil end
  local dTot, hTot = 0, 0
  for _, ab in pairs(Pr.abilities) do dTot = dTot + ab.damage; hTot = hTot + ab.healing end
  local out = {}
  local seconds = FR.ObservedDuration and FR.ObservedDuration(Pr) or 0
  for name, ab in pairs(Pr.abilities) do
    local o = { damageShare = dTot > 0 and ab.damage / dTot or 0, healingShare = hTot > 0 and ab.healing / hTot or nil }
    o.share = o.damageShare
    -- (6.0.2) not a weapon imbue's damage ("Windfury Weapon"): its casts are putting the imbue on
    -- your weapon (0.1 a minute), so its damage "a cast" was a whole imbue's (28,684 for Windfury 3)
    local imbue = ns.Evaluator and ns.Evaluator.IsImbueDamage and ns.Evaluator.IsImbueDamage(name)
    if seconds > 0 and ab.casts > 0 and not imbue then
      o.castsPerMin = ab.casts / seconds * 60      -- (a minute of fighting: test13 had a minute of auto-attacking)
      if ab.damage > 0 then o.damagePerCast = ab.damage / ab.casts end
      if ab.healing > 0 then o.healingPerCast = ab.healing / ab.casts end
    end
    out[name] = o
  end
  return out, Pr.fights
end
