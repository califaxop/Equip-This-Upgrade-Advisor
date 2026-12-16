-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- MeterAPI: the game's own damage meter (C_DamageMeter, Blizzard_APIDocumentationGenerated, build
-- 71091), used to check the DPS model against real fights: damage per spell for you in a finished
-- combat session. Its values are secret in combat, so it's read after combat.
-- Enum values from DamageMeterConstantsDocumentation: DamageMeterType.DamageDone = 0.
local _, ns = ...; ns = ns.Engine
local Meter = ns.Module("MeterAPI")
local Compat = ns.Compat
Meter.DAMAGE_DONE = 0
Meter.HEALING_DONE = 2
Meter.ENEMY_DAMAGE_TAKEN = 10   -- (DamageMeterType.EnemyDamageTaken: its sources are the enemies)

function Meter.Available()
  local ok, yes, why = Compat.Call("C_DamageMeter.IsDamageMeterAvailable")
  if not ok then return false, "the game has no damage meter API here" end
  if yes == Compat.SECRET then return false, "hidden right now" end
  return yes and true or false, Compat.Plain(why)
end

-- the newest finished session: { id, name, duration }
function Meter.LastSession()
  local ok, list = Compat.Call("C_DamageMeter.GetAvailableCombatSessions")
  if not ok or type(list) ~= "table" then return nil end
  local best
  for _, s in ipairs(list) do
    local id = Compat.Field(s, "sessionID")
    if type(id) == "number" and (not best or id > best.id) then
      best = { id = id, name = Compat.Field(s, "name"), duration = Compat.Field(s, "durationSeconds") }
    end
  end
  return best
end

-- every finished fight the meter keeps: { { id, name, duration } }
function Meter.Sessions()
  local ok, list = Compat.Call("C_DamageMeter.GetAvailableCombatSessions")
  local out = {}
  if not ok or type(list) ~= "table" then return out end
  for _, s in ipairs(list) do
    local id, d = Compat.Field(s, "sessionID"), Compat.Field(s, "durationSeconds")
    if type(id) == "number" then out[#out + 1] = { id = id, name = Compat.Field(s, "name"), duration = type(d) == "number" and d or nil } end
  end
  return out
end

-- all fights since the meter was last reset (DamageMeterSessionType.Overall = 0)
Meter.OVERALL = 0
function Meter.OverallDuration() return Compat.Value("C_DamageMeter.GetSessionDurationSeconds", Meter.OVERALL) end
function Meter.Reset() return Compat.Call("C_DamageMeter.ResetAllCombatSessions") end

-- (6.0.1) which creature of yours did a meter entry's damage or healing, or nil (you). Blizzard's
-- meter lists your pets', totems' and summons' spells under you, each with creatureName
-- (DamageMeterCombatSpell, Forever's API docs 1.60.1.71346); empty (or your own name) is you. A
-- spell only a summon casts (Data/Generated.lua summons: Searing Totem's, named "Attack" as your auto
-- attack is) counts as its summon's when the meter gives no name.
-- (6.0.1) a creature's name without its rank, when it's a totem or one of your spells: the meter
-- names Searing Totem's "Searing Totem V" (seen in game), and the next rank mustn't start over as
-- another. A pet's own name is kept as it is.
function Meter.BaseName(c)
  local base = type(c) == "string" and c:match("^(.-) [IVXL]+$")
  if not base or base == "" then return c end
  if base:find(" Totem$") then return base end
  for _, n in pairs(ns.GENERATED and ns.GENERATED.summons or {}) do if n == base then return base end end
  local known = ns.profile and ns.profile.spells and ns.profile.spells.known
  for _, n in pairs(known or {}) do
    if (tostring(n):gsub(" %(.*%)$", "")) == base then return base end
  end
  return c
end

function Meter.Creature(sp, id)
  local c = Compat.Field(sp, "creatureName")
  if type(c) == "string" and c ~= "" and c ~= Compat.Value("UnitName", "player") then return Meter.BaseName(c) end
  local G = ns.GENERATED and ns.GENERATED.summons
  return G and G[id] or nil
end

-- your damage per spell in a session (sessionID, or "overall"): { total, spells = { [spellID] = amount },
-- summons = { [creature name] = amount } } or nil, why. (6.0.1: your pets', totems' and summons'
-- damage in summons, never in spells: Searing Totem's "Attack" was counted as your auto attacks)
function Meter.MySpells(sessionID, guid, kind)
  local ok, src
  kind = kind or Meter.DAMAGE_DONE
  if sessionID == "overall" then
    ok, src = Compat.Call("C_DamageMeter.GetCombatSessionSourceFromType", Meter.OVERALL, kind, guid)
  else
    ok, src = Compat.Call("C_DamageMeter.GetCombatSessionSourceFromID", sessionID, kind, guid)
  end
  if not ok or type(src) ~= "table" then return nil, "no data for that fight" end
  local spells, summons, total = {}, {}, 0
  local list = Compat.Field(src, "combatSpells")
  if type(list) ~= "table" then return nil, "no spells in that fight" end
  for _, sp in ipairs(list) do
    local id, amt = Compat.Field(sp, "spellID"), Compat.Field(sp, "totalAmount")
    if type(id) == "number" and type(amt) == "number" then
      local who = Meter.Creature(sp, id)
      if who then summons[who] = (summons[who] or 0) + amt
      else spells[id] = (spells[id] or 0) + amt end
      total = total + amt
    elseif amt == Compat.SECRET then
      return nil, "the values are hidden (in combat): try again after the fight"
    end
  end
  return { total = total, spells = spells, summons = summons }
end

-- (6.0.1) your healing per spell in a session, as Blizzard's meter keeps it: { total, overkill,
-- source = the source's own totalAmount, spells = { { id, total, overkill } } } or nil, why.
-- DamageMeterCombatSpell has totalAmount and overkillAmount (Forever's API docs); for healing,
-- overkillAmount is taken to be overhealing, and whether totalAmount already leaves it out isn't
-- confirmed in game: /eqt probe heal shows both, to check against the meter's own window.
function Meter.MyHealing(sessionID, guid)
  local ok, src = Compat.Call("C_DamageMeter.GetCombatSessionSourceFromID", sessionID, Meter.HEALING_DONE, guid)
  if not ok or type(src) ~= "table" then return nil, "no healing for that fight" end
  local list = Compat.Field(src, "combatSpells")
  if type(list) ~= "table" then return nil, "no spells in that fight" end
  local out = { total = 0, overkill = 0, source = Compat.Field(src, "totalAmount"), spells = {} }
  for _, sp in ipairs(list) do
    local id, amt, ok2 = Compat.Field(sp, "spellID"), Compat.Field(sp, "totalAmount"), Compat.Field(sp, "overkillAmount")
    if amt == nil then
      -- (Compat.Field reads a hidden value as nil: hidden is "not read", never 0)
      local okR, raw = pcall(function() return sp.totalAmount end)
      if not okR or Compat.IsSecret(raw) then return nil, "the values are hidden (in combat): try again after the fight" end
    end
    if type(id) == "number" and type(amt) == "number" then
      local over = type(ok2) == "number" and ok2 or nil
      out.spells[#out.spells + 1] = { id = id, total = amt, overkill = over }
      out.total = out.total + amt
      if over then out.overkill = out.overkill + over end
    end
  end
  return out
end

-- How many enemies took damage in a session (5.3.0), or nil, why. Anyone's damage counts: in a
-- group, enemies only others hit count too. Unreadable (a value hidden, none listed) is nil, never 1.
function Meter.Enemies(sessionID)
  local ok, s = Compat.Call("C_DamageMeter.GetCombatSessionFromID", sessionID, Meter.ENEMY_DAMAGE_TAKEN)
  local list = ok and Compat.Field(s, "combatSources")
  if type(list) ~= "table" then return nil, "no enemies listed for that fight" end
  local n = 0
  for _, src in ipairs(list) do
    local amt = Compat.Field(src, "totalAmount")
    if type(amt) ~= "number" then return nil, "an enemy's damage is hidden or missing" end
    if amt > 0 then n = n + 1 end
  end
  if n == 0 then return nil, "no enemy took damage" end
  return n
end
