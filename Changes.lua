-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.4.0", {
    "We've made block value count at the level cap: survivability now weighs it against how hard the bosses of your raid hit, not a small enemy's swing, so shields and block value gear are scored fairly for tanks.",
    "We've made the raid you pick (Settings: Raid at 60) count the right resistance: fire in Molten Core and Blackwing Lair, nature in Ahn'Qiraj. Until you pick one, every resistance counts the same.",
  } },
  { "5.3.6", {
    "We've added a Changelogs tab to the settings window (the note icon at the end of the icon row): the latest changes to each of our addons you have installed.",
  } },
})
