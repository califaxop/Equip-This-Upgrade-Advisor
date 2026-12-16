-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- AbilityScanner (milestone 4): what the game says about your damage abilities and weapon imbues,
-- into profile.abilities, for the pure AbilityInterpreter:
--   spells[spellID] = { known, desc, cooldownText }   abilities in Data/Generated.lua you know
--                                                     (desc: C_Spell.GetSpellDescription, the game's
--                                                     own resolved text; cooldownText: the tooltip's
--                                                     right side, "8 sec cooldown")
--   casts[name] = { spellID, desc, castText, manaText, cooldownText }   your highest rank of each
--                                                     damage or heal spell in Data/Generated.lua
--   imbues[slot] = { enchantID, castSpell, desc, procDesc }   a temporary weapon enchant on 16/17
--                                                     (Windfury...): the spell of yours that puts it
--                                                     on, and its description
local _, ns = ...; ns = ns.Engine
local AbilityScanner = ns.Module("AbilityScanner")
local Spell = ns.SpellAPI

-- (6.0.1) your spell damage (the spell's school) or healing power right now: the game writes it into
-- a spell's tooltip amount (Lightning Bolt rank 10 at 57: the client tables' 336 to 374, the
-- tooltip's 395 to 434 with about 83 spell damage x 0.714), so it's kept with the reading and taken
-- out again (Models/Spells.lua). nil when the game doesn't say.
local function powerNow(d)
  local Compat = ns.Compat
  if not (d and Compat) then return nil end
  if d.kind == "heal" then
    local ok, v = Compat.Call("GetSpellBonusHealing")
    return ok and type(v) == "number" and v or nil
  end
  local school = d.school and d.school:upper()
  for i, sch in ipairs(ns.CharacterAPI and ns.CharacterAPI.SCHOOLS or {}) do
    if sch == school then
      local ok, v = Compat.Call("GetSpellBonusDamage", i + 1)
      return ok and type(v) == "number" and v or nil
    end
  end
  return nil
end

local function cooldownText(id, tip)
  tip = tip or Spell.Tooltip(id)
  for _, r in pairs(tip and tip.right or {}) do
    if r:find("[Cc]ooldown") then return r end
  end
end
-- "2.5 sec cast" / "Instant" and "120 Mana" from a spell's tooltip (left or right side)
local function tipTexts(tip)
  local cast, mana
  for _, side in ipairs({ tip and tip.left or {}, tip and tip.right or {} }) do
    for _, t in pairs(side) do
      if not cast and (t:find("sec cast") or t:find("^Instant")) then cast = t end
      if not mana and t:find("^%d+ Mana") then mana = t end
    end
  end
  return cast, mana
end

-- (6.0.1) the spells a temporary buff or debuff of yours changes right now (Maelstrom Weapon:
-- Lightning Bolt +15% damage a stack, -20% cast time and mana; Nature's Swiftness, Clearcasting,
-- Arcane Power, Noxious Breath...: Data/TalentMods.lua TEMP, from Forever's client tables). The game
-- writes them into those spells' tooltips while they're up, and a tooltip read then was kept until
-- the next read (an imbue put on, a spell learned): a Lightning Bolt read at a stack stayed +15%.
-- -> { [spell name] = buff name }, or nil
function AbilityScanner.Touched(profile)
  local TEMP = ns.TalentMods and ns.TalentMods.TEMP
  local b = profile.buffs
  if not TEMP or not b then return nil end
  local out
  for _, list in ipairs({ b.helpful or {}, b.harmful or {} }) do
    for _, a in ipairs(list) do
      local t = a.spellId and TEMP[a.spellId]
      if t then
        out = out or {}
        for _, n in ipairs(t.spells) do out[n] = out[n] or t.name end
      end
    end
  end
  return out
end

function AbilityScanner.Scan(profile)
  local G = ns.GENERATED or {}
  local known = profile.spells and profile.spells.known or {}
  local out = { spells = {}, imbues = {}, casts = {} }
  -- (6.0.1) a tooltip a temporary buff is in isn't read: the last reading of it is kept (this
  -- session's, the same rank), else nothing (game data then); read again once the buff is gone
  local touched = AbilityScanner.Touched(profile)
  local before = ns.profile and ns.profile ~= profile and ns.profile.abilities
  -- damage and heal spells: your highest rank of each
  local best = {}
  for id in pairs(known) do
    local d = G.spells and G.spells[id]
    if d and (not best[d.name] or d.level > G.spells[best[d.name]].level) then best[d.name] = id end
  end
  for name, id in pairs(best) do
    local buff = touched and touched[name]
    if buff then
      local old = before and before.casts and before.casts[name]
      if old and old.spellID == id and not old.heldBack then
        out.casts[name] = old
      else
        out.casts[name] = { spellID = id, heldBack = buff }
      end
      out.heldBack = out.heldBack or {}
      out.heldBack[name] = buff
    else
      local tip = Spell.Tooltip(id)
      local castText, manaText = tipTexts(tip)
      out.casts[name] = { spellID = id, desc = Spell.Description(id), castText = castText, manaText = manaText,
        cooldownText = cooldownText(id, tip), power = powerNow(G.spells[id]) }
    end
  end
  for id, data in pairs(G.abilities or {}) do
    local isKnown = known[id] ~= nil or Spell.IsKnown(id) == true
    if isKnown then
      local buff = touched and touched[data.name]
      local old = buff and before and before.spells and before.spells[id]
      if buff then
        out.spells[id] = (old and not old.heldBack) and old or { known = true, heldBack = buff }
        out.heldBack = out.heldBack or {}
        out.heldBack[data.name] = buff
      else
        out.spells[id] = { known = true, desc = Spell.Description(id), cooldownText = cooldownText(id) }
      end
    end
  end
  for _, slot in ipairs({ 16, 17 }) do
    local it = profile.equipment and profile.equipment.slots[slot]
    for _, te in ipairs(it and it.tempEnchants or {}) do
      local imb = G.imbues and G.imbues[te.enchantID]
      if imb then
        local cast
        for _, sid in ipairs(imb.spells or {}) do if known[sid] then cast = sid end end
        out.imbues[slot] = { enchantID = te.enchantID, castSpell = cast, desc = cast and Spell.Description(cast),
          procDesc = imb.spell and Spell.Description(imb.spell) }
      else
        out.imbues[slot] = { enchantID = te.enchantID }
      end
    end
  end
  profile.abilities = out
  return out
end
