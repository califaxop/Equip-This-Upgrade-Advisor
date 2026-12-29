-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "6.0.7", {
    "We've fixed characters with the same first name sharing their presets and What-If scenarios: WoW: Forever names have a surname, and Equip This! now keeps them by full name. Presets go to the character whose class they're for (a Shaman's to the Shaman, not to a Warrior of the same name); What-Ifs, your raid choice and the welcome carry over.",
  } },
  { "6.0.6", {
    "We've made Equip This! ready for WoW: Forever 1.60.2 (on the test realm now): it lists both 1.60.1 and 1.60.2, so it won't show as out of date when 1.60.2 arrives. We checked what it uses against 1.60.2's code and nothing it needs changes.",
  } },
})
