-- Bridge (5.0): Equip This!'s settings, tooltip and quest rewards on top of the engine (ns.Engine).
-- The engine evaluates each item as complete setups (both ring slots, weapon pairs, set bonuses,
-- enchants, procs) and gives each metric apart: damage (DPS), healing (HPS), threat (tanks),
-- effective health (EHP), and PvP. The verdict on the tooltip ("Upgrade +4.4%") mixes them the way
-- your build says (the slider: damage or healing <-> survivability); the numbers stay apart under it.
local _, ns = ...
local B = {}
ns.Bridge = B
local function E() return ns.Engine end

-- talent trees per class (as Forever names them)
B.TREES = {
  WARRIOR = { "Arms", "Fury", "Protection" }, PALADIN = { "Holy", "Protection", "Retribution" },
  HUNTER = { "Beast Mastery", "Marksmanship", "Survival" }, ROGUE = { "Assassination", "Combat", "Subtlety" },
  PRIEST = { "Discipline", "Holy", "Shadow" }, SHAMAN = { "Elemental", "Enhancement", "Restoration" },
  MAGE = { "Arcane", "Fire", "Frost" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
  DRUID = { "Balance", "Feral Combat", "Restoration" },
}

---------------------------------------------------------------------------
-- Your spec and build
---------------------------------------------------------------------------
-- the tree in use: your setting, or the one your talents have most points in
-- (the spec setting is kept for all your characters: another class's tree counts as Auto)
function B.SpecChoice()
  local s = ns.db.spec
  if type(s) ~= "string" or s == "auto" then return "auto" end
  for _, t in ipairs(B.TREES[ns.Class()] or {}) do if t == s then return s end end
  return "auto"
end
function B.Tree()
  local s = B.SpecChoice()
  if s ~= "auto" then return s end
  local p = E() and E().profile
  return p and p.talents and p.talents.primaryTree or nil
end
function B.SpecKey() return tostring(ns.Class()) .. ":" .. tostring(B.Tree()) end

function B.MaxLevel()
  local cap = (GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion()) or (GetMaxPlayerLevel and GetMaxPlayerLevel())
  return (type(cap) == "number" and cap > 0) and cap or 60
end
local function level() return (UnitLevel and UnitLevel("player")) or 1 end

-- { id, name, survival share (non-tanks), survival share (tanks), description }
B.BUILDS = {
  { "auto", "Auto", nil, nil, "Leveling until the level cap, then Damage (tanks: Tanking). Switches by itself." },
  { "damage", "Damage", 0, 0, "All damage (or healing; tanks: threat)." },
  { "leveling", "Leveling", 0.25, 0.5, "Mostly damage, a quarter survivability: easier fights while you level. Tanks: half and half." },
  { "balanced", "Balanced", 0.5, 0.75, "Half damage, half survivability." },
  { "survival", "Survival", 1, 1, "All survivability (effective health). Tanks: Tanking." },
  { "custom", "Your mix", nil, nil, "Your own mix (the slider)." },
}
local BUILD = {}
for _, b in ipairs(B.BUILDS) do BUILD[b[1]] = b end

local function choice(key)
  ns.db.builds = ns.db.builds or {}
  return ns.db.builds[key or B.SpecKey()] or {}
end
local function save(c, key) ns.db.builds = ns.db.builds or {}; ns.db.builds[key or B.SpecKey()] = c end

function B.IsTankSpec() return B.Tree() == "Protection" end
-- tanking by what's on you: a threat-raising stance, form or aura (Defensive Stance, Bear Form,
-- Righteous Fury), the engine's own check (5.3.0: the engine counted these as tanking while the
-- build's mix, label and raid damage share didn't). Returns its name, or nil.
function B.TankByStance()
  local Eng = E()
  local p = Eng and Eng.profile
  if not (p and Eng.ThreatModel) then return nil end
  for _, src in ipairs(Eng.ThreatModel.Sources(p)) do
    if src.source == "aura" and src.pct > 0 then return (src.name:gsub(" %(Passive.-%)$", ""):gsub(" Passive$", "")) end
  end
  return nil
end
function B.IsTank() return B.IsTankSpec() or choice().tank and true or B.TankByStance() ~= nil end
function B.SetTank(on) local c = ns.Copy(choice()); c.tank = on and true or nil; save(c) end
function B.BuildName(id)
  if id == "survival" and B.IsTank() then return "Tanking" end
  return BUILD[id] and BUILD[id][2] or id
end
-- the build in effect (Auto as Leveling / Damage / Tanking)
function B.Build()
  local b = choice().build or "auto"
  if b == "auto" then
    if level() < B.MaxLevel() then return "leveling", true end
    return B.IsTank() and "survival" or "damage", true
  end
  return b, false
end
function B.SetBuild(id)
  local c = ns.Copy(choice())
  if id == "custom" and c.survival == nil then c.survival = B.Mix() end
  c.build = id
  save(c)
end
-- how much of your build is survivability, 0-1
function B.Mix()
  local b = B.Build()
  if b == "custom" then return math.max(0, math.min(1, choice().survival or 0)) end
  local e = BUILD[b]
  return e and ((B.IsTank() and e[4]) or e[3]) or 0
end
function B.SetMix(x) local c = ns.Copy(choice()); c.build = "custom"; c.survival = x; save(c) end
function B.ResetBuild() save(nil) end

function B.ScoringLabel()
  local b = B.Build()
  local label = tostring(B.Tree() or "your spec") .. ", " .. B.BuildName(b)
  if b == "custom" then label = label .. format(" (%d%% survival)", B.Mix() * 100 + 0.5) end
  if B.IsTank() and not B.IsTankSpec() then label = label .. " (tanking)" end
  return label
end
-- what the damage side of the mix is: "DPS", "HPS" or "Threat"
-- the metric the verdict is in: the engine's own choice (Evaluator.MainMetric), so the best slot or
-- bag partner it picks is the one the verdict shows (5.3.0)
local UNIT = { tps = "Threat", hps = "HPS", dps = "DPS", ehp = "EHP" }
function B.MainMetric()
  local ctx = E() and E().Context and E().Context()
  local key = ctx and E().Evaluator.MainMetric(ctx) or "dps"
  return key, UNIT[key]
end

-- How far learning your rotation from your fights has got (5.3.1): { fights, need, relearn }, or
-- nil when it's learned, off, or yours from /eqt measure
function B.Learning()
  local Eng = E()
  if not (Eng and Eng.db and Eng.db.learn ~= false and Eng.profile and Eng.FightRecorder and Eng.Evaluator) then return nil end
  local key = Eng.Evaluator.RotationKey(Eng.profile)
  local rot = Eng.Personal.Rotation(Eng.db, key)
  if rot and not rot.auto then return nil end
  local FR = Eng.FightRecorder
  local log = Eng.Personal.FightLog(Eng.db, key)
  local n = (log and log.current and log.fights) or 0
  if n >= FR.LEARN_AFTER then return nil end
  -- (6.0.1) the rotation in use was learned with other talents (a respec): until the new one's learned
  local now = FR.TalentBuild and FR.TalentBuild(Eng.profile)
  local newTalents = rot and rot.build and now and rot.build ~= now.fp or nil
  return { fights = math.floor(n), need = FR.LEARN_AFTER, relearn = rot ~= nil, newTalents = newTalents }
end
-- Retrain (5.3.2): forget your rotation for this spec and learn it again from your next fights.
-- ask = true: asks first (the settings' button, /eqt retrain).
function B.Retrain(ask)
  local Eng = E()
  if not (Eng and Eng.profile and Eng.FightRecorder) then ns.Print("your character isn't read yet: try again in a moment."); return end
  local spec = tostring(B.Tree() or "this spec")
  local need = Eng.FightRecorder.LEARN_AFTER
  local function go()
    Eng.FightRecorder.Forget(Eng.Evaluator.RotationKey(Eng.profile))
    B.Sync()
    ns.Print(format("forgot how you play as %s: learning again from your next %d fights against a single enemy.", spec, need))
    if ns.RefreshOptions then ns.RefreshOptions() end
  end
  if not ask then return go() end
  return ns.UI.Confirm("EquipThisRetrain", format("Retrain Equip This! for %s?\n\nWhat it learned of how you play is forgotten, and learned again from your next %d fights. Until then it uses the default rotation.", spec, need), go)
end
function B.LearningText()
  local l = B.Learning()
  if not l then return nil end
  if l.newTalents then
    return format("Relearning your rotation for your new talents: %d of %d fights (until then, the one from your previous talents)", l.fights, l.need)
  end
  return format("%s your rotation from your fights: %d of %d", l.relearn and "Relearning" or "Learning", l.fights, l.need)
end

---------------------------------------------------------------------------
-- Raid at 60 (5.7.0): WoW: Forever's own raids (The Barrow Deeps, Hyjal Summit, Onyxia's Lair), measured
-- on Warcraft Logs' Forever site (RaidData.lua, tools/wcl/build_forever.py): how much of what hits you
-- is magic and of which schools (tanks and everyone else), and how hard its bosses swing (the median
-- hardest hitter's raw melee swing on its tanks, before armor). Classic's raids (Molten Core to
-- Naxxramas) were dropped in 5.7.0: a character that had one picked counts as not picked. While leveling the
-- engine's 20% is used, split evenly. Not picked: the first raid's magic share and swing, the magic
-- split evenly over the schools (resistances count as a whole until you say where you raid).
---------------------------------------------------------------------------
local RD = ns.RAID_DATA or { order = {} }
B.RAIDS, B.RAID_ORDER = {}, {}
for _, k in ipairs(RD.order or {}) do
  if RD[k] and RD[k].tank and RD[k].other then B.RAIDS[k] = RD[k]; B.RAID_ORDER[#B.RAID_ORDER + 1] = k end
end
B.DEFAULT_RAID = B.RAID_ORDER[1]
-- the raid you picked for this character, or nil (none picked yet)
function B.RaidChosen()
  local r = ns.db and ns.db.raids and ns.db.raids[ns.CharKey()]
  if r and B.RAIDS[r] then return r end
  return nil
end
-- the raid the numbers use: yours, else the first one (nil: no raid data)
function B.Raid() return B.RaidChosen() or B.DEFAULT_RAID end
function B.SetRaid(r)
  ns.db.raids = ns.db.raids or {}
  ns.db.raids[ns.CharKey()] = B.RAIDS[r] and r or nil   -- ("none": not picked)
end
function B.MagicShare()
  if level() < B.MaxLevel() then return nil end
  local r = B.RAIDS[B.Raid() or ""]
  if not r then return nil end
  return B.IsTank() and r.tank or r.other
end
-- the schools of that magic, once you've picked a raid (nil: split evenly)
function B.MagicSchools()
  if level() < B.MaxLevel() then return nil end
  local k = B.RaidChosen()
  if not k then return nil end
  return B.IsTank() and B.RAIDS[k].tankSchools or B.RAIDS[k].otherSchools
end
-- a boss's raw melee swing in that raid (block value takes its share of it); nil while leveling
function B.BossSwing()
  if level() < B.MaxLevel() then return nil end
  local r = B.RAIDS[B.Raid() or ""]
  return r and r.swing
end

-- Equip This!'s settings into the engine's, and start over (call after any change)
-- (your build's settings are kept per spec: until the engine has read your talents the spec isn't
-- known, so they're pushed again each time the engine builds its context, not only at a change:
-- 5.3.0, a /reload left the engine with "not a tank" and the default mix)
local function Push(db)
  db.tree = ns.db.spec or "auto"
  db.pvp = ns.db.pvp and true or false
  db.fightLength = ns.db.fightLength or 180
  db.role = B.IsTank() and "tank" or "auto"
  db.magicShare = B.MagicShare()
  db.magicSchools = B.MagicSchools()
  db.bossSwing = B.BossSwing()
  db.mix = B.Mix()   -- (the engine picks the best option by the same mix the verdict shows)
end
-- 6.0.1: the engine's /eqt fight, /eqt pvp and /eqt role change these settings (Push overwrote the
-- engine's own copies at the next refresh, so they never stuck in Equip This!)
function B.SetSetting(k, v)
  if k == "fightLength" then ns.db.fightLength = math.max(60, math.min(600, math.floor(v / 30 + 0.5) * 30))
  elseif k == "pvp" then ns.db.pvp = v and true or false
  elseif k == "role" then B.SetTank(v == "tank") end
  B.Sync()
end

function B.Sync()
  local Eng = E()
  if not (Eng and Eng.db) then return end
  Eng.SetSetting = B.SetSetting
  Push(Eng.db)
  Eng.BeforeContext = function() Push(Eng.db) end
  Eng.evalContext = nil
  if Eng.Cache then Eng.Cache.Invalidate("evaluation") end
end

---------------------------------------------------------------------------
-- An item: the engine's comparison, as the tooltip and the quest rewards use it
--   { kind = "upgrade" | "downgrade" | "same" | "new" | "equipped" | "unusable" | "unique" | "twohand" | "armortype",
--     pct (the mix), metrics = { dps, hps, tps, ehp }, vs (link), partner (link), hand, enchant, parts,
--     unread (effects not counted), notes, pvp, confidence, reasons, assumptions }
---------------------------------------------------------------------------
local BEST_ARMOR = { SHAMAN = 3, HUNTER = 3, WARRIOR = 4, PALADIN = 4 }   -- (armor subclass: 1 cloth ... 4 plate)
local ARMOR_NAME = { [3] = "mail", [4] = "plate" }

function B.StatName(k)
  if k == "WEAPON" then return "Weapon" elseif k == "EFFECTS" then return "Effects" end
  local n = E() and E().StatDefs and E().StatDefs.NAMES[k]
  return n or k
end

function B.Item(link)
  local Eng = E()
  if not (Eng and Eng.EquipmentScanner) then return nil end
  local ok, it = pcall(Eng.EquipmentScanner.ReadItem, link)
  return ok and it or nil
end

function B.Facts(link)
  local it = B.Item(link)
  if not (it and it.loaded) then return nil end
  return { sell = it.sellPrice or 0, usable = it.canUse ~= false, equipLoc = it.equipLoc }
end

-- a verdict under 0.2 % either way is a "Sidegrade" (5.7.1: was 1 % and "About the same"; 5.3.4: was
-- 0.1 %): too small to act on, and
-- such an item doesn't glow as the best quest reward
B.SAME = 0.2
function B.Compare(link)
  local Eng = E()
  if not (Eng and Eng.Tooltip and Eng.Context and Eng.Context()) then return nil end
  local ok, res = pcall(Eng.Tooltip.Evaluate, link)
  if not ok or type(res) ~= "table" then return nil end
  local st = res.status
  local item = B.Item(link)
  if st == "loading" or st == "unknown" then return nil end
  if st == "cantuse" then return { kind = "unusable" } end
  if st == "equipped" then return { kind = "equipped", equipLoc = item and item.equipLoc } end
  if st == "unique" then return { kind = "unique" } end
  -- "none": only an off-hand that needs a one-hander you don't have says so; anything else the
  -- engine doesn't evaluate (consumables, trade goods, bags...) shows no Equip This! lines
  if st == "none" then
    if res.code == "needsOneHander" then return { kind = "twohand", why = res.why } end
    if res.code == "gearChanged" then return { kind = "changed" } end
    return nil
  end
  local b = res.best
  if not b then return nil end
  -- your best armor type only (setting, from level 40)
  local class = ns.Class()
  if ns.db.bestArmorOnly and level() >= 40 and item and item.classID == 4 and BEST_ARMOR[class]
    and item.subclassID and item.subclassID >= 1 and item.subclassID < BEST_ARMOR[class] and item.equipLoc ~= "INVTYPE_CLOAK" then
    return { kind = "armortype", best = ARMOR_NAME[BEST_ARMOR[class]] }
  end
  -- the engine's own score (its metric and the synced mix): the same that chose res.best
  local Ev, ctx = E().Evaluator, E().Context()
  local function mix(x) return Ev.Score(ctx, x) end
  local c = { pct = mix(b) or 0, metrics = { dps = b.dps, hps = b.hps, tps = b.tps, ehp = b.ehp }, pvp = b.pvp,
    notes = b.notes, confidence = res.confidence, confidenceWhy = res.confidenceWhy, reasons = res.reasons, assumptions = res.assumptions, equipLoc = item and item.equipLoc,
    hand = b.slot == 17 and "oh" or nil, parts = {}, resSick = ctx.resSick,
    hitBase = Ev.HitCap and Ev.HitCap(ctx), hitNew = b.hitCap }   -- (5.7.1: the hit cap, yours and with this item)
  for _, p in ipairs(b.parts or {}) do
    local v = mix(p)
    if v then c.parts[p.stat] = (c.parts[p.stat] or 0) + v end
  end
  -- (5.7.1) the numbers your build counts (the main metric unless it's all survival; EHP unless it's
  -- none), each with what moves it: { key, pct, by = { { stat, amount, pct }... } }, biggest first
  local key, t = Ev.MainMetric(ctx), math.max(0, math.min(1, ctx.mix or 0))
  c.counted = {}
  local function count(k)
    local e = { key = k, pct = b[k], by = {} }
    for _, p in ipairs(b.parts or {}) do
      if p[k] and math.abs(p[k]) >= 0.05 then e.by[#e.by + 1] = { stat = p.stat, amount = p.amount, pct = p[k] } end
    end
    table.sort(e.by, function(x, y) return math.abs(x.pct) > math.abs(y.pct) end)
    c.counted[#c.counted + 1] = e
  end
  if key ~= "ehp" and t < 1 then count(key) end
  if key == "ehp" or t > 0 then count("ehp") end
  if #(b.removed or {}) == 0 then c.kind = "new"
  elseif math.abs(c.pct) < B.SAME then c.kind = "same"
  else c.kind = c.pct > 0 and "upgrade" or "downgrade" end
  c.vs = b.removed and b.removed[1] and b.removed[1].link
  for _, a in ipairs(b.added or {}) do
    if a.link and a.link ~= link and a ~= item then c.partner = a.link end
  end
  if b.carry and b.carry[1] then c.enchant = tostring(b.carry[1]):gsub("^Enchanted: ", "") end
  -- (5.7.1) the verdict with each enchant: "With the same enchant", or "With its ..." / "With your ..."
  -- (each enchant's worth: the item with it vs the item bare, in your build's score)
  local en = b.enchant
  if en then
    local bare = en.bare and mix(en.bare)
    c.enchants = { same = en.same, own = en.own, yours = en.yours, uncounted = en.uncounted }
    if bare then
      if en.own and not en.uncounted and not en.same then c.enchants.ownWorth = c.pct - bare end
      local withYours = en.alt and mix(en.alt) or ((not en.own or en.same or en.uncounted) and c.pct) or nil
      if en.yours and withYours then c.enchants.yoursWorth = withYours - bare end
    end
  end
  if item and item.effects and #item.effects > 0 then c.unread = table.concat(item.effects, " | ") end
  return c
end
