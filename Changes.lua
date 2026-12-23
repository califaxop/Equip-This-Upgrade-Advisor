-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "6.0.4", {
    "We've matched the melee hit cap to Forever's own character sheet too: 8% hit means your attacks never miss a raid boss (it was 9%). Melee hit's worth in your stat weights and the hit lines on tooltips now follow it, for melee classes, hunters and tanks. New: Model Breakdown's Overview and Stat Weights now say in green when you're hit capped (8% melee, 17% spells against a raid boss), so you know more hit does nothing.",
  } },
  { "6.0.3", {
    "We've matched the spell hit cap to Forever's own character sheet: 17% spell hit means your spells never miss a raid boss (it was 16%, from Classic's rule that 1% of spells always miss, which Forever's sheet doesn't have), and 4% an enemy of your level. Casters' hit on tooltips, the hit cap in Model Breakdown, and spell hit's worth in your stat weights now follow it.",
  } },
})
