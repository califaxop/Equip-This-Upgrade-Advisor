-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Personal (6.0 M2): the Personal model layer, read side. What Equip This! has seen of you:
-- your /eqn measure results and rotations learned from your own fights (db.rotation), the last
-- measurement, and the fight recorder's log (db.fightLog). The fight recorder and /eqn measure are
-- the only writers; everything here reads, and what it hands out about the log is a copy.
-- Personal data always comes first: a benchmark (Reference) never replaces it (ModelInputs).
local _, ns = ...; ns = ns.Engine
local P = ns.Module("Personal")

-- your saved rotation for a spec key (measured or learned), or nil. The saved table itself:
-- callers don't change it.
function P.Rotation(settings, key)
  return settings and settings.rotation and settings.rotation[key]
end

-- your last /eqn measure, when it's for this spec (records from 0.4.x have no key: taken when
-- the level matches), or nil
function P.LastMeasurement(settings, key, level)
  local last = settings and settings.lastMeasurement
  if last and (last.key == key or (last.key == nil and last.level == level)) then return last end
end

-- what the fight recorder has for a spec key, copied: { fights, current, skipped, readings, counts,
-- unknownTargets, restarts } or nil. current: false when the log is from an older recorder version.
function P.FightLog(db, key)
  local log = db and db.fightLog and db.fightLog[key]
  if not log then return nil end
  local FR = ns.FightRecorder or {}
  local copy = ns.ModelInspector and ns.ModelInspector.Copy or function(v) return v end
  return {
    fights = log.fights or 0, current = log.v == FR.LOG_VERSION,
    skipped = copy(log.skipped), readings = copy(log.readings), counts = copy(log.counts),
    unknownTargets = log.unknownTargets or 0, restarts = log.restarts or 0,
  }
end
