-- Equip This!: which gear is better for you. Shared namespace, settings, helpers.
-- (5.0: the evaluation is the engine in Engine/ (ns.Engine); Bridge.lua connects it to the tooltip,
-- quest rewards and settings.)
local ADDON, ns = ...
ns.name = ADDON

ns.isSecret = issecretvalue or function() return false end
function ns.Print(...) print("|cff7fd6ffEquip This!:|r", ...) end

ns.DEFAULTS = {
  spec = "auto",          -- "auto" (from your talents) or a talent tree's name ("Enhancement")
  tooltip = true,         -- the "Equip This!: Upgrade +12%" line on item tooltips
  rewards = true,         -- glow the best quest reward
  sellFallback = true,    -- no upgrade among the rewards: mark the one that sells for most
  bestArmorOnly = false,  -- from level 40, only mail (shamans, hunters) or plate (warriors, paladins) can be upgrades
  pvp = false,            -- a PvP line on tooltips too (burst, sustained, survival vs players)
  fightLength = 180,      -- seconds a fight lasts, for mana
  raids = {},             -- per character: the raid its level-cap EHP is for ("bd", "hyjal", "ony": RaidData.lua; none
                          -- or an old Classic one: not picked, the first raid's numbers with resistances counted as a whole)
  builds = {},            -- per spec ("CLASS:Tree"): { build = "auto" | "damage" | ..., survival = 0-1, tank = true }
}

local function Copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = Copy(x) end
  return t
end
ns.Copy = Copy

-- this character, for settings kept per character ("Name-Realm").
-- (6.0.7) WoW: Forever names have a surname, and UnitName gives it as its second value (Blizzard's
-- own NameUtil.FormatUnitNameForDisplay on Forever: name .. " " .. surname). Before 6.0.7 the key
-- was the first name alone, so two characters named Califax shared their presets and What-Ifs
-- ("Califax-"); now it's "Califax Ironbane-" (ns.MoveOldName hands the old ones on).
local function readable(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
function ns.FullName()
  local name, second = nil, nil
  if UnitName then name, second = UnitName("player") end
  if not readable(name) or type(name) ~= "string" or name == "" then name = "?" end
  if readable(second) and type(second) == "string" and second ~= "" then name = name .. " " .. second end
  return name
end
function ns.CharKey()
  local realm = GetRealmName and GetRealmName() or ""
  return format("%s-%s", ns.FullName(), tostring(realm))
end
-- the key before 6.0.7 (first name only): nil when it's the same as now
function ns.OldCharKey()
  local name = UnitName and UnitName("player")
  if not readable(name) or type(name) ~= "string" or name == "" then return nil end
  local old = format("%s-%s", name, tostring(GetRealmName and GetRealmName() or ""))
  return old ~= ns.CharKey() and old or nil
end
-- (6.0.7) at login: what was kept under the first name alone, for this character
--   welcome seen, raid picked, What-If scenarios: carried over (a copy: any of that name may have them)
--   presets: moved when their specs are this class's (a Shaman's presets go to the Shaman, not to a
--   Warrior of the same name); Auto-spec presets alone: a copy; another class's: left for it
function ns.MoveOldName()
  local old, new, db = ns.OldCharKey(), ns.CharKey(), ns.db
  if not (old and db) then return end
  local w = db.welcome
  if type(w) == "table" and type(w.chars) == "table" and w.chars[old] and not w.chars[new] then w.chars[new] = true end
  if type(db.raids) == "table" and db.raids[old] ~= nil and db.raids[new] == nil then db.raids[new] = db.raids[old] end
  if type(db.whatif) == "table" and type(db.whatif[old]) == "table" and db.whatif[new] == nil then db.whatif[new] = Copy(db.whatif[old]) end
  local st = type(db.presets) == "table" and db.presets[old]
  local here = db.presets and db.presets[new]
  local empty = here == nil or (type(here) == "table" and #(type(here.list) == "table" and here.list or {}) == 0)
  if type(st) == "table" and empty then
    local trees, mine, other = {}, 0, 0
    for _, t in ipairs(ns.Bridge and ns.Bridge.TREES and ns.Bridge.TREES[ns.Class()] or {}) do trees[t] = true end
    for _, p in ipairs(type(st.list) == "table" and st.list or {}) do
      if type(p) == "table" and p.spec and p.spec ~= "auto" then
        if trees[p.spec] then mine = mine + 1 else other = other + 1 end
      end
    end
    if other == 0 and mine > 0 then db.presets[new], db.presets[old] = st, nil
    elseif other == 0 then db.presets[new] = Copy(st) end
  end
end

function ns.LoadDB()
  EquipThisDB = EquipThisDB or {}
  for k, v in pairs(ns.DEFAULTS) do
    if EquipThisDB[k] == nil then EquipThisDB[k] = Copy(v) end
  end
  ns.db = EquipThisDB
  -- (5.3.1) the welcome, for every install: characters that have had it; chat = a chat line instead
  -- of the window (chosen with "Don't show this again"). v2: the 5.3.1 test build gave installs from
  -- before it the chat line; they get the window too now
  if type(ns.db.welcome) ~= "table" or ns.db.welcome.v ~= 2 then ns.db.welcome = { v = 2, chars = {}, chat = false } end
  -- (5.0: the old scoring's settings are gone: Forever Upgrades' values, stat priorities)
  for _, k in ipairs({ "priorities", "skills", "scaleSkills", "model", "learn", "learned", "learnSeen", "split",
    "weights", "scales", "scale", "importanceV", "form" }) do ns.db[k] = nil end
  -- (4.x spec keys were "SHAMAN:2": back to Auto)
  if type(ns.db.spec) == "string" and ns.db.spec:find(":%d$") then ns.db.spec = "auto" end
end

function ns.Class()
  local _, token = UnitClass("player")
  return token
end
