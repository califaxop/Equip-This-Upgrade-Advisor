-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- ItemText: reading numbers from item tooltip text (weapon speed and damage, shield block, set bonus
-- and enchant lines). Pure; English client text (other locales: unknown lines are reported, never
-- guessed).
local _, ns = ...; ns = ns.Engine
local IT = ns and ns.Module and ns.Module("ItemText") or {}

function IT.Speed(tooltip)
  for i, r in pairs(tooltip and tooltip.right or {}) do
    local v = tonumber(tostring(r):match("^Speed (%d+%.?%d*)$"))
    if v then return v end
  end
end

function IT.Damage(tooltip)
  for _, l in ipairs(tooltip and tooltip.left or {}) do
    local a, b = l:match("^(%d+) %- (%d+) Damage$")
    if a then return tonumber(a), tonumber(b) end
  end
end

function IT.ShieldBlock(tooltip)
  for _, l in ipairs(tooltip and tooltip.left or {}) do
    local v = tonumber(l:match("^(%d+) Block$"))
    if v then return v end
  end
end

-- "(2) Set: +10 Attack Power." -> { { pieces = 2, text = "+10 Attack Power." } }. A bonus that's
-- active shows as "Set: ..." without its count: its count is one of those below the first inactive
-- one that no inactive line has (sets start at 2), given in order.
function IT.SetBonuses(tooltip)
  local out, active = {}, {}
  local known = {}
  for _, l in ipairs(tooltip and tooltip.left or {}) do
    local n, text = l:match("^%((%d+)%) Set: (.+)$")
    if n then
      out[#out + 1] = { pieces = tonumber(n), text = text }
      known[tonumber(n)] = true
    else
      local t = l:match("^Set: (.+)$")
      if t then active[#active + 1] = t end
    end
  end
  local n = 2
  for _, t in ipairs(active) do
    while known[n] do n = n + 1 end
    out[#out + 1] = { pieces = n, text = t, wasActive = true }
    known[n] = true
  end
  table.sort(out, function(a, b) return a.pieces < b.pieces end)
  return out
end

-- An "Equip:" stat the item's stat table doesn't have (e.g. "+2% block" on a non-shield): engine stats.
-- A % line is already covered when the item has the matching rating (its % is that rating's).
local COVERED_BY = { CRIT_PCT = { "CRIT_RATING", "CRIT_MELEE_RATING" }, HIT_PCT = { "HIT_RATING", "HIT_MELEE_RATING" },
  -- (5.7.1: spell and ranged hit given in %: only the matching rating covers them; plain Hit Rating
  -- reads "Improves your chance to hit by N%", never "with spells")
  SPELLHIT_PCT = { "HIT_SPELL_RATING" }, RANGEDHIT_PCT = { "HIT_RANGED_RATING" },
  SPELLCRIT_PCT = { "CRIT_RATING", "CRIT_SPELL_RATING" }, DODGE_PCT = { "DODGE_RATING" }, PARRY_PCT = { "PARRY_RATING" },
  BLOCK_PCT = { "BLOCK_RATING" },
  -- "Equip: Increased Defense +4." is also in Forever's stat table, as 4 Defense Rating (1 skill a
  -- point, in-game test of 0.2.0): read once (5.3.0: both were counted, +8 defense)
  DEFENSE_SKILL = { "DEFENSE_RATING" } }
local GENERIC_SP = "[Ii]ncreases damage and healing done by magical spells"
function IT.ExtraStats(lines, normalizedStats)
  local extra, used = {}, {}
  for _, l in ipairs(lines or {}) do
    if l:find("^Equip:") then
      local s = IT.ParseStatText(l)
      if s then
        local covered = true
        for k in pairs(s) do
          local by = COVERED_BY[k]
          local has = normalizedStats[k] ~= nil
          if by then for _, r in ipairs(by) do if normalizedStats[r] then has = true end end end
          if not has then covered = false end
        end
        if not covered then
          for k, v in pairs(s) do
            extra[k] = (extra[k] or 0) + v
            -- one school's spell damage the stat table gives as plain spell damage (same amount, no
            -- line for all schools): it's that school's only
            if k:find("^SP_") and normalizedStats.SP == v then
              local generic = false
              for _, l2 in ipairs(lines) do if l2:find(GENERIC_SP) then generic = true end end
              if not generic then extra.SP = (extra.SP or 0) - v end
            end
          end
          used[#used + 1] = l
        end
      end
    end
  end
  return extra, used
end

-- An effect text -> engine stats, or nil when it isn't a plain stat ("+3 Stamina", "+10 Attack Power",
-- "Increases attack power by 20.", "Improves your chance to get a critical strike by 1%.",
-- "Increases damage and healing done by magical spells and effects by up to 12.", "+5 All Resistances").
local NAMED = {
  Strength = "STR", Agility = "AGI", Stamina = "STA", Intellect = "INT", Spirit = "SPI", Armor = "ARMOR",
  ["Attack Power"] = "AP", ["Ranged Attack Power"] = "RAP", ["Spell Damage"] = "SP", ["Healing"] = "HEAL",
  ["Defense"] = "DEFENSE_SKILL", ["Fire Resistance"] = "RES_FIRE", ["Frost Resistance"] = "RES_FROST",
  ["Nature Resistance"] = "RES_NATURE", ["Shadow Resistance"] = "RES_SHADOW", ["Arcane Resistance"] = "RES_ARCANE",
  ["Weapon Damage"] = "WEAPON_DMG", ["mana every 5 sec"] = "MP5", ["Mana every 5 sec"] = "MP5",
  ["Critical Strike Rating"] = "CRIT_RATING", ["Hit Rating"] = "HIT_RATING", ["Haste Rating"] = "HASTE_RATING",
  ["Spell Hit Rating"] = "HIT_SPELL_RATING", ["Ranged Hit Rating"] = "HIT_RANGED_RATING", ["Melee Hit Rating"] = "HIT_MELEE_RATING",
}
local SENTENCES = {
  { "^Increases attack power by (%d+)%.?$", "AP" },
  { "^Improves your chance to get a critical strike by (%d+%.?%d*)%%%.?$", "CRIT_PCT" },
  { "^Improves your chance to hit by (%d+%.?%d*)%%%.?$", "HIT_PCT" },
  -- (5.7.1) every hit wording on Forever's items, enchants and sets (its spell data, build 71346):
  { "^Increases your chance to hit by (%d+%.?%d*)%%%.?$", "HIT_PCT" },
  { "^Improves your chance to hit with attacks by (%d+%.?%d*)%%%.?$", "HIT_PCT" },
  { "^Improves your chance to hit with spells by (%d+%.?%d*)%%%.?$", "SPELLHIT_PCT" },
  { "^Increases your chance to hit with spells by (%d+%.?%d*)%%%.?$", "SPELLHIT_PCT" },
  { "^Improves your chance to hit with ranged weapons by (%d+%.?%d*)%%%.?$", "RANGEDHIT_PCT" },
  { "^Improves your chance to hit with all spells and attacks by (%d+%.?%d*)%%%.?$", "HIT_PCT", "SPELLHIT_PCT" },
  { "^Increases your chance to hit with all spells and attacks by (%d+%.?%d*)%%%.?$", "HIT_PCT", "SPELLHIT_PCT" },
  { "^Improves your hit rating by (%d+)%.?$", "HIT_RATING" },
  { "^Improves your chance to hit with Off Hand attacks by (%d+%.?%d*)%%%.?$", "OHHIT_PCT" },
  { "^Increases your [Ss]pell [Hh]it chance by (%d+%.?%d*)%%%.?$", "SPELLHIT_PCT" },
  { "^Improves your chance to get a critical strike with spells by (%d+%.?%d*)%%%.?$", "SPELLCRIT_PCT" },
  { "^Increases damage and healing done by magical spells and effects by up to (%d+)%.?$", "SP", "HEAL" },
  { "^Increases healing done by spells and effects by up to (%d+)%.?$", "HEAL" },
  { "^Restores (%d+) mana per 5 sec%.?$", "MP5" },
  { "^Increased Defense %+(%d+)%.?$", "DEFENSE_SKILL" },
  { "^Increases your chance to dodge an attack by (%d+%.?%d*)%%%.?$", "DODGE_PCT" },
  { "^Increases your chance to parry an attack by (%d+%.?%d*)%%%.?$", "PARRY_PCT" },
  { "^Increases your chance to [Bb]lock attacks with a shield by (%d+%.?%d*)%%%.?$", "BLOCK_PCT" },
  { "^Increases the block value of your shield by (%d+)%.?$", "BLOCK_VALUE" },
  { "^Restores (%d+) health per 5 sec%.?$", "HP5" },
  { "^Your spells pierce (%d+) Magical Resistance%.?$", "SPELL_PEN" },
  { "^Decreases the magical resistances of your spell targets by (%d+)%.?$", "SPELL_PEN" },
}
function IT.ParseStatText(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("^Enchanted: ", ""):gsub("^Equip: ", ""):gsub("%s+$", "")
  -- one school's spell damage: "Increases damage done by Arcane spells and effects by up to 51."
  local school, n = text:match("^Increases damage done by (%a+) spells and effects by up to (%d+)%.?$")
  local SCHOOL_SP = { HOLY = true, FIRE = true, NATURE = true, FROST = true, SHADOW = true, ARCANE = true }
  if school and SCHOOL_SP[school:upper()] then return { ["SP_" .. school:upper()] = tonumber(n) } end
  -- a whole sentence
  for _, sn in ipairs(SENTENCES) do
    local v = tonumber(text:match(sn[1]))
    if v then
      local out = {}
      for i = 2, #sn do out[sn[i]] = v end
      return out
    end
  end
  -- "+N Name", or a list of them joined by "and" / ","
  local out, any = {}, false
  local body = text:gsub("%.$", "")
  for part in (body:gsub(",", " and ") .. " and "):gmatch("(.-) and ") do
    part = part:gsub("^%s+", ""):gsub("%s+$", "")
    if part ~= "" then
      local n, name = part:match("^%+(%d+) (.+)$")
      if not n then name, n = part:match("^(.-) %+(%d+)$") end   -- ("Stamina +3", as enchants read)
      if n and name == "All Resistances" then
        for _, r in ipairs({ "RES_FIRE", "RES_FROST", "RES_NATURE", "RES_SHADOW", "RES_ARCANE" }) do out[r] = (out[r] or 0) + tonumber(n) end
        any = true
      elseif n and NAMED[name] then
        out[NAMED[name]] = (out[NAMED[name]] or 0) + tonumber(n); any = true
      else
        return nil   -- a part that isn't a plain stat: the text isn't plain stats
      end
    end
  end
  return any and out or nil
end

-- (5.7.1) A permanent enchant's tooltip line -> engine stats, or nil when a part of it isn't a plain
-- stat (a proc like Crusader: not counted). Blizzard's item stats leave enchants out, so an item's
-- own enchant is read from its line: "Stamina +20/Hit +1%/Healing and Spell Damage +12", "+3% Hit",
-- "Hit +2%", "+7 Stamina", "Healing and Spell Damage +18/Spell Hit +1%" (Forever's enchant names).
-- Parts that change neither damage nor survival ("Minor Speed") are left out.
local ENCHANT_PCT = {
  ["hit"] = { "HIT_PCT" }, ["spell hit"] = { "SPELLHIT_PCT" }, ["ranged hit"] = { "RANGEDHIT_PCT" },
  ["chance to hit"] = { "HIT_PCT" }, ["dodge"] = { "DODGE_PCT" }, ["parry"] = { "PARRY_PCT" }, ["block"] = { "BLOCK_PCT" },
  ["critical strike"] = { "CRIT_PCT" }, ["crit"] = { "CRIT_PCT" }, ["critical hit"] = { "CRIT_PCT" },
  ["critical strike chance"] = { "CRIT_PCT" }, ["spell critical strike"] = { "SPELLCRIT_PCT" }, ["blocking"] = { "BLOCK_PCT" }, ["block chance"] = { "BLOCK_PCT" },
  ["haste"] = { "HASTE_PCT" }, ["attack speed"] = { "HASTE_PCT" },
}
local ENCHANT_FLAT = {
  ["strength"] = { "STR" }, ["agility"] = { "AGI" }, ["stamina"] = { "STA" }, ["intellect"] = { "INT" }, ["spirit"] = { "SPI" },
  ["all stats"] = { "STR", "AGI", "STA", "INT", "SPI" }, ["armor"] = { "ARMOR" }, ["defense"] = { "DEFENSE_SKILL" },
  ["attack power"] = { "AP" }, ["ranged attack power"] = { "RAP" }, ["weapon damage"] = { "WEAPON_DMG" },
  ["damage"] = { "WEAPON_DMG" }, ["health"] = { "HEALTH" }, ["hit points"] = { "HEALTH" }, ["mana"] = { "MANA" },
  ["healing and spell damage"] = { "SP", "HEAL" }, ["spell damage and healing"] = { "SP", "HEAL" },
  ["healing spells"] = { "HEAL" }, ["healing"] = { "HEAL" }, ["spell damage"] = { "SP" },
  ["spell power"] = { "SP", "HEAL" }, ["mana regen"] = { "MP5" }, ["mana every 5 sec"] = { "MP5" }, ["mp5"] = { "MP5" },
  ["fire resistance"] = { "RES_FIRE" }, ["frost resistance"] = { "RES_FROST" }, ["nature resistance"] = { "RES_NATURE" },
  ["shadow resistance"] = { "RES_SHADOW" }, ["arcane resistance"] = { "RES_ARCANE" },
  ["all resistances"] = { "RES_FIRE", "RES_FROST", "RES_NATURE", "RES_SHADOW", "RES_ARCANE" },
  ["resistance to all schools"] = { "RES_FIRE", "RES_FROST", "RES_NATURE", "RES_SHADOW", "RES_ARCANE" },
  ["damage and healing spells"] = { "SP", "HEAL" }, ["block value"] = { "BLOCK_VALUE" }, ["hp"] = { "HEALTH" },
  ["damage spells"] = { "SP" }, ["mana per 5 sec"] = { "MP5" }, ["to all attributes"] = { "STR", "AGI", "STA", "INT", "SPI" },
  ["health every 5 sec"] = { "HP5" }, ["increases healing"] = { "HEAL" }, ["increase healing"] = { "HEAL" },
  ["increase spell damage"] = { "SP" }, ["increases spell damage"] = { "SP" },
  ["hit rating"] = { "HIT_RATING" }, ["critical strike rating"] = { "CRIT_RATING" }, ["haste rating"] = { "HASTE_RATING" },
  ["defense rating"] = { "DEFENSE_RATING" }, ["dodge rating"] = { "DODGE_RATING" },
}
function IT.EnchantName(text)
  if type(text) ~= "string" then return nil end
  return (text:gsub("^Enchanted: ", ""):gsub("%s+$", ""):gsub("%.$", ""))
end
local SCHOOLS = { HOLY = true, FIRE = true, NATURE = true, FROST = true, SHADOW = true, ARCANE = true }
function IT.EnchantStats(text)
  local name = IT.EnchantName(text)
  if not name or name == "" then return nil end
  local out, any = {}, false
  local function add(keys, v) for _, k in ipairs(keys) do out[k] = (out[k] or 0) + v end; any = true end
  -- "Poultry Precision Scope (+3% Hit)": what's in brackets; a scope's "+N Damage" is its ranged
  -- weapon's, which no stat here is: not counted
  local inner = name:match("%((.-)%)%s*$")
  if inner then
    if not inner:find("%%") then return nil end
    name = inner
  end
  local body = name:gsub("; ", "/"):gsub(", and ", "/"):gsub(", ", "/"):gsub(" and (%+)", "/%1"):gsub("([%d%%]) and ", "%1/")
  for part in (body .. "/"):gmatch("(.-)/") do
    part = part:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%.$", "")
    if part ~= "" then
      local low = part:lower()
      local n, what = low:match("^%+(%d+%.?%d*)%% (.+)$")
      if not n then what, n = low:match("^(.-) %+(%d+%.?%d*)%%$") end
      if not n then n, what = low:match("^.- %+(%d+%.?%d*)%% (.+)$") end   -- ("Counterweight +3% Attack Speed")
      if n and ENCHANT_PCT[what] then add(ENCHANT_PCT[what], tonumber(n))
      else
        n, what = low:match("^%+(%d+) (.+)$")
        if not n then what, n = low:match("^(.-) %+(%d+)$") end
        if not n then what, n = low:match("^(mana regen) (%d+) per 5 sec$") end
        if not n then n, what = low:match("^(%d+) (mana per 5 sec)$") end
        local school = what and (what:match("^(%a+) spell damage$") or what:match("^increases? (%a+) damage$") or what:match("^(%a+) damage$")
          or what:match("^increases? (%a+) effects$") or (what:match("^resist (%a+)$") and nil))
        local resist = what and what:match("^resist (%a+)$")
        if n and ENCHANT_FLAT[what] then add(ENCHANT_FLAT[what], tonumber(n))
        elseif n and school and SCHOOLS[school:upper()] then add({ "SP_" .. school:upper() }, tonumber(n))
        elseif n and resist and SCHOOLS[resist:upper()] and resist ~= "holy" then add({ "RES_" .. resist:upper() }, tonumber(n))
        elseif ns.ItemEffects and (ns.ItemEffects.IsIrrelevant(part) or ns.ItemEffects.IsIrrelevant(low)) or low:find("speed") and not low:find("attack speed") then
          -- (run speed, mounts...: nothing for the models)
        else
          return nil
        end
      end
    end
  end
  return any and out or {}
end
