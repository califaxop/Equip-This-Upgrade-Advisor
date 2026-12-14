-- (bundled from EquipThisNext: edit it there and run tools/next/bundle.py)
-- Procs a minute measured on Warcraft Logs for items whose rate the game keeps on its server (their
-- client tables say 100% per hit). Source: Classic Era 40-player raids (MC, BWL, AQ40, Naxxramas),
-- recent public fights, Nov 2026: procs per minute of fight for players wearing the item (the same
-- measurement the released Equip This! 4.4.0 uses). From 5.7.0 also WoW: Forever's own items, from
-- its raid kills on forever.warcraftlogs.com (Barrow Deeps, Hyjal Summit, Onyxia; Dec 2026).
local _, ns = ...; ns = ns.Engine
ns.MEASURED_PPM = {
  [13040] = 2.26,   -- Heartseeking Crossbow
  [19287] = 3.25,   -- Darkmoon Card: Heroism
  [19289] = 2.24,   -- Darkmoon Card: Maelstrom
  [23221] = 3.27,   -- Misplaced Servo Arm
  [260205] = 6.56,  -- Highborne Research Tablet (Forever: 34 melee and ranged wearers)
}
