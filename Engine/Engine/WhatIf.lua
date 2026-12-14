-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- WhatIf (Equip This! 5.5.0, Model Breakdown milestone 6): hypothetical characters, worked out on
-- copies. A scenario is a set of stat changes ({ STR = 20, CRIT_RATING = -10 }); its numbers come from
-- StatEngine.Apply's copy of your stats and Evaluator.Performance on it, the same path as the stat
-- weights and the gear verdicts. Nothing here writes to the profile, the evaluation context, your
-- stats, saved fight data or the evaluation cache: results go in this module's own cache, one per
-- evaluation context (a rebuilt context, after anything about you changes, starts it again).
--
-- Scenarios live in a store the caller keeps ({ list, current, nextId }); the functions here only
-- check and change that store.
local _, ns = ...; ns = ns.Engine
local WI = ns.Module("WhatIf")

WI.MAX_CHANGE = 1000        -- a change of more than this (either way) isn't taken
WI.MAX_SCENARIOS = 8
WI.NAME_LEN = 24
WI.METRICS = { "dps", "hps", "tps", "ehp" }
-- stats that can't go below 0: a change that would take one under 0 is cut to what you have
WI.FLOOR = { STR = "STR", AGI = "AGI", STA = "STA", INT = "INT", SPI = "SPI", AP = "AP", SP = "SP", HEAL = "HEAL", ARMOR = "armor" }

local function Stats() return ns.Evaluator.WEIGHT_STATS end
local function IsStat(k)
  for _, s in ipairs(Stats()) do if s == k then return true end end
  return false
end
function WI.StatName(k) return (ns.StatDefs and ns.StatDefs.NAMES and ns.StatDefs.NAMES[k]) or k end

---------------------------------------------------------------------------
-- Scenarios
---------------------------------------------------------------------------
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Find(store, id) for i, sc in ipairs(store.list) do if sc.id == id then return sc, i end end end
local function FreeName(store, base)
  local taken = {}
  for _, sc in ipairs(store.list) do taken[sc.name] = true end
  if not taken[base] then return base end
  for n = 2, 99 do local x = base .. " " .. n; if not taken[x] then return x end end
  return base
end

-- a store from saved data (or a new one): unknown stats, bad numbers and extra scenarios left out
function WI.Store(saved)
  local st = { list = {}, nextId = 1 }
  if type(saved) == "table" and type(saved.list) == "table" then
    for _, sc in ipairs(saved.list) do
      if type(sc) == "table" and #st.list < WI.MAX_SCENARIOS then
        local c = { id = st.nextId, name = Trim(sc.name):sub(1, WI.NAME_LEN), changes = {} }
        st.nextId = st.nextId + 1
        if c.name == "" then c.name = "What-If " .. c.id end
        if type(sc.changes) == "table" then
          for k, v in pairs(sc.changes) do
            v = tonumber(v)
            if IsStat(k) and v and v == v and v ~= 0 then c.changes[k] = math.max(-WI.MAX_CHANGE, math.min(WI.MAX_CHANGE, math.floor(v + 0.5))) end
          end
        end
        if saved.current == sc.id then st.current = c.id end
        st.list[#st.list + 1] = c
      end
    end
  end
  if #st.list == 0 then WI.Create(st) end
  if not Find(st, st.current) then st.current = st.list[1].id end
  return st
end

function WI.Current(store) return Find(store, store.current) or store.list[1] end

-- a new, empty scenario (it becomes the current one). nil, why when there are too many.
function WI.Create(store, name)
  if #store.list >= WI.MAX_SCENARIOS then return nil, string.format("at most %d scenarios", WI.MAX_SCENARIOS) end
  local id = store.nextId or 1
  store.nextId = id + 1
  name = Trim(name):sub(1, WI.NAME_LEN)
  local sc = { id = id, name = name ~= "" and FreeName(store, name) or FreeName(store, "What-If " .. id), changes = {} }
  store.list[#store.list + 1] = sc
  store.current = id
  return sc
end

function WI.Duplicate(store, id)
  local from = Find(store, id or store.current)
  if not from then return nil, "no such scenario" end
  local sc, why = WI.Create(store, (from.name .. " copy"):sub(1, WI.NAME_LEN))
  if not sc then return nil, why end
  for k, v in pairs(from.changes) do sc.changes[k] = v end
  return sc
end

function WI.Rename(store, id, name)
  local sc = Find(store, id or store.current)
  if not sc then return false, "no such scenario" end
  name = Trim(name):sub(1, WI.NAME_LEN)
  if name == "" then return false, "a name can't be empty" end
  sc.name = name
  return true
end

-- its changes cleared (the scenario stays)
function WI.Reset(store, id)
  local sc = Find(store, id or store.current)
  if sc then sc.changes = {} end
  return sc
end

-- removed; the last one left is cleared instead (there's always one)
function WI.Delete(store, id)
  local sc, i = Find(store, id or store.current)
  if not sc then return false end
  if #store.list == 1 then sc.changes = {}; return true end
  table.remove(store.list, i)
  if store.current == sc.id then store.current = store.list[math.min(i, #store.list)].id end
  return true
end

function WI.Switch(store, id)
  if not Find(store, id) then return false end
  store.current = id
  return true
end

-- one stat's change set (0 removes it); amount kept within +/- MAX_CHANGE and whole
function WI.SetChange(store, id, stat, amount)
  local sc = Find(store, id or store.current)
  amount = tonumber(amount)
  if not (sc and IsStat(stat) and amount and amount == amount) then return false end
  amount = math.max(-WI.MAX_CHANGE, math.min(WI.MAX_CHANGE, math.floor(amount + 0.5)))
  sc.changes[stat] = amount ~= 0 and amount or nil
  return true
end
function WI.AddChange(store, id, stat, by)
  local sc = Find(store, id or store.current)
  if not sc then return false end
  return WI.SetChange(store, sc.id, stat, (sc.changes[stat] or 0) + (tonumber(by) or 0))
end

-- the changes as one line of text, in the weights' stat order (also the cache's key)
function WI.Key(changes)
  local out = {}
  for _, k in ipairs(Stats()) do
    local v = changes and changes[k]
    if v and v ~= 0 then out[#out + 1] = k .. "=" .. v end
  end
  return table.concat(out, ",")
end

---------------------------------------------------------------------------
-- Working a scenario out (on copies)
---------------------------------------------------------------------------
-- the changes as applied: whole numbers, and nothing taken below 0. cut = { stat = asked } for those cut.
function WI.Clamp(ctx, changes)
  local d, cut = {}, {}
  for _, k in ipairs(Stats()) do
    local v = changes and tonumber(changes[k])
    if v and v ~= 0 then
      local have = WI.FLOOR[k] and ctx.state[WI.FLOOR[k]]
      if type(have) == "number" and v < -have then cut[k] = v; v = -math.floor(have) end
      if v ~= 0 then d[k] = v end
    end
  end
  return d, cut
end

-- the rating stats among the changes whose conversion to % wasn't read (they count as nothing)
local function UnknownRatings(ctx, d)
  local out = {}
  for _, k in ipairs(Stats()) do
    if d[k] then
      for _, cr in ipairs(ns.StatDefs.RATINGS and ns.StatDefs.RATINGS[k] or {}) do
        if not (ctx.state.rating and ctx.state.rating[cr]) then out[#out + 1] = k; break end
      end
    end
  end
  return out
end

local function Pct(after, before)
  if type(after) ~= "number" or type(before) ~= "number" or before == 0 then return nil end
  return (after - before) / before * 100
end

-- each metric before and after: { state, before, after, diff, pct }
local function Metrics(base, p)
  local out = {}
  for _, m in ipairs(WI.METRICS) do
    local b, a = base[m], p[m]
    if type(b) == "number" and type(a) == "number" then out[m] = { state = "ok", before = b, after = a, diff = a - b, pct = Pct(a, b) }
    else out[m] = { state = "na" } end
  end
  return out
end

-- what moved ability by ability: { { name, before, after, diff } }, largest change first
local function Parts(infoA, infoB, key)
  local before, seen, out = {}, {}, {}
  for _, p in ipairs(infoA and infoA.parts or {}) do before[p.name] = (before[p.name] or 0) + (p[key] or 0) end
  local after = {}
  for _, p in ipairs(infoB and infoB.parts or {}) do after[p.name] = (after[p.name] or 0) + (p[key] or 0) end
  for _, t in ipairs({ before, after }) do
    for name in pairs(t) do
      if not seen[name] then
        seen[name] = true
        local b, a = before[name] or 0, after[name] or 0
        if math.abs(a - b) >= 0.005 then out[#out + 1] = { name = name, before = b, after = a, diff = a - b } end
      end
    end
  end
  table.sort(out, function(x, y) if math.abs(x.diff) ~= math.abs(y.diff) then return math.abs(x.diff) > math.abs(y.diff) end return x.name < y.name end)
  return out
end

-- the verdict score of a change (its % per metric), weighed like the verdicts: Evaluator.Score with
-- mix (0 = all the main number, 1 = all effective health); mix nil = your build's
function WI.Score(ctx, pcts, mix)
  local alt = mix ~= nil and setmetatable({ mix = math.max(0, math.min(1, mix)) }, { __index = ctx }) or ctx
  return ns.Evaluator.Score(alt, pcts)
end

-- Evaluate(ctx, changes, mix): { changes, cut, empty, main, metrics, converts, parts = { dps, hps },
-- survival = { health, taken } before/after, alone = { { key, amount, metrics } }, unknown = { stat },
-- score }
function WI.Evaluate(ctx, changes, mix)
  local Ev, SE, MI = ns.Evaluator, ns.StatEngine, ns.ModelInspector
  local d, cut = WI.Clamp(ctx, changes)
  local s2 = SE.Apply(ctx.state, d, ctx.talents)
  local p = Ev.Performance(s2, ctx)
  local base = ctx.base
  local out = { changes = d, cut = cut, empty = next(d) == nil, main = Ev.MainMetric(ctx), metrics = Metrics(base, p),
    converts = MI.Converts(ctx.state, s2), unknown = UnknownRatings(ctx, d) }
  out.parts = { dps = Parts(base.dpsInfo, p.dpsInfo, "dps"), hps = Parts(base.hpsInfo, p.hpsInfo, "hps") }
  local SM = ns.SurvivalModel
  if SM and SM.EHP then
    local _, i0 = SM.EHP(ctx.state, ctx)
    local _, i1 = SM.EHP(s2, ctx)
    if i0 and i1 then
      out.survival = { healthBefore = ctx.state.health, healthAfter = s2.health, takenBefore = i0.taken, takenAfter = i1.taken }
    end
  end
  -- each change on its own (stats work together: the sum of these isn't the whole)
  out.alone = {}
  local n = 0
  for _ in pairs(d) do n = n + 1 end
  if n > 1 then
    for _, k in ipairs(Stats()) do
      if d[k] then
        local _, p1 = Ev.StatChange(ctx, { [k] = d[k] })
        out.alone[#out.alone + 1] = { key = k, name = WI.StatName(k), amount = d[k], metrics = Metrics(base, p1) }
      end
    end
  end
  local pcts = {}
  for _, m in ipairs(WI.METRICS) do pcts[m] = out.metrics[m].pct end
  out.pcts = pcts
  out.score = WI.Score(ctx, pcts, mix)
  return out
end

-- Recommend(ctx, changes, step): what `step` more of each stat would do on top of this scenario (your
-- character when it has no changes): % a point for each metric, the same way as the stat weights.
-- { step, main, onScenario, rows = { { key, name, perPoint = { dps, hps, tps, ehp } (% a point), unknown } } }
function WI.Recommend(ctx, changes, step)
  local Ev, SE = ns.Evaluator, ns.StatEngine
  step = math.max(1, math.floor(tonumber(step) or 10))
  local d = WI.Clamp(ctx, changes)
  local s2, p2 = ctx.state, ctx.base
  if next(d) then s2 = SE.Apply(ctx.state, d, ctx.talents); p2 = Ev.Performance(s2, ctx) end
  local out = { step = step, main = Ev.MainMetric(ctx), onScenario = next(d) ~= nil, rows = {} }
  for _, k in ipairs(Stats()) do
    local row = { key = k, name = WI.StatName(k), perPoint = {} }
    for _, cr in ipairs(ns.StatDefs.RATINGS and ns.StatDefs.RATINGS[k] or {}) do
      if not (ctx.state.rating and ctx.state.rating[cr]) then row.unknown = "Blizzard's conversion of it to % wasn't read" end
    end
    if not row.unknown then
      local p3 = Ev.Performance(SE.Apply(s2, { [k] = step }, ctx.talents), ctx)
      for _, m in ipairs(WI.METRICS) do
        local x = Pct(p3[m], p2[m])
        row.perPoint[m] = x and x / step or nil
      end
    end
    out.rows[#out.rows + 1] = row
  end
  return out
end

-- the recommendation ranked for a weighing (mix nil: your build's): rows with .score (% a point,
-- weighed), best first; not known last. A new list: the recommendation itself isn't changed.
function WI.Rank(ctx, rec, mix)
  local rows = {}
  for _, r in ipairs(rec.rows) do
    local x = { key = r.key, name = r.name, perPoint = r.perPoint, unknown = r.unknown }
    if not r.unknown then x.score = WI.Score(ctx, r.perPoint, mix) end
    rows[#rows + 1] = x
  end
  table.sort(rows, function(a, b)
    local ka, kb = a.score or -math.huge, b.score or -math.huge
    if ka ~= kb then return ka > kb end
    return a.key < b.key
  end)
  return rows
end

---------------------------------------------------------------------------
-- Cache: one per evaluation context; scenarios by their changes, recommendations by changes and step
---------------------------------------------------------------------------
WI.builds = 0
local function Slot(ctx)
  local c = WI.cache
  if not (c and c.ctx == ctx) or c.n > 64 then c = { ctx = ctx, eval = {}, rec = {}, n = 0 }; WI.cache = c end
  return c
end

-- (mix isn't part of the key: the score is worked out again from the kept % each time)
function WI.Get(ctx, changes, mix)
  if not (ctx and ctx.base) then return nil, "your character isn't read yet" end
  local c = Slot(ctx)
  local key = WI.Key(changes)
  local r = c.eval[key]
  if not r then
    local ok, res = pcall(WI.Evaluate, ctx, changes)
    if not ok then return nil, tostring(res) end
    r = res
    c.eval[key], c.n, WI.builds = r, c.n + 1, WI.builds + 1
  end
  r.score = WI.Score(ctx, r.pcts, mix)
  return r
end

function WI.GetRecommend(ctx, changes, step)
  if not (ctx and ctx.base) then return nil, "your character isn't read yet" end
  local c = Slot(ctx)
  local key = WI.Key(changes) .. "|" .. tostring(step)
  local r = c.rec[key]
  if not r then
    local ok, res = pcall(WI.Recommend, ctx, changes, step)
    if not ok then return nil, tostring(res) end
    r = res
    c.rec[key], c.n, WI.builds = r, c.n + 1, WI.builds + 1
  end
  return r
end

function WI.Forget() WI.cache = nil end
