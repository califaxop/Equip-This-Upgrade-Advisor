-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- StatEngine: the character as numbers the models use (a "state"), and how a change of gear moves
-- them. Pure Lua.
--
-- The state starts from the character sheet (the game's own numbers, buffs included). A gear change
-- is applied as a difference: the stats it adds or removes, through the game's own conversions
-- measured on this character (attack power per Strength, crit per Agility, % per rating point...)
-- and the talent conversions (Mental Dexterity: Intellect -> attack power). Nothing is assumed where
-- the game gives the number; where it doesn't (missing data), a Classic constant is used and the
-- state's `assumed` list says so.
local _, ns = ...; ns = ns.Engine
local SE = ns and ns.Module and ns.Module("StatEngine") or {}

-- Blizzard's Forever paper doll constants (Camelot/PaperDollFrameStats.lua)
SE.ARMOR_PER_AGILITY = 2
SE.BLOCK_VALUE_PER_STRENGTH = 20
SE.SCHOOLS = { "HOLY", "FIRE", "NATURE", "FROST", "SHADOW", "ARCANE" }
SE.AP_PER_DPS = 14
SE.MANA_PER_INT = 15            -- MANA_PER_INTELLECT (Blizzard's Camelot paper doll constants)            -- ATTACK_POWER_MAGIC_NUMBER

local function v(p, key) return p.stats and p.stats.values and p.stats.values[key] end

-- a damage multiplier as UnitDamage gives it (1 = none); anything odd = 1
function SE.Pct(x)
  if type(x) == "number" and x >= 0.5 and x <= 3 then return x end
  return 1
end

-- Sum of the worn gear's stats (engine names)
function SE.GearTotals(profile)
  local total, unknown = {}, {}
  for _, it in pairs(profile.equipment and profile.equipment.slots or {}) do
    if it.loaded and it.stats then
      local s, u = ns.StatDefs.Normalize(it.stats)
      total = ns.StatDefs.Add(total, s)
      for _, k in ipairs(u) do unknown[k] = true end
    end
  end
  return total, unknown
end

-- % per rating point for a rating (CR_ name): the game's calculator, else the sheet's ratio, else nil
local function ratingPct(profile, cr)
  local c = profile.calc and profile.calc.ratingPct and profile.calc.ratingPct[cr]
  if c then return c, "game" end
  local r, b = v(profile, "rating." .. cr), v(profile, "ratingBonus." .. cr)
  if r and b and r > 0 then return b / r, "sheet" end
  return nil
end

-- The state from the sheet. Returns state, or nil and why.
-- A druid fighting in Cat or Bear Form (5.3.0): "cat" or "bear" when the form is on you, "feral"
-- for a Feral Combat druid seen out of form (assumed to fight in one), else nil. In a form, the
-- weapon's damage and speed don't count, only its stats (Classic; Forever's paper doll uses the
-- Feral Combat skill in any form: Camelot/PaperDollFrameStats.lua).
SE.FORMS = { ["Cat Form"] = "cat", ["Bear Form"] = "bear", ["Dire Bear Form"] = "bear" }
function SE.Form(profile)
  if not (profile.identity and profile.identity.class == "DRUID") then return nil end
  for _, a in ipairs(profile.buffs and profile.buffs.helpful or {}) do
    if a.name and SE.FORMS[a.name] then return SE.FORMS[a.name] end
  end
  if profile.talents and profile.talents.primaryTree == "Feral Combat" then return "feral" end
  return nil
end

-- the form on you that raises the armor from items (Bear, Dire Bear, Moonkin on Forever: Data/
-- Generated.lua itemArmor, read from the game's tables; 5.4.0), or nil
function SE.ArmorForm(profile)
  local IA = ns.GENERATED and ns.GENERATED.itemArmor or {}
  for _, a in ipairs(profile.buffs and profile.buffs.helpful or {}) do
    if a.name and IA[a.name] then return a.name, IA[a.name] end
  end
end

-- Thick Hide on Forever (5.4.0): base armor from Defense skill while in Bear Form (and Moonkin).
-- From the talent's own description as the game shows it: "another N base Armor for each point of
-- defense skill beyond five times your level" (per point above 5 x level), or "base Armor equal to
-- N% of your Defense skill" (every point). Returns armor per point, above (true: only beyond 5 x level).
function SE.ThickHide(profile)
  local text = profile.calc and profile.calc.talentText or {}
  for _, n in ipairs(profile.talents and profile.talents.nodes or {}) do
    if n.name == "Thick Hide" and (n.rank or 0) > 0 then
      local d = n.spellID and text[n.spellID]
      if type(d) == "string" then
        local per = tonumber(d:match("another ([%d%.]+) base [Aa]rmor for each point of [Dd]efense skill beyond"))
        if per then return per, true end
        local pct = tonumber(d:match("base [Aa]rmor equal to ([%d%.]+)%% of your [Dd]efense skill"))
        if pct then return pct / 100, false end
      end
    end
  end
end

-- armor from Defense skill d (Thick Hide)
function SE.ArmorFromDefense(state, d)
  if not state.armorPerDefense then return 0 end
  if state.armorPerDefenseAbove then d = math.max(0, d - (state.level or 0) * 5) end
  return d * state.armorPerDefense
end

function SE.Baseline(profile)
  local val = profile.stats and profile.stats.values
  if not val or not next(val) then return nil, "no character sheet read yet" end
  local s = { level = profile.identity.level, class = profile.identity.class, assumed = {}, slope = {}, rating = {} }
  for _, k in ipairs({ "STR", "AGI", "STA", "INT", "SPI" }) do s[k] = v(profile, "stat." .. k .. ".effective") or 0 end
  s.AP = (v(profile, "ap.base") or 0) + (v(profile, "ap.pos") or 0) - (v(profile, "ap.neg") or 0)
  s.crit = v(profile, "crit.melee") or 0
  s.spellCrit = v(profile, "critSpell.spell") or 0
  s.hit = (v(profile, "hit.melee") or 0) + (v(profile, "ratingBonus.CR_HIT_MELEE") or 0)
  -- the off-hand's own hit (Forever's paper doll shows it apart when it differs: GetOffhandHitModifier)
  local ohMod = v(profile, "hitOffhand.offHand")
  s.ohHit = ohMod and (ohMod + (v(profile, "ratingBonus.CR_HIT_MELEE") or 0)) or s.hit
  s.spellHit = (v(profile, "hitSpell.spell") or 0) + (v(profile, "ratingBonus.CR_HIT_SPELL") or 0)
  s.haste = v(profile, "hasteMelee.melee") or 0
  -- (6.0.2) the sheet's melee haste with Flurry's buff on you has Flurry's haste in it, which the
  -- auto-attack model adds itself (from its crit chance): taken out. A sheet read just after a fight
  -- often has it (the buff outlasts the fight), so the model there was ~30% faster than out of combat
  -- and your fights' auto-attack time read low (an Enhancement shaman's Auto Attack 23% for 29% seen)
  -- (confirmed in game, 6.0.2: GetMeleeHaste() read 30 with Flurry 5/5 up just after a fight, 0 once it was gone)
  for _, a in ipairs(profile.buffs and profile.buffs.helpful or {}) do
    local f = a.name == "Flurry" and type(a.points) == "table" and tonumber(a.points[1])
    if f and f > 0 then
      s.haste = math.max(0, ((1 + s.haste / 100) / (1 + f / 100) - 1) * 100)
      s.flurryOnSheet = f
      break
    end
  end
  s.expertise = v(profile, "expertise.mainHand") or 0
  s.SP = v(profile, "spellDamage.NATURE") or 0
  for _, sch in ipairs({ "FIRE", "FROST", "SHADOW", "ARCANE", "HOLY" }) do s.SP = math.max(s.SP, v(profile, "spellDamage." .. sch) or 0) end
  -- spell damage per school, as the sheet has it (gear like "+51 Arcane" raises one school only)
  s.spBySchool = {}
  for _, sch in ipairs(SE.SCHOOLS) do s.spBySchool[sch] = v(profile, "spellDamage." .. sch) or s.SP end
  s.HEAL = v(profile, "healing.bonus") or 0
  s.health = v(profile, "health.max") or 0
  s.armor = v(profile, "armor.effective") or 0
  -- defense: the skill and its modifier (UnitDefenseSkill). The sheet's dodge, parry and block
  -- include it; sheetDefense remembers it so the survival model applies a change of it once
  local dBase = v(profile, "defense.base")
  if dBase then
    s.defense = dBase + (v(profile, "defense.modifier") or 0)
  else
    s.defense = s.level * 5
    s.assumed[#s.assumed + 1] = "defense skill = 5 x level (not read)"
  end
  s.sheetDefense = s.defense
  s.dodge, s.parry, s.block = v(profile, "dodge.chance") or 0, v(profile, "parry.chance") or 0, v(profile, "block.chance") or 0
  s.blockValue = v(profile, "blockValue.value") or 0
  s.res = {}
  for _, sch in ipairs({ "HOLY", "FIRE", "NATURE", "FROST", "SHADOW", "ARCANE" }) do s.res["RES_" .. sch] = v(profile, "resist." .. sch .. ".effective") or 0 end
  s.mp5 = v(profile, "regen.casting") -- (mana per second while casting, as the sheet gives it)
  -- mana (milestone 6): the pool, regen while casting (GetManaRegen: per second), and how Spirit
  -- moves it: Spirit's regen per point (GetManaRegenFromSpirit / Spirit, taken as proportional) times
  -- the share of regen kept while casting (casting / base)
  s.manaMax = v(profile, "manaMax.value")
  s.regenCast = v(profile, "regen.casting") or 0
  local rb = v(profile, "regen.base") or 0
  local fromSpi = v(profile, "manaFromSpirit.value")
  s.slope.regenPerSPI = (fromSpi and s.SPI > 0 and rb > 0) and (fromSpi / s.SPI) * (s.regenCast / rb) or 0
  -- main hand: the sheet's average swing (weapon + attack power + flat bonuses) and speed
  local mn, mx, sp = v(profile, "melee.min"), v(profile, "melee.max"), v(profile, "speed.mainHand")
  if mn and mx and sp and sp > 0 then s.swing, s.speed = (mn + mx) / 2, sp end
  -- (6.0.1) the sheet's damage is after your % physical damage (talents: Two-Handed Weapon
  -- Specialization, Bastion...; UnitDamage's 7th value, which Blizzard's paper doll divides out to
  -- show the base): attack power and weapon damage from gear get it too
  s.physPct = SE.Pct(v(profile, "melee.pct"))
  s.rangedPct = SE.Pct(v(profile, "ranged.pct"))
  local ws = profile.stats.weaponSkills and profile.stats.weaponSkills[16]
  s.skills = profile.stats.skillByLine or {}
  s.form = SE.Form(profile)
  -- a form raising the armor from items: its % (the sheet already has it); Thick Hide in bear
  s.armorForm, s.itemArmorPct = SE.ArmorForm(profile)
  s.itemArmorPct = s.itemArmorPct or 0
  if s.form == "bear" then s.armorPerDefense, s.armorPerDefenseAbove = SE.ThickHide(profile) end
  if s.form then
    -- Cat or Bear Form: the Feral Combat skill (Forever's paper doll), not the weapon's
    local fs = s.skills[ns.StatDefs.FERAL_SKILL]
    s.weaponSkill = fs or (s.level * 5)
    if not fs then s.assumed[#s.assumed + 1] = "Feral Combat skill = 5 x level (not read)" end
  else
    s.weaponSkill = ws and ws.rank and (ws.rank + (ws.modifier or 0)) or (s.level * 5)
    if not (ws and ws.rank) then s.assumed[#s.assumed + 1] = "weapon skill = 5 x level" end
  end
  s.baseSkill = s.weaponSkill
  -- weapons worn: { dps, speed, subclass, twoHand }; the swing's flat part (beyond weapon and AP:
  -- "+N weapon damage" gear, imbues...) is what's left of the sheet's swing
  local eq = profile.equipment and profile.equipment.slots or {}
  local function weapon(it)
    if it and it.loaded and it.weapon and it.weapon.dps and it.weapon.speed then
      return { dps = it.weapon.dps, speed = it.weapon.speed, subclass = it.subclassID,
        twoHand = it.equipLoc == "INVTYPE_2HWEAPON" }
    end
  end
  s.mh, s.oh = weapon(eq[16]), weapon(eq[17])
  -- ranged (milestone 5: hunters): the sheet's ranged attack power, average shot and speed; the
  -- shot's flat part (ammo, scopes) is what's left beyond the ranged weapon and attack power
  s.RAP = (v(profile, "rap.base") or 0) + (v(profile, "rap.pos") or 0) - (v(profile, "rap.neg") or 0)
  s.rangedCrit = v(profile, "critRanged.ranged") or s.crit
  s.rangedHit = (v(profile, "hitRanged.ranged") or 0) + (v(profile, "ratingBonus.CR_HIT_RANGED") or 0)
  s.rangedHaste = v(profile, "hasteRanged.ranged") or 0
  local rmn, rmx, rsp = v(profile, "ranged.min"), v(profile, "ranged.max"), v(profile, "speed.ranged")
  if rmn and rmx and rsp and rsp > 0 and rmx > 0 then s.rangedSwing, s.rangedSpeed = (rmn + rmx) / 2, rsp end
  s.ranged = weapon(eq[18])
  if s.ranged and s.rangedSwing then
    s.rangedFlat = s.rangedSwing / s.rangedPct - (s.ranged.dps + s.RAP / SE.AP_PER_DPS) * s.ranged.speed
    s.rangedSpeed = s.ranged.speed
  end
  local o = eq[17]
  s.hasShield = o and o.loaded and o.classID == ns.StatDefs.SHIELD.class and o.subclassID == ns.StatDefs.SHIELD.subclass or false
  if s.mh and s.swing then
    s.flat = s.swing / s.physPct - (s.mh.dps + s.AP / SE.AP_PER_DPS) * s.mh.speed
    s.speed = s.mh.speed     -- (the weapon's own speed: haste is applied by the model)
  end
  -- the game's conversions, per point, measured on this character
  local function per(key, stat)
    local x, n = v(profile, key), s[stat]
    if x and n and n > 0 then return x / n end
  end
  s.slope.apPerSTR = per("apFromStat.STR", "STR") or 0
  s.slope.apPerAGI = per("apFromStat.AGI", "AGI") or 0
  s.slope.rapPerAGI = per("rapFromStat.AGI", "AGI") or 0
  s.slope.rapPerSTR = per("rapFromStat.STR", "STR") or 0
  s.slope.critPerAGI = (per("critFromStat.AGI", "AGI") or 0) * 100       -- (the game gives a fraction)
  s.slope.spellCritPerINT = (per("spellCritFromStat.INT", "INT") or 0) * 100
  s.slope.dodgePerAGI = (per("dodgeFromAgi.chance", "AGI") or 0) * 100
  s.slope.hpPerSTA = v(profile, "hpPerStamina.value") or 10
  if not v(profile, "hpPerStamina.value") then s.assumed[#s.assumed + 1] = "10 health per Stamina" end
  -- % per rating point
  for _, list in pairs(ns.StatDefs.RATINGS) do
    for _, cr in ipairs(list) do
      if s.rating[cr] == nil then
        local r = ratingPct(profile, cr)
        s.rating[cr] = r or false
      end
    end
  end
  return s
end

local function rate(state, cr, points)
  if not points or points == 0 then return 0 end
  local r = state.rating[cr]
  if not r then
    state.missingRating = state.missingRating or {}
    state.missingRating[cr] = true
    return 0
  end
  return points * r
end

-- A copy of state with a gear difference applied (delta: engine stats, + gained / - lost).
-- talents: TalentInterpreter output (conversions). weapons (optional): { mh = weapon, oh = weapon or
-- false, shield = bool } for a weapon change (delta then has no WEAPON_DPS). Returns the new state.
function SE.Apply(state, delta, talents, weapons)
  local d = {}
  for k, x in pairs(delta or {}) do d[k] = x end
  -- talent conversions (from the stat as the item gives it)
  for _, c in ipairs(talents and talents.conversions or {}) do
    if d[c.from] and d[c.from] ~= 0 then d[c.to] = (d[c.to] or 0) + d[c.from] * c.pct end
  end
  local s = {}
  for k, x in pairs(state) do s[k] = x end
  -- (its own list of unknown rating conversions: adding to it mustn't add to yours, 5.5.0)
  if state.missingRating then
    s.missingRating = {}
    for k, x in pairs(state.missingRating) do s.missingRating[k] = x end
  end
  s.res = {}
  for k, x in pairs(state.res or {}) do s.res[k] = x + (d[k] or 0) end
  local g = function(k) return d[k] or 0 end
  for _, k in ipairs({ "STR", "AGI", "STA", "INT", "SPI" }) do s[k] = state[k] + g(k) end
  local dAP = g("AP") + g("STR") * state.slope.apPerSTR + g("AGI") * state.slope.apPerAGI
  s.AP = state.AP + dAP
  s.crit = state.crit + g("AGI") * state.slope.critPerAGI + rate(s, "CR_CRIT_MELEE", g("CRIT_RATING") + g("CRIT_MELEE_RATING"))
  -- ranged: "Attack Power" gear counts for ranged too (Classic: assumed for Forever); Agility's ranged
  -- crit is the same per point as melee's (Classic: assumed)
  local dRAP = g("RAP") + g("AP") + g("AGI") * (state.slope.rapPerAGI or 0) + g("STR") * (state.slope.rapPerSTR or 0)
  s.RAP = (state.RAP or 0) + dRAP
  s.rangedCrit = (state.rangedCrit or 0) + g("AGI") * state.slope.critPerAGI + rate(s, "CR_CRIT_RANGED", g("CRIT_RATING") + g("CRIT_RANGED_RATING")) + g("CRIT_PCT")
  s.rangedHit = (state.rangedHit or 0) + rate(s, "CR_HIT_RANGED", g("HIT_RATING") + g("HIT_RANGED_RATING")) + g("HIT_PCT") + g("RANGEDHIT_PCT")
  if state.rangedSwing and state.rangedSpeed then
    s.rangedSwing = state.rangedSwing + dRAP / SE.AP_PER_DPS * state.rangedSpeed * (state.rangedPct or 1)
  end
  s.spellCrit = state.spellCrit + g("INT") * state.slope.spellCritPerINT + rate(s, "CR_CRIT_SPELL", g("CRIT_RATING") + g("CRIT_SPELL_RATING"))
  s.hit = state.hit + rate(s, "CR_HIT_MELEE", g("HIT_RATING") + g("HIT_MELEE_RATING"))
  s.ohHit = (state.ohHit or state.hit) + (s.hit - state.hit)
  s.spellHit = state.spellHit + rate(s, "CR_HIT_SPELL", g("HIT_RATING") + g("HIT_SPELL_RATING"))
  s.haste = state.haste + rate(s, "CR_HASTE_MELEE", g("HASTE_RATING") + g("HASTE_MELEE_RATING"))
  s.expertise = state.expertise + rate(s, "CR_EXPERTISE", g("EXPERTISE_RATING"))
  s.SP = state.SP + g("SP")
  if state.spBySchool then
    s.spBySchool = {}
    for _, sch in ipairs(SE.SCHOOLS) do s.spBySchool[sch] = (state.spBySchool[sch] or state.SP) + g("SP") + g("SP_" .. sch) end
  end
  s.HEAL = state.HEAL + g("HEAL")
  s.health = state.health + g("STA") * state.slope.hpPerSTA + g("HEALTH")
  -- (armor from items: times a form's bonus, Bear Form +180%, Dire Bear and Moonkin +360% on Forever)
  s.armor = state.armor + g("ARMOR") * (1 + (state.itemArmorPct or 0) / 100) + g("AGI") * SE.ARMOR_PER_AGILITY
  -- defense (rating: the game's conversion to skill; "+N Defense": skill). Its effect on dodge, parry,
  -- block, miss, crit and crushing is the survival model's, applied there once (5.3.0: it was added
  -- to dodge, parry and block here too, so each point counted twice)
  s.defense = state.defense + rate(s, "CR_DEFENSE_SKILL", g("DEFENSE_RATING")) + g("DEFENSE_SKILL")
  s.armor = s.armor + SE.ArmorFromDefense(state, s.defense) - SE.ArmorFromDefense(state, state.defense)   -- (Thick Hide)
  s.dodge = state.dodge + g("AGI") * state.slope.dodgePerAGI + rate(s, "CR_DODGE", g("DODGE_RATING"))
  s.parry = state.parry + rate(s, "CR_PARRY", g("PARRY_RATING"))
  s.block = state.block + rate(s, "CR_BLOCK", g("BLOCK_RATING"))
  s.blockValue = state.blockValue + g("BLOCK_VALUE") + g("STR") / SE.BLOCK_VALUE_PER_STRENGTH
  -- stats given in % (set bonuses: "+1% crit"...)
  s.crit = s.crit + g("CRIT_PCT")
  s.hit = s.hit + g("HIT_PCT")
  s.ohHit = s.ohHit + g("HIT_PCT") + g("OHHIT_PCT")   -- (5.7.1: "with Off Hand attacks")
  s.spellCrit = s.spellCrit + g("SPELLCRIT_PCT") + g("CRIT_PCT")
  s.spellHit = s.spellHit + g("SPELLHIT_PCT")   -- (5.7.1: "chance to hit with spells by 1%")
  s.dodge = s.dodge + g("DODGE_PCT")
  s.parry = s.parry + g("PARRY_PCT")
  -- no parry on the sheet: you can't parry (druids, shamans without the talent): gear doesn't change that
  if (state.parry or 0) <= 0 then s.parry = 0 end
  s.block = s.block + g("BLOCK_PCT")
  s.haste = s.haste + g("HASTE_PCT")
  -- mana: 15 per Intellect (MANA_PER_INTELLECT in Forever's paper doll code), MP5 gear / 5 a second
  if state.manaMax then s.manaMax = state.manaMax + g("INT") * SE.MANA_PER_INT + g("MANA") end
  s.regenCast = (state.regenCast or 0) + g("MP5") / 5 + g("SPI") * (state.slope.regenPerSPI or 0)    -- (attack speed % from a proc or use effect, averaged)      -- (the survival model counts block only with a shield)
  local pp = state.physPct or 1
  if weapons then
    -- a weapon change: main hand, off-hand (false = none), shield
    -- (mh = false: a main hand with no weapon damage, or none: no weapon swings at all)
    if weapons.mh == false then s.mh, s.noWeapon = nil, true else s.mh = weapons.mh or state.mh end
    if weapons.oh == false then s.oh = nil elseif weapons.oh then s.oh = weapons.oh else s.oh = state.oh end
    if weapons.shield ~= nil then s.hasShield = weapons.shield end
    if state.form then
      -- Cat or Bear Form: the form's own attacks, whatever the weapon (only its stats count)
      s.swing = state.swing and (state.swing + (dAP / SE.AP_PER_DPS * state.speed + g("WEAPON_DMG")) * pp) or nil
    elseif s.mh and state.flat then
      s.speed = s.mh.speed
      s.swing = ((s.mh.dps + s.AP / SE.AP_PER_DPS) * s.mh.speed + state.flat + g("WEAPON_DMG")) * pp
      local line = s.mh.subclass and ns.StatDefs.WEAPON_SKILL[s.mh.subclass]
      local sk = line and state.skills and state.skills[line]
      if sk then s.weaponSkill = sk else s.weaponSkill = state.level * 5; s.assumedSkill = true end
    elseif not s.mh then
      s.swing, s.speed = nil, nil
    end
  elseif state.swing and state.speed then
    s.swing = state.swing + (dAP / SE.AP_PER_DPS * state.speed + g("WEAPON_DMG") + g("WEAPON_DPS") * state.speed) * pp
  end
  -- a ranged weapon change (weapons.rangedW: the new one, or false for none)
  if weapons and weapons.rangedW ~= nil then
    s.ranged = weapons.rangedW or nil
    if s.ranged and state.rangedFlat then
      s.rangedSpeed = s.ranged.speed
      s.rangedSwing = ((s.ranged.dps + s.RAP / SE.AP_PER_DPS) * s.ranged.speed + state.rangedFlat) * (state.rangedPct or 1)
    elseif not s.ranged then
      s.rangedSwing, s.rangedSpeed = nil, nil
    end
  end
  return s
end
