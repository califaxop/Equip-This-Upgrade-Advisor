-- 5.3.0 Phase 2: model accuracy. Each test pins a formula to its source (MODEL_ASSUMPTIONS.md).
MOCK.Reset()
local ns = LoadAddon()
local M, R, S, SE, Ev = ns.MeleeModel, ns.RangedModel, ns.SpellModel, ns.StatEngine, ns.Evaluator

local function st(over)
  local s = { level = 60, weaponSkill = 300, baseSkill = 300, hit = 0, ohHit = 0, crit = 10, spellHit = 0, rangedHit = 0, rangedCrit = 10,
    swing = 100, speed = 2, AP = 0, skills = {}, effects = {}, assumed = {} }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end
local G = { chance = 0.4, penalty = 0.35 }   -- (the game's glancing numbers, given: not what's tested here)

T.Test("melee table at full skill: Forever's own miss and dodge tables, the level difference counted once", function()
  local MISS, DODGE = { [0] = 5.0, 5.2, 5.4, 8.0 }, { [0] = 5.0, 5.5, 6.0, 6.5 }   -- (6.0.4: +3 is 8%, the character sheet's hit tooltip)
  for off = 0, 3 do
    local t = M.Table(st(), { offset = off, glancing = G })
    T.Near(t.miss, MISS[off], 1e-9, "miss vs +" .. off .. " (regression: 9.6 vs +3, the level gap added again)")
    T.Near(t.dodge, DODGE[off], 1e-9, "dodge vs +" .. off)
    local y = M.Special(st(), { offset = off })
    T.Near(y.miss, MISS[off], 1e-9, "special attacks: miss vs +" .. off)
    T.Near(y.dodge, DODGE[off], 1e-9, "special attacks: dodge vs +" .. off)
  end
end)

T.Test("weapon skill under or over its maximum: 0.04 % a point on miss and dodge", function()
  local low = M.Table(st({ weaponSkill = 295 }), { offset = 3, glancing = G })
  T.Near(low.miss, 8.2, 1e-9, "5 points short: +0.2"); T.Near(low.dodge, 6.7, 1e-9)
  local high = M.Table(st({ weaponSkill = 305 }), { offset = 3, glancing = G })
  T.Near(high.miss, 7.8, 1e-9, "5 points over (racials): -0.2"); T.Near(high.dodge, 6.3, 1e-9)
end)

T.Test("crit vs higher levels: 0.04 % less per point of the target's defense over your skill (assumed, unchanged)", function()
  T.Near(M.Table(st(), { offset = 3, glancing = G }).crit, 10 - 15 * 0.04, 1e-9, "vs +3 at full skill")
  T.Near(M.Table(st(), { offset = 0, glancing = G }).crit, 10, 1e-9, "same level")
end)

T.Test("dual wielding: +19 % miss for auto attacks (Forever's DUAL_WIELD_HIT_PENALTY), not for special attacks", function()
  T.Near(M.Table(st(), { offset = 0, glancing = G }, nil, true).miss, 24, 1e-9)
  T.Near(M.Special(st(), { offset = 0 }).miss, 5, 1e-9)
end)

T.Test("off-hand: its own hit (GetOffhandHitModifier), not the main hand's", function()
  local s = st({ hit = 6, ohHit = 2 })
  T.Near(M.Table(s, { offset = 3, glancing = G }, nil, true, s.ohHit).miss, 8 + 19 - 2, 1e-9, "off-hand")
  T.Near(M.Table(s, { offset = 3, glancing = G }, nil, true).miss, 8 + 19 - 6, 1e-9, "main hand")
  -- from the sheet, and moved by hit gear like the main hand's
  local p = ns.Database.Copy(FIXTURE_SHAMAN42); p.calc = p.calc or {}
  p.stats.values["hitOffhand.offHand"] = 3
  local b = SE.Baseline(p)
  T.Near(b.ohHit, 3 + (p.stats.values["ratingBonus.CR_HIT_MELEE"] or 0), 1e-9, "read")
  local a = SE.Apply(b, { HIT_PCT = 1 }, nil)
  T.Near(a.ohHit - b.ohHit, 1, 1e-9, "+1 % hit: both hands")
end)

T.Test("item procs that deal spell damage: your spell hit counts (regression: Classic's table without it)", function()
  local proc = { kind = "procDamage", slot = 16, rate = { chance = 10 }, avg = 100, school = "Fire", item = "Fiery Weapon" }
  local function procDps(spellHit)
    local _, info = M.DPS(st({ spellHit = spellHit, effects = { proc } }), { offset = 3, glancing = G })
    for _, p in ipairs(info.parts) do if p.name == "Fiery Weapon" then return p.dps end end
  end
  local a, b = procDps(0), procDps(5)
  T.Near(b / a, (1 - 0.12) / (1 - 0.17), 1e-9, "17 % miss vs +3, 12 % with 5 % spell hit")
  T.Near(procDps(20) / a, 1 / (1 - 0.17), 1e-9, "down to 0 % (as spells, 6.0.3)")
end)

T.Test("ranged: the ranged weapon's skill under its maximum moves miss and dodge too", function()
  local bow = { dps = 40, speed = 3, subclass = 2 }   -- (a bow: skill line 45)
  local full = R.Table(st({ ranged = bow, skills = { [45] = 300 } }), { offset = 3 })
  T.Near(full.miss, 8, 1e-9); T.Near(full.dodge, 6.5, 1e-9)
  local short = R.Table(st({ ranged = bow, skills = { [45] = 290 } }), { offset = 3 })
  T.Near(short.miss, 8.4, 1e-9, "10 short: +0.4"); T.Near(short.dodge, 6.9, 1e-9)
  local unknown = R.Table(st({ ranged = bow }), { offset = 3 })
  T.Near(unknown.miss, 8, 1e-9, "skill not read: none added")
end)

T.Test("spells: Forever's spell miss table (4 / 5 / 6 / 17), less spell hit, down to 0 (6.0.3: no 1% floor); crits 150 %", function()
  for off, m in pairs({ [0] = 4, 5, 6, 17 }) do T.Near(S.Miss(st(), { offset = off }), m, 1e-9, "+" .. off) end
  T.Near(S.Miss(st({ spellHit = 5 }), { offset = 0 }), 0, 1e-9, "down to 0 (Forever's sheet: 4% never misses a level 60)")
  T.Near(S.Miss(st({ spellHit = 17 }), { offset = 3 }), 0, 1e-9, "17% never misses a raid boss")
  T.Near(S.Miss(st({ spellHit = 16 }), { offset = 3 }), 1, 1e-9)
  T.Eq(S.CRIT_MULT, 1.5)
end)

T.Test("assumptions are shown, for the character they touch", function()
  local function has(list, word) for _, x in ipairs(list) do if x:find(word, 1, true) then return true end end return false end
  local tank = Ev.Assumptions({ melee = true, tank = true, offset = 3, state = { oh = { speed = 2 } }, rotation = {} })
  T.Ok(has(tank, "can parry") and has(tank, "Sunder Armor") and has(tank, "off-hand") and has(tank, "crits are a little rarer"), table.concat(tank, " | "))
  local healer = Ev.Assumptions({ healer = true, offset = 0, rotation = { rates = { ["Healing Wave"] = 0.3 } } })
  T.Ok(has(healer, "overhealing") and has(healer, "spell crits"), table.concat(healer, " | "))
  T.Ok(not has(healer, "can parry") and not has(healer, "off-hand"), "nothing that doesn't touch a healer")
  local p = MakeClassProfile(ns, "PRIEST", "Holy")
  local res = Ev.Compare(Ev.Context(p, { targetOffset = 0, maxLevel = 60 }), { link = "item:7", itemID = 7, loaded = true,
    equipLoc = "INVTYPE_FINGER", stats = { ITEM_MOD_SPIRIT_SHORT = 10 }, effects = {} })
  T.Ok(has(res.assumptions or {}, "overhealing"), "on the comparison: " .. table.concat(res.assumptions or {}, " | "))
end)

T.Test("Increased Defense +4: read once (it's in the stat table as Defense Rating too; regression: +8)", function()
  local IT = ns.ItemText
  local lines = { "Ring of Defense", "Finger", "Equip: Increased Defense +4." }
  local extra = IT.ExtraStats(lines, ns.StatDefs.Normalize({ ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 4 }))
  T.Eq(extra.DEFENSE_SKILL, nil, "covered by the stat table's Defense Rating")
  local only = IT.ExtraStats(lines, ns.StatDefs.Normalize({}))
  T.Eq(only.DEFENSE_SKILL, 4, "with no stat table entry, the text counts")
end)

T.Test("every stat the engine counts has a name for the tooltip (regression: 'DEFENSE_SKILL' shown)", function()
  local src = io.open(ROOT .. "Engine/StatEngine.lua"):read("*a")
  local missing = {}
  for k in src:gmatch('g%("([A-Z_]+)"%)') do if not ns.StatDefs.NAMES[k] then missing[#missing + 1] = k end end
  for _, v in pairs(ns.StatDefs.ITEM_KEYS) do if not ns.StatDefs.NAMES[v] then missing[#missing + 1] = v end end
  T.Eq(#missing, 0, "no name: " .. table.concat(missing, ", "))
end)
