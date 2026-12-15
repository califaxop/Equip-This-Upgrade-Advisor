-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- ModelInputs (6.0 M2): picks each input the evaluation uses from the three layers, in a fixed
-- order (personal first, then reference, then a default), and keeps a trail of what it tried, so
-- /eqt model and Model Breakdown can say where a number came from and why.
-- Results are exactly what Evaluator.Rotation gave before 6.0 (Tests/GoldenTests.lua).
local _, ns = ...; ns = ns.Engine
local MIn = ns.Module("ModelInputs")

-- rotation, trail. trail = { chosen = layer, why = text, tried = { { layer, found, note } ... } }
-- layer: "personal" | "reference" | "default"
function MIn.Rotation(ctx, settings)
  local Ev, P, Ref = ns.Evaluator, ns.Personal, ns.Reference
  local key = Ev.RotationKey(ctx.profile)
  local tried = {}
  local function trail(layer, why) return { chosen = layer, why = why, tried = tried } end

  local r = P.Rotation(settings, key)
  tried[#tried + 1] = { layer = "personal", found = r ~= nil, note = r and (r.auto and "learned from your fights" or "your /eqt measure") or "nothing saved for " .. key }
  if r then return r, trail("personal", r.auto and "learned from your own fights" or "your own measurement") end

  local last = P.LastMeasurement(settings, key, ctx.state.level)
  tried[#tried + 1] = { layer = "personal", found = last ~= nil, note = last and "your last /eqt measure" or "no measurement for this spec" }
  if last then return Ev.LearnRotation(ctx, last), trail("personal", "your last measurement") end

  local class = ctx.profile.identity and ctx.profile.identity.class
  local tree = ctx.profile.talents and ctx.profile.talents.primaryTree
  local logs, borrowed = Ref.Rotation(class, tree, Ev.SpecKind)
  tried[#tried + 1] = { layer = "reference", found = logs ~= nil,
    note = logs and (borrowed and ("borrowed from " .. borrowed) or "your spec's logged raid kills") or "no logged spec for your class" }
  if logs then
    local r2 = Ev.RotationFromLogs(ctx, logs)
    r2.borrowed = borrowed
    return r2, trail("reference", "Warcraft Logs, until Equip This! has learned yours")
  end

  local out = { rates = {}, strikes = {}, source = "assumed" }
  local S = ns.SpellModel
  if ctx.healer then out.rates = S.DefaultRotation(ctx.state, ctx, ctx.spells, "heal")
  elseif not ctx.melee then out.rates = S.DefaultRotation(ctx.state, ctx, ctx.spells, "damage")
  else
    out.source = next(ctx.spells or {}) and "none" or "assumed"
  end
  tried[#tried + 1] = { layer = "default", found = true, note = out.source == "none" and "spells not counted" or "a default rotation" }
  return out, trail("default", out.source == "none" and "nothing known yet: spells aren't counted" or "a default")
end

-- the trail in one line, for /eqt model: "your saved rotation: none > last /eqt measure: none >
-- Warcraft Logs: your spec's logged raid kills (used)"
MIn.LAYER_NAMES = { personal = "yours", reference = "Warcraft Logs", default = "default" }
function MIn.TrailText(trail)
  if not trail then return nil end
  local parts = {}
  for i, t in ipairs(trail.tried or {}) do
    local used = i == #trail.tried
    parts[#parts + 1] = string.format("%s: %s%s", MIn.LAYER_NAMES[t.layer] or t.layer, t.note, used and " (used)" or "")
  end
  return table.concat(parts, " > ")
end
