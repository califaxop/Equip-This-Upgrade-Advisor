-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.6.1", {
    "We've fixed items that go in your weapon slot but have no weapon damage (like the Torch of Retribution quest item) being judged as if you kept your current weapon's damage: they now count as no weapon, so they show as the big downgrade they are.",
  } },
  { "5.6.0", {
    "We've added build presets you can link to sets in Blizzard's Equipment Manager: click the gear icon on a set, then \"Equip This! build\", and pick a preset in the small Build Presets window. Putting that set on switches Equip This! to it, so a tank set is judged for tanking and a healing set for healing.",
    "We've added a Build Presets window, like Proc This!'s list: \"+ New preset\", \"Edit\" (name, spec, build, weighing, tanking) and \"Delete\". Open it from a set's gear icon, or from Settings, Your Build, \"Manage presets...\".",
    "We've fixed a spec picked in the settings carrying over to characters of other classes: there it now counts as Auto.",
  } },
})
