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
  fightLog = {},     -- ["CLASS:Tree"] = { v = 2, duration, active, fights, rates/strikes = { [name] = casts a second x active seconds },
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

function DB.Load()
  EquipThisEngineDB = EquipThisEngineDB or {}
  for k, v in pairs(DB.DEFAULTS) do
    if EquipThisEngineDB[k] == nil then EquipThisEngineDB[k] = copy(v) end
  end
  ns.db = EquipThisEngineDB
end
