-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.5.0", {
    "We've added Model Breakdown to your character panel (its own tab at the side): how Equip This! sees your character, section by section: Overview, DPS, Healing, Survivability, Stat Weights, Recommended Stats, What-If and Methodology.",
    "We've shown every number apart with where it comes from (measured, learned from your fights, Blizzard's data, inferred or assumed), and each ability's damage, healing and mana worked out step by step.",
    "We've added What-If: try more or less of any stat, or gear you don't wear (drop or shift-click an item, or pick one from your bags), in up to 8 scenarios per character, and see why the numbers change. Nothing of your real character changes.",
    "We've added Recommended Stats, the stats that raise your build's score the most, and put your build's weighing slider on the Overview.",
    "We've added Methodology: the formulas behind each number, how an item's verdict is reached, any item taken apart step by step (and sent to What-If), and the assumptions in use.",
  } },
  { "5.4.4", {
    "We've fixed the addon's description at the top of the settings window running under the search box when several of our addons are installed: it now stops short of it, in a smaller font on two lines when it's long.",
  } },
})
