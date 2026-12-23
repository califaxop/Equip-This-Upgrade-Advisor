-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "6.0.5", {
    "We've fixed crafted items (the ones that say \"Made by\") not being read at all: Model Breakdown said they were \"still loading\" forever, and comparisons for their slots and their set bonuses (Ironfeather Armor...) left them out. Their item links carry who made them, which Equip This! didn't expect. Items with no stats on them (a totem, libram or idol, or a trinket with only a Use: or Equip: effect) are now read as having no stats too, and if an item really is still loading, the Overview says which slot it's in.",
    "We've moved your hit cap line to the top of Model Breakdown's Overview (Your numbers, open by default), so the green \"Hit capped\" note, or how much hit you still need, is the first thing you see. It was under Your character, which starts closed.",
  } },
  { "6.0.4", {
    "We've matched the melee hit cap to Forever's own character sheet too: 8% hit means your attacks never miss a raid boss (it was 9%). Melee hit's worth in your stat weights and the hit lines on tooltips now follow it, for melee classes, hunters and tanks. New: Model Breakdown's Overview and Stat Weights now say in green when you're hit capped (8% melee, 17% spells against a raid boss), so you know more hit does nothing.",
  } },
})
