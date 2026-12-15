-- What's new (the Changelogs tab in the settings window, Suite.lua): the latest versions, newest
-- first, in players' words ("We've fixed...", "We've added..."). Updated with each release.
local _, ns = ...
ns.Suite.Changes("Equip This!", {
  { "5.7.1", {
    "We've made the tooltip answer first: one line with the verdict and what it's against (\"Downgrade -1.0% vs [Royal Decorated Armor]\"), then one line for each number your build counts with the 2 stats that move it most (\"EHP -7.9% (-26 Stamina, -56 Armor)\"). Hold Shift for the rest: numbers your build doesn't count (HPS for a damage dealer), your damage/survival mix and the enchant lines.",
    "We've added your hit cap: on items that change your hit, the tooltip says how much more hit you need so your melee, ranged or spell attacks stop missing and what the item changes (for example \"You need 3% more hit for the melee hit cap (9%); 1.5% with this item\"), or that its hit would be wasted. Model Breakdown's Overview and Stat Weights say it too. Against a raid boss the cap is 9% for melee and ranged, dual wielders included, and 16% for spells. Healers don't get the line: heals can't miss.",
    "We've made every way Forever's items word hit count: spell hit (\"chance to hit with spells\", \"Spell Hit chance\"), ranged hit (\"with ranged weapons\"), off-hand hit, \"all spells and attacks\", and the same on use effects, procs and set bonuses. Before, items with these lines showed them as \"Not counted\" and their hit wasn't valued.",
    "We've made enchants count, with a line of their own on Shift whenever one is in the picture, saying what it adds for your build: \"Enchanted with [Stamina +5 and Armor +40]: +0.2% for your build\", and when yours is different, \"If enchanted with [Stamina +10] (yours) instead: +0.6% for your build\". An item is judged with its own enchant, and an enchant's hit (a +3% Hit scope, a +1% Hit head or leg enchant) moves the hit cap line too. Enchants that aren't plain stats (procs like Crusader, runes) say they aren't counted.",
    "We've renamed \"About the same\" to \"Sidegrade\", now with its %, and lowered it from 1% to 0.2% either way: an item 0.2% better or worse for your build is an Upgrade or Downgrade. Numbers an item moves by 0.2% or more now show too.",
    "We've fixed fights against a pack being learned as single-target fights: Blizzard's damage meter could count several enemies as one, so area spells (an Enhancement shaman's Fire Nova and Magma Totem) looked like part of your single-target rotation. Enemies are now also counted from nameplates (keep enemy nameplates on), your rotation is learned again from your next 10 single-target fights, and /eqn model lists each fight's count.",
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
