-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "6.0.6", {
    "We've made Equip This! ready for WoW: Forever 1.60.2 (on the test realm now): it lists both 1.60.1 and 1.60.2, so it won't show as out of date when 1.60.2 arrives. We checked what it uses against 1.60.2's code and nothing it needs changes.",
  } },
  { "6.0.5", {
    "We've fixed crafted items (the ones that say \"Made by\") not being read at all: Model Breakdown said they were \"still loading\" forever, and comparisons for their slots and their set bonuses (Ironfeather Armor...) left them out. Their item links carry who made them, which Equip This! didn't expect. Items with no stats on them (a totem, libram or idol, or a trinket with only a Use: or Equip: effect) are now read as having no stats too, and if an item really is still loading, the Overview says which slot it's in.",
    "We've moved your hit cap line to the top of Model Breakdown's Overview (Your numbers, open by default), so the green \"Hit capped\" note, or how much hit you still need, is the first thing you see. It was under Your character, which starts closed.",
  } },
})
