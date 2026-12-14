-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- WhatIf (Equip This! 5.5.0, Model Breakdown milestone 6): hypothetical characters, worked out on
-- copies. A scenario is a set of stat changes ({ STR = 20, CRIT_RATING = -10 }); its numbers come from
-- StatEngine.Apply's copy of your stats and Evaluator.Performance on it, the same path as the stat
-- weights and the gear verdicts. Nothing here writes to the profile, the evaluation context, your
-- stats, saved fight data or the evaluation cache: results go in this module's own cache, one per
-- evaluation context (a rebuilt context, after anything about you changes, starts it again).
--
-- A scenario can also hold equipment (milestone 7): { [slot] = item link, or false for a slot
-- emptied (an off-hand under a two-hander) }. Those are worked out by Evaluator.Evaluate, the same
-- as the tooltips' verdicts (weapons, two-handers, shields, set bonuses, modelled effects), with the
-- stat changes added on top.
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
-- the slots a scenario can change (EquipmentAPI.SLOTS: the shirt and tabard aren't evaluated)
WI.SLOTS, WI.SLOT_NAME = {}, {}
for _, sl in ipairs(ns.EquipmentAPI and ns.EquipmentAPI.SLOTS or {}) do WI.SLOTS[#WI.SLOTS + 1] = sl.id; WI.SLOT_NAME[sl.id] = sl.name end
WI.PAIR = { [11] = 12, [12] = 11, [13] = 14, [14] = 13 }   -- (rings and trinkets: either slot)
local function IsLink(v) return type(v) == "string" and v:find("|Hitem:%d") ~= nil end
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
        c.items = {}
        if type(sc.items) == "table" then
          for slot, v in pairs(sc.items) do
            slot = tonumber(slot)
            if slot and WI.SLOT_NAME[slot] and (v == false or IsLink(v)) then c.items[slot] = v end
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

function WI.Current(store)
  local sc = Find(store, store.current) or store.list[1]
  sc.items = sc.items or {}
  return sc
end

-- a new, empty scenario (it becomes the current one). nil, why when there are too many.
function WI.Create(store, name)
  if #store.list >= WI.MAX_SCENARIOS then return nil, string.format("at most %d scenarios", WI.MAX_SCENARIOS) end
  local id = store.nextId or 1
  store.nextId = id + 1
  name = Trim(name):sub(1, WI.NAME_LEN)
  local sc = { id = id, name = name ~= "" and FreeName(store, name) or FreeName(store, "What-If " .. id), changes = {}, items = {} }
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
  for k, v in pairs(from.items or {}) do sc.items[k] = v end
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

-- its changes and equipment cleared (the scenario stays)
function WI.Reset(store, id)
  local sc = Find(store, id or store.current)
  if sc then sc.changes, sc.items = {}, {} end
  return sc
end

-- removed; the last one left is cleared instead (there's always one)
function WI.Delete(store, id)
  local sc, i = Find(store, id or store.current)
  if not sc then return false end
  if #store.list == 1 then sc.changes, sc.items = {}, {}; return true end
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

-- the changes as one line of text, in the weights' stat order, then the equipment by slot (also the
-- cache's key)
function WI.Key(changes, items)
  local out = {}
  for _, k in ipairs(Stats()) do
    local v = changes and changes[k]
    if v and v ~= 0 then out[#out + 1] = k .. "=" .. v end
  end
  for _, slot in ipairs(WI.SLOTS) do
    local v = items and items[slot]
    if v ~= nil then out[#out + 1] = slot .. "=" .. (v or "empty") end
  end
  return table.concat(out, ",")
end

---------------------------------------------------------------------------
-- Equipment in a scenario
---------------------------------------------------------------------------
-- an item record from a link (EquipmentScanner.ReadItem: the same reading as the tooltips)
function WI.Item(link, slot)
  if not IsLink(link) then return nil end
  local ok, it = pcall(ns.EquipmentScanner.ReadItem, link, slot, WI.SLOT_NAME[slot])
  return ok and it or nil
end

local function IsTwoHand(it) return it and it.equipLoc == "INVTYPE_2HWEAPON" end

-- Place(ctx, store, id, link): puts an item where the tooltip's verdict would (Evaluator.Compare:
-- the best of its slots, a two-hander emptying the off-hand, an off-hand with a one-hander from your
-- bags under a worn two-hander), into a slot the scenario hasn't used yet where it can.
-- true, option | false, why ("loading": the item's data isn't in yet; ask again)
function WI.Place(ctx, store, id, link)
  local sc = Find(store, id or store.current)
  if not sc then return false, "no such scenario" end
  sc.items = sc.items or {}
  local item = WI.Item(link)
  if not item or item.unreadable then return false, "that isn't an item" end
  if not item.loaded then return false, "loading" end
  local Ev = ns.Evaluator
  local res = Ev.Compare(ctx, item)
  if res.status == "loading" then return false, "loading" end
  if res.status == "cantuse" then return false, res.why or "you can't use it" end
  if res.status == "equipped" then return false, "you're wearing it already" end
  local opts = {}
  for _, o in ipairs(res.options or {}) do if o.status == "ok" and o.changes then opts[#opts + 1] = o end end
  if #opts == 0 then
    local o = res.options and res.options[1]
    if o and o.status == "unique" then return false, "it's unique and you wear one already" end
    if o and o.status == "unknown" then return false, o.why or "it can't be worked out" end
    return false, res.why or "it doesn't go in a slot Equip This! evaluates"
  end
  table.sort(opts, function(a, b) return (Ev.Score(ctx, a) or -math.huge) > (Ev.Score(ctx, b) or -math.huge) end)
  local pick = opts[1]
  for _, o in ipairs(opts) do
    local free = true
    for slot in pairs(o.changes) do if sc.items[slot] ~= nil then free = false end end
    if free then pick = o; break end
  end
  -- unique: not twice in the scenario
  if item.unique then
    for slot, l in pairs(sc.items) do
      if l and pick.changes[slot] == nil then
        local other = WI.Item(l)
        if other and other.itemID == item.itemID then return false, "it's unique and the scenario has one already" end
      end
    end
  end
  -- the hands: a two-hander empties the off-hand; an off-hand (or a one-hander) replaces a two-hander
  -- the scenario put in
  if pick.changes[17] and IsTwoHand(WI.Item(sc.items[16])) then sc.items[16] = nil end
  if pick.changes[16] and not IsTwoHand(pick.changes[16]) and sc.items[17] == false then sc.items[17] = nil end
  for slot, it in pairs(pick.changes) do sc.items[slot] = it and it.link or false end
  return true, pick
end

-- an item out of the scenario: that slot back to what you wear (a two-hander also gives back the
-- off-hand it emptied)
function WI.RemoveItem(store, id, slot)
  local sc = Find(store, id or store.current)
  if not (sc and sc.items) then return false end
  if slot == 16 and IsTwoHand(WI.Item(sc.items[16])) and sc.items[17] == false then sc.items[17] = nil end
  sc.items[slot] = nil
  return true
end

-- a ring or trinket to its other slot (what was there, if anything, to this one)
function WI.SwapSlot(store, id, slot)
  local sc = Find(store, id or store.current)
  local other = WI.PAIR[slot]
  if not (sc and sc.items and other) then return false end
  sc.items[slot], sc.items[other] = sc.items[other], sc.items[slot]
  return true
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
-- the scenario's equipment as Evaluate's changes { [slot] = item record or false }; nil, status, why
-- when it can't be worked out yet (an item still loading) or at all
function WI.Gear(ctx, items)
  local changes, eq, n = {}, ctx.profile.equipment.slots, 0
  for _, slot in ipairs(WI.SLOTS) do
    local v = items and items[slot]
    if v == false then changes[slot] = false; n = n + 1
    elseif v then
      local it = WI.Item(v, slot)
      if not it or it.unreadable then return nil, "unknown", "an item link couldn't be read" end
      if not it.loaded then return nil, "loading", "waiting for the item data of " .. v end
      changes[slot] = it; n = n + 1
    end
  end
  -- (two hands: never a two-hander with something in the off-hand)
  local mh = changes[16] == nil and eq[16] or changes[16]
  local oh = changes[17] == nil and eq[17] or changes[17]
  if IsTwoHand(mh) and oh and not oh.empty then return nil, "unknown", "a two-hander with something in the off-hand" end
  return changes, n
end

function WI.Evaluate(ctx, changes, mix, items)
  local Ev, SE, MI = ns.Evaluator, ns.StatEngine, ns.ModelInspector
  local d, cut = WI.Clamp(ctx, changes)
  local gear, n, why = WI.Gear(ctx, items)
  if not gear then return { status = n, why = why } end
  local s2, p, opt
  if n > 0 then
    -- the tooltips' own evaluation of this setup, with the stat changes on top
    opt, s2 = Ev.Evaluate(ctx, gear, nil, nil, next(d) and d or nil)
    if not opt or opt.status ~= "ok" then return { status = opt and opt.status or "unknown", why = opt and opt.why or "it couldn't be worked out" } end
    p = opt.perf
  else
    s2 = SE.Apply(ctx.state, d, ctx.talents)
    p = Ev.Performance(s2, ctx)
  end
  local base = ctx.base
  local out = { status = "ok", changes = d, cut = cut, empty = next(d) == nil and n == 0, main = Ev.MainMetric(ctx), metrics = Metrics(base, p),
    converts = MI.Converts(ctx.state, s2), unknown = UnknownRatings(ctx, d) }
  if opt then
    local function names(list) local t = {} for _, it in ipairs(list or {}) do t[#t + 1] = { name = it.name, link = it.link, slot = it.slot } end return t end
    out.gear = { removed = names(opt.removed), added = names(opt.added), setGained = opt.setGained, setLost = opt.setLost,
      setUnknown = opt.setUnknown, notes = opt.notes, lost = opt.lost, carry = opt.carry, assumedRates = opt.assumedRates }
    -- the equipment alone and the stat changes alone (they work together, too)
    if next(d) then
      local g = Ev.Evaluate(ctx, gear)
      if g and g.status == "ok" then out.gearAlone = Metrics(base, g.perf) end
      local _, ps = Ev.StatChange(ctx, d)
      out.statsAlone = Metrics(base, ps)
    end
  end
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
  local nd = 0
  for _ in pairs(d) do nd = nd + 1 end
  if nd > 1 and not opt then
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

---------------------------------------------------------------------------
-- Cache: one per evaluation context; scenarios by their changes
---------------------------------------------------------------------------
WI.builds = 0
local function Slot(ctx)
  local c = WI.cache
  if not (c and c.ctx == ctx) or c.n > 64 then c = { ctx = ctx, eval = {}, n = 0 }; WI.cache = c end
  return c
end

-- (mix isn't part of the key: the score is worked out again from the kept % each time)
-- (an item still loading isn't kept: asked again, it's worked out once its data is in)
function WI.Get(ctx, changes, mix, items)
  if not (ctx and ctx.base) then return nil, "your character isn't read yet" end
  local c = Slot(ctx)
  local key = WI.Key(changes, items)
  local r = c.eval[key]
  if not r then
    local ok, res = pcall(WI.Evaluate, ctx, changes, nil, items)
    if not ok then return nil, tostring(res) end
    r = res
    WI.builds = WI.builds + 1
    if r.status == "ok" then c.eval[key], c.n = r, c.n + 1 end
  end
  if r.status ~= "ok" then return r end
  r.score = WI.Score(ctx, r.pcts, mix)
  return r
end

-- Gear in your bags: each equippable item's verdict, as its tooltip gives it (Evaluator.Compare and
-- Score), best first. Kept per evaluation context.
function WI.BagGear(ctx)
  if not (ctx and ctx.base) then return {} end
  local c = Slot(ctx)
  if c.bags then return c.bags end
  local Ev, out = ns.Evaluator, {}
  for _, it in ipairs(ctx.profile.bags or {}) do
    if it.loaded and it.link and it.equipLoc and it.equipLoc ~= "" then
      local ok, res = pcall(Ev.Compare, ctx, it)
      if ok and res and res.best and res.status == "ok" then
        out[#out + 1] = { link = it.link, name = it.name, score = Ev.Score(ctx, res.best), slot = res.best.slot, slotName = res.best.slotName,
          replaces = res.best.removed and res.best.removed[1] and res.best.removed[1].name }
      end
    end
  end
  table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return tostring(a.name) < tostring(b.name) end)
  c.bags = out
  return out
end

-- an item's own verdict in a slot, as its tooltip gives it for that slot (against what you wear;
-- Evaluator.Compare and Score). nil while it's loading or when it can't go there.
function WI.SlotVerdict(ctx, slot, link)
  if not (ctx and ctx.base and IsLink(link)) then return nil end
  local c = Slot(ctx)
  c.verdict = c.verdict or {}
  local key = slot .. "|" .. link
  if c.verdict[key] ~= nil then return c.verdict[key] or nil end
  local item = WI.Item(link, slot)
  if not (item and item.loaded) then return nil end
  local Ev = ns.Evaluator
  local ok, res = pcall(Ev.Compare, ctx, item)
  local v = false
  if ok and res then
    for _, o in ipairs(res.options or {}) do
      if o.status == "ok" and o.changes and o.changes[slot] ~= nil then v = Ev.Score(ctx, o) or false; break end
    end
  end
  c.verdict[key] = v
  return v or nil
end

function WI.Forget() WI.cache = nil end
