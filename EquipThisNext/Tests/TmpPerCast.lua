MOCK.Reset()
local ns = LoadAddon()
local Ev = ns.Evaluator
T.Test("tmp per-cast", function()
  for class, trees in pairs(FOREVER_SPECS) do for _, tree in ipairs(trees) do
    local p = MakeClassProfile(ns, class, tree)
    local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60 })
    local logs = Ev.LogsFor(ctx)
    local anchor = ctx.ranged and "auto shot" or (ctx.melee and "auto attack" or nil)
    local parts = {}
    for _, q in ipairs(ctx.base.dpsInfo and ctx.base.dpsInfo.parts or {}) do parts[q.name] = q end
    local shareA = 0
    for _, a in ipairs(logs and logs.damage or {}) do if a.name == anchor then shareA = a.share end end
    if anchor and shareA > 0 and parts[anchor] then
      local unit = parts[anchor].dps * 100 / shareA
      for _, a in ipairs(logs.damage) do
        local sp = ctx.spells[a.name]
        if sp and a.cpm and sp.kind ~= "heal" then
          local per = ns.SpellModel.PerCast(sp, ctx.state, ctx)
          local logged = a.share * unit / (a.cpm * 100 / 60)
          OUT(string.format("  %-8s %-13s %-18s model %6.0f logged %6.0f x%.2f", class, tree, a.name, per, logged, logged / per))
        end
      end
    end
  end end
end)
