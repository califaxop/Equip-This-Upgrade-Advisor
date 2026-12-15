-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Reference (6.0 M2): the Reference model layer. Everything Equip This! knows from other players,
-- never from you: the rotations, overhealing, talents and enchants in WoW: Forever's logged raid
-- kills (Data/Rotations.lua, Data/Builds.lua), item proc rates measured there
-- (Data/MeasuredProcs.lua), and (6.0 M5) damage and healing distributions, pack-fight rotations,
-- weapon setups, common items and set bonuses (Data/Benchmarks.lua, tools/wcl/build.py). All of it was pulled offline from forever.warcraftlogs.com and ships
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

-- what the reference data is (6.0 M5: Data/Benchmarks.lua's REFERENCE_META): { source, game, pulled
-- (the raid pull's date, "YYYY-MM-DD"), built, specs, players (summed over the logged specs, a player
-- counted once per spec), raids, packs = { pulled, days, reports, fights, players } }
function Ref.Meta()
  local specs, players = 0, 0
  for _, r in pairs(ns.ROTATIONS or {}) do
    if not r.classic then specs = specs + 1; players = players + (r.players or 0) end
  end
  local m = ns.REFERENCE_META or {}
  return { source = m.source or Ref.SOURCE, game = m.game, pulled = Ref.PULLED, built = m.built, version = m.version,
    specs = specs, players = players, raids = m.raids, packs = m.packs }
end
Ref.PULLED = (ns.REFERENCE_META and ns.REFERENCE_META.raids and ns.REFERENCE_META.raids.pulled) or "2026-12-14"
-- the dates the data covers ("2026-12-09 to 2026-12-14"); nil when unknown
function Ref.Span(which)
  local m = ns.REFERENCE_META and ns.REFERENCE_META[which]
  if not (m and m.from and m.to) or m.from == "?" then return nil end
  return m.from == m.to and m.from or (m.from .. " to " .. m.to)
end

-- how many days old the data of a context is ("raids" or "packs"), or nil if there's none or no date
function Ref.AgeDays(which, now)
  local m = ns.REFERENCE_META and ns.REFERENCE_META[which or "raids"]
  local y, mo, d = tostring(m and m.pulled or ""):match("^(%d+)-(%d+)-(%d+)$")
  if not y or not time then return nil end
  local t = time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 })
  now = now or time()
  return t and now and math.max(0, math.floor((now - t) / 86400)) or nil
end
Ref.STALE_DAYS = 180

-- a spec's damage (healers: healing) a second on Warcraft Logs, for a context: "raid" (boss kills),
-- "single", "small" or "large" (pulls by enemy count). { n, fights, p25, p50, p75, p90 } (p25-p75 only
-- with 10+ players, p90 with 20+), or nil
function Ref.Benchmark(key, context)
  local b = ns.BENCHMARKS and ns.BENCHMARKS[key]
  return b and b[context or "raid"]
end

-- (6.0.1) what tanks of a spec do on raid bosses, apart from the damage dealers (whose numbers are
-- never used for a tank): { n (tanks), fights, dps, avoid, block }, each of those { n, p25..p90 }
-- (avoid / block: shares of the melee swings at them). key: "CLASS:Tree", as for Ref.Benchmark. Or nil.
function Ref.TankBenchmark(key)
  return ns.TANK_BENCHMARKS and ns.TANK_BENCHMARKS[tostring(key) .. ":tank"]
end

-- (Data/Benchmarks.lua keeps pack rotations and setups as compact strings; decoded here on first use,
-- for the asking spec only, and kept)
local decoded = {}
local function split(str, sep)
  local out = {}
  if not str or str == "" then return out end
  for part in (str .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
  return out
end
local function perf(n, v)
  n, v = tonumber(n), tonumber(v)
  return n and v and { n = n, vsMedian = v } or nil
end
function Ref.DecodePack(str)
  if type(str) ~= "string" then return str end
  local players, fights, list = str:match("^(%d+)|(%d+)|(.*)$")
  if not players then return nil end
  local out = { players = tonumber(players), fights = tonumber(fights), damage = {} }
  for _, a in ipairs(split(list, ";")) do
    local f = split(a, ":")
    out.damage[#out.damage + 1] = { name = f[1], share = tonumber(f[2]), cpm = tonumber(f[3]) }
  end
  return out
end
function Ref.DecodeSetup(raw)
  if type(raw) ~= "table" or type(raw.weapons) ~= "string" then return raw end
  local out = { players = raw.players, weapons = {}, items = {}, sets = {} }
  for _, w in ipairs(split(raw.weapons, ";")) do
    local f = split(w, ":")
    out.weapons[#out.weapons + 1] = { setup = f[1], share = tonumber(f[2]), perf = perf(f[3], f[4]) }
  end
  for _, sl in ipairs(split(raw.items, ";")) do
    local slot, list = sl:match("^(%a+)=(.*)$")
    if slot then
      out.items[slot] = {}
      for _, it in ipairs(split(list, ",")) do
        local f = split(it, ":")
        out.items[slot][#out.items[slot] + 1] = { id = tonumber(f[1]), share = tonumber(f[2]), perf = perf(f[3], f[4]) }
      end
    end
  end
  for _, st in ipairs(split(raw.sets, ";")) do
    local f = split(st, ":")
    out.sets[#out.sets + 1] = { id = tonumber(f[1]), pieces = tonumber(f[2]), share = tonumber(f[3]), perf = perf(f[4], f[5]) }
  end
  return out
end

-- a spec's damage split in pulls of 2-3 ("small") or 4+ ("large") enemies:
-- { players, fights, damage = { { name, share, cpm } } }, or nil
function Ref.PackRotation(key, profile)
  local r = ns.PACK_ROTATIONS and ns.PACK_ROTATIONS[key]
  if not r or not r[profile] then return nil end
  local k = "pack:" .. key .. ":" .. profile
  if decoded[k] == nil or decoded[k].raw ~= r[profile] then decoded[k] = { raw = r[profile], v = Ref.DecodePack(r[profile]) } end
  return decoded[k].v
end

-- a spec's weapon setups, common items per slot and set bonuses: { players, weapons = { { setup,
-- share, perf } }, items = { [slot] = { { id, share, perf } } }, sets = { { id, pieces, share, perf } } }
-- (perf = { n, vsMedian } or nil), or nil
function Ref.Setup(key)
  local r = ns.SETUPS and ns.SETUPS[key]
  if not r then return nil end
  local k = "setup:" .. key
  if decoded[k] == nil or decoded[k].raw ~= r then decoded[k] = { raw = r, v = Ref.DecodeSetup(r) } end
  return decoded[k].v
end

-- (6.0 M5) keep only your class's reference data: the other classes' rows are never read (borrowing
-- stays within a class). Saves memory in game; called once your class is known. Returns the rows dropped.
Ref.PRUNED = nil
function Ref.Prune(class)
  if not class or Ref.PRUNED then return 0 end
  local prefix, n = tostring(class) .. ":", 0
  for _, t in ipairs({ ns.ROTATIONS, ns.BUILDS, ns.BENCHMARKS, ns.PACK_ROTATIONS, ns.SETUPS, ns.TANK_BENCHMARKS }) do
    local drop = {}
    for k in pairs(t or {}) do if k:sub(1, #prefix) ~= prefix then drop[#drop + 1] = k end end
    for _, k in ipairs(drop) do t[k] = nil end
    n = n + #drop
  end
  Ref.PRUNED = class
  return n
end
