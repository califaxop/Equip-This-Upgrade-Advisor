-- 5.3.0 Phase 5: the gaps in the coverage list (TESTING.md, "Coverage"): dual wielding, a
-- two-hander replacing a weapon and shield, trinkets, and every spec with every kind of item.
MOCK.Reset()
local ns = LoadAddon()
local Ev = ns.Evaluator

local function item(id, loc, classID, subclassID, stats, weapon)
  return { link = "item:" .. id, itemID = id, name = "Item " .. id, loaded = true, equipLoc = loc, classID = classID, subclassID = subclassID,
    canUse = true, effects = {}, modeled = {}, stats = stats or {}, weapon = weapon }
end
local function sword(id, dps) return item(id, "INVTYPE_WEAPON", 2, 7, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = dps }, { dps = dps, speed = 2.6, subclass = 7 }) end
local function wear(p, slot, it) it.slot = slot; p.equipment.slots[slot] = it end
local function ctxOf(p, settings) return Ev.Context(p, settings or { targetOffset = 0, maxLevel = 60 }) end
local function finite(x) return x == nil or (x == x and x ~= math.huge and x ~= -math.huge) end

T.Test("dual wielding: a one-hander is offered for both hands; the main hand gains more (off-hand: half damage, +19 % miss)", function()
  local p = MakeClassProfile(ns, "ROGUE", "Combat")
  p.stats.values.dualWield = 1
  wear(p, 16, sword(601, 40)); wear(p, 17, sword(602, 40))
  local ctx = ctxOf(p)
  T.Ok(ctx.state.oh, "the off-hand is read")
  local res = Ev.Compare(ctx, sword(603, 55))
  T.Eq(res.status, "ok")
  local by = {}
  for _, o in ipairs(res.options) do by[o.slotName] = o end
  T.Ok(by["Main hand"] and by["Off hand"], "both hands offered")
  T.Ok(by["Main hand"].dps > by["Off hand"].dps and by["Off hand"].dps > 0, string.format("main %.2f, off %.2f", by["Main hand"].dps, by["Off hand"].dps))
  T.Eq(res.best.slot, 16, "the main hand chosen")
end)

T.Test("dual wielding: an off-hand-only weapon is usable only by those who can dual wield", function()
  local dagger = item(604, "INVTYPE_WEAPONOFFHAND", 2, 15, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 30 }, { dps = 30, speed = 1.8, subclass = 15 })
  local mage = MakeClassProfile(ns, "MAGE", "Fire")
  wear(mage, 16, sword(605, 30))
  T.Eq(Ev.Compare(ctxOf(mage), dagger).status, "cantuse")
  local rogue = MakeClassProfile(ns, "ROGUE", "Combat")
  rogue.stats.values.dualWield = 1
  wear(rogue, 16, sword(606, 40)); wear(rogue, 17, sword(607, 20))
  T.Eq(Ev.Compare(ctxOf(rogue), dagger).status, "ok")
end)

T.Test("a two-hander for a one-hander and shield: both go, and the shield's block and armor with them", function()
  local p = MakeClassProfile(ns, "WARRIOR", "Protection")
  wear(p, 16, sword(611, 40))
  wear(p, 17, item(612, "INVTYPE_SHIELD", 4, 6, { RESISTANCE0_NAME = 1500, ITEM_MOD_STAMINA_SHORT = 10 }))
  p.stats.values["block.chance"] = 15
  local ctx = ctxOf(p)
  T.Eq(ctx.state.hasShield, true)
  local axe = item(613, "INVTYPE_2HWEAPON", 2, 1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 60 }, { dps = 60, speed = 3.6, subclass = 1, twoHand = true })
  local res = Ev.Compare(ctx, axe)
  T.Eq(res.status, "ok")
  local gone = {}
  for _, r in ipairs(res.best.removed or {}) do gone[r.link] = true end
  T.Ok(gone["item:611"] and gone["item:612"], "the one-hander and the shield")
  T.Ok(res.best.ehp < -5, "survivability down (no block, less armor and Stamina): " .. tostring(res.best.ehp))
  T.Ok(res.best.dps > 0, "damage up")
end)

T.Test("trinkets: the weaker one for your metric is replaced, wherever it's worn", function()
  local p = MakeClassProfile(ns, "ROGUE", "Combat")
  wear(p, 13, item(621, "INVTYPE_TRINKET", 4, 0, { ITEM_MOD_STAMINA_SHORT = 12 }))
  wear(p, 14, item(622, "INVTYPE_TRINKET", 4, 0, { ITEM_MOD_ATTACK_POWER_SHORT = 30 }))
  local new = item(623, "INVTYPE_TRINKET", 4, 0, { ITEM_MOD_ATTACK_POWER_SHORT = 40 })
  local dmg = Ev.Compare(ctxOf(p), new)
  T.Eq(dmg.best.slot, 13, "damage: the Stamina trinket goes")
  local surv = Ev.Compare(ctxOf(p, { targetOffset = 0, maxLevel = 60, mix = 1 }), new)
  T.Eq(surv.best.slot, 14, "all survival: the attack power one goes")
  -- the same one worn: Equipped
  T.Eq(Ev.Compare(ctxOf(p), item(622, "INVTYPE_TRINKET", 4, 0, { ITEM_MOD_ATTACK_POWER_SHORT = 30 })).status, "equipped")
end)

-- every class and spec, every kind of item: a status that makes sense and numbers that are numbers
local KINDS = {
  { "ring", item(631, "INVTYPE_FINGER", 4, 0, { ITEM_MOD_STAMINA_SHORT = 10, ITEM_MOD_INTELLECT_SHORT = 10, ITEM_MOD_STRENGTH_SHORT = 10 }) },
  { "trinket", item(632, "INVTYPE_TRINKET", 4, 0, { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 20, ITEM_MOD_ATTACK_POWER_SHORT = 30 }) },
  { "chest", item(633, "INVTYPE_CHEST", 4, 1, { RESISTANCE0_NAME = 100, ITEM_MOD_STAMINA_SHORT = 12, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 30 }) },
  { "two-hander", item(634, "INVTYPE_2HWEAPON", 2, 10, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 50, ITEM_MOD_AGILITY_SHORT = 10 }, { dps = 50, speed = 3.2, subclass = 10, twoHand = true }) },
  { "one-hander", sword(635, 45) },
  { "shield", item(636, "INVTYPE_SHIELD", 4, 6, { RESISTANCE0_NAME = 1200, ITEM_MOD_STAMINA_SHORT = 8 }) },
  { "held in off-hand", item(637, "INVTYPE_HOLDABLE", 4, 0, { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 12 }) },
  { "ranged", item(638, "INVTYPE_RANGED", 2, 2, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 40 }, { dps = 40, speed = 2.8, subclass = 2 }) },
}
local OK_STATUS = { ok = true, none = true, cantuse = true, equipped = true, unique = true }
for class, trees in pairs(FOREVER_SPECS) do
  for _, tree in ipairs(trees) do
    T.Test("every spec, every kind of item: " .. class .. " " .. tree, function()
      local ctx = ctxOf(MakeClassProfile(ns, class, tree))
      local want = (tree == "Protection" and "tps") or (Ev.SpecKind(class, tree) == "healer" and "hps") or "dps"
      T.Eq(Ev.MainMetric(ctx), want, "main metric")
      for _, k in ipairs(KINDS) do
        local res = Ev.Compare(ctx, k[2])
        T.Ok(OK_STATUS[res.status], k[1] .. ": status " .. tostring(res.status))
        if res.best then
          for _, m in ipairs({ "dps", "hps", "tps", "ehp" }) do
            T.Ok(finite(res.best[m]), k[1] .. " " .. m .. ": " .. tostring(res.best[m]))
          end
          T.Ok(finite(Ev.Score(ctx, res.best)), k[1] .. ": score")
        end
      end
    end)
  end
end
