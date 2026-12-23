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
  measured = "Measured",       -- seen in your own fights (/eqt measure)
  observed = "Observed",       -- (6.0) counted directly in your fights, like your casts
  learned = "Learned",         -- worked out from the fights the recorder kept
  logs = "Warcraft Logs",      -- (6.0) other players' logged raid kills on WoW: Forever (Reference layer)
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
      return SRC.learned, string.format("learned from %d of your single-target fights%s", math.floor((rot.fights or 0) + 0.5),
        next(rot.observed or {}) and ", your casts counted" or "")
    end
    return SRC.measured, "from your own measurement (/eqt measure)"
  elseif rot.source == "logs" then
    return SRC.logs, string.format("from Warcraft Logs: %s players of %s (%s)", tostring(rot.players or "?"),
      rot.borrowed and (rot.borrowed .. ", your class's closest logged spec") or "your spec", ns.Evaluator.LogsWhere(rot))
  elseif rot.source == "none" then
    return SRC.unavailable, "your spells aren't counted until Equip This! learns how you use them"
  end
  return SRC.assumed, "a default: abilities whenever ready, best spells in between"
end

---------------------------------------------------------------------------
-- Learning from your fights (the fight recorder's state, read only)
---------------------------------------------------------------------------
-- { status, text, fights, need, ... }. status: "disabled" | "measured" | "learned" | "relearning" |
-- "learning" | "default"
MI.CONFIDENCE_WORDS = { insufficient = "too few fights yet", unrated = "not rated yet (needs 3 fights recorded by this version)",
  learning = "learning", developing = "developing", established = "established", high = "high" }
function MI.Learning(ctx)
  local db = ns.db or {}
  local FR = ns.FightRecorder or {}
  local key = ns.Evaluator.RotationKey(ctx.profile)
  local need = FR.LEARN_AFTER or 10
  local log = ns.Personal.FightLog(db, key)
  local fights = (log and log.current and math.floor(log.fights)) or 0
  local saved = ns.Personal.Rotation(db, key)
  local rot = ctx.rotation or {}
  local out = { key = key, fights = fights, need = need, source = rot.source, enabled = db.learn ~= false }
  if log and log.skipped then
    out.skipped = { uptime = log.skipped.uptime or 0, unknown = log.skipped.unknown or 0 }
    out.readings = log.readings
  end
  -- (6.0) the three profiles: fights and how sure each is
  out.profiles = log and log.profiles or {}
  local single = out.profiles.single
  out.confidence = single and single.confidence
  if saved and not saved.auto then
    out.status, out.text = "measured", "Using your own measurement (/eqt measure). Fights you record don't replace it."
  elseif saved and saved.auto then
    if fights < need and out.enabled then
      out.status, out.text = "relearning", string.format("Learned from your fights. Relearning since your last change: %d of %d fights.", fights, need)
    else
      out.status, out.text = "learned", string.format("Learned from your single-target fights (%d recorded; confidence: %s).",
        math.floor((saved.fights or fights) + 0.5), MI.CONFIDENCE_WORDS[out.confidence or "unrated"] or "not rated yet")
    end
  elseif not out.enabled then
    out.status, out.text = "disabled", "Learning from your fights is off (Settings), so a default is used."
  elseif fights > 0 then
    out.status, out.text = "learning", string.format("Learning how you play: %d of %d fights. Using a default until then.", fights, need)
  else
    out.status, out.text = "default", string.format("Using a default for now. Equip This! learns how you play over your next %d fights against a single enemy.", need)
  end
  if rot.source == "measured" and not saved and rot.at then
    out.lastMeasurement = true   -- (Rotation fell back on the last /eqt measure)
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
      if ctx.enemyDodge or ctx.enemyParry then add("the enemy's dodge and parry", SRC.game, "your character sheet")
      else add("the enemy's dodge and parry", SRC.inferred, "Classic's rules for an enemy " .. (ctx.offset or 0) .. " level(s) above you") end
      if t and t.assumedGlancing then add("glancing blows", SRC.assumed, "Classic's values (not read for this target)")
      elseif ctx.melee then add("glancing blows", ctx.glancing and SRC.game or SRC.inferred, ctx.glancing and "Blizzard's tables" or "Classic's rules") end
      add("how often you use your abilities", rotSrc, rotNote)
      local rates = base.dpsInfo and base.dpsInfo.parts or {}
      for _, p in ipairs(rates) do
        if p.procsPerMin and p.rateSource == "assumed" then add(p.name .. "'s proc rate", SRC.assumed, "not known for this item") end
      end
    end
    if next(ctx.spells or {}) then
      add("your spells' damage and costs", SRC.game, "Blizzard's spell data")
      add("your spell power, crit and hit", SRC.game, "your character sheet")
      if not (ctx.melee or ctx.ranged) then add("how often you cast them", rotSrc, rotNote) end
    end
    if key == "tps" then
      add("threat from your talents, stances and forms", SRC.game, #(ctx.threat or {}) > 0 and "read from you" or "none on you")
      add("abilities' own threat (Sunder Armor, Heroic Strike...)", SRC.unavailable, "not counted")
    end
  elseif key == "hps" then
    add("your heals' healing and costs", SRC.game, "Blizzard's spell data")
    add("your healing power and spell crit", SRC.game, "your character sheet")
    add("how often you cast them", rotSrc, rotNote)
    local oh = ns.Evaluator.Overheal(ctx)
    if oh then add("overhealing", SRC.logs, string.format("about %d%% wasted for your spec in Forever's raids (Warcraft Logs); all of yours counts, which cuts no item more than another", oh * 100 + 0.5))
    else add("overhealing", SRC.unavailable, "not known: all healing counts") end
  elseif key == "ehp" then
    add("your health, armor, avoidance and resistances", SRC.game, "your character sheet")
    local a = (s.level or 0) + (ctx.offset or 0)
    add("the enemy's level", SRC.assumed, string.format("level %d: yours +%d", a, ctx.offset or 0))
    local info = base.ehpInfo or {}
    if info.assumedK then add("how much armor cuts", SRC.inferred, "Classic's armor formula")
    else add("how much armor cuts", SRC.game, "Blizzard's, read in game") end
    add("how much of the damage is magic", ctx.magicShare and SRC.logs or SRC.assumed, ctx.magicShare and string.format("%d%%: from your raid's logs", ctx.magicShare * 100 + 0.5)
      or string.format("%d%%: the default while leveling", ns.SurvivalModel.MAGIC_SHARE * 100 + 0.5))
    add("how hard the enemy hits", SRC.assumed, ctx.swingRaw and string.format("a raid boss's swing (%d)", ctx.swingRaw)
      or string.format("%s level %d", ctx.tank and "an elite of" or "an enemy of", a))
  end
  return list
end

local LABELS = { dps = "Damage per second", hps = "Healing per second", tps = "Threat per second", ehp = "Effective health" }
local EXPLAIN = {
  dps = "The damage you do each second to one enemy.",
  hps = "The healing you do each second (wasted overhealing isn't known, so all of it counts).",
  tps = "The threat you make each second: your damage, times your threat bonuses.",
  ehp = "How much damage you can take before you die, after armor, dodges, blocks and resistances.",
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
-- Ability by ability (DPS and Healing sections): each part's numbers and how it was worked out,
-- from the numbers the models used (each part's calc, SpellModel.PerCast's breakdown). Steps are
-- { what, value, unit, source, note }; unit: "" | "%" | "s" | "/min" | "x". No step changes a result.
---------------------------------------------------------------------------
local function TableSteps(add, t, ctx, glancing)
  local tableSrc = (ctx.enemyDodge or ctx.enemyParry) and SRC.game or SRC.inferred
  add("Miss", t.miss, "%", SRC.game, "your character sheet, less your hit")
  add("Dodged", t.dodge, "%", tableSrc)
  if (t.parry or 0) > 0 then add("Parried (you face it)", t.parry, "%", tableSrc) end
  if glancing and (t.glance or 0) > 0 then
    add("Glancing blows", t.glance, "%", t.assumedGlancing and SRC.assumed or SRC.game)
    add("Glancing damage lost", (t.glancePenalty or 0) * 100, "%", t.assumedGlancing and SRC.assumed or SRC.game)
  end
  add("Critical hits (double damage)", t.crit, "%", SRC.game, "your crit, a little less against higher-level enemies")
  add("Normal hits", t.hit, "%", SRC.inferred, "what's left")
end

local KIND_OF = { auto = "auto", offhand = "auto", autoShot = "auto", strike = "strike", physical = "physical",
  windfury = "proc", procDamage = "proc", procExtra = "proc" }

-- one row: { name, key, value, share, kind, perCast, perMin, source, note, steps, formula }
local function AbilityRow(ctx, base, p, key, sum)
  local r = { name = p.name, value = p[key] or 0, steps = {} }
  r.share = sum and sum > 0 and r.value / sum or nil
  local function add(what, value, unit, source, note)
    r.steps[#r.steps + 1] = { what = what, value = value, unit = unit or "", source = source, note = note }
  end
  local rotSrc, rotNote = MI.RotationSource(ctx.rotation)
  local c = p.calc
  local sp = not c and ctx.spells and ctx.spells[p.name]
  if c and (c.kind == "auto" or c.kind == "offhand" or c.kind == "autoShot") then
    r.kind, r.perCast, r.perMin = "auto", c.perHit, c.perMin
    r.source, r.note = SRC.game, "your weapon's speed"
    add(c.kind == "offhand" and "Average off-hand hit (half damage)" or (c.kind == "autoShot" and "Average shot (weapon, ranged attack power, ammo)" or
      "Average swing (weapon and attack power)"), c.swing, "", SRC.game, c.kind ~= "offhand" and "with gear's procs averaged in" or nil)
    add(c.kind == "autoShot" and "Weapon speed" or "Weapon speed", c.speed, "s", SRC.game)
    if (c.haste or 0) ~= 0 then add("Attack speed bonus", c.haste, "%", SRC.game) end
    if (c.flurry or 0) > 0 then
      add("Flurry's speed bonus", (c.flurryHaste or 0) * 100, "%", SRC.game, "your talent")
      add("Swings Flurry speeds up", c.flurry * 100, "%", SRC.inferred, "a crit in your last 3 swings")
    end
    add(c.kind == "autoShot" and "Shots a minute" or "Swings a minute", c.perMin, "/min", SRC.inferred, "60 / speed x speed bonuses")
    TableSteps(add, c.table, ctx, c.kind ~= "autoShot")
    add("Average hit, after misses and crits", c.perHit, "", SRC.inferred)
    r.formula = c.kind == "autoShot" and "damage a shot = your average shot, less misses, crits doubled (more with Mortal Shots); DPS = that x shots a minute / 60"
      or "damage a swing = your average swing, less misses and glancing blows, crits doubled; DPS = that x swings a minute / 60"
  elseif c and c.kind == "strike" then
    r.kind, r.perCast, r.perMin = "strike", p.perCast, p.perMin
    if c.learned then r.source, r.note = rotSrc, rotNote
    else r.source, r.note = SRC.assumed, string.format("used on cooldown (every %s s)", tostring(p.cooldown)) end
    add("Average swing", c.swing, "", SRC.game)
    add("Weapon damage", c.weaponPct, "%", SRC.game, "the ability's description")
    if (c.bonusPct or 0) ~= 0 then add("Bonus from your items", c.bonusPct, "%", SRC.game, "item tooltips") end
    TableSteps(add, c.table, ctx, false)
    if p.scale then
      add("Damage a use, the model's", p.modelPerCast, "", SRC.inferred)
      add("Your damage a use vs that", p.scale, "x", SRC.observed, "your fights (the target's armor cuts it; the model leaves armor out)")
    end
    add("Damage a use", p.perCast, "", SRC.inferred)
    add("Uses a minute", p.perMin, "/min", r.source, r.note)
    r.formula = "damage a use = your swing x the ability's weapon damage (+ item bonus), less misses, crits doubled (more with talents that raise it)"
  elseif c and c.kind == "summon" then
    -- (6.0.1) a pet's, totem's or summon's damage: as your fights show it
    r.kind, r.source, r.note = "summon", rotSrc, "your fights: Blizzard's meter lists it under you, by the creature's name"
    add("Its damage a second of fighting", c.dps, "", rotSrc, r.note)
    r.formula = "DPS = its damage in your fights / the time you were fighting; the same whatever gear you wear (in Classic a pet's or totem's damage doesn't grow with your gear)"
  elseif c and c.kind == "physical" then
    r.kind, r.source, r.note = "physical", rotSrc, rotNote
    add(c.ranged and "Damage scale: ranged weapon and attack power" or "Damage scale: weapon and attack power", c.scale, "", SRC.inferred,
      "your weapon and attack power, after misses and crits")
    add("Its share of your damage, per point of that scale", c.k, "x", rotSrc, rotNote)
    add("How often you use it", nil, "", SRC.unavailable, "the damage meter counts damage, not casts")
    r.formula = "DPS = its share x the damage scale, so it grows with your weapon and attack power"
  elseif c and c.kind == "windfuryTotem" then
    r.kind, r.perCast, r.perMin = "proc", c.perProc, p.procsPerMin
    r.source, r.note = rotSrc, "how much of the time it was up: from its damage in " .. (rotSrc == SRC.logs and "raiders' fights" or "your fights")
    add("Chance on a main-hand hit", c.chance, "%", SRC.game, "Forever's client data")
    add("Internal cooldown", c.icd, "s", SRC.game)
    add("Attack power bonus on it", c.ap, "", c.rankGuessed and SRC.assumed or SRC.game,
      c.rankGuessed and "rank 1: you don't have the totem, so its rank isn't known" or ("your rank " .. tostring(c.rank)))
    add("Up", c.uptime * 100, "%", r.source, r.note)
    if c.boost then
      add("Damage against Blizzard's data", c.boost, "x", r.source, "your fights show more than Blizzard's data gives with it always up: each proc counts for that much more (why isn't known)")
    end
    add("Main-hand hits a minute (landed)", c.hitsPerMin, "/min", SRC.inferred, "swings and strikes that land")
    add("Damage an extra attack", c.perHit, "", SRC.inferred, "an average swing with the bonus, after misses and crits")
    add("Procs a minute", p.procsPerMin, "/min", SRC.inferred)
    r.formula = "procs a minute = landed main-hand hits x 20% x the time it's up; DPS = procs a minute x damage an extra attack" .. (c.boost and " x its damage against Blizzard's data" or "") .. " / 60"
  elseif c and (c.kind == "windfury" or c.kind == "procDamage" or c.kind == "procExtra") then
    r.kind, r.perCast, r.perMin = "proc", c.perProc, p.procsPerMin
    local rate = c.rate or {}
    if c.kind == "windfury" then
      r.source, r.note = SRC.game, "its chance and internal cooldown"
      add("Chance on a main-hand hit", c.chance, "%", SRC.game, "the imbue's description")
      if (c.icd or 0) > 0 then add("Internal cooldown", c.icd, "s", SRC.game) end
      add("Extra attacks", c.attacks, "", SRC.game)
      if (c.ap or 0) > 0 then add("Attack power bonus on them", c.ap, "", SRC.game) end
      add("Main-hand hits a minute (landed)", c.hitsPerMin, "/min", SRC.inferred, "swings and strikes that land")
      add("Damage an extra attack", c.perHit, "", SRC.inferred, "an average swing with the bonus, after misses and crits")
    else
      local rs = p.rateSource
      r.source = rs == "game data" and SRC.game or (rs == "measured" and SRC.logs or SRC.assumed)
      r.note = rs == "game data" and "the item's own rate" or (rs == "measured" and "measured on Warcraft Logs (other players' fights)"
        or "not known for this item: once a minute is guessed")
      if rate.chance then add("Chance on hit", rate.chance, "%", r.source, r.note)
      elseif rate.ppm then add("Procs a minute (at a 100% hit rate)", rate.ppm, "/min", r.source, r.note) end
      if (rate.icd or 0) > 0 then add("Internal cooldown", rate.icd, "s", SRC.game) end
      add("Hits a minute (landed)", c.hitsPerMin, "/min", SRC.inferred)
      if c.kind == "procDamage" then
        add("Damage a proc (tooltip)", c.avg, "", SRC.game, "the item's tooltip")
        if c.spellMiss then add("Spell miss", c.spellMiss, "%", SRC.inferred, "it's a spell: your spell hit counts") end
      else
        add("Extra attacks", c.attacks, "", SRC.game, "the item's tooltip")
      end
    end
    add("Procs a minute", p.procsPerMin, "/min", r.source)
    r.formula = "procs a minute = hits that land a minute x chance (fewer while it's on cooldown); DPS = procs a minute x damage a proc / 60"
  elseif sp then
    r.kind, r.perCast, r.perMin = sp.kind == "heal" and "heal" or "spell", p.perCast, p.perMin
    r.source, r.note = rotSrc, rotNote
    local b = {}
    ns.SpellModel.PerCast(sp, ctx.state, ctx, b)
    local heal = sp.kind == "heal"
    local power = heal and "healing power" or (b.schoolPower and ((sp.school or "") .. " spell damage") or "spell damage")
    if sp.direct then
      add(heal and "Base heal" or "Base damage", b.baseDirect or sp.direct.avg, "", SRC.game,
        sp.direct.text and "your spell's tooltip, less the spell power and % talents in it (counted below)" or "Blizzard's spell data")
      add("Share of your " .. power .. " it adds", sp.direct.coef, "x", SRC.game, "Blizzard's spell data")
    end
    if sp.dot then
      add(heal and "Heal over time (all ticks)" or "Damage over time (all ticks)", b.baseDot or sp.dot.total, "", SRC.game,
        sp.dot.text and "your spell's tooltip, less the spell power and % talents in it (counted below)" or "Blizzard's spell data")
      add("Share of your " .. power .. " it adds over time", sp.dot.coef, "x", SRC.game)
    end
    add("Your " .. power, b.power, "", SRC.game)
    if not heal then add("Spell miss", (1 - (b.land or 1)) * 100, "%", SRC.game, "Forever's spell miss table (its character sheet), less your spell hit") end
    if sp.direct then add(string.format("Spell crit (%d%% damage)", (b.critMult or 1.5) * 100 + 0.5), (b.crit or 0) * 100, "%", SRC.game) end
    for _, w in ipairs(b.modWhy or {}) do
      add(w.text, w.mult, "x", SRC.game, "Forever's client tables")
    end
    if p.scale then
      add(heal and "Healing a cast, the model's" or "Damage a cast, the model's", p.modelPerCast, "", SRC.inferred)
      add(heal and "Your healing a cast vs that" or "Your damage a cast vs that", p.scale, "x", SRC.observed,
        "your fights (Forever's spells can hit harder than Blizzard's data says)")
    end
    add(heal and "Healing a cast" or "Damage a cast", p.perCast, "", SRC.inferred)
    if (sp.cast or 0) > 0 then add("Cast time", sp.cast, "s", SRC.game) end
    if (sp.cooldown or 0) > 0 then add("Cooldown", sp.cooldown, "s", SRC.game) end
    if (sp.mana or 0) > 0 then
      add("Mana a cast", sp.mana, "", SRC.game)
      add((heal and "Healing" or "Damage") .. " per point of mana", p.perCast / sp.mana, "", SRC.inferred)
    end
    add("Casts a minute", p.perMin, "/min", rotSrc, rotNote)
    local limit = base.manaInfo and base.manaInfo.limit
    if limit and limit < 1 then add("Low on mana, so cast this often", limit * 100, "%", SRC.inferred, "see Mana") end
    local cx = string.format("crits x %.2f", b.critMult or 1.5):gsub("0+$", ""):gsub("%.$", "")
    r.formula = heal and ("healing a cast = base + a share of your healing power, " .. cx .. ", + any heal over time")
      or ("damage a cast = base + a share of your spell damage, less misses, " .. cx .. ", + any damage over time")
  else
    r.kind, r.source, r.note = "other", SRC.unavailable, "no calculation recorded"
  end
  return r
end

-- rows for "dps" or "hps", largest first
function MI.Abilities(ctx, base, key)
  local info
  if key == "hps" then info = base.hpsInfo else info = base.dpsInfo end
  if not (info and info.parts) then return {} end
  local sum = 0
  for _, p in ipairs(info.parts) do sum = sum + (p[key] or 0) end
  local rows = {}
  for _, p in ipairs(info.parts) do rows[#rows + 1] = AbilityRow(ctx, base, p, key, sum) end
  table.sort(rows, function(a, b) return a.value > b.value end)
  return rows
end

-- The default rotation's numbers (what you'd get without your fights), for a rotation learned or
-- measured: the same evaluator on a copy of your character (its own context and stats, so nothing
-- of yours is touched). nil when the rotation already is the default.
function MI.Default(ctx)
  local rot = ctx.rotation or {}
  if rot.source ~= "measured" then return nil end
  local Ev = ns.Evaluator
  local alt = setmetatable({ rotation = Ev.Rotation(ctx, nil) }, { __index = ctx })
  local b = Ev.Performance(Copy(ctx.state), alt)
  local out = { dps = b.dps, hps = b.hps, perMin = {}, value = {} }
  out.class, out.note = MI.RotationSource(alt.rotation)
  out.source = alt.rotation.source
  for _, p in ipairs(b.dpsInfo and b.dpsInfo.parts or {}) do out.perMin[p.name], out.value[p.name] = p.perMin or p.procsPerMin, p.dps end
  for _, p in ipairs(b.hpsInfo and b.hpsInfo.parts or {}) do out.perMin[p.name], out.value[p.name] = p.perMin, p.hps end
  return out
end

-- Mana: does your rotation's casting last? status: "na" (no mana) | "sustainable" | "partial" |
-- "unsustainable" | "insufficient"
MI.MANA_STATUS = { sustainable = "Sustainable", partial = "Partially sustainable", unsustainable = "Unsustainable",
  insufficient = "Insufficient data" }
MI.NO_MANA = { WARRIOR = true, ROGUE = true }
function MI.Mana(ctx, base)
  local s = ctx.state or {}
  if not (s.manaMax and s.manaMax > 0) then
    -- a class with mana (all but warriors and rogues) whose pool wasn't read: not known, not "no mana"
    local class = ctx.profile and ctx.profile.identity and ctx.profile.identity.class
    if class and not MI.NO_MANA[class] then
      return { status = "insufficient", label = MI.MANA_STATUS.insufficient, why = "your mana pool wasn't read from the character sheet" }
    end
    return { status = "na", why = "you don't use mana" }
  end
  local rot = ctx.rotation or {}
  local out = { pool = s.manaMax, regen = s.regenCast or 0, measured = rot.source == "measured",
    fight = ctx.fightLength or ns.Evaluator.FIGHT_LENGTH, fightSet = ctx.fightLength ~= nil }
  if rot.source == "none" then
    out.status, out.why = "insufficient", "your spells aren't counted until Equip This! learns how you use them"
  elseif not base.spellMana or base.spellMana <= 0 then
    out.status, out.cost, out.why = "sustainable", 0, "your rotation casts no spells that cost mana"
  else
    local b = ns.Evaluator.ManaBudget(s, ctx, base.spellMana)
    out.cost, out.available, out.limit, out.oom = b.cost, b.available, b.limit, b.oom
    if not b.oom then out.status = "sustainable"
    elseif b.oom >= b.fight then out.status = "partial"
    else out.status = "unsustainable" end
  end
  out.label = MI.MANA_STATUS[out.status]
  return out
end

---------------------------------------------------------------------------
-- Survivability (milestone 4): effective health, the defenses behind it, and what a few points of
-- each defensive stat add. Each change is SurvivalModel.EHP on StatEngine.Apply's copy of your
-- stats (the same path as the stat weights), so nothing of yours is changed. Only stats given as
-- points or % (what Forever's gear has) are used: no rating conversions.
---------------------------------------------------------------------------
MI.DEFENSIVE = {
  { key = "STA", label = "+10 Stamina", delta = { STA = 10 } },
  { key = "DEFENSE", label = "+10 Defense", delta = { DEFENSE_SKILL = 10 } },
  { key = "DODGE", label = "+1% Dodge", delta = { DODGE_PCT = 1 } },
  { key = "PARRY", label = "+1% Parry", delta = { PARRY_PCT = 1 }, need = "parry" },
  { key = "BLOCK", label = "+1% Block", delta = { BLOCK_PCT = 1 }, need = "shield" },
  { key = "BLOCK_VALUE", label = "+10 Block Value", delta = { BLOCK_VALUE = 10 }, need = "shield" },
  { key = "ARMOR", label = "+100 Armor", delta = { ARMOR = 100 } },
  { key = "RES_FIRE", label = "+10 Fire Resistance", delta = { RES_FIRE = 10 } },
  { key = "RES_NATURE", label = "+10 Nature Resistance", delta = { RES_NATURE = 10 } },
}

-- the parts of an EHP result a page shows (copies)
local function EhpParts(value, info, state)
  return { value = value, health = state.health, taken = info.taken, melee = info.melee, spell = info.spell,
    table = Copy(info.table), armorReduction = info.armorReduction, blockedTaken = info.blockedTaken, schools = Copy(info.schools) }
end

function MI.Survival(ctx, base)
  local e, info = base.ehp, base.ehpInfo
  if not e then return { state = "unknown", why = base.why and base.why.ehp or "not worked out" } end
  local s = ctx.state
  local out = { state = "ok", value = e, health = s.health, info = Copy(info), tank = ctx.tank or false,
    canParry = (s.parry or 0) > 0, hasShield = s.hasShield or false, res = Copy(s.res), hpPerSTA = s.slope and s.slope.hpPerSTA,
    leveling = ctx.magicShare == nil, impacts = {} }
  out.before = EhpParts(e, info, s)
  for _, d in ipairs(MI.DEFENSIVE) do
    local imp = { key = d.key, label = d.label }
    if d.need == "parry" and not out.canParry then
      imp.state, imp.why = "na", "you can't parry (no parry on your character sheet)"
    elseif d.need == "shield" and not out.hasShield then
      imp.state, imp.why = "na", "you have no shield equipped: you don't block"
    else
      local s2 = ns.StatEngine.Apply(s, d.delta, ctx.talents)
      local e2, i2 = ns.SurvivalModel.EHP(s2, ctx)
      if e2 then
        imp.state, imp.ehp, imp.diff = "ok", e2, e2 - e
        imp.pct = (e2 - e) / e * 100
        imp.after = EhpParts(e2, i2, s2)
      else
        imp.state, imp.why = "unknown", tostring(i2)
      end
    end
    out.impacts[#out.impacts + 1] = imp
  end
  return out
end

---------------------------------------------------------------------------
-- Stat weights (milestone 5): what `step` more of each stat (Evaluator.WEIGHT_STATS) does to the
-- four numbers, through Evaluator.StatChange (StatEngine.Apply's copy, then Performance: the same
-- path as Evaluator.Weights and the comparisons). Marginal: each stat alone, on top of your gear.
---------------------------------------------------------------------------
-- what a stat turns into: the fields StatEngine.Apply changes, as { what, unit }
MI.CONVERTS = {
  { "AP", "attack power", "" }, { "RAP", "ranged attack power", "" }, { "swing", "average swing", "" },
  { "crit", "melee crit", "%" }, { "rangedCrit", "ranged crit", "%" }, { "spellCrit", "spell crit", "%" },
  { "hit", "melee hit", "%" }, { "rangedHit", "ranged hit", "%" }, { "spellHit", "spell hit", "%" },
  { "haste", "attack speed", "%" }, { "expertise", "expertise", "" },
  { "SP", "spell damage", "" }, { "HEAL", "healing power", "" },
  { "health", "health", "" }, { "manaMax", "mana", "" }, { "regenCast", "mana a second while casting", "" },
  { "armor", "armor", "" }, { "defense", "defense", "" }, { "dodge", "dodge", "%" }, { "parry", "parry", "%" },
  { "block", "block", "%" }, { "blockValue", "block value", "" },
}
local METRICS = { "dps", "hps", "tps", "ehp" }

-- the stats a change moved: { { what, before, after, unit } }
function MI.Converts(before, after)
  local out = {}
  for _, c in ipairs(MI.CONVERTS) do
    local x, y = before[c[1]], after[c[1]]
    -- (block and block value count only with a shield on)
    if (c[1] == "block" or c[1] == "blockValue") and not after.hasShield then x, y = nil, nil end
    if type(x) == "number" and type(y) == "number" and math.abs(y - x) > 1e-9 then out[#out + 1] = { what = c[2], before = x, after = y, unit = c[3] } end
  end
  for _, k in ipairs({ "RES_FIRE", "RES_FROST", "RES_NATURE", "RES_SHADOW", "RES_ARCANE", "RES_HOLY" }) do
    local x, y = before.res and before.res[k], after.res and after.res[k]
    if x and y and math.abs(y - x) > 1e-9 then out[#out + 1] = { what = k:sub(5):lower() .. " resistance", before = x, after = y, unit = "" } end
  end
  return out
end

-- Weights(ctx, step): { step, main, rows = { { key, name, metrics = { dps = { state, before, after, diff, pct, perPoint } }, converts, unknown } } }
function MI.Weights(ctx, step)
  step = tonumber(step) or 10
  local base = ctx.base
  local out = { step = step, main = ns.Evaluator.MainMetric(ctx), rows = {} }
  local names = ns.StatDefs and ns.StatDefs.NAMES or {}
  for _, k in ipairs(ns.Evaluator.WEIGHT_STATS) do
    local row = { key = k, name = names[k] or k, metrics = {} }
    local s2, p = ns.Evaluator.StatChange(ctx, { [k] = step })
    -- a rating whose conversion wasn't read: not known (it would read as worth nothing)
    for _, cr in ipairs(ns.StatDefs.RATINGS and ns.StatDefs.RATINGS[k] or {}) do
      if not (ctx.state.rating and ctx.state.rating[cr]) then row.unknown = "Blizzard's conversion of it to % wasn't read" end
    end
    row.converts = MI.Converts(ctx.state, s2)
    -- (6.0 M4) the abilities it helps most, in the number that decides your verdicts
    row.abilities = {}
    local infoKey = out.main == "hps" and "hpsInfo" or "dpsInfo"
    local valKey = out.main == "hps" and "hps" or "dps"
    local before = {}
    for _, bp in ipairs(base[infoKey] and base[infoKey].parts or {}) do before[bp.name] = bp[valKey] or 0 end
    for _, ap in ipairs(p[infoKey] and p[infoKey].parts or {}) do
      local d = (ap[valKey] or 0) - (before[ap.name] or 0)
      if math.abs(d) >= 0.005 then row.abilities[#row.abilities + 1] = { name = ap.name, diff = d } end
    end
    table.sort(row.abilities, function(a, b2) if a.diff ~= b2.diff then return a.diff > b2.diff end return a.name < b2.name end)
    for _, m in ipairs(METRICS) do
      local b, a = base[m], p[m]
      local x = { before = b, after = a }
      if row.unknown then x.state = "unknown"
      elseif type(b) ~= "number" or type(a) ~= "number" then x.state = "na"
      else
        x.state, x.diff = "ok", a - b
        x.pct = b ~= 0 and (a - b) / b * 100 or nil
        x.perPoint = (a - b) / step
      end
      row.metrics[m] = x
    end
    out.rows[#out.rows + 1] = row
  end
  out.connections = MI.Connections(ctx)
  out.confidence = ctx.confidence
  -- largest effect on the number that decides your verdicts first; no effect last
  local main = out.main
  local function key(r) local x = r.metrics[main]; return x and x.state == "ok" and (x.pct or 0) or -math.huge end
  table.sort(out.rows, function(a, b)
    local ka, kb = key(a), key(b)
    if ka ~= kb then return ka > kb end
    return a.key < b.key
  end)
  return out
end

-- How your stats connect: what 1 point of each becomes (StatEngine.Apply alone; no Performance)
MI.CONNECT = { "STR", "AGI", "STA", "INT", "SPI", "CRIT_RATING", "HIT_RATING", "HASTE_RATING", "DEFENSE_RATING", "DODGE_RATING" }
function MI.Connections(ctx)
  local out = {}
  local names = ns.StatDefs and ns.StatDefs.NAMES or {}
  for _, k in ipairs(MI.CONNECT) do
    local c = { key = k, name = names[k] or k }
    for _, cr in ipairs(ns.StatDefs.RATINGS and ns.StatDefs.RATINGS[k] or {}) do
      if not (ctx.state.rating and ctx.state.rating[cr]) then c.unknown = "Blizzard's conversion of it to % wasn't read" end
    end
    if not c.unknown then c.converts = MI.Converts(ctx.state, ns.StatEngine.Apply(ctx.state, { [k] = 1 }, ctx.talents)) end
    out[#out + 1] = c
  end
  return out
end

-- kept per evaluation context and step (a context is rebuilt when anything about you changes)
function MI.GetWeights(step)
  local ctx = ns.Context and ns.Context()
  if not ctx then return nil end
  step = tonumber(step) or 10
  local c = MI.weightCache
  if not (c and c.ctx == ctx) then c = { ctx = ctx, byStep = {} }; MI.weightCache = c end
  if not c.byStep[step] then
    local ok, w = pcall(MI.Weights, ctx, step)
    if not ok then return nil, tostring(w) end
    c.byStep[step] = w
    MI.weightBuilds = (MI.weightBuilds or 0) + 1
  end
  return c.byStep[step]
end

---------------------------------------------------------------------------
-- Recommended stats: the stat weights ranked by the score behind your verdicts (Evaluator.Score):
-- (1 - mix) x the main number's % + mix x effective health's %, for `step` of each stat on your
-- character as it is. mix nil: your build's (the settings' slider); another is only tried here.
---------------------------------------------------------------------------
MI.TIERS = { { "Best", 2 / 3 }, { "Good", 1 / 3 }, { "Some", 0 } }

-- Rank(ctx, w, mix): { step, main, mix, rows = { { key, name, score, main, ehp (% for the step), converts,
-- unknown, tier, frac (of the best) } } }, best first; not known last. w: Weights(ctx, step).
function MI.Rank(ctx, w, mix)
  local Ev = ns.Evaluator
  local t = mix ~= nil and math.max(0, math.min(1, mix)) or math.max(0, math.min(1, ctx.mix or 0))
  local alt = setmetatable({ mix = t }, { __index = ctx })
  local main = w.main
  local out = { step = w.step, main = main, mix = t, rows = {} }
  for _, r in ipairs(w.rows) do
    local x = { key = r.key, name = r.name, converts = r.converts, unknown = r.unknown }
    if not r.unknown then
      local pcts = {}
      for m, v in pairs(r.metrics) do pcts[m] = v.state == "ok" and (v.pct or 0) or nil end
      x.main, x.ehp = pcts[main], pcts.ehp
      x.score = Ev.Score(alt, pcts)
    end
    out.rows[#out.rows + 1] = x
  end
  table.sort(out.rows, function(a, b)
    local ka, kb = a.score or -math.huge, b.score or -math.huge
    if ka ~= kb then return ka > kb end
    return a.key < b.key
  end)
  local best = out.rows[1] and out.rows[1].score or 0
  for _, r in ipairs(out.rows) do
    if r.score and best > 0 and r.score > best * 1e-3 then
      r.frac = r.score / best
      for _, tier in ipairs(MI.TIERS) do if r.frac >= tier[2] then r.tier = tier[1]; break end end
    elseif r.score then r.tier = "None"; r.frac = 0 end
  end
  return out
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
-- Your build next to the common one (5.7.0): Data/Builds.lua, the talents at least half of your
-- spec's raiders take and the enchant most of them use per slot (Warcraft Logs, WoW Forever raids).
-- Tanks are compared with the spec's players logged as tanks. Nothing here changes a number: it's
-- shown for you to judge (a build that differs can be right for you).
---------------------------------------------------------------------------
MI.SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
  [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket", [14] = "Trinket", [15] = "Back",
  [16] = "Main Hand", [17] = "Off Hand", [18] = "Ranged" }
function MI.Build(ctx)
  local B = ns.BUILDS
  local p = ctx.profile or {}
  if not B then return nil end
  local key = ns.Evaluator.RotationKey(p)
  local b = (ctx.tank and B[key .. ":tank"]) or B[key]
  if not b then return { none = true, key = key } end
  local mine = {}
  for _, n in ipairs(p.talents and p.talents.nodes or {}) do
    if n.nodeID and (n.rank or 0) > 0 then mine[n.nodeID] = n.rank end
  end
  local out = { key = key, players = b.players, tank = b == B[key .. ":tank"], common = #b.talents, have = 0,
    missing = {}, lower = {}, enchants = {} }
  for _, t in ipairs(b.talents) do
    local node, name, rank, maxRank, share = t[1], t[2], t[3], t[4], t[5]
    local r = mine[node]
    if not r then out.missing[#out.missing + 1] = { name = name, rank = rank, maxRank = maxRank, share = share }
    elseif r < rank then out.lower[#out.lower + 1] = { name = name, rank = rank, mine = r, maxRank = maxRank, share = share }
    else out.have = out.have + 1 end
  end
  local slots = p.equipment and p.equipment.slots or {}
  for slot, e in pairs(b.enchants) do
    local it = slots[slot]
    if it and not it.empty then
      local same = it.enchantID == e[1]
      out.enchants[#out.enchants + 1] = { slot = slot, slotName = MI.SLOT_NAMES[slot] or tostring(slot), name = e[2], share = e[3],
        same = same, none = not it.enchantID or it.enchantID == 0, mineText = it.enchantText }
    end
  end
  table.sort(out.enchants, function(a, c) return a.slot < c.slot end)
  MI.AddSetups(out, ns.Reference.Setup(key), p)
  return out
end

-- (6.0 M5) weapons, items and set bonuses next to your spec's raiders (Data/Benchmarks.lua's SETUPS):
-- out.weapons = { mine, list = { { setup, share, perf, mine } } }, out.items = { { slot, slotName, id,
-- share, perf } } (a common item in a slot where you wear none of the common ones), out.sets = { { id,
-- pieces, share, perf, mine (your pieces) } }. share: how many raiders (popularity); perf: apart, the
-- median damage of those players against the spec's median, and how many.
MI.SETUP_SLOTS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, chest = { 5 }, waist = { 6 }, legs = { 7 }, feet = { 8 },
  wrist = { 9 }, hands = { 10 }, finger = { 11, 12 }, trinket = { 13, 14 }, back = { 15 }, mainhand = { 16 }, offhand = { 17 },
  ranged = { 18 } }
MI.SETUP_SLOT_NAMES = { head = "Head", neck = "Neck", shoulder = "Shoulder", chest = "Chest", waist = "Waist", legs = "Legs",
  feet = "Feet", wrist = "Wrist", hands = "Hands", finger = "Finger", trinket = "Trinket", back = "Back", mainhand = "Main Hand",
  offhand = "Off Hand", ranged = "Ranged" }
MI.SETUP_ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "finger", "trinket",
  "mainhand", "offhand", "ranged" }
function MI.WeaponSetup(slots)
  local mh, oh = slots[16], slots[17]
  if not mh or mh.empty or not mh.equipLoc then return nil end
  if mh.equipLoc == "INVTYPE_2HWEAPON" then return "two-hand" end
  if not oh or oh.empty then return "one-hand" end
  local o = oh.equipLoc
  if o == "INVTYPE_WEAPON" or o == "INVTYPE_WEAPONOFFHAND" or o == "INVTYPE_WEAPONMAINHAND" then return "dual wield" end
  if o == "INVTYPE_SHIELD" then return "one-hand and shield" end
  if o == "INVTYPE_HOLDABLE" then return "one-hand and off-hand" end
  return nil
end
function MI.AddSetups(out, su, p)
  if not su then return end
  local slots = p.equipment and p.equipment.slots or {}
  local mine = MI.WeaponSetup(slots)
  out.setupPlayers = su.players
  out.weapons = { mine = mine, list = {} }
  for _, w in ipairs(su.weapons or {}) do
    out.weapons.list[#out.weapons.list + 1] = { setup = w.setup, share = w.share, perf = w.perf, mine = w.setup == mine }
  end
  out.items = {}
  for _, slot in ipairs(MI.SETUP_ORDER) do
    local list = su.items and su.items[slot]
    if list and list[1] then
      local worn = {}
      for _, id in ipairs(MI.SETUP_SLOTS[slot]) do
        local it = slots[id]
        if it and not it.empty and it.itemID then worn[it.itemID] = true end
      end
      local any = false
      for _, x in ipairs(list) do if worn[x.id] then any = true end end
      if not any then
        out.items[#out.items + 1] = { slot = slot, slotName = MI.SETUP_SLOT_NAMES[slot] or slot, id = list[1].id, share = list[1].share, perf = list[1].perf }
      end
    end
  end
  out.sets = {}
  for _, st in ipairs(su.sets or {}) do
    local have = p.sets and p.sets[st.id]
    out.sets[#out.sets + 1] = { id = st.id, pieces = st.pieces, share = st.share, perf = st.perf, mine = have and have.count or 0,
      name = (have and have.name) or (ns.ItemAPI and ns.ItemAPI.SetName(st.id)) }
  end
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
  local incomplete, which
  local loading = meta.pendingItems or 0
  if loading > 0 then
    incomplete = string.format("%d item(s) still loading", loading)
    -- (6.0.5) the page's status line names the slots; each number keeps the short line
    local names = meta.pendingSlots
    if type(names) == "table" and #names > 0 then which = incomplete .. " (" .. table.concat(names, ", ") .. ")" end
  elseif p.stats and p.stats.restricted then incomplete = "your stats were hidden (in combat): read again after it"
  elseif meta.complete == false then incomplete = "not everything about your character was read yet" end
  local base = ctx.base
  local snap = {
    ok = true, fingerprint = meta.fingerprint, incomplete = which or incomplete,
    character = Character(ctx),
    metrics = {}, order = { "dps", "hps", "tps", "ehp" },
    main = ns.Evaluator.MainMetric(ctx), mix = ctx.mix or 0, tank = ctx.tank or false, healer = ctx.healer or false,
    melee = ctx.melee or false, ranged = ctx.ranged or false,
    attacker = { level = ((ctx.state and ctx.state.level) or 0) + (ctx.offset or 0), offset = ctx.offset or 0 },
    rotation = { source = (ctx.rotation or {}).source, auto = (ctx.rotation or {}).auto, fights = (ctx.rotation or {}).fights,
      uptime = (ctx.rotation or {}).uptime, players = (ctx.rotation or {}).players, borrowed = (ctx.rotation or {}).borrowed,
      trail = Copy(ctx.rotationTrail) },
    assumptions = Copy(ns.Evaluator.Assumptions(ctx)),
    mana = Copy(base.manaInfo),
    skillNote = ctx.skillNote, resSick = ctx.resSick or false,
  }
  snap.rotation.class, snap.rotation.note = MI.RotationSource(ctx.rotation)
  snap.abilities = { dps = MI.Abilities(ctx, base, "dps"), hps = MI.Abilities(ctx, base, "hps") }
  snap.default = MI.Default(ctx)
  snap.manaPlan = MI.Mana(ctx, base)
  snap.survival = MI.Survival(ctx, base)
  snap.build = MI.Build(ctx)
  snap.hitCap = Copy(ns.Evaluator.HitCap(ctx))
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

-- An item's verdict, step by step (Methodology): read from the tooltips' own comparison (res:
-- Evaluator.Compare, or the tooltip's kept copy of it). Nothing is worked out again but each factor's
-- score: Evaluator.Score of a part the comparison already has (each stat on its own, the weapon, the
-- item effects). Pure: reads ctx and res, returns copies.
MI.FACTOR_NAME = { WEAPON = "the weapon itself (damage and speed)", EFFECTS = "item effects (procs, use effects)" }
function MI.Verdict(ctx, res)
  local Ev = ns.Evaluator
  if not (ctx and ctx.base) then return { status = "unknown", why = "your character isn't read yet" } end
  if not res then return { status = "unknown", why = "no comparison" } end
  local b = res.best
  if res.status ~= "ok" or not b then return { status = res.status or "unknown", why = res.why, code = res.code } end
  local main = Ev.MainMetric(ctx)
  local function names(list)
    local t = {}
    for _, it in ipairs(list or {}) do t[#t + 1] = { name = it.name, link = it.link, slot = it.slot, slotName = it.slotName } end
    return t
  end
  local out = { status = "ok", main = main, mix = math.max(0, math.min(1, ctx.mix or 0)), slot = b.slot, slotName = b.slotName,
    score = Ev.Score(ctx, b), removed = names(b.removed), added = names(b.added), metrics = {}, stats = {}, factors = {},
    setGained = Copy(b.setGained or {}), setLost = Copy(b.setLost or {}), setUnknown = Copy(b.setUnknown or {}),
    carry = Copy(b.carry or {}), lost = {}, assumedRates = Copy(b.assumedRates or {}), notes = Copy(b.notes or {}),
    reasons = Copy(res.reasons or {}), confidence = res.confidence, others = {} }
  for _, e in ipairs(b.lost or {}) do if type(e) == "string" then out.lost[#out.lost + 1] = e end end
  -- each number: before, with the item, and the % (only those the comparison has)
  for _, m in ipairs({ "dps", "hps", "tps", "ehp" }) do
    if b[m] ~= nil then
      out.metrics[#out.metrics + 1] = { key = m, pct = b[m], before = ctx.base[m], after = b.perf and b.perf[m], main = m == main }
    end
  end
  -- the stats that change (gear, set bonuses), in the weights' order, then the rest by name
  local order = {}
  for i, k in ipairs(Ev.WEIGHT_STATS) do order[k] = i end
  for k, d in pairs(b.delta or {}) do
    if type(d) == "number" and d ~= 0 then out.stats[#out.stats + 1] = { key = k, amount = d } end
  end
  table.sort(out.stats, function(x, y)
    local a, c = order[x.key] or 999, order[y.key] or 999
    if a ~= c then return a < c end
    return tostring(x.key) < tostring(y.key)
  end)
  -- the factors: each part's own score at your weighing, largest first
  for _, p in ipairs(b.parts or {}) do
    out.factors[#out.factors + 1] = { stat = p.stat, amount = p.amount, special = MI.FACTOR_NAME[p.stat] ~= nil,
      score = Ev.Score(ctx, p), main = p[main], ehp = p.ehp }
  end
  table.sort(out.factors, function(x, y) return math.abs(x.score or 0) > math.abs(y.score or 0) end)
  -- the other setups tried (the other ring slot...), with their scores
  for _, o in ipairs(res.options or {}) do
    if o ~= b then
      out.others[#out.others + 1] = { slotName = o.slotName, status = o.status, score = o.status == "ok" and Ev.Score(ctx, o) or nil }
    end
  end
  return out
end

function MI.Forget() MI.cache = nil end
