-- 6.0 M4: Insights (profiles, the model next to your fights, you next to Warcraft Logs, one
-- confidence, model health) and what Model Breakdown, /eqn model and the tooltip show of them.
MOCK.Reset()
local ns = LoadAddon()
for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
MOCK.Fire("ADDON_LOADED", "EquipThisNext"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
local Ev, FR, S, DB, I = ns.Evaluator, ns.FightRecorder, ns.SpellModel, ns.Database, ns.Insights
local function context() return Ev.Context(DB.Copy(ns.profile), { targetOffset = 0, maxLevel = 60, rotation = ns.db.rotation }) end
ns.db = { learn = true }
local ctx = context()
local key = Ev.RotationKey(ctx.profile)
local by = {}
for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p end
local lbPer = S.PerCast(ctx.spells["Lightning Bolt"], ctx.state, ctx)
local ssPer = by["Stormstrike"].dps / by["Stormstrike"].rate
local function play(ss, lb, lbMult, totem)
  local active = 30 * 0.8
  return { Attack = by["auto attack"].dps * active, Stormstrike = ss * ssPer * active, ["Lightning Bolt"] = lb * lbPer * active * (lbMult or 1),
    ["Windfury Totem"] = totem }
end
local function casts(ss, lb) return { Stormstrike = ss * 24, ["Lightning Bolt"] = lb * 24, ["Windfury Totem"] = 0.5 } end
local function fights(n, enemies, lbMult)
  for _ = 1, n do FR.Add(ctx, key, play(0.1, 0.05, lbMult, 400), {}, 30, enemies or 1, casts(0.1, 0.05), "high") end
end

T.Test("6.0 M4: profiles: nothing yet, then single target learned and judged on; packs shown apart, never mixed in", function()
  ns.db = { learn = true }
  local pr = I.Profiles(context())
  T.Eq(#pr.list, 3); T.Eq(pr.list[1].name, "single"); T.Eq(pr.list[1].fights, 0)
  T.Ok(pr.list[1].gear and not pr.list[2].gear and not pr.list[3].gear, "gear: single target only")
  T.Ok(pr.gear.source ~= "yours" and pr.gear.why:find("0 of the 10", 1, true), pr.gear.why)
  fights(10, 1, 2)
  fights(3, 3, 1)
  local c = context()
  pr = I.Profiles(c)
  T.Eq(pr.gear.source, "yours")
  local single, small, large = pr.list[1], pr.list[2], pr.list[3]
  T.Eq(single.fights, 10); T.Ok(single.ready); T.Near(single.seconds, 30, 1e-9); T.Near(single.enemies, 1, 1e-9)
  T.Near(single.modelDps, c.base.dps, 1e-6, "single: the model gear is judged with")
  T.Eq(small.fights, 3); T.Ok(small.ready and small.modelDps and small.modelDps > 0); T.Near(small.enemies, 3, 1e-9)
  T.Ok(math.abs(small.modelDps - single.modelDps) > 1, "its own rotation (Lightning Bolt hit half as hard there)")
  T.Eq(large.fights, 0); T.Ok(not large.ready and not large.modelDps)
  -- (test20) the share of the fights you were attacking, for the model's number over the whole fight
  T.Ok(small.attacking and small.attacking > 0 and small.attacking <= 1, "attacking share")
  T.Ok(single.seenDps > 0, "the DPS seen in your fights")
  -- nothing in the context changed working out the packs
  local dps, rot = c.base.dps, c.rotation
  I.Profiles(c); I.Abilities(c, "small")
  T.Eq(c.base.dps, dps); T.Eq(c.rotation, rot)
end)

T.Test("6.0 M4: abilities: the model next to your fights (share, casts a minute, damage a cast vs Blizzard's data)", function()
  local c = context()
  local ab = I.Abilities(c, "single")
  local row = {}
  for _, r in ipairs(ab.rows) do row[r.name] = r end
  local lb = row["Lightning Bolt"]
  T.Ok(lb.model and lb.seen)
  T.Near(lb.seen.perCast, lbPer * 2, 1e-6, "seen: twice Blizzard's data")
  T.Near(lb.model.basePerCast, lbPer, 1e-6, "Blizzard's data")
  T.Near(lb.model.perCast, lbPer * 2, 1e-6, "the model uses what your fights show")
  T.Near(lb.seen.perMin, 0.05 * 60 * 0.8, 1e-9, "casts a minute of fighting")
  T.Ok(row["auto attack"] and row["auto attack"].seen, "the meter's Attack is auto attack")
  -- (6.0.2) each row's damage a second in your fights: share x all their damage over all their time
  local tot = ns.FightRecorder.Totals(ns.FightRecorder.Spec(ns.db, ns.Evaluator.RotationKey(c.profile)).profiles.single)
  T.Near(row["auto attack"].seen.dps, row["auto attack"].seen.share * tot.dps, 1e-6, "auto attack's damage a second")
  local sum = 0
  for _, r in ipairs(ab.rows) do sum = sum + (r.seen and r.seen.dps or 0) end
  T.Ok(sum <= tot.dps + 1e-6 and sum > tot.dps * 0.95, "the rows add up to your fights' damage a second (less rows under 0.5%)")
  -- (6.0.2) the model's swings a minute of fighting and damage a swing, for the row the meter can't count
  local aa, autoPart = row["auto attack"].model
  for _, p in ipairs(c.base.dpsInfo.parts) do if p.name == "auto attack" then autoPart = p end end
  local P = ns.FightRecorder.Spec(ns.db, ns.Evaluator.RotationKey(c.profile)).profiles.single
  T.Eq(aa.unit, "swing")
  T.Near(aa.unitPerMin, autoPart.calc.perMin * math.min(1, P.active / P.duration), 1e-9, "a minute of fighting")
  T.Near(aa.unitDamage, autoPart.calc.perHit, 1e-9)
  local wt = row["Windfury Totem"]
  T.Ok(wt and wt.model and wt.seen and not wt.notModelled, "Windfury Totem: its own part (6.0), not Windfury Weapon")
  T.Near(wt.model.share, wt.seen.share, 0.02, "its share as in your fights")
  T.Eq(row["Attack"], nil)
  local small = I.Abilities(c, "small")
  T.Ok(#small.rows > 0 and not small.notReady)
  T.Ok(I.Abilities(c, "large").notReady)
  -- under 3 fights: what you did shows, the model's numbers don't (test15)
  FR.Add(c, key, play(0.1, 0.05, 1), {}, 30, 5, casts(0.1, 0.05), "high")
  local large = I.Abilities(c, "large")
  T.Ok(large.notReady and #large.rows > 0, "seen from the first fight")
  for _, r in ipairs(large.rows) do T.Ok(r.seen and not r.model and not r.notModelled, r.name) end
  -- (test20) named as the single-target model names them: the meter's "Attack" is auto attack, once
  local lrow = {}
  for _, r in ipairs(large.rows) do T.Eq(lrow[r.name], nil, "one row: " .. r.name); lrow[r.name] = r end
  T.Ok(lrow["auto attack"] and not lrow["Attack"], "auto attack, not the meter's Attack")
end)

T.Test("6.0 M4: you next to Warcraft Logs: few fights, a different setting, missing, similar, more, a possible opportunity; never a mistake", function()
  local c = context()
  local vs = I.VsReference(c)
  T.Ok(not vs.none and vs.players > 0)
  local function verdicts(v) local o = {} for _, r in ipairs(v.rows) do o[r.name] = r.verdict end return o end
  local v = verdicts(vs)
  T.Eq(v["Fire Nova"] ~= nil and v["Fire Nova"] or "missing", "missing")
  if c.state.level < 60 then T.Eq(v["Lightning Bolt"], "context", "under 60: raiders are 60 on bosses") end
  -- at 60: 2.4 a minute vs raiders' 3.29 over these 13 fights' casts is within your own counts' noise
  local at60 = setmetatable({ state = setmetatable({ level = 60 }, { __index = c.state }) }, { __index = c })
  T.Eq(verdicts(I.VsReference(at60))["Lightning Bolt"], "similar", "a 27% difference, ~10 casts: not meaningful")
  -- 20 fights at 1.44 a minute: clearly less, and it's 16% of raiders' damage
  ns.db = { learn = true }
  for _ = 1, 20 do FR.Add(c, key, play(0.1, 0.03), {}, 30, 1, casts(0.1, 0.03), "high") end
  local v60 = verdicts(I.VsReference(at60))
  T.Eq(v60["Lightning Bolt"], "less", "possible opportunity")
  T.Ok(I.VERDICT_TEXT.less:find("possible", 1, true) and not I.VERDICT_TEXT.less:find("mistake"))
  -- too few fights: not judged
  ns.db = { learn = true }
  fights(2)
  T.Eq(verdicts(I.VsReference(at60))["Lightning Bolt"], "few")
  for _, t in pairs(I.VERDICT_TEXT) do T.Ok(not t:lower():find("wrong") and not t:lower():find("mistake"), t) end
end)

T.Test("6.0 M4: one confidence: where the rotation comes from, how many fights, what's missing; an item adds close calls and uncounted effects", function()
  ns.db = { learn = true }
  local c = context()
  T.Eq(c.rotation.source, "logs")
  local conf = I.Confidence(c)
  T.Eq(conf.level, "medium", "Warcraft Logs until yours is learned")
  fights(10, 1, 1)
  c = context()
  conf = I.Confidence(c)
  T.Eq(conf.factors[1].what, "Source"); T.Eq(conf.factors[1].level, "high")
  T.Ok(conf.level ~= "low", conf.level)
  local sick = setmetatable({ resSick = true }, { __index = c })
  T.Eq(I.Confidence(sick).level, "low")
  local lvl, why = I.ForComparison(c, {}, 0.1)
  T.Ok(lvl ~= "high" and table.concat(why, ";"):find("close call"), "close call")
  lvl = I.ForComparison(c, { "the item has effects not counted yet" }, 5)
  T.Eq(lvl, "low")
  T.Eq(c.confidence.level, I.Confidence(c).level, "kept on the context")
end)

T.Test("6.0 M4: model health: each part read, learned or missing, and the confidence", function()
  local list, c = I.Health(context())
  local what = {}
  for _, h in ipairs(list) do what[h.what] = h; T.Ok(h.state == "ok" or h.state == "warn" or h.state == "missing", h.what) end
  for _, k in ipairs({ "Character", "Talents", "Equipment", "Your fights", "Warcraft Logs", "Judged with", "Confidence" }) do T.Ok(what[k], k) end
  T.Ok(what["Your fights"].text:find("single target", 1, true))
  T.Ok(c and c.level)
end)

T.Test("6.0 M4: /eqn model says how sure, and why not more", function()
  ns.db = { learn = true }
  ns.evalContext = nil
  PRINTS = {}; SlashCmdList.EQUIPTHISNEXT("model")
  local out = table.concat(PRINTS, "\n")
  T.Ok(out:find("confidence: medium (source: Warcraft Logs", 1, true), out)
  T.Ok(out:find("reference: forever.warcraftlogs.com, raid kills " .. (ns.Reference.Span("raids") or "") .. " pulled " .. ns.Reference.PULLED, 1, true), "6.0 M5: the reference's date")
end)
