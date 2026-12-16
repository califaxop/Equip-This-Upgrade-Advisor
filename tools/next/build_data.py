"""Builds EquipThisNext/Data/Generated.lua from WoW: Forever's own client tables (wago.tools, product
wowf): what the game's data says about item procs, weapon imbues and abilities. Every value here is
read from a table; nothing is typed in by hand. In game, the addon prefers what the game itself shows
(spell descriptions) and uses these where the game shows nothing (proc chances, internal cooldowns,
ability cooldowns).

  python tools/next/build_data.py <build> [csv folder]
    with a csv folder (one <Table>.csv per table, as wago.tools serves them), nothing is downloaded.
"""
import csv, io, os, re, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "EquipThisNext", "Data", "Generated.lua"))
WAGO = "https://wago.tools/db2/{}/csv?build={}"
ON_EQUIP, ON_USE = "1", "0"


def table(name, build, folder):
    if folder:
        with open(os.path.join(folder, name + ".csv"), encoding="utf-8") as f:
            return list(csv.DictReader(f))
    req = urllib.request.Request(WAGO.format(name, build), headers={"User-Agent": "EquipThisNext-data-builder"})
    with urllib.request.urlopen(req, timeout=300) as r:
        return list(csv.DictReader(io.StringIO(r.read().decode("utf-8"))))


def num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return 0.0


def fmt(x):
    x = round(float(x), 4)
    return str(int(x)) if x == int(x) else repr(x)


def main():
    build = sys.argv[1]
    folder = sys.argv[2] if len(sys.argv) > 2 else None
    T = lambda n: table(n, build, folder)
    effects = {}
    for r in T("SpellEffect"):
        if r["DifficultyID"] in ("0", ""):
            effects.setdefault(r["SpellID"], []).append(r)
    ppm = {r["ID"]: num(r["BaseProcRate"]) for r in T("SpellProcsPerMinute")}
    aura = {}
    for r in T("SpellAuraOptions"):
        if r["DifficultyID"] in ("0", ""):
            aura[r["SpellID"]] = {"chance": num(r["ProcChance"]), "icd": num(r["ProcCategoryRecovery"]) / 1000,
                                  "ppm": ppm.get(r["SpellProcsPerMinuteID"], 0)}
    levels = {r["SpellID"]: r for r in T("SpellLevels") if r.get("DifficultyID", "0") in ("0", "")}
    cds = {r["SpellID"]: r for r in T("SpellCooldowns") if r["DifficultyID"] in ("0", "")}
    names = {r["ID"]: r["Name_lang"] for r in T("SpellName")}
    descs = {r["ID"]: r.get("Description_lang") or "" for r in T("Spell")}

    # item procs: an item's on-equip spell's aura (chance per qualifying hit, procs a minute, internal cooldown)
    item_effects = {r["ID"]: r for r in T("ItemEffect")}
    procs = {}
    for r in T("ItemXItemEffect"):
        e = item_effects.get(r["ItemEffectID"])
        if not e or e["TriggerType"] != ON_EQUIP:
            continue
        a = aura.get(e["SpellID"])
        if not a or not (0 < a["chance"] < 100 or a["ppm"] > 0 or a["icd"] > 0):
            continue  # (100% with no rate: the real rate is kept on the server)
        procs[int(r["ItemID"])] = a

    # weapon imbues: temporary enchants, the spell they run while on the weapon, its chance and internal cooldown
    casts = {}
    for sid, effs in effects.items():
        for e in effs:
            if e["Effect"] in ("54", "360") and e["EffectMiscValue_0"] not in ("0", ""):
                casts.setdefault(e["EffectMiscValue_0"], []).append(int(sid))
    imbues = {}
    for r in T("SpellItemEnchantment"):
        name = r["Name_lang"] or ""
        kind = next((k for k in ("Windfury", "Flametongue", "Frostbrand", "Rockbiter") if name.startswith(k)), None)
        if not kind or num(r["Duration"]) <= 0:
            continue
        spell = r["EffectArg_0"]
        a = aura.get(spell, {})
        imb = {"kind": kind.lower(), "name": name, "spells": sorted(casts.get(r["ID"], [])),
               "chance": num(r["EffectPointsMin_0"]) or a.get("chance", 0), "icd": a.get("icd", 0), "spell": int(num(spell))}
        if kind == "Windfury":
            # extra attacks: the "$<spell>s2" its description names (an add-extra-attacks effect, type 19)
            m = re.search(r"\$(\d+)s2 extra", descs.get(spell, ""))
            for e in effects.get(m.group(1) if m else "", []):
                if e["Effect"] == "19":
                    imb["attacks"] = num(e["EffectBasePointsF"])
            # its attack power: the spell named in its description ("$8233s1 extra melee attack power")
            ap_spell = None
            for e in effects.get(spell, []):
                if e["EffectAura"] in ("4", "99") and num(e["EffectBasePointsF"]) > 0:
                    ap_spell = spell
                    lv = levels.get(spell, {})
                    imb["ap"] = {"base": num(e["EffectBasePointsF"]), "perLevel": num(e["EffectRealPointsPerLevel"]),
                                 "baseLevel": num(lv.get("BaseLevel")), "maxLevel": num(lv.get("MaxLevel"))}
                    break
        imbues[int(r["ID"])] = imb

    # abilities: weapon strikes (weapon damage %) and their cooldowns
    abilities = {}
    for sid in ("17364",):  # Stormstrike
        a = {"name": names.get(sid, "")}
        for e in effects.get(sid, []):
            if e["Effect"] == "31":
                a["weaponPct"] = num(e["EffectBasePointsF"])
            if e["Effect"] == "6" and e["EffectAura"] == "271":
                a["natureBonusPct"] = num(e["EffectBasePointsF"])
        c = cds.get(sid, {})
        a["cooldown"] = max(num(c.get("RecoveryTime")), num(c.get("CategoryRecoveryTime"))) / 1000
        abilities[int(sid)] = a

    # class spells that deal damage or heal: coefficients, ranks' base values, cast times, cooldowns
    misc = {r["SpellID"]: r for r in T("SpellMisc") if r.get("DifficultyID", "0") in ("0", "")}
    manacost = {}
    for r in T("SpellPower"):
        if r["PowerType"] in ("0", "") and num(r["ManaCost"]) > 0:
            manacost[r["SpellID"]] = num(r["ManaCost"])
    category = {r["SpellID"]: r["Category"] for r in T("SpellCategories") if r.get("DifficultyID", "0") in ("0", "") and r["Category"] not in ("0", "")}
    casttimes = {r["ID"]: num(r["Base"]) for r in T("SpellCastTimes")}
    durations = {r["ID"]: num(r["Duration"]) for r in T("SpellDuration")}
    SCHOOL = {1: "Physical", 2: "Holy", 4: "Fire", 8: "Nature", 16: "Frost", 32: "Shadow", 64: "Arcane"}
    class_spells = set()
    spell_mask = {}
    for r in T("SkillLineAbility"):
        if r["ClassMask"] not in ("0", ""):
            class_spells.add(r["Spell"])
            spell_mask[r["Spell"]] = spell_mask.get(r["Spell"], 0) | int(num(r["ClassMask"]))

    def parts(sid):
        """the spell's own damage/heal effects: direct and periodic"""
        out = {}
        for e in effects.get(sid, []):
            coef = num(e["EffectBonusCoefficient"])
            if e["Effect"] in ("2", "10"):  # school damage, heal
                out["kind"] = "heal" if e["Effect"] == "10" else "damage"
                out["direct"] = {"base": num(e["EffectBasePointsF"]), "perLevel": num(e["EffectRealPointsPerLevel"]),
                                 "variance": num(e["Variance"]), "coef": coef}
            elif e["Effect"] == "6" and e["EffectAura"] in ("3", "8") and num(e["EffectAuraPeriod"]) > 0:
                out.setdefault("kind", "heal" if e["EffectAura"] == "8" else "damage")
                m = misc.get(sid, {})
                d = durations.get(m.get("DurationIndex"), 0)
                out["dot"] = {"tick": num(e["EffectBasePointsF"]), "ticks": int(d // num(e["EffectAuraPeriod"])) if d > 0 else 0,
                              "coef": coef, "period": num(e["EffectAuraPeriod"]) / 1000}
        return out

    spells = {}
    for sid in class_spells:
        p_ = parts(sid)
        linked = None
        if not p_:
            m = re.search(r"\$(\d+)s1 \w+ damage", descs.get(sid, ""))
            if m and m.group(1) in effects:
                p_ = parts(m.group(1))
                linked = m.group(1)
        if not p_ or not any(x.get("coef", 0) > 0 for x in (p_.get("direct", {}), p_.get("dot", {}))):
            continue
        if int(num(misc.get(linked or sid, {}).get("SchoolMask"))) == 1:
            continue  # (physical: a coefficient of 1 there is the weapon / attack power, not spell power)
        m = misc.get(linked or sid, {}) if linked else misc.get(sid, {})
        mm = misc.get(sid, {})
        c = cds.get(sid, {})
        lv = levels.get(sid, {})
        spells[int(sid)] = dict(p_, name=names.get(sid, ""), school=SCHOOL.get(int(num(m.get("SchoolMask"))), "?"),
                                cast=casttimes.get(mm.get("CastingTimeIndex"), 0) / 1000,
                                cooldown=max(num(c.get("RecoveryTime")), num(c.get("CategoryRecoveryTime"))) / 1000,
                                gcd=num(c.get("StartRecoveryTime")) / 1000 if c else 1.5,
                                level=num(lv.get("SpellLevel")), baseLevel=num(lv.get("BaseLevel")), maxLevel=num(lv.get("MaxLevel")),
                                linked=int(linked) if linked else None, mask=spell_mask.get(sid, 0), manaCost=manacost.get(sid),
                                category=int(category[sid]) if sid in category and num(c.get("CategoryRecoveryTime")) > 0 else None)

    # physical abilities (weapon %, normalized weapon damage, weapon damage + bonus, physical school
    # damage) by name, per class (ChrClasses ID -> mask bit 1 << (ID - 1)); ranged: a ranged attack
    CLASSES = {1: "WARRIOR", 2: "PALADIN", 3: "HUNTER", 4: "ROGUE", 5: "PRIEST", 7: "SHAMAN", 8: "MAGE", 9: "WARLOCK", 11: "DRUID"}
    sla_mask = {}
    for r in T("SkillLineAbility"):
        if r["ClassMask"] not in ("0", ""):
            sla_mask[r["Spell"]] = sla_mask.get(r["Spell"], 0) | int(num(r["ClassMask"]))
    physical = {}
    for sid, mask in sla_mask.items():
        kinds = set()
        for e in effects.get(sid, []):
            if e["Effect"] in ("17", "31", "58", "121"):
                kinds.add(e["Effect"])
            elif e["Effect"] == "2" and int(num(misc.get(sid, {}).get("SchoolMask"))) == 1:
                kinds.add("2")
        if not kinds:
            continue
        name = names.get(sid, "")
        if not name:
            continue
        cls = [c for i, c in CLASSES.items() if mask & (1 << (i - 1))]
        ranged = int(num(misc.get(sid, {}).get("RangeIndex"))) not in (0, 1, 2) and "58" in kinds and "Shot" in name or name in ("Auto Shot", "Shoot", "Multi-Shot", "Aimed Shot")
        cur = physical.setdefault(name, {"classes": set(), "ranged": False})
        cur["classes"].update(cls)
        cur["ranged"] = cur["ranged"] or bool(ranged)
    # (6.0.1) summons[spellID] = the class spell that summons what casts it: the spells a class
    # spell's description points to ($3606s1: Searing Totem's) that are named "Attack", as your own
    # auto attack (6603) is. Blizzard's meter lists a totem's damage under you; when it gives no
    # creature name, these keep it out of your auto attacks.
    summons = {}
    for sid in sla_mask:
        for ref in set(re.findall(r"\$(\d+)[a-zA-Z]", descs.get(sid, ""))):
            if ref != "6603" and names.get(ref) == "Attack" and names.get(sid):
                summons.setdefault(int(ref), names[sid])

    # abilities whose damage the game says is "increased by your Block Value" (Shield Slam on
    # Forever): each rank's base damage (its school damage effect) and the level it's learned at;
    # the block value is added to it (5.4.0)
    block_value = {}
    for sid, d in descs.items():
        if "increased by your Block Value" not in d:
            continue
        base = [num(e["EffectBasePointsF"]) for e in effects.get(sid, []) if e["Effect"] == "2"]
        name = names.get(sid, "")
        if not (base and name):
            continue
        lv = levels.get(sid, {})
        block_value.setdefault(name, []).append((int(sid), base[0], num(lv.get("BaseLevel")) or num(lv.get("SpellLevel"))))

    # forms that raise the armor from items (Bear Form, Dire Bear Form on Forever): the description's
    # "Armor contribution from items by $<passive>s<n>%" -> that passive spell's effect n (5.4.0)
    item_armor = {}
    for sid, d in descs.items():
        m = re.search(r"Armor contribution from items by \$(\d+)s(\d)%", d)
        name = names.get(sid, "")
        if not (m and name):
            continue
        idx = str(int(m.group(2)) - 1)
        for e in effects.get(m.group(1), []):
            if e["EffectIndex"] == idx:
                item_armor[name] = num(e["EffectBasePointsF"])

    # threat modifiers (aura 10, "mod threat": % per school mask)
    threat = {}
    for sid, effs in effects.items():
        for e in effs:
            if e["Effect"] == "6" and e["EffectAura"] == "10" and num(e["EffectBasePointsF"]) != 0:
                threat.setdefault(int(sid), {"name": names.get(sid, ""), "mods": []})["mods"].append(
                    (num(e["EffectBasePointsF"]), int(num(e["EffectMiscValue_0"]))))

    L = ["-- AUTO GENERATED by tools/next/build_data.py from WoW: Forever's client tables: do not edit.",
         "-- itemProcs[itemID] = { chance = % per qualifying hit, ppm = procs a minute, icd = internal cooldown (s) }",
         "-- imbues[enchantID] = { kind, name, spells = the spells that put it on, chance, icd, spell, ap = { base,",
         "--   perLevel, baseLevel, maxLevel } }   abilities[spellID] = { weaponPct, cooldown (s), natureBonusPct }",
         "local _, ns = ...", "ns.GENERATED = {", '  build = "%s",' % build, "  itemProcs = {"]
    for i in sorted(procs):
        a = procs[i]
        L.append("    [%d] = { chance = %s, ppm = %s, icd = %s }," % (i, fmt(a["chance"]), fmt(a["ppm"]), fmt(a["icd"])))
    L.append("  },")
    L.append("  imbues = {")
    for i in sorted(imbues):
        m = imbues[i]
        ap = m.get("ap")
        aps = (", attacks = %s" % fmt(m["attacks"])) if m.get("attacks") else ""
        aps += (", ap = { base = %s, perLevel = %s, baseLevel = %s, maxLevel = %s }" % (fmt(ap["base"]), fmt(ap["perLevel"]), fmt(ap["baseLevel"]), fmt(ap["maxLevel"]))) if ap else ""
        L.append('    [%d] = { kind = "%s", name = "%s", spells = { %s }, chance = %s, icd = %s, spell = %d%s },' % (
            i, m["kind"], m["name"].replace('"', '\\"'), ", ".join(map(str, m["spells"])), fmt(m["chance"]), fmt(m["icd"]), m["spell"], aps))
    L.append("  },")
    L.append("  -- spells[spellID] = { name, kind = damage|heal, school, direct = { base, perLevel, variance, coef },")
    L.append("  --   dot = { tick, ticks, coef (per tick) }, cast, cooldown, gcd (s), level, baseLevel, maxLevel, linked }")
    L.append("  spells = {")
    def tbl(d):
        return "{ " + ", ".join("%s = %s" % (k, fmt(v)) for k, v in d.items()) + " }"
    for i in sorted(spells):
        x = spells[i]
        cells = ['name = "%s"' % x["name"].replace('"', '\\"'), 'kind = "%s"' % x["kind"], 'school = "%s"' % x["school"]]
        if "direct" in x: cells.append("direct = " + tbl(x["direct"]))
        if "dot" in x: cells.append("dot = " + tbl(x["dot"]))
        cells += ["cast = %s" % fmt(x["cast"]), "cooldown = %s" % fmt(x["cooldown"]), "gcd = %s" % fmt(x["gcd"]),
                  "level = %s" % fmt(x["level"]), "baseLevel = %s" % fmt(x["baseLevel"]), "maxLevel = %s" % fmt(x["maxLevel"])]
        if x["linked"]: cells.append("linked = %d" % x["linked"])
        if x["mask"]: cells.append("classMask = %d" % x["mask"])
        if x["manaCost"]: cells.append("mana = %s" % fmt(x["manaCost"]))
        if x["category"]: cells.append("category = %d" % x["category"])  # (spells of a category share their cooldown)
        L.append("    [%d] = { %s }," % (i, ", ".join(cells)))
    L.append("  },")
    L.append("  -- physical[name] = { classes = { CLASS = true }, ranged }: abilities that hit with the weapon or for physical damage")
    L.append("  physical = {")
    for n in sorted(physical):
        x = physical[n]
        L.append('    ["%s"] = { classes = { %s }, ranged = %s },' % (n.replace('"', '\\"'), ", ".join("%s = true" % c for c in sorted(x["classes"])), "true" if x["ranged"] else "false"))
    L.append("  },")
    L.append("  -- summons[spellID] = name: spells named \"Attack\" (as auto attack is) that a summoned totem casts")
    L.append("  summons = {")
    for i in sorted(summons):
        L.append('    [%d] = "%s",' % (i, summons[i].replace('"', '\\"')))
    L.append("  },")
    L.append("  -- blockValue[name] = { { spellID, base, level } } (by rank): damage \"increased by your Block Value\" (base + it)")
    L.append("  blockValue = {")
    for n in sorted(block_value):
        L.append('    ["%s"] = { %s },' % (n.replace('"', '\\"'), ", ".join("{ %d, %s, %s }" % (i, fmt(b), fmt(lv)) for i, b, lv in sorted(block_value[n], key=lambda x: x[1]))))
    L.append("  },")
    L.append("  -- itemArmor[form name] = % more armor from items while in that form")
    L.append("  itemArmor = {")
    for n in sorted(item_armor):
        L.append('    ["%s"] = %s,' % (n.replace('"', '\\"'), fmt(item_armor[n])))
    L.append("  },")
    L.append("  -- threat[spellID] = { name, mods = { { pct, schoolMask } } }: auras that change the threat you make")
    L.append("  threat = {")
    for i in sorted(threat):
        t = threat[i]
        L.append('    [%d] = { name = "%s", mods = { %s } },' % (i, t["name"].replace('"', '\\"'),
                 ", ".join("{ %s, %d }" % (fmt(p_), m) for p_, m in t["mods"])))
    L.append("  },")
    L.append("  abilities = {")
    for i in sorted(abilities):
        a = abilities[i]
        L.append('    [%d] = { name = "%s", weaponPct = %s, cooldown = %s, natureBonusPct = %s },' % (
            i, a["name"], fmt(a.get("weaponPct", 0)), fmt(a["cooldown"]), fmt(a.get("natureBonusPct", 0))))
    L.append("  },")
    L.append("}")
    with open(OUT, "w", newline="\n") as f:
        f.write("\n".join(L) + "\n")
    print("item procs %d, imbues %d, abilities %d -> %s" % (len(procs), len(imbues), len(abilities), OUT))


if __name__ == "__main__":
    main()
