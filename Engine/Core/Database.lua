-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Database: saved settings (EquipThisEngineDB). Snapshots taken with /eqn dump are kept per
-- character so they can be copied out of the SavedVariables file and used as test fixtures.
local _, ns = ...; ns = ns.Engine
local DB = ns.Module("Database")

DB.DEFAULTS = {
  debug = false,
  targetOffset = "auto",  -- target level above yours: "auto" (+3 at the level cap, +0 below) or 0-3
  tooltip = true,         -- the comparison line on item tooltips
  snapshots = {},
  pvp = false,
  fightLength = 180, -- seconds a fight lasts, for mana (/eqn fight)       -- PvP numbers on tooltips too (burst, sustained, survival vs players)
  role = "auto",     -- "auto" (Protection spec or a threat stance/form/aura: tank), "tank", "notank"
  confirmed = {},
  learn = true,      -- learn how you fight from the game's damage meter after each fight (stays on your computer)
  share = false,     -- opt in: keep anonymous fight records to share (/eqn report): class, spec, level, damage per spell
  personal = nil,    -- (6.0) your learned fights per spec and profile (FightRecorder, Personal.lua): { schema, specs = {
                     --   ["CLASS:Tree"] = { talents, restarts, unknownTargets, skipped, counts, readings,
                     --   profiles = { single, small, large = { fights, weight, duration, active, learnedAt, rates, strikes,
                     --   physical, abilities = { [name] = { damage, healing, casts, castsSeen } }, observedActive, recent } } } } }
  fightLog = {},     -- (before 6.0; kept for one version, read only by migration 1) ["CLASS:Tree"] = { v = 2, duration, active, fights, rates/strikes = { [name] = casts a second x active seconds },
                     --   physical = { [name] = { k x active, ranged } }, talents, skipped = { targets, uptime }, unknownTargets, restarts, readings = { % } }
  shared = {},       -- the opt-in records (at most 200)
  -- (also kept: lastSession, the damage meter session recorded last, so it is never recorded twice)
  tree = "auto",     -- the spec to evaluate for: "auto" (your talents) or a tree name
  magicShare = nil,  -- share of incoming damage that's magic (Equip This!'s raid choice at 60); nil: the model's
  magicSchools = nil, -- { RES_FIRE = part, ... } of that magic (the raid picked); nil: split evenly
  bossSwing = nil,   -- a boss's raw melee swing at the level cap (the raid's); nil: the model's   -- [model part] = true: a measurement (/eqn measure) agreed with the model
  measurements = {},
  rotation = {},    -- ["CLASS:Tree"] = how often you use each ability and spell, learned by /eqn measure  -- the last /eqn measure results (model vs the game's damage meter)   -- ["Name-Realm"] = { taken = time, profile = CharacterProfile }
}

local function copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end
DB.Copy = copy

-- (6.0) numbered migrations of the saved data, each run once, in order: db.migrated is the last
-- one run. Registered by the module that owns the data (FightRecorder: 1).
DB.MIGRATIONS = DB.MIGRATIONS or {}
function DB.Migrate(db)
  local done = db.migrated or 0
  for i = done + 1, #DB.MIGRATIONS do
    local ok = ns.Safe("migration " .. i, DB.MIGRATIONS[i], db)
    if ok == false then return done end   -- (stops there: tried again next time)
    db.migrated, done = i, i
  end
  return done
end

-- (6.0 M7) checks of the saved data's shape, run before the migrations: a damaged SavedVariables
-- file (edited by hand, cut short) starts the damaged part over instead of breaking the addon.
-- Registered by the module that owns the data (FightRecorder: the personal store). Each returns
-- how many parts it started over; DB.repaired is the total, for a message at login.
DB.CHECKS = DB.CHECKS or {}
function DB.Load()
  if type(EquipThisEngineDB) ~= "table" then EquipThisEngineDB = {} end
  local repaired = 0
  for k, v in pairs(DB.DEFAULTS) do
    local cur = EquipThisEngineDB[k]
    if cur == nil then EquipThisEngineDB[k] = copy(v)
    elseif type(v) == "table" and type(cur) ~= "table" then EquipThisEngineDB[k] = copy(v); repaired = repaired + 1 end
  end
  if type(EquipThisEngineDB.migrated) ~= "number" then EquipThisEngineDB.migrated = nil end
  ns.db = EquipThisEngineDB
  for _, check in ipairs(DB.CHECKS) do
    local ok, n = pcall(check, ns.db)
    repaired = repaired + (ok and tonumber(n) or 0)
  end
  DB.repaired = repaired
  DB.Migrate(ns.db)
end
