-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.6.0", {
    "We've added build presets you can link to sets in Blizzard's Equipment Manager: click the gear icon on a set, then \"Equip This! build\", and pick a preset in the small Build Presets window. Putting that set on switches Equip This! to it, so a tank set is judged for tanking and a healing set for healing.",
    "We've added a Build Presets window, like Proc This!'s list: \"+ New preset\", \"Edit\" (name, spec, build, weighing, tanking) and \"Delete\". Open it from a set's gear icon, or from Settings, Your Build, \"Manage presets...\".",
    "We've fixed a spec picked in the settings carrying over to characters of other classes: there it now counts as Auto.",
  } },
  { "5.5.0", {
    "We've added Model Breakdown to your character panel (its own tab at the side): how Equip This! sees your character, section by section: Overview, DPS, Healing, Survivability, Stat Weights, Recommended Stats, What-If and Methodology.",
    "We've shown where every number comes from, and how each ability's damage, healing and mana is worked out, in plain words.",
    "We've added What-If: try more or less of any stat, or gear you don't wear (drop or shift-click an item, or pick one from your bags), in up to 8 scenarios per character, and see why the numbers change. Nothing of your real character changes.",
    "We've added Recommended Stats, the stats that raise your build's score the most, and put your build's weighing slider on the Overview.",
    "We've added Methodology: the formulas behind each number, how an item's verdict is reached, any item taken apart step by step (and sent to What-If), and the assumptions in use.",
  } },
})
