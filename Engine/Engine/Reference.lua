-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Reference (6.0 M2): the Reference model layer. Everything Equip This! knows from other players,
-- never from you: the rotations, overhealing, talents and enchants in WoW: Forever's logged raid
-- kills (Data/Rotations.lua, Data/Builds.lua) and item proc rates measured there
-- (Data/MeasuredProcs.lua). All of it was pulled offline from forever.warcraftlogs.com and ships
-- with the addon: nothing here touches the network, and nothing here ever writes.
-- Its tables are shared: callers read them and never change them (Tests/IsolationTests.lua).
local _, ns = ...; ns = ns.Engine
local Ref = ns.Module("Reference")

Ref.SOURCE = "forever.warcraftlogs.com"

-- the logged rotation for a class and spec; else the class's spec of the same kind with the most
-- players (borrowed = its key); else nil. kindOf(class, tree): the evaluator's spec kind.
function Ref.Rotation(class, tree, kindOf)
  local R = ns.ROTATIONS or {}
  local key = tostring(class) .. ":" .. tostring(tree)
  if R[key] then return R[key] end
  local kind = kindOf(class, tree)
  local best, bestKey
  for k, r in pairs(R) do
    local c, t = k:match("^(.-):(.+)$")
    if c == class and kindOf(c, t) == kind and (not best or r.players > best.players) then best, bestKey = r, k end
  end
  return best, bestKey
end

-- the share of a spec's healing that's overhealing in Forever's raids, or nil (no borrowing)
function Ref.Overheal(key)
  local r = ns.ROTATIONS and ns.ROTATIONS[key]
  return r and r.overheal
end

-- common talents and enchants for a spec (Data/Builds.lua), or nil
function Ref.Build(key)
  return ns.BUILDS and ns.BUILDS[key]
end

-- an item's procs a minute measured in Forever's logs, or nil
function Ref.ProcRate(itemID)
  return itemID and ns.MEASURED_PPM and ns.MEASURED_PPM[itemID]
end

-- what the reference data is: { source, pulled, specs, players } (players: the sum over the logged
-- specs, a player counted once per spec they were logged as)
Ref.PULLED = "December 2026"   -- (the date in Data/Rotations.lua's and Data/Builds.lua's headers)
function Ref.Meta()
  local specs, players = 0, 0
  for _, r in pairs(ns.ROTATIONS or {}) do
    if not r.classic then specs = specs + 1; players = players + (r.players or 0) end
  end
  return { source = Ref.SOURCE, pulled = Ref.PULLED, specs = specs, players = players }
end
