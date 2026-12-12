-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.4.3", {
    "We've called Blizzard's damage meter, tables and character sheet Blizzard's in the settings and chat, rather than \"the game's\".",
  } },
  { "5.4.2", {
    "We've refreshed spell and item data from Blizzard's latest tables: Seal and Judgement of Fury's new damage, Holy Shock's new healing and Righteous Fury's new threat now count.",
  } },
})
