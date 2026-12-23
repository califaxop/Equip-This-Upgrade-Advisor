-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "6.0.3", {
    "We've matched the spell hit cap to Forever's own character sheet: 17% spell hit means your spells never miss a raid boss (it was 16%, from Classic's rule that 1% of spells always miss, which Forever's sheet doesn't have), and 4% an enemy of your level. Casters' hit on tooltips, the hit cap in Model Breakdown, and spell hit's worth in your stat weights now follow it.",
  } },
  { "6.0.2", {
    "We've tidied up Model Breakdown's Your fights table: Model and Learned (each ability's share of the model's damage and of your fights'), DPS (its damage a second in your fights, Auto Attack and Windfury included) and Dmg/cast. Dmg/cast now shows only for what you cast: totems no longer show all they did between drops as one cast (Windfury Totem's 1,092).",
    "We've fixed Enhancement shamans' and warriors' Auto Attack reading low next to your fights (23% for 29% seen): a character sheet read just after a fight, with Flurry still on you, already had Flurry's attack speed in it, and the model added Flurry again, so the time you spent auto-attacking was underestimated. Flurry now counts once. Fights learned before this catch up as new ones come in.",
    "We've fixed Windfury's row in Model Breakdown's Your fights showing 0.1 casts a minute and tens of thousands of damage a cast: putting the imbue on your weapon was counted as a cast. A weapon imbue's row now shows its share of your damage only, as Auto Attack does.",
  } },
})
