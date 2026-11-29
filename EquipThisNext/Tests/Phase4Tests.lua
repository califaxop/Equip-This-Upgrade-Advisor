-- 5.3.0 Phase 4: classes and specs. Druid forms; tanks by stance, form or aura, not only Protection.
MOCK.Reset()
local ns = LoadAddon()
local Ev, SE = ns.Evaluator, ns.StatEngine

-- a two-hander: much more damage, no stats; and one with Strength only
local function staff(dps, str)
  return { link = "item:77", itemID = 77, name = "Test Staff", loaded = true, equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 10,
    canUse = true, effects = {}, modeled = {}, weapon = { dps = dps, speed = 3.0 },
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = dps, ITEM_MOD_STRENGTH_SHORT = str } }
end
local function druid(tree, aura, feralSkill)
  local p = MakeClassProfile(ns, "DRUID", tree)
  if aura then p.buffs.helpful = { { name = aura } } end
  if feralSkill then p.stats.skillByLine[ns.StatDefs.FERAL_SKILL] = feralSkill end
  return p
end
local function ctxOf(p) return Ev.Context(p, { targetOffset = 0, maxLevel = 60 }) end

T.Test("druid forms: Cat Form, Bear Form and Dire Bear Form are forms; Moonkin isn't; only druids", function()
  T.Eq(SE.Form(druid("Balance", "Cat Form")), "cat")
  T.Eq(SE.Form(druid("Balance", "Bear Form")), "bear")
  T.Eq(SE.Form(druid("Restoration", "Dire Bear Form")), "bear")
  T.Eq(SE.Form(druid("Balance", "Moonkin Form")), nil)
  T.Eq(SE.Form(druid("Feral Combat")), "feral", "a Feral druid out of form: taken to fight in one")
  T.Eq(SE.Form(druid("Restoration")), nil)
  local w = MakeClassProfile(ns, "WARRIOR", "Arms"); w.buffs.helpful = { { name = "Cat Form" } }
  T.Eq(SE.Form(w), nil, "not a druid")
end)

T.Test("in a form a weapon's damage doesn't count, only its stats (regression: a feral was told a high-damage staff was a big upgrade)", function()
  local ctx = ctxOf(druid("Feral Combat", "Cat Form"))
  local plain = Ev.Compare(ctx, staff(120, 0))
  T.Eq(plain.status, "ok")
  T.Near(plain.best.dps, 0, 1e-6, "twice the weapon damage, no stats: nothing")
  local strong = Ev.Compare(ctx, staff(60, 30))
  T.Ok(strong.best.dps > 0, "its Strength counts: " .. tostring(strong.best.dps))
  T.Ok(table.concat(Ev.Assumptions(ctx), " | "):find("Cat and Bear Form", 1, true), "said, as assumed")
  -- the same staff for a shaman: its damage counts
  local sham = ctxOf(MakeClassProfile(ns, "SHAMAN", "Enhancement"))
  T.Ok(Ev.Compare(sham, staff(120, 0)).best.dps > 10, "a shaman's weapon damage counts")
end)

T.Test("in a form: the Feral Combat skill (Forever's paper doll), not the weapon's", function()
  local ctx = ctxOf(druid("Feral Combat", "Bear Form", 290))
  T.Eq(ctx.state.weaponSkill, 290, "read")
  local unread = ctxOf(druid("Feral Combat", "Bear Form"))
  T.Eq(unread.state.weaponSkill, 300, "not read: 5 x level")
  T.Ok(table.concat(unread.state.assumed, " | "):find("Feral Combat skill", 1, true), "and said")
  -- a swap keeps the form's skill (no "untrained weapon" for a mace never trained)
  local s = SE.Apply(ctx.state, {}, ctx.talents, { mh = { dps = 50, speed = 3.0, subclass = 4, twoHand = true } })
  T.Eq(s.weaponSkill, 290)
end)

T.Test("a druid out of form, not Feral: the weapon counts as for anyone", function()
  local ctx = ctxOf(druid("Restoration"))
  T.Eq(ctx.state.form, nil)
  T.Ok(not table.concat(Ev.Assumptions(ctx), " | "):find("Cat and Bear Form", 1, true))
end)

T.Test("what a class's model leaves out is said: pets, poisons, a paladin's missing spells", function()
  local function says(class, tree, word)
    local ctx = ctxOf(MakeClassProfile(ns, class, tree))
    return table.concat(Ev.Assumptions(ctx), " | "):find(word, 1, true) ~= nil
  end
  T.Ok(says("HUNTER", "Beast Mastery", "pet")); T.Ok(says("WARLOCK", "Demonology", "pet"))
  T.Ok(says("ROGUE", "Combat", "poisons")); T.Ok(says("PALADIN", "Retribution", "Consecration"))
  T.Ok(not says("PALADIN", "Holy", "Consecration"), "a Holy paladin heals")
  T.Ok(not says("MAGE", "Fire", "pet"), "nothing for a mage")
end)

T.Test("a worn ring that isn't unique says Equipped (regression: compared against the other ring, as if a second copy)", function()
  local p = MakeClassProfile(ns, "SHAMAN", "Enhancement")
  local function ring(id, stats) return { slot = 11, loaded = true, name = "Ring " .. id, itemID = id, link = "item:" .. id, classID = 4, subclassID = 0,
    equipLoc = "INVTYPE_FINGER", canUse = true, stats = stats, effects = {}, modeled = {} } end
  p.equipment.slots[11] = ring(501, { ITEM_MOD_STAMINA_SHORT = 7 }); p.equipment.slots[11].slot = 11
  p.equipment.slots[12] = ring(502, { ITEM_MOD_STAMINA_SHORT = 8, ITEM_MOD_ATTACK_POWER_SHORT = 9 }); p.equipment.slots[12].slot = 12
  local ctx = ctxOf(p)
  T.Eq(Ev.Compare(ctx, ring(502, { ITEM_MOD_STAMINA_SHORT = 8, ITEM_MOD_ATTACK_POWER_SHORT = 9 })).status, "equipped")
  local other = Ev.Compare(ctx, ring(503, { ITEM_MOD_STAMINA_SHORT = 20 }))
  T.Eq(other.status, "ok", "another ring is still compared")
end)

T.Test("confidence names rage and energy only for the classes that use them (regression: a shaman was told)", function()
  local function reasons(class, tree)
    local ctx = ctxOf(MakeClassProfile(ns, class, tree))
    return table.concat(Ev.Compare(ctx, staff(60, 30)).reasons or {}, " | ")
  end
  T.Ok(not reasons("SHAMAN", "Enhancement"):find("rage"), reasons("SHAMAN", "Enhancement"))
  T.Ok(reasons("WARRIOR", "Arms"):find("rage", 1, true), reasons("WARRIOR", "Arms"))
  T.Ok(reasons("ROGUE", "Combat"):find("energy", 1, true))
end)
