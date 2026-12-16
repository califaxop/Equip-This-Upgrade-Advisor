-- 6.0.1 M: a spell's tooltip is read for its damage (rune spells' level scaling is only there), its
-- cast time, mana and cooldown, and the game writes your buffs into it: a Lightning Bolt read at one
-- Maelstrom Weapon stack showed +15%, kept until the next read, and fights learned against it
-- (745 a cast shown for 803 seen). Temporary buffs and debuffs that do this, every class's, from
-- Forever's client tables (Data/TalentMods.lua TEMP); your % talents are in the tooltip too.
local function boot(buffs)
  MOCK.Reset()
  local saved = MOCK.BUFFS
  if buffs then MOCK.BUFFS = buffs end
  local ns = LoadAddon()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  return ns, saved
end

local MW = { name = "Maelstrom Weapon", spellId = 408505, applications = 1, isFromPlayerOrPlayerPet = true }
local LS = { name = "Lightning Shield", spellId = 8134, applications = 3, isFromPlayerOrPlayerPet = true }
-- Lightning Bolt's tooltip: 15 to 17 (16), +15% while Maelstrom Weapon is up (17 to 20)
local function hasMW()
  for _, b in ipairs(MOCK.BUFFS or {}) do if b.spellId == 408505 then return true end end
end
local baseDesc = C_Spell.GetSpellDescription
local function lbDesc(id)
  if id == 403 then
    return hasMW() and "Casts a bolt of lightning at the target for 17 to 20 Nature damage."
      or "Casts a bolt of lightning at the target for 15 to 17 Nature damage."
  end
  return baseDesc(id)
end

T.Test("6.0.1 M: buffs that change spells' tooltips for a while, every class's, from Forever's client tables", function()
  MOCK.Reset()
  local ns = LoadAddon()            -- (before login: every class's)
  local TEMP = ns.TalentMods.TEMP
  local mw = TEMP[408505]
  T.Eq(mw.name, "Maelstrom Weapon"); T.Eq(mw.class, "SHAMAN")
  T.Eq(table.concat(mw.ops, ","), "cast time,cost,damage"); T.Eq(table.concat(mw.spells, ","), "Lightning Bolt")
  T.Ok(TEMP[16188] ~= nil, "Nature's Swiftness: no duration, used up by a cast (charges)")
  T.Ok(TEMP[12043] ~= nil and TEMP[12042] ~= nil, "Presence of Mind, Arcane Power")
  T.Ok(TEMP[1216485] ~= nil, "Noxious Breath (a debuff: +10 sec cooldowns)")
  T.Eq(TEMP[443359], nil, "Moonkin Form's: there all the time in the form, so its tooltips are right")
  T.Eq(TEMP[403789], nil, "Metamorphosis: the same")
  local classes, valid = {}, { PALADIN = 1, HUNTER = 1, PRIEST = 1, SHAMAN = 1, MAGE = 1, WARLOCK = 1, DRUID = 1, WARRIOR = 1, ROGUE = 1 }
  for _, t in pairs(TEMP) do
    T.Ok(valid[t.class], "a class: " .. tostring(t.class))
    T.Ok(#t.spells > 0 and #t.ops > 0, t.name)
    classes[t.class] = true
  end
  for _, c in ipairs({ "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "SHAMAN", "WARLOCK" }) do T.Ok(classes[c], c) end
  ns = boot()
  for _, t in pairs(ns.TalentMods.TEMP) do T.Eq(t.class, "SHAMAN", "after login: the class's own only") end
end)

T.Test("6.0.1 M: a tooltip a temporary buff is in isn't read: the last reading is kept, and read again once it's gone", function()
  C_Spell.GetSpellDescription = lbDesc
  local ns, saved = boot({ LS })
  local AI = ns.AbilityInterpreter
  T.Eq(ns.profile.abilities.casts["Lightning Bolt"].desc:match("(%d+ to %d+)"), "15 to 17", "read clean at login")
  T.Eq(ns.profile.abilities.heldBack, nil)
  -- a Maelstrom Weapon stack, then something that reads the tooltips again (a weapon imbue put on)
  MOCK.BUFFS = { LS, MW }
  MOCK.Fire("UNIT_AURA", "player"); MOCK.Fire("WEAPON_ENCHANT_CHANGED"); MOCK.RunTimers()
  local ab = ns.profile.abilities
  T.Eq(ab.casts["Lightning Bolt"].desc:match("(%d+ to %d+)"), "15 to 17", "the reading from before the buff kept")
  T.Eq(ab.heldBack and ab.heldBack["Lightning Bolt"], "Maelstrom Weapon", "and why")
  T.Near(AI.Spells(ns.profile)["Lightning Bolt"].direct.avg, 16, 1e-9)
  -- gone: read again
  MOCK.BUFFS = { LS }
  MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
  ab = ns.profile.abilities
  T.Eq(ab.heldBack, nil, "read again once it's gone")
  T.Eq(ab.casts["Lightning Bolt"].desc:match("(%d+ to %d+)"), "15 to 17")
  -- without the guard the buffed tooltip would have been read (the bug)
  T.Eq(lbDesc(403):match("(%d+ to %d+)"), "15 to 17")
  MOCK.BUFFS = saved
  C_Spell.GetSpellDescription = baseDesc
end)

T.Test("6.0.1 M: logged in with the buff up: game data until it's gone, and fights don't learn that spell meanwhile", function()
  C_Spell.GetSpellDescription = lbDesc
  local ns, saved = boot({ LS, MW })
  local ab = ns.profile.abilities
  T.Eq(ab.casts["Lightning Bolt"].desc, nil, "nothing earlier to keep: not read")
  T.Eq(ab.casts["Lightning Bolt"].heldBack, "Maelstrom Weapon")
  local ctx = ns.Context()
  local lb = ctx.spells["Lightning Bolt"]
  T.Eq(lb.source, "game data"); T.Eq(lb.heldBack, "Maelstrom Weapon")
  local one = ns.Evaluator.LearnRotation(ctx, { duration = 30, parts = {}, other = { { name = "Lightning Bolt", amount = 900 } }, healing = {} })
  T.Eq(one.rates["Lightning Bolt"], nil, "not learned against game data (a rune spell's scaling isn't in it)")
  MOCK.BUFFS = { LS }
  MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
  T.Eq(ns.profile.abilities.casts["Lightning Bolt"].desc:match("(%d+ to %d+)"), "15 to 17", "read once it's gone")
  ns.evalContext = nil
  local lb2 = ns.Context().spells["Lightning Bolt"]
  T.Eq(lb2.source, "description"); T.Eq(lb2.heldBack, nil)
  MOCK.BUFFS = saved
  C_Spell.GetSpellDescription = baseDesc
end)

T.Test("6.0.1 M: your spell power and % talents are in a tooltip's amount already: each counted once", function()
  local ns = boot()
  local S = ns.SpellModel
  local ctx = { offset = 0, talents = { abilityMods = { ["Lightning Bolt"] = { damage = 1.05, periodic = 1.10, critBonus = 0, why = {} } } } }
  local state = { SP = 100, spellCrit = 0, spellHit = 20 }      -- (no crits; 1% misses at least)
  local L = 1 - S.Miss(state, ctx) / 100
  -- read with 40 spell power: tooltip = (base + share x 40) x talent
  local text = { name = "Lightning Bolt", kind = "damage", direct = { avg = 105, coef = 0.5, text = true, textPower = 40 },
    dot = { total = 110, coef = 0.2, text = true, textPower = 40 } }
  local data = { name = "Lightning Bolt", kind = "damage", direct = { avg = 105, coef = 0.5 }, dot = { total = 110, coef = 0.2 } }
  local bD, bT = 105 / 1.05 - 0.5 * 40, 110 / 1.10 - 0.2 * 40       -- (80, 92: the spell data alone)
  T.Near(S.PerCast(text, state, ctx, nil, true), ((bD + 50) + (bT + 20)) * L, 1e-9, "raw: power now added once")
  T.Near(S.PerCast(data, state, ctx, nil, true), ((105 + 50) + (110 + 20)) * L, 1e-9, "game data: neither in it")
  local b = {}
  T.Near(S.PerCast(text, state, ctx, b), ((bD + 50) * 1.05 + (bT + 20) * 1.10) * L, 1e-9, "the model: the talent once")
  T.Near(b.baseDirect, 80, 1e-9, "Model Breakdown's base: without either"); T.Near(b.baseDot, 92, 1e-9)
  T.Near(S.PerCast(data, state, ctx), ((105 + 50) * 1.05 + (110 + 20) * 1.10) * L, 1e-9)
  -- no power kept with the reading: yours now
  local old = { name = "Lightning Bolt", kind = "damage", direct = { avg = 105, coef = 0.5, text = true } }
  T.Near(S.PerCast(old, state, ctx, nil, true), (105 / 1.05) * L, 1e-9)
end)

T.Test("6.0.1 M: in game, Lightning Bolt rank 10 at 57: the tooltip less its spell power is the client tables' spell", function()
  local ns = boot()
  local AI, S = ns.AbilityInterpreter, ns.SpellModel
  -- (the author's screenshots: no stacks 395 to 434; 5 Maelstrom Weapon stacks 691 to 759, x1.75)
  local a0 = AI.SpellAmounts("Casts a bolt of lightning at the target for 395 to 434 Nature damage.", "damage")
  local a5 = AI.SpellAmounts("Casts a bolt of lightning at the target for 691 to 759 Nature damage.", "damage")
  T.Near(a5.direct / a0.direct, 1.75, 0.005, "5 stacks: x1.75, spell power and all")
  local d = ns.GENERATED.spells[15208]
  local data = d.direct.base + d.direct.perLevel * (57 - d.baseLevel)          -- (355.1)
  local sp = { name = "Lightning Bolt", kind = "damage", direct = { avg = a0.direct, coef = d.direct.coef, text = true, textPower = 83 } }
  local b = {}
  S.PerCast(sp, { SP = 83, spellCrit = 0, spellHit = 0 }, { offset = 0 }, b, true)
  T.Near(b.baseDirect, data, 1.0, "414.5 - 0.714 x 83 = the client tables' 355")
  -- the scanner keeps your power with the reading (the mock's Nature spell damage: 25)
  T.Eq(ns.profile.abilities.casts["Lightning Bolt"].power, 25)
end)

T.Test("6.0.1 M: spell rates saved against a buffed tooltip are made again once from their own damage", function()
  local ns = boot()
  local FR, S = ns.FightRecorder, ns.SpellModel
  local ctx = ns.Context()
  local key = ns.Evaluator.RotationKey(ctx.profile)
  local raw = S.PerCast(ctx.spells["Lightning Bolt"], ctx.state, ctx, nil, true)
  local P = FR.NewProfile()
  P.active, P.observedActive, P.fights = 100, 100, 12
  P.abilities["Lightning Bolt"] = { damage = 803 * 11.5, healing = 0, casts = 11.5, castsSeen = 16 }
  P.rates["Lightning Bolt"] = P.abilities["Lightning Bolt"].damage / (raw * 1.077)    -- (read with a stack up)
  P.spellsBase = nil
  ns.db.personal = { specs = {} }
  FR.Spec(ns.db, key, true).profiles.single = P
  -- not while a tooltip is held back (game data then)
  ctx.profile.abilities.heldBack = { ["Lightning Bolt"] = "Maelstrom Weapon" }
  FR.RepairStrikes(ns.db, ctx)
  T.Eq(P.spellsBase, nil, "waits for a clean reading")
  ctx.profile.abilities.heldBack = nil
  T.Eq(FR.RepairStrikes(ns.db, ctx), true)
  T.Near(P.rates["Lightning Bolt"], 803 * 11.5 / raw, 1e-6, "its damage / its spell data now")
  T.Near((P.rates["Lightning Bolt"] / P.active) / (11.5 / P.observedActive) * raw, 803, 1e-6, "shown: the damage a cast your fights show")
  T.Eq(P.spellsBase, true)
  T.Eq(FR.RepairStrikes(ns.db, ctx), false, "once")
  T.Eq(FR.NewProfile().spellsBase, true, "new profiles don't need it")
  ns.evalContext = nil
end)
