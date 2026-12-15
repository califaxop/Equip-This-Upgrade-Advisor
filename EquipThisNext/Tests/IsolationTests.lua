-- 6.0 M2: the three model layers stay apart. Reference data (Warcraft Logs) and your saved data are
-- never changed by evaluating; your own rotation always comes before a benchmark; every rotation
-- says where it came from.
MOCK.Reset()
local ns = LoadAddon()
local Ev, MI = ns.Evaluator, ns.ModelInspector

-- a deep, ordered fingerprint of a table (plain data)
local function fp(v, seen)
  if type(v) ~= "table" then return type(v) == "number" and string.format("%.12g", v) or tostring(v) end
  seen = seen or {}
  if seen[v] then return "<loop>" end
  seen[v] = true
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. fp(v[k], seen) end
  seen[v] = nil
  return "{" .. table.concat(parts, ",") .. "}"
end

local RING = { link = "item:1", itemID = 1, name = "Test Ring", loaded = true, equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0,
  canUse = true, effects = {}, modeled = {}, stats = { ITEM_MOD_STAMINA_SHORT = 10, ITEM_MOD_AGILITY_SHORT = 10, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 10 } }

T.Test("6.0 M2: evaluating every spec leaves the Reference data (Warcraft Logs) untouched", function()
  local before = { fp(ns.ROTATIONS), fp(ns.BUILDS), fp(ns.MEASURED_PPM) }
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local ctx = Ev.Context(MakeClassProfile(ns, class, tree), { targetOffset = 3, maxLevel = 60 })
      Ev.Compare(ctx, RING)
      MI.Snapshot(ctx)
    end
  end
  T.Eq(fp(ns.ROTATIONS), before[1], "rotations")
  T.Eq(fp(ns.BUILDS), before[2], "builds")
  T.Eq(fp(ns.MEASURED_PPM), before[3], "proc rates")
end)

T.Test("6.0 M2: your own rotation comes before Warcraft Logs, and your saved data isn't changed", function()
  local p = MakeClassProfile(ns, "SHAMAN", "Enhancement")
  local key = Ev.RotationKey(p)
  T.Ok(ns.ROTATIONS[key], "Warcraft Logs has this spec")
  local settings = { rotation = { [key] = { rates = {}, strikes = { ["Stormstrike"] = 0.05 }, physical = {}, source = "measured", auto = true, fights = 12, uptime = 0.9 } },
    fightLog = { [key] = { v = ns.FightRecorder.LOG_VERSION, fights = 12, skipped = { targets = 3, uptime = 1 }, counts = { "1/1" } } } }
  settings.targetOffset, settings.maxLevel = 3, 60
  local before = fp(settings)
  local ctx = Ev.Context(p, settings)
  T.Eq(ctx.rotation.source, "measured", "yours is used")
  T.Eq(ctx.rotationTrail.chosen, "personal", "trail: personal")
  T.Eq(#ctx.rotationTrail.tried, 1, "nothing else tried")
  Ev.Compare(ctx, RING); MI.Snapshot(ctx)
  T.Eq(fp(settings), before, "saved data unchanged")
  -- the fight log handed out is a copy
  local log = ns.Personal.FightLog(settings, key)
  log.skipped.targets = 99; log.counts[1] = "x"
  T.Eq(fp(settings), before, "a copy")
end)

T.Test("6.0 M2: without your own, Warcraft Logs; without either, a default; each with its trail", function()
  local p = MakeClassProfile(ns, "MAGE", "Frost")
  local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
  T.Eq(ctx.rotation.source, "logs")
  T.Eq(ctx.rotationTrail.chosen, "reference")
  local text = ns.ModelInputs.TrailText(ctx.rotationTrail)
  T.Ok(text:find("yours: nothing saved") and text:find("Warcraft Logs: your spec's logged raid kills %(used%)"), text)
  OUT("    " .. text)
  local saved = ns.ROTATIONS
  ns.ROTATIONS = {}
  local ok, err = pcall(function()
    local c2 = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
    T.Eq(c2.rotation.source, "assumed")
    T.Eq(c2.rotationTrail.chosen, "default")
    T.Eq(#c2.rotationTrail.tried, 4, "all layers tried")
  end)
  ns.ROTATIONS = saved
  if not ok then error(err, 0) end
end)

T.Test("6.0 M2: Warcraft Logs numbers are tagged Warcraft Logs, not Assumed", function()
  local ctx = Ev.Context(MakeClassProfile(ns, "PRIEST", "Holy"), { targetOffset = 3, maxLevel = 60 })
  local snap = MI.Snapshot(ctx)
  T.Eq(snap.rotation.class, "Warcraft Logs", "rotation")
  T.Eq(snap.rotation.trail.chosen, "reference", "the trail is in the snapshot")
  -- (no overhealing ships yet: a stand-in for the logs' value, put back after)
  local orig = ns.ROTATIONS["PRIEST:Holy"]
  ns.ROTATIONS["PRIEST:Holy"] = setmetatable({ overheal = 0.3 }, { __index = orig })
  local ok, found = pcall(function()
    local s2 = MI.Snapshot(Ev.Context(MakeClassProfile(ns, "PRIEST", "Holy"), { targetOffset = 3, maxLevel = 60 }))
    for _, i in ipairs(s2.metrics.hps.inputs) do if i.what == "overhealing" then return i.source end end
  end)
  ns.ROTATIONS["PRIEST:Holy"] = orig
  T.Eq(found, "Warcraft Logs", "overhealing")
  local r = ns.ItemEffects.Rate(next(ns.MEASURED_PPM))
  T.Eq(r.source, "measured", "proc rate measured on Warcraft Logs")
end)

T.Test("6.0 M2: the Reference layer says what it is", function()
  local m = ns.Reference.Meta()
  T.Eq(m.source, "forever.warcraftlogs.com")
  T.Ok(m.specs >= 20 and m.players > 1000, "specs " .. m.specs .. ", players " .. m.players)
  OUT(string.format("    %d specs, %d players, %s", m.specs, m.players, m.pulled))
end)
