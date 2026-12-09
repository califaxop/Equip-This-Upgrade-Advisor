-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.4.1", {
    "We've refreshed spell and item data from the game's latest tables: Seal and Judgement of Fury's new damage, Holy Shock's new healing and Righteous Fury's new threat now count.",
  } },
  { "5.4.0", {
    "We've made block value count properly: survivability weighs it against how hard your enemies really hit (your raid's bosses at the level cap; elites while you tank on the way up), and for warriors it raises Shield Slam's damage and threat once Equip This! has learned you use it.",
    "We've made tank stats count the way Forever works them: Expertise (it takes off a boss's dodge, then its parry, and tanks facing a boss can be parried), Bear, Dire Bear and Moonkin Form's armor bonus on your items, and Thick Hide's armor from Defense. Parry on gear no longer counts for characters who can't parry.",
    "We've made the raid you pick (Settings: Raid at 60) count the right resistance: fire in Molten Core and Blackwing Lair, nature in Ahn'Qiraj. Until you pick one, every resistance counts the same.",
  } },
  { "5.3.6", {
    "We've added a Changelogs tab to the settings window (the note icon at the end of the icon row): the latest changes to each of our addons you have installed.",
  } },
})
