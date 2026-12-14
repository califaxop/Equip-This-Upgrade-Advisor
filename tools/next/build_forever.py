"""Builds Equip This!'s WoW: Forever raid data from Warcraft Logs (forever.warcraftlogs.com, 5.7.0).

Input: the pulled kills (fights.json: per kill, every player's damage done, casts, healing and
damage taken per ability, and their spec, stats, gear, enchants and talents) and a folder of
Forever's client tables (wago.tools csv: TraitNode, TraitNodeEntry, TraitDefinition,
TraitNodeXTraitNodeEntry, SpellName, SkillLineAbility).

Writes:
  RaidData.lua                     each raid's damage mix (how much is magic, which schools; tanks
                                   and everyone else) and its bosses' raw melee swing
  EquipThisNext/Data/Builds.lua    each spec's common talent picks and enchants
  (and, through build_rotations.py, EquipThisNext/Data/Rotations.lua: each spec's rotation)
Only averages are written: no player, guild or report names.

  python tools/next/build_forever.py <fights.json> <csv folder>
"""
import collections, csv, json, os, statistics, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)

RAID_KEY = {"Barrow Deeps": "bd", "Hyjal Summit": "hyjal", "Onyxia": "ony"}
RAID_NAME = {"bd": "The Barrow Deeps", "hyjal": "Hyjal Summit", "ony": "Onyxia's Lair"}
RAID_ORDER = ["bd", "hyjal", "ony"]
BITS = [(2, "RES_HOLY"), (4, "RES_FIRE"), (8, "RES_NATURE"), (16, "RES_FROST"), (32, "RES_SHADOW"), (64, "RES_ARCANE")]
# damage players do to themselves or that no gear can change
SELF = {"Life Tap", "Hellfire Effect", "Hellfire", "Sacrifice", "Dark Pact", "Sapper Charge", "Goblin Sapper Charge",
        "The Fumigator", "Demonic Rune", "Bloodrage", "Fel Energy", "Falling", "Lava", "Drowning", "Huge Bomb", "Large Bomb", "Bomb"}
TREE = {"Feral": "Feral Combat", "BeastMastery": "Beast Mastery", "Guardian": "Feral Combat", "Warden": "Feral Combat"}
MIN_PLAYERS = 5


def school(t):
    if t in (None, 0, 1):
        return "PHYS"
    for b, n in BITS:
        if t & b:
            return n
    return "PHYS"


def spec_key(p):
    icon = p.get("icon") or ""
    if "-" not in icon:
        return None
    cls, spec = icon.split("-", 1)
    return "%s:%s" % (cls.upper(), TREE.get(spec, spec))


def raid_of(f):
    for k, v in RAID_KEY.items():
        if (f.get("raid") or "").startswith(k):
            return v
    return None


# ---------------------------------------------------------------------------------------------
# 1. Raid damage mixes and boss swings
# ---------------------------------------------------------------------------------------------
def raids(fights):
    per = {r: {"tank": [], "other": [], "swing": [], "kills": 0, "bosses": set()} for r in RAID_ORDER}
    for key, f in fights.items():
        r = f and raid_of(f)
        if not r:
            continue
        R = per[r]
        R["kills"] += 1
        R["bosses"].add(f["boss"])
        tanks = set(f.get("tanks") or [])
        acc = {"tank": collections.Counter(), "other": collections.Counter()}
        swings = []
        for e in f.get("taken") or []:
            if e.get("type") in ("Pet", "NPC"):
                continue
            role = "tank" if e["id"] in tanks else "other"
            for a in e["abilities"]:
                if a["name"] in SELF:
                    continue
                raw = (a.get("total") or 0) + (a.get("reduced") or 0) + (a.get("blocked") or 0) + (a.get("absorbed") or 0)
                s = school(a.get("type"))
                hits, uses = a.get("hits") or 0, a.get("uses") or 0
                # a tank's dodged, parried and missed swings never show as damage: counted back in at
                # the size of the ones that landed (the gear that avoids them is what EHP weighs)
                if role == "tank" and s == "PHYS" and hits > 0 and uses > hits:
                    raw = raw * uses / hits
                acc[role][s] += raw
                if role == "tank" and a["name"] == "Melee" and hits >= 10:
                    swings.append(((a.get("total") or 0) + (a.get("reduced") or 0) + (a.get("blocked") or 0) + (a.get("absorbed") or 0)) / hits)
        for role in ("tank", "other"):
            if sum(acc[role].values()) > 0:
                R[role].append((f["boss"], acc[role]))
        if swings:
            R["swing"].append(max(swings))
    out = {}
    for r in RAID_ORDER:
        R = per[r]
        if R["kills"] == 0:
            continue
        o = {"name": RAID_NAME[r], "kills": R["kills"], "bosses": len(R["bosses"])}
        for role in ("tank", "other"):
            # each boss weighs the same (a long fight doesn't swamp the mix); within a boss, its kills pooled
            byboss = collections.defaultdict(collections.Counter)
            for boss, c in R[role]:
                byboss[boss].update(c)
            shares = []
            for boss, c in byboss.items():
                T = sum(c.values())
                shares.append({k: v / T for k, v in c.items()})
            if not shares:
                continue
            avg = collections.Counter()
            for s in shares:
                for k, v in s.items():
                    avg[k] += v / len(shares)
            magic = 1 - avg["PHYS"]
            o[role] = round(magic, 2)
            o[role + "Schools"] = {k: round(v / magic, 2) for k, v in sorted(avg.items(), key=lambda kv: -kv[1])
                                   if k != "PHYS" and magic > 0 and v / magic >= 0.005}
        if R["swing"]:
            o["swing"] = int(statistics.median(R["swing"]) + 0.5)
        out[r] = o
    return out


def write_raids(out, source):
    L = ["-- AUTO GENERATED by tools/next/build_forever.py: do not edit.",
         "-- Raid at 60 (5.7.0): WoW: Forever's raids, measured on Warcraft Logs (forever.warcraftlogs.com,",
         "-- %s). tank / other: the share of the damage that hits you that is magic" % source,
         "-- (before your armor and resistances; a tank's avoided swings counted back in); *Schools: how that",
         "-- magic splits over the schools; swing: the median boss's raw melee hit on its tank, before armor.",
         "-- Each boss weighs the same. Averages only: no player, guild or report names.",
         "local _, ns = ...",
         "ns.RAID_DATA = {",
         "  order = { %s }," % ", ".join('"%s"' % r for r in RAID_ORDER if r in out),
         ]
    for r in RAID_ORDER:
        if r not in out:
            continue
        o = out[r]
        parts = ['name = "%s"' % o["name"], "kills = %d" % o["kills"], "bosses = %d" % o["bosses"]]
        for role in ("tank", "other"):
            if role in o:
                parts.append("%s = %.2f" % (role, o[role]))
        if "swing" in o:
            parts.append("swing = %d" % o["swing"])
        L.append("  %s = { %s," % (r, ", ".join(parts)))
        for role in ("tank", "other"):
            sch = o.get(role + "Schools")
            if sch:
                L.append("    %sSchools = { %s }," % (role, ", ".join("%s = %.2f" % kv for kv in sch.items())))
        L.append("  },")
    L.append("}")
    open(os.path.join(ROOT, "RaidData.lua"), "w", newline="\n").write("\n".join(L) + "\n")


# ---------------------------------------------------------------------------------------------
# 3. Common talent picks and enchants per spec
# ---------------------------------------------------------------------------------------------
def node_names(W):
    def rows(t):
        return list(csv.DictReader(open(os.path.join(W, t + ".csv"), encoding="utf-8")))
    name = {r["ID"]: r["Name_lang"] for r in rows("SpellName")}
    ent = {r["ID"]: r for r in rows("TraitNodeEntry")}
    de = {r["ID"]: r for r in rows("TraitDefinition")}
    out = {}
    for r in rows("TraitNodeXTraitNodeEntry"):
        e = ent.get(r["TraitNodeEntryID"])
        d = e and de.get(e["TraitDefinitionID"])
        if not d:
            continue
        n = d.get("OverrideName_lang") or name.get(d.get("SpellID") or "0")
        if n:
            out[int(r["TraitNodeID"])] = (n, int(e.get("MaxRanks") or 1))
    return out


def builds(fights, names):
    players = collections.defaultdict(dict)   # spec -> { player guid-ish key: talents/gear } (one per player)
    for key, f in fights.items():
        if not f:
            continue
        code = key.split(":")[0]
        for pid, p in (f.get("players") or {}).items():
            sk = spec_key(p)
            if not sk or not p.get("talents"):
                continue
            if p.get("role") == "tanks":
                sk += ":tank"
            players[sk][(code, pid)] = p
    out = {}
    for sk, ps in players.items():
        if len(ps) < MIN_PLAYERS:
            continue
        n = len(ps)
        picks = collections.defaultdict(list)
        for p in ps.values():
            for node, entry, rank in p["talents"]:
                if rank and node:
                    picks[node].append(rank)
        talents = []
        for node, ranks in picks.items():
            share = len(ranks) / n
            if share < 0.5 or node not in names:
                continue
            rank = collections.Counter(ranks).most_common(1)[0][0]
            talents.append((node, names[node][0], rank, names[node][1], share))
        talents.sort(key=lambda t: (-t[4], t[1]))
        ench = collections.defaultdict(collections.Counter)
        worn = collections.Counter()
        for p in ps.values():
            for g in p.get("gear") or []:
                slot = (g.get("slot") or 0) + 1   # (Warcraft Logs: 0-based; the game: 1-based)
                worn[slot] += 1
                if g.get("ench"):
                    ench[slot][(g["ench"], g.get("enchName") or "")] += 1
        enchants = {}
        for slot, c in ench.items():
            (eid, en), k = c.most_common(1)[0]
            share = k / max(1, worn[slot])
            if share >= 0.25 and en:
                enchants[slot] = (eid, en, share)
        out[sk] = {"players": n, "talents": talents, "enchants": enchants}
    return out


def write_builds(out, source):
    L = ["-- AUTO GENERATED by tools/next/build_forever.py: do not edit.",
         "-- Common builds per spec (5.7.0): the talents at least half of each spec's raiders take, and the",
         "-- enchant most of them use per slot, from Warcraft Logs (forever.warcraftlogs.com, %s)." % source,
         "-- BUILDS[\"CLASS:Tree\"] (\":tank\" for players logged as tanks) = { players,",
         "--   talents = { { node, name, rank, maxRank, share } }, enchants = { [slot] = { id, name, share } } }",
         "-- Averages only: no player, guild or report names.",
         "local _, ns = ...",
         "ns.BUILDS = {"]
    for sk in sorted(out):
        o = out[sk]
        L.append('  ["%s"] = { players = %d,' % (sk, o["players"]))
        L.append("    talents = { %s }," % ", ".join('{ %d, "%s", %d, %d, %.2f }' % (n, nm.replace('"', '\\"'), r, mr, s)
                                                     for n, nm, r, mr, s in o["talents"]))
        L.append("    enchants = { %s }," % ", ".join('[%d] = { %d, "%s", %.2f }' % (slot, eid, en.replace('"', '\\"'), s)
                                                      for slot, (eid, en, s) in sorted(o["enchants"].items())))
        L.append("  },")
    L.append("}")
    open(os.path.join(ROOT, "EquipThisNext", "Data", "Builds.lua"), "w", newline="\n").write("\n".join(L) + "\n")


# ---------------------------------------------------------------------------------------------
# 2. Rotations: build_rotations.py, fed these kills (its format: dmg, casts, heal, stats per kill)
# ---------------------------------------------------------------------------------------------
def rotations(fights, W, source, path):
    conv = {}
    for key, f in fights.items():
        if not f or not f.get("ms"):
            continue
        conv[key] = {"boss": f["boss"], "ms": f["ms"], "dmg": f["dmg"], "casts": f["casts"], "heal": f["heal"],
                     "stats": {pid: p.get("stats") or {} for pid, p in (f.get("players") or {}).items()}}
    json.dump(conv, open(path, "w"))
    import build_rotations
    sys.argv = ["build_rotations.py", path, W, "--source", source]
    build_rotations.main()


def main():
    fights = json.load(open(sys.argv[1]))
    W = sys.argv[2]
    kills = sum(1 for f in fights.values() if f)
    source = os.environ.get("EQT_SOURCE") or "%d recent public kills, December 2026" % kills
    out = raids(fights)
    write_raids(out, source)
    for r, o in out.items():
        print("%-6s %3d kills %2d bosses  tank magic %s  other magic %s  swing %s" % (r, o["kills"], o["bosses"],
              o.get("tank"), o.get("other"), o.get("swing")))
        for role in ("tank", "other"):
            print("        %s: %s" % (role, o.get(role + "Schools")))
    b = builds(fights, node_names(W))
    write_builds(b, source)
    for sk, o in sorted(b.items()):
        print("%-28s %3d players, %2d common talents, enchants on %d slots" % (sk, o["players"], len(o["talents"]), len(o["enchants"])))
    rotations(fights, W, source, os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), "rot_fights.json"))


if __name__ == "__main__":
    main()
