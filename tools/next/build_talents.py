"""Builds EquipThisNext/Data/TalentMods.lua from WoW: Forever's own client tables (wago.tools, product
wowf): which talents change the damage, healing or critical strike damage of which of your spells and
abilities, and by how much at each rank. Every value is read from a table; nothing is typed in.

  python tools/next/build_talents.py <build> [csv folder]
    with a csv folder (one <Table>.csv per table, as wago.tools serves them), nothing is downloaded.

How it's read (6.0.1 talent audit):
  talents      TraitNodeEntry -> TraitDefinition.SpellID (the talent's spell), its class from the
               talent tree it sits in.
  what it does the talent spell's SpellEffect rows: aura 108 (add % modifier) with SpellModOp 0
               (damage and healing), 15 (critical strike damage bonus) or 22 (periodic damage).
  to what      EffectSpellClassMask against each spell's SpellClassOptions (same class family), kept
               to spells a class can learn (SkillLineAbility).
  by how much  TraitDefinitionEffectPoints -> CurvePoint: the value at each rank (Forever's own; the
               spell's base points are rank 1's or the top rank's depending on the talent, so they
               aren't used when a curve is there).
Talents that are cast (cooldowns, forms: Arcane Power, Shadowform) aren't passive: left out here.
"""
import csv, io, os, sys, urllib.request
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "EquipThisNext", "Data", "TalentMods.lua"))
WAGO = "https://wago.tools/db2/{}/csv?build={}"
FAMILY = {"3": "MAGE", "4": "WARRIOR", "5": "WARLOCK", "6": "PRIEST", "7": "DRUID", "8": "ROGUE",
          "9": "HUNTER", "10": "PALADIN", "11": "SHAMAN"}
OPS = {"0": "damage", "15": "critBonus", "22": "periodic"}
PASSIVE = 0x40          # SpellMisc.Attributes_0: SPELL_ATTR0_PASSIVE
# rank curves kept for other talents the engine reads (Flurry's attack speed: the talent spell is a
# marker, its curve holds the buff's value at each rank)
RANKS_FOR = {"Flurry"}
# (6.0.1) buffs and debuffs that change other spells' numbers for a while: "add" modifiers (aura 107
# flat, 108 %) on these SpellModOps. The game writes them into those spells' tooltips while they're
# up (a Lightning Bolt read at 1 Maelstrom Weapon stack shows +15%), so the scanner doesn't read the
# tooltips they touch then. Temporary: a set duration, or used up by casts (Nature's Swiftness).
TEXT_OPS = {"0": "damage", "3": "points", "8": "points", "12": "points", "23": "points", "22": "periodic",
            "10": "cast time", "14": "cost", "11": "cooldown"}


def table(name, build, folder):
    if folder:
        with open(os.path.join(folder, name + ".csv"), encoding="utf-8") as f:
            return list(csv.DictReader(f))
    req = urllib.request.Request(WAGO.format(name, build), headers={"User-Agent": "EquipThisNext-data-builder"})
    with urllib.request.urlopen(req, timeout=300) as r:
        return list(csv.DictReader(io.StringIO(r.read().decode("utf-8"))))


def fmt(x):
    x = round(float(x), 4)
    return str(int(x)) if x == int(x) else repr(x)


def lstr(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    build = sys.argv[1]
    folder = sys.argv[2] if len(sys.argv) > 2 else None
    T = lambda n: table(n, build, folder)
    names = {r["ID"]: r["Name_lang"] for r in T("SpellName")}
    misc = [r for r in T("SpellMisc") if r.get("DifficultyID", "0") in ("0", "")]
    passive = {r["SpellID"]: int(r["Attributes_0"] or 0) & PASSIVE != 0 for r in misc}
    durs = {r["ID"]: int(float(r["Duration"] or 0)) for r in T("SpellDuration")}
    duration = {r["SpellID"]: durs.get(r["DurationIndex"], 0) for r in misc}
    charges = {r["SpellID"]: int(r["ProcCharges"] or 0) for r in T("SpellAuraOptions") if r.get("DifficultyID", "0") in ("0", "")}
    learnable = {r["Spell"] for r in T("SkillLineAbility")}
    sco = {r["SpellID"]: r for r in T("SpellClassOptions")}
    effects = defaultdict(list)
    for r in T("SpellEffect"):
        if r["DifficultyID"] in ("0", ""):
            effects[r["SpellID"]].append(r)
    # spells by (class family, mask bit), learnable ones only
    bits = defaultdict(set)
    for sid, r in sco.items():
        if sid not in learnable or sid not in names:
            continue
        for w in range(4):
            m = int(r["SpellClassMask_%d" % w] or 0) & 0xFFFFFFFF
            for b in range(32):
                if m >> b & 1:
                    bits[(r["SpellClassSet"], w * 32 + b)].add(names[sid])
    # rank curves
    points = defaultdict(list)
    for r in T("CurvePoint"):
        points[r["CurveID"]].append((float(r["Pos_0"]), float(r["Pos_1"])))
    curve = defaultdict(dict)
    for r in T("TraitDefinitionEffectPoints"):
        if r["OperationType"] == "0":
            curve[r["TraitDefinitionID"]][int(r["EffectIndex"])] = [v for _, v in sorted(points[r["CurveID"]])]
    defs = {r["ID"]: r for r in T("TraitDefinition")}
    node_of = {r["TraitNodeEntryID"]: r["TraitNodeID"] for r in T("TraitNodeXTraitNodeEntry")}
    tree_of = {r["ID"]: r["TraitTreeID"] for r in T("TraitNode")}
    talents = {}
    tree_fams = defaultdict(lambda: defaultdict(int))
    for e in T("TraitNodeEntry"):
        d = defs.get(e["TraitDefinitionID"])
        if not d or d["SpellID"] in ("", "0"):
            continue
        sid = d["SpellID"]
        tree = tree_of.get(node_of.get(e["ID"]))
        fam = sco.get(sid, {}).get("SpellClassSet")
        if fam in FAMILY:
            tree_fams[tree][fam] += 1
        talents[sid] = {"def": d["ID"], "maxRank": int(e["MaxRanks"] or 1), "tree": tree, "fam": fam}
    tree_class = {t: FAMILY[max(c, key=c.get)] for t, c in tree_fams.items() if c}

    mods, ranks, skipped = {}, {}, []
    for sid, t in sorted(talents.items(), key=lambda kv: int(kv[0])):
        name = names.get(sid, sid)
        cls = FAMILY.get(t["fam"]) or tree_class.get(t["tree"])
        cur = curve.get(t["def"], {})
        if name in RANKS_FOR and cur:
            ranks[sid] = (name, cls, cur)
        out = []
        for x in effects.get(sid, []):
            if x["Effect"] != "6" or x["EffectAura"] != "108" or x["EffectMiscValue_0"] not in OPS:
                continue
            idx = int(x["EffectIndex"])
            vals = cur.get(idx)
            if not vals:
                bp = float(x["EffectBasePointsF"] or 0)
                if t["maxRank"] == 1 and bp:
                    vals = [bp]
                else:
                    skipped.append("%s (%s): %s with no rank curve" % (name, sid, OPS[x["EffectMiscValue_0"]]))
                    continue
            fam = t["fam"] or x.get("SpellClassSet")
            tgt = set()
            for w in range(4):
                m = int(x["EffectSpellClassMask_%d" % w] or 0) & 0xFFFFFFFF
                for b in range(32):
                    if m >> b & 1:
                        tgt |= bits.get((fam, w * 32 + b), set())
            if not tgt:
                continue
            if not any(vals):
                skipped.append("%s (%s): %s is 0 at every rank" % (name, sid, OPS[x["EffectMiscValue_0"]]))
                continue
            out.append((OPS[x["EffectMiscValue_0"]], vals, sorted(tgt)))
        if not out:
            continue
        if not passive.get(sid, False):
            skipped.append("%s (%s): cast, not passive" % (name, sid))
            continue
        mods[sid] = (name, cls, t["maxRank"], out)

    # temporary modifiers (any spell of a class family, talent or not, that isn't passive)
    temp = {}
    for sid, effs in effects.items():
        if passive.get(sid, False) or sid not in names:
            continue
        fam = sco.get(sid, {}).get("SpellClassSet")
        if fam not in FAMILY:
            continue
        if not (duration.get(sid, 0) > 0 or charges.get(sid, 0) > 0):
            continue   # (forms, set bonuses: always there while they apply, so the tooltip is right)
        tgt, ops = set(), set()
        for x in effs:
            if x["Effect"] != "6" or x["EffectAura"] not in ("107", "108") or x["EffectMiscValue_0"] not in TEXT_OPS:
                continue
            if float(x["EffectBasePointsF"] or 0) == 0:
                continue
            got = set()
            for w in range(4):
                m = int(x["EffectSpellClassMask_%d" % w] or 0) & 0xFFFFFFFF
                for b in range(32):
                    if m >> b & 1:
                        got |= bits.get((fam, w * 32 + b), set())
            if got:
                tgt |= got
                ops.add(TEXT_OPS[x["EffectMiscValue_0"]])
        if tgt:
            temp[sid] = (names[sid], FAMILY[fam], sorted(ops), sorted(tgt))

    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Generated by tools/next/build_talents.py from WoW: Forever's own client tables (wago.tools,\n")
        f.write("-- product wowf, build %s). Do not edit by hand: run the tool again.\n" % build)
        f.write("--   BY_SPELL[talent spell ID] = { name, class, maxRank, mods = { { op, ranks, spells } } }\n")
        f.write("--     op: \"damage\" (damage and healing %), \"critBonus\" (% more critical strike damage bonus),\n")
        f.write("--         \"periodic\" (periodic damage %); ranks: the value at each rank; spells: what it changes\n")
        f.write("--   RANKS[talent spell ID] = { name, class, [effect index] = { value at each rank } } (Flurry)\n")
        f.write("--   TEMP[buff spell ID] = { name, class, ops, spells }: buffs and debuffs that change those spells'\n")
        f.write("--     numbers (and so their tooltips) for a while; ops: what they change\n")
        f.write("-- Left out (cast, not passive; or no value for each rank):\n")
        for s in skipped:
            f.write("--   %s\n" % s)
        f.write("local _, ns = ...\n")
        f.write("local TM = ns and ns.Module and ns.Module(\"TalentMods\") or {}\n")
        f.write("TM.BUILD = %s\n" % lstr(build))
        f.write("TM.BY_SPELL = {\n")
        for sid, (name, cls, mr, out) in mods.items():
            f.write("  [%s] = { name = %s, class = %s, maxRank = %d, mods = {\n" % (sid, lstr(name), lstr(cls or "?"), mr))
            for op, vals, tgt in out:
                f.write("    { op = %s, ranks = { %s }, spells = { %s } },\n" % (
                    lstr(op), ", ".join(fmt(v) for v in vals), ", ".join(lstr(s) for s in tgt)))
            f.write("  } },\n")
        f.write("}\n")
        f.write("TM.RANKS = {\n")
        for sid, (name, cls, cur) in sorted(ranks.items()):
            f.write("  [%s] = { name = %s, class = %s,\n" % (sid, lstr(name), lstr(cls or "?")))
            for i, vals in sorted(cur.items()):
                f.write("    [%d] = { %s },\n" % (i, ", ".join(fmt(v) for v in vals)))
            f.write("  },\n")
        f.write("}\n")
        f.write("TM.TEMP = {\n")
        for sid, (name, cls, ops, tgt) in sorted(temp.items(), key=lambda kv: int(kv[0])):
            f.write("  [%s] = { name = %s, class = %s, ops = { %s }, spells = { %s } },\n" % (
                sid, lstr(name), lstr(cls), ", ".join(lstr(o) for o in ops), ", ".join(lstr(t) for t in tgt)))
        f.write("}\n")
        f.write("return TM\n")
    print("wrote", OUT, len(mods), "talents,", len(ranks), "rank tables,", len(skipped), "left out,", len(temp), "temporary modifiers")


if __name__ == "__main__":
    main()
