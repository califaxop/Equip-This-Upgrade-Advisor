"""Pulls WoW: Forever fights from Warcraft Logs for Equip This!'s reference data (6.0 M5).

  find-raids   recent public boss kills (The Barrow Deeps, Hyjal Summit, Onyxia), one per report
               per boss, up to PER_BOSS each                           -> raids_kills.json
  pull-raids   per kill: damage done, casts, healing, damage taken (every player, every ability),
               player details (spec, stats, gear, enchants, talents)  -> raids.json
  find-packs   dungeon pulls (level 55-60 dungeons, zone 3000) with each pull's enemy count (the sum of
               its enemy NPCs' instance counts); RAID_TRASH=1 adds raid trash (off: raid trash mixes
               many more players' abilities, and AoE builds are about clearing dungeons)
                                                                       -> packs_index.json
  pull-packs   per picked pull: damage done and casts per player      -> packs.json

Output goes to WCL_OUT (never into the repository: raw pulls have player names; only averages
are written to the addon by build.py). Resumable: what's in an output file is never pulled again.
Needs WCL_TOKEN_FILE (see wcl.py).
"""
import collections, json, os, sys, time
import wcl

OUT = os.environ.get("WCL_OUT") or sys.exit("WCL_OUT isn't set: a folder outside the repository for the raw pulls")
os.makedirs(OUT, exist_ok=True)
# search windows: raids are new, so the first clears (21 days covers them); dungeons the last 30 days
RAID_DAYS = int(os.environ.get("RAID_DAYS") or os.environ.get("DAYS") or 21)
PACK_DAYS = int(os.environ.get("PACK_DAYS") or os.environ.get("DAYS") or 30)
PER_BOSS = int(os.environ.get("PER_BOSS", "6"))
RAID_ZONES = [int(x) for x in os.environ.get("RAID_ZONES", "3003,3002,3001").split(",")]
DUNGEON_ZONE = 3000
# level 55-60 dungeons (Forever's dungeon "encounters" are whole runs, by dungeon name)
ENDGAME = ("Blackrock Depths", "Lower Blackrock Spire", "Upper Blackrock Spire", "Scholomance", "Stratholme",
           "Dire Maul")
MIN_PULL_MS = 20000


def path(n):
    return os.path.join(OUT, n)


def load(n, default):
    p = path(n)
    return json.load(open(p)) if os.path.exists(p) else default


def save(n, data):
    tmp = path(n) + ".tmp"
    json.dump(data, open(tmp, "w"))
    os.replace(tmp, path(n))


def zones():
    z = wcl.query("{ worldData { expansions { zones { id name encounters { id name } } } } }")
    return {zz["id"]: zz for e in z["worldData"]["expansions"] for zz in e["zones"]}


def entries(t):
    out = []
    for e in ((t or {}).get("data") or {}).get("entries", []):
        out.append({"id": e["id"], "name": e["name"], "type": e["type"], "icon": e.get("icon"), "total": e.get("total"),
                    "active": e.get("activeTime"), "overheal": e.get("overheal"), "ilvl": e.get("itemLevel"),
                    "abilities": [{"guid": a.get("guid"), "name": a["name"], "total": a.get("total", 0), "type": a.get("type"),
                                   "reduced": a.get("totalReduced", 0), "hits": a.get("hitCount"), "overheal": a.get("overheal"),
                                   "absorbed": a.get("absorbed"), "blocked": a.get("blocked"), "misses": a.get("missCount"),
                                   "uses": a.get("uses"), "crits": a.get("critHitCount")} for a in e.get("abilities", [])],
                    "targets": [{"name": x["name"], "total": x.get("total", 0)} for x in e.get("targets", [])]})
    return out


# ---- raids ------------------------------------------------------------------------------------
def find_raids():
    Z = zones()
    names, raid_of = {}, {}
    for zid in RAID_ZONES:
        for en in Z[zid]["encounters"]:
            names[en["id"]] = en["name"]
            raid_of[en["id"]] = Z[zid]["name"]
    picked = collections.defaultdict(list, {int(k): v for k, v in load("raids_kills.json", {}).items()})
    since = int((time.time() - RAID_DAYS * 86400) * 1000)
    for zid in RAID_ZONES:
        ids = [e["id"] for e in Z[zid]["encounters"]]
        page, idle = 1, 0
        while page <= 40 and idle < 5:
            if min(len(picked[i]) for i in ids) >= PER_BOSS:
                break
            if page % 4 == 1:
                wcl.budget()
            r = wcl.query("query($z:Int!,$p:Int!,$s:Float!){ reportData { reports(zoneID:$z, startTime:$s, limit:25, page:$p) { has_more_pages data { code startTime fights(killType:Kills) { id encounterID size difficulty startTime endTime } } } } }",
                          {"z": zid, "p": page, "s": since})
            rs = ((r or {}).get("reportData") or {}).get("reports") or {}
            before = sum(len(picked[i]) for i in ids)
            for rep in rs.get("data") or []:
                for f in rep.get("fights") or []:
                    e = f.get("encounterID")
                    if e in ids and len(picked[e]) < PER_BOSS and all(x["code"] != rep["code"] for x in picked[e]):
                        picked[e].append({"code": rep["code"], "fight": f["id"], "size": f.get("size"), "difficulty": f.get("difficulty"),
                                          "ms": f["endTime"] - f["startTime"], "boss": names[e], "raid": raid_of[e],
                                          "start": rep.get("startTime")})
            idle = idle + 1 if sum(len(picked[i]) for i in ids) == before else 0
            save("raids_kills.json", picked)
            print(Z[zid]["name"], "page", page, {names[i]: len(picked[i]) for i in ids}, flush=True)
            if not rs.get("has_more_pages"):
                break
            page += 1


QR = """query($c:String!,$f:[Int]!){ reportData{ report(code:$c){
  dmg: table(dataType:DamageDone, fightIDs:$f) casts: table(dataType:Casts, fightIDs:$f)
  heal: table(dataType:Healing, fightIDs:$f) taken: table(dataType:DamageTaken, fightIDs:$f)
  pd: playerDetails(fightIDs:$f, includeCombatantInfo:true) }}}"""


def pull_raids():
    kills = load("raids_kills.json", {})
    out = load("raids.json", {})
    lists = list(kills.values())
    order = [v[i] for i in range(max(map(len, lists))) for v in lists if i < len(v)]
    for n, k in enumerate(order):
        key = "%s:%s" % (k["code"], k["fight"])
        if key in out:
            continue
        if n % 3 == 0:
            wcl.budget()
        r = wcl.query(QR, {"c": k["code"], "f": [k["fight"]]})
        rep = ((r or {}).get("reportData") or {}).get("report")
        if not rep:
            out[key] = None
            continue
        players, tanks = {}, []
        pdd = rep["pd"]["data"]["playerDetails"] if isinstance(rep.get("pd"), dict) else {}
        for role, lst in (pdd.items() if isinstance(pdd, dict) else []):
            for pl in lst:
                ci = pl.get("combatantInfo") or {}
                if role == "tanks":
                    tanks.append(pl["id"])
                players[pl["id"]] = {"role": role, "class": pl.get("type"), "icon": pl.get("icon"),
                    "stats": {s: v.get("max") for s, v in (ci.get("stats") or {}).items() if isinstance(v, dict) and v.get("max") is not None},
                    "gear": [{"id": g.get("id"), "slot": g.get("slot"), "ilvl": g.get("itemLevel"), "ench": g.get("permanentEnchant"),
                              "enchName": g.get("permanentEnchantName"), "temp": g.get("temporaryEnchant"), "set": g.get("setID")}
                             for g in ci.get("gear") or [] if g.get("id")],
                    "talents": [[t.get("nodeID"), t.get("id"), t.get("rank")] for t in ci.get("talentTree") or []]}
        out[key] = dict(k, tanks=tanks, players=players, dmg=entries(rep["dmg"]), casts=entries(rep["casts"]),
                        heal=entries(rep["heal"]), taken=entries(rep["taken"]))
        save("raids.json", out)
        print(n, key, k["raid"], k["boss"], len(players), "players", flush=True)
    print("done", len(out), flush=True)


# ---- packs: dungeon pulls and raid trash -------------------------------------------------------
FIGHTS = "fights(killType:All){ id encounterID name kill startTime endTime friendlyPlayers enemyNPCs{ gameID instanceCount petOwner } }"


def pulls_of(rep, context, dungeon=None):
    out = []
    for f in rep.get("fights") or []:
        ms = f["endTime"] - f["startTime"]
        if f.get("encounterID") or ms < MIN_PULL_MS:
            continue
        npcs = [n for n in (f.get("enemyNPCs") or []) if not n.get("petOwner")]
        enemies = sum(n.get("instanceCount") or 0 for n in npcs)
        if enemies < 1:
            continue
        out.append({"code": rep["code"], "fight": f["id"], "ms": ms, "enemies": enemies, "kinds": len(npcs),
                    "players": len(f.get("friendlyPlayers") or []), "context": context, "dungeon": dungeon, "start": rep.get("startTime")})
    return out


def bucket(n):
    return "single" if n == 1 else ("small" if n <= 3 else "large")


def find_packs():
    idx = load("packs_index.json", {"seen": [], "pulls": []})
    seen = set(idx["seen"])
    since = int((time.time() - PACK_DAYS * 86400) * 1000)
    pages = int(os.environ.get("PAGES", "12"))
    first = int(os.environ.get("PAGE0", "1"))   # (to go further back without listing the first pages again)
    for page in range(first, first + pages):
        if page % 4 == 1:
            wcl.budget()
        r = wcl.query("query($p:Int!,$s:Float!){ reportData { reports(zoneID:%d, startTime:$s, limit:25, page:$p) { has_more_pages data { code startTime %s } } } }" % (DUNGEON_ZONE, FIGHTS),
                      {"p": page, "s": since})
        rs = ((r or {}).get("reportData") or {}).get("reports") or {}
        for rep in rs.get("data") or []:
            if rep["code"] in seen:
                continue
            seen.add(rep["code"])
            # (Forever logs a dungeon run as one "encounter" named after the dungeon, and its pulls as
            # separate fights outside the run's time: a report with a level 55-60 run keeps all of its
            # pulls; build.py keeps players by item level)
            runs = {f["name"] for f in rep.get("fights") or [] if f.get("encounterID")}
            if any(n.startswith(ENDGAME) for n in runs):
                one = runs.pop() if len(runs) == 1 else None
                idx["pulls"] += [dict(p, dungeon=one) for p in pulls_of(rep, "dungeon") if p["players"] >= 3]
        idx["seen"] = sorted(seen)
        save("packs_index.json", idx)
        print("dungeons page", page, len(idx["pulls"]), "pulls", flush=True)
        if not rs.get("has_more_pages"):
            break
    # raid trash (RAID_TRASH=1 only): from the raid reports already picked
    kills = load("raids_kills.json", {}) if os.environ.get("RAID_TRASH") == "1" else {}
    codes = sorted({k["code"] for v in kills.values() for k in v} - seen)
    for i in range(0, len(codes), 8):
        if i % 32 == 0:
            wcl.budget()
        q = "query{ reportData{ %s } }" % " ".join('r%d: report(code:"%s"){ code startTime %s }' % (j, c, FIGHTS) for j, c in enumerate(codes[i:i + 8]))
        r = wcl.query(q) or {}
        for rep in (r.get("reportData") or {}).values():
            if rep:
                seen.add(rep["code"])
                idx["pulls"] += [p for p in pulls_of(rep, "raid") if p["players"] >= 5]
        idx["seen"] = sorted(seen)
        save("packs_index.json", idx)
        print("raid reports", i + 8, len(idx["pulls"]), "pulls", flush=True)
    c = collections.Counter((p["context"], bucket(p["enemies"])) for p in idx["pulls"])
    print(dict(c))


QP = """query($c:String!,$f:[Int]!){ reportData{ report(code:$c){
  dmg: table(dataType:DamageDone, fightIDs:$f) casts: table(dataType:Casts, fightIDs:$f) }}}"""


def pick(pulls, per):
    # up to `per` pulls of each context and enemy-count kind, at most 2 per report and kind, spread
    # over reports (round robin), longest first within a report
    out = []
    groups = collections.defaultdict(lambda: collections.defaultdict(list))
    for p in pulls:
        groups[(p["context"], bucket(p["enemies"]))][p["code"]].append(p)
    for g, reps in sorted(groups.items()):
        for lst in reps.values():
            lst.sort(key=lambda p: -p["ms"])
        chosen = []
        for i in range(2):
            for code in sorted(reps):
                if i < len(reps[code]) and len(chosen) < per:
                    chosen.append(reps[code][i])
        out += chosen
    return out


def pull_packs():
    idx = load("packs_index.json", {"pulls": []})
    out = load("packs.json", {})
    contexts = set(os.environ.get("CONTEXTS", "dungeon").split(","))
    order = pick([p for p in idx["pulls"] if p["context"] in contexts], int(os.environ.get("PER_KIND", "60")))
    for n, p in enumerate(order):
        key = "%s:%s" % (p["code"], p["fight"])
        if key in out:
            continue
        if n % 4 == 0:
            wcl.budget()
        r = wcl.query(QP, {"c": p["code"], "f": [p["fight"]]})
        rep = ((r or {}).get("reportData") or {}).get("report")
        out[key] = dict(p, dmg=entries(rep["dmg"]), casts=entries(rep["casts"])) if rep else None
        save("packs.json", out)
        print(n, len(order), key, p["context"], p.get("dungeon"), p["enemies"], "enemies", flush=True)
    print("done", len(out), flush=True)


if __name__ == "__main__":
    {"find-raids": find_raids, "pull-raids": pull_raids, "find-packs": find_packs, "pull-packs": pull_packs}[sys.argv[1]]()
