-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- ModelInspector (Equip This! 5.5.0, Model Breakdown): a read-only view of the evaluator's own
-- results, for the character panel's Model Breakdown tab. Nothing here works anything out again:
-- every number is the evaluator's (Evaluator.Context / Performance / Assumptions / MainMetric) or the
-- fight recorder's, copied out so a page can't change them. No writes to the profile, the context,
-- saved data or the evaluation cache; its own cache is one snapshot per evaluation context.
--
-- Each number comes with a state, so a page never shows a 0 for something not known:
--   ok          a calculated value (0 included: a real zero)
--   na          the mechanic doesn't apply (no healing spells: no HPS)
--   unknown     not known: the game didn't give it, or the model can't work it out yet (why says)
--   incomplete  waiting on the game (items still loading, stats hidden in combat)
-- and a source: where it comes from (MI.SOURCES).
local _, ns = ...; ns = ns.Engine
local MI = ns.Module("ModelInspector")

MI.SOURCES = {
  measured = "Measured",       -- seen in your own fights (/eqn measure)
  learned = "Learned",         -- worked out from the fights the recorder kept
  game = "Game data",          -- read from the game: sheet, tooltips, talents, spells, Blizzard's tables
  inferred = "Inferred",       -- worked out from game rules and the sheet's conversions
  assumed = "Assumed",         -- a default until there's something better
  unavailable = "Unavailable", -- not known
}
local SRC = MI.SOURCES

-- a copy with no shared tables (plain data only; functions and loops left out)
local function Copy(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then return nil end
  seen[v] = true
  local t = {}
  for k, x in pairs(v) do
    if type(x) ~= "function" then t[k] = Copy(x, seen) end
  end
  seen[v] = nil
  return t
end
MI.Copy = Copy

---------------------------------------------------------------------------
-- How often you use your abilities and spells: where Evaluator.Rotation got it
---------------------------------------------------------------------------
function MI.RotationSource(rot)
  rot = rot or {}
  if rot.source == "measured" then
    if rot.auto then
      return SRC.learned, string.format("learned from %d of your fights", math.floor((rot.fights or 0) + 0.5))
    end
    return SRC.measured, "from your own measurement (/eqn measure)"
  elseif rot.source == "logs" then
    return SRC.assumed, string.format("from Warcraft Logs: %s players of %s", tostring(rot.players or "?"),
      rot.borrowed and (rot.borrowed .. ", your class's closest logged spec") or "your spec")
  elseif rot.source == "none" then
    return SRC.unavailable, "your spells aren't counted until Equip This! learns how you use them"
  end
  return SRC.assumed, "a default rotation (abilities on cooldown; casters: the best spells cast back to back)"
end

---------------------------------------------------------------------------
-- Learning from your fights (the fight recorder's state, read only)
---------------------------------------------------------------------------
-- { status, text, fights, need, ... }. status: "disabled" | "measured" | "learned" | "relearning" |
-- "learning" | "default"
function MI.Learning(ctx)
  local db = ns.db or {}
  local FR = ns.FightRecorder or {}
  local key = ns.Evaluator.RotationKey(ctx.profile)
  local need = FR.LEARN_AFTER or 10
  local log = db.fightLog and db.fightLog[key]
  local fights = (log and log.v == FR.LOG_VERSION and math.floor(log.fights or 0)) or 0
  local saved = db.rotation and db.rotation[key]
  local rot = ctx.rotation or {}
  local out = { key = key, fights = fights, need = need, source = rot.source, enabled = db.learn ~= false }
  if log and log.skipped then
    out.skipped = { targets = log.skipped.targets or 0, uptime = log.skipped.uptime or 0 }
    out.readings = Copy(log.readings)
  end
  if saved and not saved.auto then
    out.status, out.text = "measured", "Your own measurement (/eqn measure) is used: it isn't replaced by what the recorder learns."
  elseif saved and saved.auto then
    if fights < need and out.enabled then
      out.status, out.text = "relearning", string.format("Learned from your fights; relearning since your last change: %d of %d fights.", fights, need)
    else
      out.status, out.text = "learned", string.format("Learned from your fights (%d recorded).", math.floor((saved.fights or fights) + 0.5))
    end
  elseif not out.enabled then
    out.status, out.text = "disabled", "Learning from your fights is off in the settings: the default rotation is used."
  elseif fights > 0 then
    out.status, out.text = "learning", string.format("Learning from your fights: %d of %d. Until then the default rotation is used.", fights, need)
  else
    out.status, out.text = "default", string.format("Default rotation assumed: Equip This! learns yours over your next %d fights against a single enemy.", need)
  end
  if rot.source == "measured" and not saved and rot.at then
    out.lastMeasurement = true   -- (Rotation fell back on the last /eqn measure)
  end
  return out
end

---------------------------------------------------------------------------
-- The four numbers
---------------------------------------------------------------------------
local function total(parts, key)
  local t = 0
  for _, p in ipairs(parts or {}) do t = t + (p[key] or 0) end
  return t
end

-- the parts, largest first, with their share of the total (copies)
local function Parts(parts, key, sum)
  local out = {}
  for _, p in ipairs(parts or {}) do
    local c = Copy(p)
    c.value = p[key]
    c.share = (sum and sum > 0 and p[key]) and p[key] / sum or nil
    out[#out + 1] = c
  end
  table.sort(out, function(a, b) return (a.value or 0) > (b.value or 0) end)
  return out
end

local function anyHealSpell(ctx)
  for _, sp in pairs(ctx.spells or {}) do if sp.kind == "heal" then return true end end
  return false
end

-- where a metric's inputs come from: { { what, source, note } }
local function Inputs(ctx, key, base)
  local list = {}
  local function add(what, source, note) list[#list + 1] = { what = what, source = source, note = note } end
  local rotSrc, rotNote = MI.RotationSource(ctx.rotation)
  local s = ctx.state or {}
  if key == "dps" or key == "tps" then
    if ctx.melee or ctx.ranged then
      add("your weapon damage, attack power, crit and hit", SRC.game, "your character sheet")
      local t = base.dpsInfo and base.dpsInfo.table
      if ctx.enemyDodge or ctx.enemyParry then add("the enemy's dodge and parry", SRC.game, "Blizzard's paper doll tables")
      else add("the enemy's dodge and parry", SRC.inferred, "Classic's rules for a target " .. (ctx.offset or 0) .. " level(s) above you") end
      if t and t.assumedGlancing then add("glancing blows", SRC.assumed, "Classic's values (not read for this target)")
      elseif ctx.melee then add("glancing blows", ctx.glancing and SRC.game or SRC.inferred, ctx.glancing and "Blizzard's tables" or "Classic's rules") end
      add("how often you use your abilities", rotSrc, rotNote)
      local rates = base.dpsInfo and base.dpsInfo.parts or {}
      for _, p in ipairs(rates) do
        if p.procsPerMin and p.rateSource == "assumed" then add(p.name .. "'s proc rate", SRC.assumed, "not known for this item") end
      end
    end
    if next(ctx.spells or {}) then
      add("your spells' damage, coefficients and costs", SRC.game, "Blizzard's spell data")
      add("your spell power, crit and hit", SRC.game, "your character sheet")
      if not (ctx.melee or ctx.ranged) then add("how often you cast them", rotSrc, rotNote) end
    end
    if key == "tps" then
      add("threat from your talents, stances and forms", SRC.game, #(ctx.threat or {}) > 0 and "read from you" or "none on you")
      add("abilities' own threat (Sunder Armor, Heroic Strike...)", SRC.unavailable, "not counted")
    end
  elseif key == "hps" then
    add("your heals' healing, coefficients and costs", SRC.game, "Blizzard's spell data")
    add("your healing power and spell crit", SRC.game, "your character sheet")
    add("how often you cast them", rotSrc, rotNote)
    add("overhealing", SRC.unavailable, "not modelled: all healing counts as useful")
  elseif key == "ehp" then
    add("your health, armor, avoidance and resistances", SRC.game, "your character sheet")
    local a = (s.level or 0) + (ctx.offset or 0)
    add("the enemy's level", SRC.assumed, string.format("level %d: yours +%d", a, ctx.offset or 0))
    local info = base.ehpInfo or {}
    if info.assumedK then add("how much armor cuts", SRC.inferred, "Classic's armor formula")
    else add("how much armor cuts", SRC.game, "Blizzard's armor effectiveness, read in game") end
    add("how much of the damage is magic", SRC.assumed, ctx.magicShare and string.format("%d%%: from your raid's logs", ctx.magicShare * 100 + 0.5)
      or string.format("%d%%: the default while leveling", ns.SurvivalModel.MAGIC_SHARE * 100 + 0.5))
    add("how hard the enemy hits", SRC.assumed, ctx.swingRaw and string.format("a raid boss's swing (%d)", ctx.swingRaw)
      or string.format("%s level %d", ctx.tank and "an elite of" or "an enemy of", a))
  end
  return list
end

local LABELS = { dps = "Damage per second", hps = "Healing per second", tps = "Threat per second", ehp = "Effective health" }
local EXPLAIN = {
  dps = "The damage you'd do each second on a single enemy, from your gear, talents and how often you use each ability.",
  hps = "The healing you'd do each second from your heals and how often you cast them. Theoretical: overhealing isn't counted.",
  tps = "The threat your damage makes each second, with your talents', stances' and forms' threat modifiers.",
  ehp = "How much raw damage you can take before dying, counting armor, avoidance and resistances against the enemies you're modelled to face.",
}

local function Metric(ctx, key, base, incomplete)
  local m = { key = key, label = LABELS[key], explain = EXPLAIN[key] }
  local v = base[key]
  if type(v) == "number" then
    m.state, m.value = "ok", v
  elseif key == "hps" then
    local rot = ctx.rotation or {}
    if not anyHealSpell(ctx) then
      m.state, m.why = "na", "you have no healing spells the model counts"
    elseif rot.source == "none" then
      m.state, m.why = "unknown", "your spells aren't counted until Equip This! learns how you use them"
    else
      -- heals known, rotation counted, none of them in it: a real zero
      m.state, m.value, m.why = "ok", 0, (rot.source == "measured" and "you didn't heal in the fights it was learned from" or "your rotation has no heals")
    end
  elseif key == "tps" then
    m.state, m.why = "unknown", base.why and base.why.dps or "no damage worked out, so no threat"
  else
    m.state, m.why = "unknown", base.why and base.why[key] or "not worked out"
  end
  if incomplete and m.state ~= "na" then m.incomplete = incomplete end
  m.inputs = Inputs(ctx, key, base)
  if key == "ehp" then
    m.info = Copy(base.ehpInfo)
    m.health = ctx.state and ctx.state.health
  end
  -- the sources this number rests on (each once, in the order met)
  m.sources = {}
  local seen = {}
  for _, i in ipairs(m.inputs) do
    if not seen[i.source] then seen[i.source] = true; m.sources[#m.sources + 1] = i.source end
  end
  if key == "dps" and base.dpsInfo then
    m.parts = Parts(base.dpsInfo.parts, "dps", v)
    m.partsTotal = total(base.dpsInfo.parts, "dps")
  elseif key == "hps" and base.hpsInfo then
    m.parts = Parts(base.hpsInfo.parts, "hps", v)
    m.partsTotal = total(base.hpsInfo.parts, "hps")
  end
  return m
end

---------------------------------------------------------------------------
-- The character
---------------------------------------------------------------------------
local function Character(ctx)
  local p = ctx.profile or {}
  local id, t = p.identity or {}, p.talents or {}
  local c = { name = id.name, realm = id.realm, class = id.class, className = id.className, race = id.raceName or id.race,
    level = (ctx.state and ctx.state.level) or id.level, spec = t.primaryTree, totalPoints = t.totalPoints, trees = {} }
  for _, tr in ipairs(t.trees or {}) do c.trees[#c.trees + 1] = { name = tr.name, points = tr.points or 0, order = tr.order } end
  table.sort(c.trees, function(a, b) return (a.order or 0) < (b.order or 0) end)
  local worn, loading = 0, 0
  for _, it in pairs(p.equipment and p.equipment.slots or {}) do
    if not it.empty then
      worn = worn + 1
      if not it.loaded then loading = loading + 1 end
    end
  end
  c.worn, c.loading = worn, loading
  local mh = p.equipment and p.equipment.slots and p.equipment.slots[16]
  c.mainHand = mh and not mh.empty and mh.name or nil
  local oh = p.equipment and p.equipment.slots and p.equipment.slots[17]
  c.offHand = oh and not oh.empty and oh.name or nil
  c.sets = {}
  for _, s in pairs(p.sets or {}) do c.sets[#c.sets + 1] = { name = s.name, count = s.count } end
  table.sort(c.sets, function(a, b) return tostring(a.name) < tostring(b.name) end)
  c.role = ctx.tank and "tank" or ctx.healer and "healer" or (ctx.melee and "melee") or (ctx.ranged and "ranged") or "caster"
  return c
end

---------------------------------------------------------------------------
-- The snapshot
---------------------------------------------------------------------------
-- Snapshot(ctx): everything the Overview shows, as copies. ctx: an evaluation context
-- (Evaluator.Context). Pure: reads ctx and the saved fight data, writes nothing.
function MI.Snapshot(ctx)
  if not ctx or not ctx.base then return { ok = false, state = "incomplete", why = "your character isn't read yet" } end
  local p = ctx.profile or {}
  local meta = p.meta or {}
  local incomplete
  local loading = meta.pendingItems or 0
  if loading > 0 then incomplete = string.format("%d item(s) still loading", loading)
  elseif p.stats and p.stats.restricted then incomplete = "your stats were hidden (in combat): read again after it"
  elseif meta.complete == false then incomplete = "not everything about your character was read yet" end
  local base = ctx.base
  local snap = {
    ok = true, fingerprint = meta.fingerprint, incomplete = incomplete,
    character = Character(ctx),
    metrics = {}, order = { "dps", "hps", "tps", "ehp" },
    main = ns.Evaluator.MainMetric(ctx), mix = ctx.mix or 0, tank = ctx.tank or false, healer = ctx.healer or false,
    melee = ctx.melee or false, ranged = ctx.ranged or false,
    attacker = { level = ((ctx.state and ctx.state.level) or 0) + (ctx.offset or 0), offset = ctx.offset or 0 },
    rotation = { source = (ctx.rotation or {}).source, auto = (ctx.rotation or {}).auto, fights = (ctx.rotation or {}).fights,
      uptime = (ctx.rotation or {}).uptime, players = (ctx.rotation or {}).players, borrowed = (ctx.rotation or {}).borrowed },
    assumptions = Copy(ns.Evaluator.Assumptions(ctx)),
    mana = Copy(base.manaInfo),
    skillNote = ctx.skillNote, resSick = ctx.resSick or false,
  }
  snap.rotation.class, snap.rotation.note = MI.RotationSource(ctx.rotation)
  for _, k in ipairs(snap.order) do snap.metrics[k] = Metric(ctx, k, base, incomplete) end
  return snap
end

-- The current character's snapshot (ns.Context, the same context the tooltips use), kept until
-- that context is rebuilt; the learning state is read fresh each time (fights add to it without a
-- rebuild). Returns snap, or nil and why.
function MI.Get()
  local ctx, why = ns.Context and ns.Context()
  if not ctx then
    return { ok = false, state = ns.profile and "unknown" or "incomplete", why = why or "your character isn't read yet" }
  end
  if not (MI.cache and MI.cache.ctx == ctx) then
    local ok, snap = pcall(MI.Snapshot, ctx)
    if not ok then return { ok = false, state = "unknown", why = "couldn't read the model: " .. tostring(snap) } end
    MI.cache = { ctx = ctx, snap = snap }
    MI.builds = (MI.builds or 0) + 1
  end
  local snap = MI.cache.snap
  snap.learning = MI.Learning(ctx)
  return snap
end

function MI.Forget() MI.cache = nil end
