-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.7.0", {
    "We've switched Raid at 60 to WoW: Forever's own raids: The Barrow Deeps, Hyjal Summit and Onyxia's Lair. How much of what hits you is magic, its schools and how hard the bosses swing are now measured on Forever's own Warcraft Logs from recent public raid kills. If you had a Classic raid picked, pick one of these.",
    "We've rebuilt the default rotations (used until Equip This! learns yours) from those Forever raid kills for all 27 specs, healers included.",
    "We've added \"Your build next to other raiders'\" to Model Breakdown's Overview: the talents at least half of your spec's raiders take that you don't (or take fewer ranks of), and the enchant most of them use in each slot. It's for you to judge: it changes no number.",
    "We've fixed spells that hit harder on Forever than Blizzard's spell data says (a hunter's Serpent Sting, an Enhancement shaman's Lightning Bolt) being counted as cast far more often than players cast them, which made spell damage look worth much more for those specs.",
    "We've shown how much of your spec's healing is overhealing in Forever's raids (Model Breakdown and the tooltips' assumptions). All of your healing still counts, so no verdict changes.",
    "We've measured how often the Highborne Research Tablet's Arcane damage goes off on Forever's raid logs (about 6.6 times a minute for melee and ranged), instead of assuming once a minute.",
  } },
  { "5.6.1", {
    "We've fixed items that go in your weapon slot but have no weapon damage (like the Torch of Retribution quest item) being judged as if you kept your current weapon's damage: they now count as no weapon, so they show as the big downgrade they are.",
  } },
})
