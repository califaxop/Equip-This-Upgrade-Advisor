"""Builds Equip This!'s Warcraft Logs reference data (6.0 M5) from the raw pulls (pull.py).

  python3 tools/wcl/build.py <WCL_OUT folder> <client csv folder>

Runs build_forever.py on raids.json (RaidData.lua, Data/Builds.lua, Data/Rotations.lua), then writes
EquipThisNext/Data/Benchmarks.lua:

  REFERENCE_META   what the data is: source, game, when it was pulled and built, reports, fights and
                   players behind it, per context
  BENCHMARKS       each spec's damage (healers: healing) a second, P25/P50/P75/P90 and the sample,
                   for raid bosses and for pulls of 1, 2-3 and 4+ enemies (level 55-60 dungeons)
  PACK_ROTATIONS   each spec's damage split in pulls of 2-3 and 4+ enemies
  SETUPS           each spec's weapon setups, common items per slot and set bonuses: how many
                   players use them (popularity), and, apart, the median damage of those who do
                   against the spec's median (performance), with the sample

Only averages and counts are written: no player, guild or report names. A player is counted once
per spec and context (the median of their fights), so one player in many fights doesn't weigh more.
"""
import collections, csv, datetime, json, os, statistics, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
from build_forever import spec_key  # noqa: E402

HEAL_TREES = {"Holy", "Restoration", "Discipline"}
TANK_SPECS = {"Protection", "Guardian", "Warden"}
ANCHOR = {"Melee": "auto attack", "Auto Shot": "auto shot"}
CLASS_ID = {"Warrior": 1, "Paladin": 2, "Hunter": 3, "Rogue": 4, "Priest": 5, "Shaman": 7, "Mage": 8, "Warlock": 9, "Druid": 11}
MIN_ACTIVE = 0.7         # of the fight: players who were dead or idle longer aren't counted
MIN_RAID_MS = 30000
MIN_ILVL = 50            # dungeon pulls: players below it aren't level 55-60 characters (unverified cut)
MIN_N = 10               # P25-P75 need 10 players; P90 needs 20
MIN_N90 = 20
OUTLIER = 5.0            # a player's number over 5x the spec's median is left out (a mislogged fight)
SLOTS = {0: "head", 1: "neck", 2: "shoulder", 4: "chest", 5: "waist", 6: "legs", 7: "feet", 8: "wrist", 9: "hands",
         10: "finger", 11: "finger", 12: "trinket", 13: "trinket", 14: "back", 15: "mainhand", 16: "offhand", 17: "ranged"}


def bucket(n):
    return "single" if n == 1 else ("small" if n <= 3 else "large")


def pct(v, p):
    v = sorted(v)
    k = (len(v) - 1) * p
    f = int(k)
    return v[f] + (v[min(f + 1, len(v) - 1)] - v[f]) * (k - f)


def dist(values):
    out = {"n": len(values)}
    if len(values) >= MIN_N:
        out.update(p25=pct(values, 0.25), p50=pct(values, 0.5), p75=pct(values, 0.75))
    if len(values) >= MIN_N90:
        out["p90"] = pct(values, 0.9)
    return out


def class_abilities(W):
    names = {r["ID"]: r["Name_lang"] for r in csv.DictReader(open(os.path.join(W, "SpellName.csv"), encoding="utf-8"))}
    out = collections.defaultdict(set)
    for r in csv.DictReader(open(os.path.join(W, "SkillLineAbility.csv"), encoding="utf-8")):
        m = int(r["ClassMask"] or 0)
        for cname, cid in CLASS_ID.items():
            if m & (1 << (cid - 1)) and names.get(r["Spell"]):
                out[cname].add(names[r["Spell"]])
    return out


def inv_types(W):
    # (Item.csv has every item; ItemSparse.csv only some of the classic ones)
    out = {}
    for t in ("ItemSparse.csv", "Item.csv"):
        p = os.path.join(W, t)
        if os.path.exists(p):
            out.update({int(r["ID"]): int(r["InventoryType"] or 0) for r in csv.DictReader(open(p, encoding="utf-8"))})
    if not out:   # without them every weapon reads as unknown and the setups come out wrong, quietly
        sys.exit("build.py: no ItemSparse.csv or Item.csv in %s (weapon types need one)" % W)
    return out


def weapon_setup(gear, inv):
    by = {g.get("slot"): g for g in gear}
    mh, oh = by.get(15), by.get(16)
    if not mh:
        return None
    t = inv.get(mh["id"])
    if t == 17:
        return "two-hand"
    if not oh:
        return "one-hand"
    o = inv.get(oh["id"])
    if o in (13, 21, 22):
        return "dual wield"
    if o == 14:
        return "one-hand and shield"
    if o == 23:
        return "one-hand and off-hand"
    return None


def entry_key(e):
    icon = e.get("icon") or ""
    return spec_key({"icon": icon}) if "-" in icon else None


# ---------------------------------------------------------------------------------------------
def raid_numbers(raids):
    """per spec: { player name: [dps or hps per kill] }, players' gear, reports, fights"""
    per = collections.defaultdict(lambda: collections.defaultdict(list))
    gear = collections.defaultdict(dict)
    reports, fights, players = set(), 0, set()
    for key, f in raids.items():
        if not f or (f.get("ms") or 0) < MIN_RAID_MS:
            continue
        ms = f["ms"]
        reports.add(key.split(":")[0])
        fights += 1
        P = f.get("players") or {}
        dmg = {e["id"]: e for e in f.get("dmg") or []}
        heal = {e["id"]: e for e in f.get("heal") or []}
        for pid, p in P.items():
            sk = spec_key(p)
            if not sk or p.get("role") == "tanks":
                continue
            healer = sk.split(":")[1] in HEAL_TREES
            e = (heal if healer else dmg).get(int(pid))
            if not e or (e.get("active") or 0) < MIN_ACTIVE * ms or not e.get("total"):
                continue
            # (a healer logged as a damage dealer, or the other way round, isn't counted)
            if (p.get("role") == "healers") != healer:
                continue
            per[sk][e["name"]].append(e["total"] / (ms / 1000))
            players.add((sk, e["name"]))
            if p.get("gear"):
                gear[sk][e["name"]] = p["gear"]
    return per, gear, {"reports": len(reports), "fights": fights, "players": len({n for _, n in players})}


# (6.0.1) tanks: what tanks of a spec do on boss kills, apart from the damage dealers' numbers (they're
# never in BENCHMARKS). Per tank and kill: damage a second (Warcraft Logs keeps no threat: the closest
# there is, and only next to other tanks), and of the melee swings at them, the share avoided (miss,
# dodge, parry) and blocked. A tank counts once (the median of their kills); a kill's swings only
# with MIN_SWINGS of them.
AVOIDED = (0, 7, 8)        # Warcraft Logs hitType: miss, dodge, parry
BLOCKED = (4, 5)           # block, crit block
SWUNG = (0, 1, 2, 4, 5, 7, 8, 15)   # every swing outcome that's a swing at the tank (hit, crit, crushing too)
MIN_SWINGS = 30


def tank_numbers(raids):
    per = collections.defaultdict(lambda: collections.defaultdict(lambda: {"dps": [], "avoid": [], "block": []}))
    fights = collections.Counter()
    for key, f in raids.items():
        if not f or (f.get("ms") or 0) < MIN_RAID_MS:
            continue
        sec = f["ms"] / 1000
        P = f.get("players") or {}
        dmg = {e["id"]: e for e in f.get("dmg") or []}
        swings = collections.defaultdict(collections.Counter)
        for src, tgt, ht, _ in f.get("tk") or []:
            if ht in SWUNG:
                swings[tgt]["all"] += 1
                if ht in AVOIDED:
                    swings[tgt]["avoid"] += 1
                if ht in BLOCKED:
                    swings[tgt]["block"] += 1
        for pid, p in P.items():
            sk = spec_key(p)
            if not sk or p.get("role") != "tanks":
                continue
            sk += ":tank"
            e = dmg.get(int(pid))
            name = e["name"] if e else pid
            row = per[sk][name]
            if e and e.get("total"):
                row["dps"].append(e["total"] / sec)
            sw = swings.get(int(pid))
            if sw and sw["all"] >= MIN_SWINGS:
                row["avoid"].append(sw["avoid"] / sw["all"])
                row["block"].append(sw["block"] / sw["all"])
            fights[sk] += 1
    out = {}
    for sk, byp in per.items():
        o = {"fights": fights[sk], "n": len(byp)}
        for m in ("dps", "avoid", "block"):
            vals = [statistics.median(r[m]) for r in byp.values() if r[m]]
            if vals:
                o[m] = dist(vals)
        out[sk] = o
    return out


def pack_numbers(packs, abilities):
    per = collections.defaultdict(lambda: collections.defaultdict(lambda: collections.defaultdict(list)))
    shares = collections.defaultdict(lambda: collections.defaultdict(list))
    cpm = collections.defaultdict(lambda: collections.defaultdict(lambda: collections.defaultdict(list)))
    nf = collections.defaultdict(set)
    reports, fights, players, ctx = set(), 0, set(), collections.Counter()
    for key, f in packs.items():
        if not f:
            continue
        ms, b = f["ms"], bucket(f["enemies"])
        reports.add(f["code"])
        fights += 1
        ctx[f["context"]] += 1
        casts = {e["id"]: {a["name"]: a["total"] for a in e["abilities"]} for e in f.get("casts") or []}
        for e in f.get("dmg") or []:
            sk = entry_key(e)
            # (no roles in pull tables: tank specs are left out by their spec)
            if not sk or e["type"] not in CLASS_ID or sk.split(":")[1] in HEAL_TREES or (e.get("icon") or "").split("-")[-1] in TANK_SPECS:
                continue
            if (e.get("active") or 0) < MIN_ACTIVE * ms or not e.get("total"):
                continue
            if f["context"] == "dungeon" and (e.get("ilvl") or 0) < MIN_ILVL:
                continue
            per[sk][b][e["name"]].append(e["total"] / (ms / 1000))
            players.add((sk, e["name"]))
            own = {}
            for a in e["abilities"]:
                n = ANCHOR.get(a["name"], a["name"])
                if n in ANCHOR.values() or a["name"] in abilities[e["type"]]:
                    own[n] = own.get(n, 0) + a["total"]
            tot = sum(own.values())
            if tot > 0:
                shares[sk][b].append((e["name"], {n: v / tot for n, v in own.items()}))
                nf[(sk, b)].add(key)
                for n in own:
                    c = casts.get(e["id"], {}).get(n)
                    if c and n not in ANCHOR.values():
                        cpm[sk][b][n].append(c / (ms / 60000))
    meta = {"reports": len(reports), "fights": fights, "players": len({n for _, n in players}), "dungeon": ctx["dungeon"], "raid": ctx["raid"]}
    return per, shares, cpm, nf, meta


def benchmarks(raid_per, pack_per):
    out = collections.defaultdict(dict)
    for sk, byp in raid_per.items():
        vals = [statistics.median(v) for v in byp.values()]
        med = statistics.median(vals)
        vals = [v for v in vals if v <= OUTLIER * med]
        out[sk]["raid"] = dist(vals)
        out[sk]["raid"]["fights"] = sum(len(v) for v in byp.values())
    for sk, byb in pack_per.items():
        for b, byp in byb.items():
            vals = [statistics.median(v) for v in byp.values()]
            if not vals:
                continue
            med = statistics.median(vals)
            vals = [v for v in vals if v <= OUTLIER * med]
            out[sk][b] = dist(vals)
            out[sk][b]["fights"] = sum(len(v) for v in byp.values())
    return out


def pack_rotations(shares, cpm, nf):
    out = collections.defaultdict(dict)
    for sk, byb in shares.items():
        for b in ("small", "large"):
            # each player once: the mean of their pulls' splits
            byp = collections.defaultdict(list)
            for name, r in byb.get(b) or []:
                byp[name].append(r)
            rows = []
            for lst in byp.values():
                ks = set(n for r in lst for n in r)
                rows.append({n: sum(r.get(n, 0) for r in lst) / len(lst) for n in ks})
            if len(rows) < 5:
                continue
            names = set(n for r in rows for n in r)
            avg = {n: sum(r.get(n, 0) for r in rows) / len(rows) for n in names}
            items = sorted([(n, s) for n, s in avg.items() if s >= 0.01], key=lambda x: -x[1])[:10]
            out[sk][b] = {"players": len(rows), "fights": len(nf[(sk, b)]),
                          "damage": [(n, s, statistics.median(cpm[sk][b][n]) if cpm[sk][b].get(n) else None) for n, s in items]}
    return out


def setups(gear, raid_per, inv):
    out = {}
    for sk, byp in gear.items():
        if len(byp) < 5:
            continue
        med = {name: statistics.median(v) for name, v in raid_per[sk].items()}
        spec_med = statistics.median(med.values()) if med else None
        n = len(byp)

        def perf(names):
            vals = [med[x] / spec_med for x in names if x in med]
            return (len(vals), statistics.median(vals)) if spec_med and len(vals) >= MIN_N else None

        weap = collections.defaultdict(list)
        items = collections.defaultdict(lambda: collections.defaultdict(list))
        worn = collections.Counter()
        sets = collections.defaultdict(list)
        for name, g in byp.items():
            w = weapon_setup(g, inv)
            if w:
                weap[w].append(name)
            pieces = collections.Counter()
            for it in g:
                slot = SLOTS.get(it.get("slot"))
                if slot:
                    worn[slot] += 1
                    items[slot][it["id"]].append(name)
                if it.get("set"):
                    pieces[it["set"]] += 1
            for s, k in pieces.items():
                if k >= 2:
                    sets[s].append((name, k))
        o = {"players": n, "weapons": [], "items": {}, "sets": []}
        for w, names in sorted(weap.items(), key=lambda kv: -len(kv[1])):
            if len(names) / n >= 0.05:
                o["weapons"].append((w, len(names) / n, perf(names)))
        for slot, c in items.items():
            top = sorted(c.items(), key=lambda kv: -len(kv[1]))[:3]
            o["items"][slot] = [(iid, len(names) / max(1, worn[slot]), perf(names)) for iid, names in top if len(names) / max(1, worn[slot]) >= 0.15]
        for s, lst in sorted(sets.items(), key=lambda kv: -len(kv[1])):
            if len(lst) / n >= 0.15:
                k = collections.Counter(x[1] for x in lst).most_common(1)[0][0]
                o["sets"].append((s, k, len(lst) / n, perf([x[0] for x in lst])))
        out[sk] = o
    return out


# ---------------------------------------------------------------------------------------------
def lua_num(v, f="%.1f"):
    return "nil" if v is None else (f % v)


def perf_lua(p):
    return "" if not p else ", perf = { n = %d, vsMedian = %.2f }" % p


def write(meta, bench, prot, setup, tanks=None):
    L = ["-- AUTO GENERATED by tools/wcl/build.py: do not edit.",
         "-- Warcraft Logs reference data (6.0 M5): WoW: Forever's public logs (%s), pulled offline;" % meta["source"],
         "-- nothing here is live. Averages and counts only: no player, guild or report names.",
         "-- BENCHMARKS[\"CLASS:Tree\"][context] = { n (players), fights, p25, p50, p75, p90 }: damage a second",
         "--   (healers: effective healing a second); context raid (boss kills), single / small (2-3) /",
         "--   large (4+): pulls by their enemy count (level 55-60 dungeons). Each player",
         "--   counts once (the median of their fights). P25-P75 need %d players, P90 %d." % (MIN_N, MIN_N90),
         "-- PACK_ROTATIONS[key].small/large = \"players|fights|name:share:cpm;...\"",
         "-- SETUPS[key] = { players, weapons = \"setup:share:n:vsMedian;...\", items = \"slot=itemID:share:n:vsMedian,...;...\",",
         "--   sets = \"setID:pieces:share:n:vsMedian;...\" }. share: of the spec's raiders (popularity); n:vsMedian, kept",
         "--   apart and only with n >= %d: the median damage of those players against the spec's median (performance)." % MIN_N,
         "-- (strings: Reference.lua decodes your spec's on first use)",
         "local _, ns = ...", ""]
    L.append("ns.REFERENCE_META = { version = %d, built = \"%s\", source = \"%s\", game = \"WoW: Forever\"," % (
        meta["version"], meta["built"], meta["source"]))
    for c in ("raids", "packs"):
        m = meta[c]
        L.append("  %s = { pulled = \"%s\", days = %d, from = \"%s\", to = \"%s\", reports = %d, fights = %d, players = %d%s }," % (
            c, m["pulled"], m["days"], m["from"], m["to"], m["reports"], m["fights"], m["players"],
            "".join(", %s = %d" % (k, m[k]) for k in ("dungeon", "raid") if k in m)))
    L.append("}")
    L.append("")
    L.append("ns.BENCHMARKS = {")
    for sk in sorted(bench):
        parts = []
        for c in ("raid", "single", "small", "large"):
            d = bench[sk].get(c)
            if d:
                parts.append("%s = { n = %d, fights = %d%s }" % (c, d["n"], d["fights"], "".join(
                    ", %s = %s" % (p, lua_num(d.get(p))) for p in ("p25", "p50", "p75", "p90") if d.get(p) is not None)))
        L.append('  ["%s"] = { %s },' % (sk, ", ".join(parts)))
    L.append("}")
    L.append("")
    # (pack rotations and setups as compact strings, decoded by Reference.lua on first use for your
    # spec only: as tables they took ~360 KB of Lua memory for all 27 specs)
    def perf_s(p):
        return "" if not p else "%d:%.2f" % p
    # (6.0.1) tanks, apart from the damage dealers: never borrowed from a damage cohort
    L.append("-- TANK_BENCHMARKS[\"CLASS:Tree:tank\"] = { n (tanks), fights, dps, avoid, block }: what tanks logged as tanks")
    L.append("--   do on boss kills. dps: damage a second (Warcraft Logs keeps no threat); avoid / block: the share of the")
    L.append("--   melee swings at them missed, dodged or parried / blocked (kills with %d+ swings). Each is { n, p25..p90 }." % MIN_SWINGS)
    L.append("ns.TANK_BENCHMARKS = {")
    for sk in sorted(tanks or {}):
        t = tanks[sk]
        parts = ["n = %d" % t["n"], "fights = %d" % t["fights"]]
        for m, f in (("dps", "%.1f"), ("avoid", "%.4f"), ("block", "%.4f")):
            d = t.get(m)
            if d:
                parts.append("%s = { n = %d%s }" % (m, d["n"], "".join(", %s = %s" % (p, lua_num(d.get(p), f)) for p in ("p25", "p50", "p75", "p90") if d.get(p) is not None)))
        L.append('  ["%s"] = { %s },' % (sk, ", ".join(parts)))
    L.append("}")
    L.append("")
    L.append("ns.PACK_ROTATIONS = {")
    for sk in sorted(prot):
        parts = []
        for b in ("small", "large"):
            r = prot[sk].get(b)
            if r:
                parts.append('%s = "%d|%d|%s"' % (b, r["players"], r["fights"], ";".join(
                    "%s:%.4f:%s" % (n.replace(":", " ").replace(";", " ").replace('"', ""), sh, "%.2f" % c if c else "") for n, sh, c in r["damage"])))
        L.append('  ["%s"] = { %s },' % (sk, ", ".join(parts)))
    L.append("}")
    L.append("")
    L.append("ns.SETUPS = {")
    for sk in sorted(setup):
        o = setup[sk]
        weapons = ";".join("%s:%.2f:%s" % (w, sh, perf_s(p)) for w, sh, p in o["weapons"])
        items = ";".join("%s=%s" % (slot, ",".join("%d:%.2f:%s" % (i, sh, perf_s(p)) for i, sh, p in lst))
                         for slot, lst in sorted(o["items"].items()) if lst)
        sets = ";".join("%d:%d:%.2f:%s" % (sid, k, sh, perf_s(p)) for sid, k, sh, p in o["sets"])
        L.append('  ["%s"] = { players = %d, weapons = "%s", items = "%s", sets = "%s" },' % (sk, o["players"], weapons, items, sets))
    L.append("}")
    path = os.path.join(ROOT, "EquipThisNext", "Data", "Benchmarks.lua")
    open(path, "w", newline="\n").write("\n".join(L) + "\n")
    return path


def span(fights):
    """the first and last report dates the data covers ("?" when unknown)"""
    ts = sorted(f["start"] for f in fights.values() if f and f.get("start"))
    day = lambda t: datetime.datetime.fromtimestamp(t / 1000, datetime.timezone.utc).strftime("%Y-%m-%d")
    return {"from": day(ts[0]) if ts else "?", "to": day(ts[-1]) if ts else "?"}


def mtime(p):
    return datetime.datetime.fromtimestamp(os.path.getmtime(p), datetime.timezone.utc).strftime("%Y-%m-%d")


def main():
    D, W = sys.argv[1], sys.argv[2]
    raids_path, packs_path = os.path.join(D, "raids.json"), os.path.join(D, "packs.json")
    if "--no-raids" not in sys.argv:
        env = dict(os.environ, EQT_SOURCE=os.environ.get("EQT_SOURCE", "200 recent public kills, December 2026"))
        subprocess.run([sys.executable, os.path.join(HERE, "build_forever.py"), raids_path, W], check=True, env=env)
    raids = json.load(open(raids_path))
    packs = json.load(open(packs_path)) if os.path.exists(packs_path) else {}
    raid_days = int(os.environ.get("RAID_DAYS") or os.environ.get("DAYS") or 21)
    pack_days = int(os.environ.get("PACK_DAYS") or os.environ.get("DAYS") or 30)
    # report dates: from the pull ("start"), else a side file of report start times (older pulls)
    starts_path = os.path.join(D, "raid_report_starts.json")
    starts = json.load(open(starts_path)) if os.path.exists(starts_path) else {}
    for f in raids.values():
        if f and not f.get("start"):
            f["start"] = starts.get(f["code"])
    # dungeons: only pulls within pack_days of the pull date
    cut = os.path.getmtime(packs_path) * 1000 - pack_days * 86400000 if packs else 0
    packs = {k: f for k, f in packs.items() if f and (f.get("start") or 0) >= cut}
    abil = class_abilities(W)
    inv = inv_types(W)
    rper, gear, rmeta = raid_numbers(raids)
    pper, shares, cpm, nf, pmeta = pack_numbers(packs, abil)
    bench = benchmarks(rper, pper)
    prot = pack_rotations(shares, cpm, nf)
    setup = setups(gear, rper, inv)
    rmeta.update(pulled=mtime(raids_path), days=raid_days, **span(raids))
    pmeta.update(pulled=mtime(packs_path) if packs else "none", days=pack_days, **span(packs))
    meta = {"version": 1, "built": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"), "source": "forever.warcraftlogs.com",
            "raids": rmeta, "packs": pmeta}
    tanks = tank_numbers(raids)
    path = write(meta, bench, prot, setup, tanks)
    # quality report (stdout only)
    print("raids:", rmeta, "\npacks:", pmeta)
    for sk in sorted(bench):
        b = bench[sk]
        print("%-28s %s" % (sk, "  ".join("%s n=%d%s" % (c, b[c]["n"], " p50=%.0f" % b[c]["p50"] if "p50" in b[c] else "")
                                          for c in ("raid", "single", "small", "large") if c in b)))
    for sk in sorted(setup):
        print("%-28s weapons %s, %d slots, %d sets" % (sk, [(w, round(s, 2)) for w, s, _ in setup[sk]["weapons"]], len(setup[sk]["items"]), len(setup[sk]["sets"])))
    for sk in sorted(tanks):
        t = tanks[sk]
        print("%-28s tanks n=%d fights=%d %s" % (sk, t["n"], t["fights"], "  ".join("%s n=%d p50=%s" % (m, t[m]["n"], round(t[m].get("p50", -1), 3)) for m in ("dps", "avoid", "block") if m in t)))
    print("wrote", path, os.path.getsize(path), "bytes")


if __name__ == "__main__":
    main()
