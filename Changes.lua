-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.7.1", {
    "We've added your hit cap: on items that change your hit, the tooltip says how much more hit you need so your melee, ranged or spell attacks stop missing and what the item changes (for example \"You need 3% more hit for the melee hit cap (9%); 1.5% with this item\"), or that its hit would be wasted. Model Breakdown's Overview and Stat Weights say it too. Against a raid boss the cap is 9% for melee and ranged, dual wielders included, and 16% for spells. Healers don't get the line: heals can't miss.",
    "We've made every way Forever's items word hit count: spell hit (\"chance to hit with spells\", \"Spell Hit chance\"), ranged hit (\"with ranged weapons\"), off-hand hit, \"all spells and attacks\", and the same on use effects, procs and set bonuses. Before, items with these lines showed them as \"Not counted\" and their hit wasn't valued.",
    "We've made enchants count on both sides, on a line of their own: \"Enchanted: Stamina +10 (the same as yours)\"; an item with its own enchant is judged as it is and says what it's worth (\"Enchanted: Stamina +5 and Armor +40 (worth +0.2% of this; you have none there)\"), or, when yours differs, gives the verdict with yours too (\"With your Stamina +10 instead: Upgrade +2.0%\"). An enchant's hit (a +3% Hit scope, a +1% Hit head or leg enchant) moves the hit cap line too. Enchants that aren't plain stats (procs like Crusader, runes) say they aren't counted.",
    "We've renamed \"About the same\" to \"Sidegrade\", now with its %, and lowered it from 1% to 0.5% either way: an item 0.5% better or worse for your build is an Upgrade or Downgrade. Numbers an item moves by 0.5% or more now show too.",
  } },
  { "5.7.0", {
    "We've switched Raid at 60 to WoW: Forever's own raids: The Barrow Deeps, Hyjal Summit and Onyxia's Lair. How much of what hits you is magic, its schools and how hard the bosses swing are now measured on Forever's own Warcraft Logs from recent public raid kills. If you had a Classic raid picked, pick one of these.",
    "We've rebuilt the default rotations (used until Equip This! learns yours) from those Forever raid kills for all 27 specs, healers included.",
    "We've added \"Your build next to other raiders'\" to Model Breakdown's Overview: the talents at least half of your spec's raiders take that you don't (or take fewer ranks of), and the enchant most of them use in each slot. It's for you to judge: it changes no number.",
    "We've fixed spells that hit harder on Forever than Blizzard's spell data says (a hunter's Serpent Sting, an Enhancement shaman's Lightning Bolt) being counted as cast far more often than players cast them, which made spell damage look worth much more for those specs.",
    "We've shown how much of your spec's healing is overhealing in Forever's raids (Model Breakdown and the tooltips' assumptions). All of your healing still counts, so no verdict changes.",
    "We've measured how often the Highborne Research Tablet's Arcane damage goes off on Forever's raid logs (about 6.6 times a minute for melee and ranged), instead of assuming once a minute.",
  } },
})
