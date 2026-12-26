#!/usr/bin/env python3
"""Builds Data_World.lua: who teaches, sells and rewards every recipe, and where they stand.

Inputs (not shipped with the addon):
  classic-db  https://github.com/cmangos/classic-db  (GPL-3.0)  unzip Full_DB/*.sql.gz to full.sql
  pfQuest     https://github.com/shagu/pfQuest       (MIT)      NPC/object coordinates
Usage: gen_world.py <full.sql> <pfQuest dir> <addon dir>     (needs: pip install lupa)
"""
import re, sys, collections
import lupa.lua51 as lupa

SQL, PFQ, ADDON = sys.argv[1:4]

# ---------------------------------------------------------------- SQL dump
WANT = {"creature_template", "npc_trainer", "npc_trainer_template", "npc_vendor", "npc_vendor_template",
        "quest_template", "creature_questrelation", "creature_involvedrelation", "gameobject_questrelation",
        "gameobject_involvedrelation", "item_template", "spell_template"}
cols, rows = {}, collections.defaultdict(list)
TOKEN = re.compile(r"\s*(?:'((?:[^'\\]|\\.|'')*)'|([^,()']+))\s*([,)])")

def parse_values(s, pos):
    n = len(s)
    while True:
        pos = s.find("(", pos)
        if pos < 0:
            return
        pos += 1
        row = []
        while True:
            m = TOKEN.match(s, pos)
            if not m:
                raise ValueError("bad row near " + s[pos:pos + 80])
            if m.group(1) is not None:
                row.append(m.group(1).replace("''", "'").replace("\\'", "'").replace('\\"', '"'))
            else:
                v = m.group(2).strip()
                row.append(None if v == "NULL" else (float(v) if "." in v or "e" in v else int(v)))
            pos = m.end()
            if m.group(3) == ")":
                break
        yield row
        while pos < n and s[pos] in ", \r\n":
            pos += 1
        if pos >= n or s[pos] != "(":
            return

text = open(SQL, encoding="utf-8", errors="replace").read()
for m in re.finditer(r"^CREATE TABLE `(\w+)` \((.*?)^\) ENGINE", text, re.M | re.S):
    if m.group(1) in WANT:
        cols[m.group(1)] = re.findall(r"^\s*`(\w+)`", m.group(2), re.M)
for m in re.finditer(r"^INSERT INTO `(\w+)` VALUES", text, re.M):
    t = m.group(1)
    if t in WANT:
        for r in parse_values(text, m.end()):
            rows[t].append(dict(zip(cols[t], r)))
del text

# ---------------------------------------------------------------- pfQuest
lua = lupa.LuaRuntime()
lua.execute("pfDB = setmetatable({}, {__index=function(t,k) local v = {} rawset(t,k,v) return v end})")
for f in ("db/units.lua", "db/objects.lua", "db/enUS/zones.lua", "db/enUS/objects.lua"):
    lua.execute(open(f"{PFQ}/{f}", encoding="utf-8").read())
pf = lua.globals().pfDB
ZONES = dict(pf["zones"]["enUS"].items())
PF_OBJ_NAMES = dict(pf["objects"]["enUS"].items())

def placed(kind, ident):
    """(zone, x, y, fac) of the first spawn with a named zone."""
    e = pf[kind]["data"][ident]
    if e is None:
        return None, None, None, None
    fac = e["fac"]
    coords = e["coords"]
    if coords is not None:
        for i in sorted(coords.keys()):
            c = coords[i]
            if c[3] in ZONES and not (c[1] == 0 and c[2] == 0):
                return ZONES[c[3]], c[1], c[2], fac
    return None, None, None, fac

# ---------------------------------------------------------------- addon recipes
recipes = []
for line in open(f"{ADDON}/Data_Vanilla.lua", encoding="utf-8"):
    m = re.match(r'\s*\{spell=(\d+),name="((?:[^"\\]|\\.)*)"', line)
    if m:
        rec = re.search(r",recipe=(\d+),", line)
        recipes.append(dict(spell=int(m.group(1)), name=m.group(2),
                            recipe=int(rec.group(1)) if rec else None, line=line))
assert len(recipes) > 1200
wanted = {r["spell"] for r in recipes}

# spell that teaches -> spell learned
teaches = collections.defaultdict(set)
for s in rows["spell_template"]:
    for i in (1, 2, 3):
        if s[f"Effect{i}"] == 36 and s[f"EffectTriggerSpell{i}"]:
            teaches[s["Id"]].add(s[f"EffectTriggerSpell{i}"])

def learned_by(spell):
    return teaches.get(spell, set()) | ({spell} & wanted)

items = {i["entry"]: i for i in rows["item_template"]}
item_teaches = collections.defaultdict(set)     # recipe item -> spells
for i in items.values():
    for n in range(1, 6):
        sp = i.get(f"spellid_{n}")
        if sp:
            for l in teaches.get(sp, ()):
                item_teaches[i["entry"]].add(l)
            if i.get(f"spelltrigger_{n}") == 6 and sp in wanted:
                item_teaches[i["entry"]].add(sp)

creatures = {c["Entry"]: c for c in rows["creature_template"]}

# ---------------------------------------------------------------- trainers and vendors
by_tpl = collections.defaultdict(list)
for t in rows["npc_trainer_template"]:
    by_tpl[t["entry"]].append(t["spell"])
direct = collections.defaultdict(list)
for t in rows["npc_trainer"]:
    direct[t["entry"]].append(t["spell"])

vend_tpl = collections.defaultdict(list)
for v in rows["npc_vendor_template"]:
    vend_tpl[v["entry"]].append(v["item"])
vend = collections.defaultdict(list)
for v in rows["npc_vendor"]:
    vend[v["entry"]].append(v["item"])

trainers, sellers = collections.defaultdict(set), collections.defaultdict(set)
for cid, c in creatures.items():
    spells = direct.get(cid, []) + by_tpl.get(c.get("TrainerTemplateId") or -1, [])
    for sp in spells:
        for l in learned_by(sp):
            if l in wanted:
                trainers[l].add(cid)
    for it in vend.get(cid, []) + vend_tpl.get(c.get("VendorTemplateId") or -1, []):
        sellers[it].add(cid)

# ---------------------------------------------------------------- quests
quests = {q["entry"]: q for q in rows["quest_template"]}

def rel(table, key):
    out = collections.defaultdict(list)
    for r in rows[table]:
        out[r["quest"]].append((key, r["id"]))
    return out

starts, ends = rel("creature_questrelation", "n"), rel("creature_involvedrelation", "n")
for k, v in rel("gameobject_questrelation", "o").items():
    starts[k] += v
for k, v in rel("gameobject_involvedrelation", "o").items():
    ends[k] += v
item_starts = collections.defaultdict(list)
for i in items.values():
    if i.get("startquest"):
        item_starts[i["startquest"]].append(("i", i["entry"]))

by_recipe_item, by_spell = collections.defaultdict(list), collections.defaultdict(list)
for r in recipes:
    if r["recipe"]:
        by_recipe_item[r["recipe"]].append(r["spell"])
spell_quests = collections.defaultdict(set)
for qid, q in quests.items():
    rew = [q.get(f"RewItemId{i}") for i in range(1, 5)] + [q.get(f"RewChoiceItemId{i}") for i in range(1, 7)]
    for it in filter(None, rew):
        for sp in by_recipe_item.get(it, []):
            spell_quests[sp].add(qid)
        for sp in item_teaches.get(it, ()):
            if sp in wanted:
                spell_quests[sp].add(qid)
    for key in ("RewSpell", "RewSpellCast"):
        if q.get(key):
            for l in learned_by(q[key]):
                if l in wanted:
                    spell_quests[l].add(qid)

# quest names already written in the recipe data (rewards sent by mail, repeatables, ...)
title_ids = collections.defaultdict(list)
for qid, q in quests.items():
    title_ids[(q.get("Title") or "").lower()].append(qid)
for r in recipes:
    if r["spell"] in spell_quests:
        continue
    for t in re.findall(r'[Qq]uest: ([^"]+)"', r["line"]):
        for qid in title_ids.get(t.lower(), []):
            spell_quests[r["spell"]].add(qid)

# drop test/unused quests that nobody can start or finish
for sp in list(spell_quests):
    spell_quests[sp] = {q for q in spell_quests[sp] if ends.get(q)}
    if not spell_quests[sp]:
        del spell_quests[sp]

ALLIANCE, HORDE = 1 | 4 | 8 | 64, 2 | 16 | 32 | 128
def side(q):
    m = q.get("RequiredRaces") or 0
    if m & ALLIANCE and not m & HORDE:
        return "Alliance"
    if m & HORDE and not m & ALLIANCE:
        return "Horde"
    return None

need_q = set()
def chain(qid):
    """Prerequisite quests, first to last."""
    out, seen, cur = [], {qid}, qid
    while True:
        prev = abs(quests[cur].get("PrevQuestId") or 0)
        if not prev or prev in seen or prev not in quests:
            break
        out.append(prev)
        seen.add(prev)
        cur = prev
    return out[::-1]

quest_ids = set().union(*spell_quests.values())
for qid in quest_ids:
    need_q.add(qid)
    need_q.update(chain(qid))

# ---------------------------------------------------------------- output
def lstr(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ") + '"'

npc_used, obj_used = set(), set()
def people(lst):
    out = []
    for kind, i in sorted(set(lst)):
        if kind == "n" and i in creatures:
            npc_used.add(i); out.append(str(i))
        elif kind == "o":
            obj_used.add(i); out.append(str(-i))       # negative = game object
        elif kind == "i" and i in items:
            out.append(lstr(items[i]["name"]))         # quest starts from an item
    return "{" + ",".join(out) + "}"

qlines = []
for qid in sorted(need_q):
    q = quests[qid]
    f = [f"t={lstr(q['Title'])}"]
    if q.get("MinLevel"):
        f.append(f"min={q['MinLevel']}")
    if (q.get("QuestLevel") or 0) > 0:
        f.append(f"lvl={q['QuestLevel']}")
    if side(q):
        f.append(f"f={lstr(side(q))}")
    f.append("from=" + people(starts.get(qid, []) + item_starts.get(qid, [])))
    f.append("to=" + people(ends.get(qid, [])))
    qlines.append(f"  [{qid}]={{{','.join(f)}}},")

def has_place(cid):
    return placed("units", cid)[0] is not None

def idlist(ids):
    keep = sorted(i for i in ids if has_place(i)) or sorted(ids)
    npc_used.update(keep)
    return "{" + ",".join(map(str, keep)) + "}"

lists, list_index = [], {}
def shared(ids):
    s = idlist(ids)
    if s not in list_index:
        lists.append(s); list_index[s] = len(lists)
    return list_index[s]

rlines = []
for r in sorted(recipes, key=lambda r: r["spell"]):
    sp, f = r["spell"], []
    if trainers.get(sp):
        f.append(f"t={shared(trainers[sp])}")
    if r["recipe"] and sellers.get(r["recipe"]):
        f.append(f"v={shared(sellers[r['recipe']])}")
    if spell_quests.get(sp):
        qs = sorted(spell_quests[sp])
        f.append("q={" + ",".join(map(str, qs)) + "}")
    if f:
        rlines.append(f"  [{sp}]={{{','.join(f)}}},")

pre = [f"  [{q}]={{{','.join(map(str, chain(q)))}}}," for q in sorted(quest_ids) if chain(q)]

def place_line(ident, name, kind, sub=None):
    z, x, y, fac = placed(kind, abs(ident))
    f = [f"n={lstr(name)}"]
    if sub:
        f.append(f"s={lstr(sub)}")
    if z:
        f.append(f"z={lstr(z)},x={x:g},y={y:g}")
    if fac in ("A", "H"):
        f.append('f="Alliance"' if fac == "A" else 'f="Horde"')
    return f"  [{ident}]={{{','.join(f)}}},"

nlines = [place_line(i, creatures[i]["Name"], "units", creatures[i].get("SubName")) for i in sorted(npc_used)]
nlines += [place_line(-i, PF_OBJ_NAMES.get(i, "Object"), "objects") for i in sorted(obj_used)]

out = """-- Aurelia Recipe Tracker: exact people and places behind every Vanilla recipe.
-- GENERATED by tools/gen_world.py - do not edit by hand.
--
-- LICENCE: GPL-3.0. Derived from CMaNGOS classic-db (GPL-3.0,
-- https://github.com/cmangos/classic-db); coordinates and factions from pfQuest (MIT,
-- https://github.com/shagu/pfQuest). Names are Blizzard's.
--
-- npcs[id]    = { n = name, s = title, z = zone, x, y, f = faction }  (negative id = object)
-- lists[i]    = { npc ids }              recipes[spell] = { t = trainer list, v = vendor list, q = { quest ids } }
-- quests[id]  = { t = title, min, lvl, f, from = { npc ids | "item name" }, to = { npc ids } }
-- chains[id]  = { prerequisite quest ids, first to last }
local ADDON, ns = ...

"""
# one table per chunk keeps every function far below the Lua 5.1 constant limit
for name, body in (("npcs", nlines), ("lists", [f"  {l}," for l in lists]), ("recipes", rlines),
                   ("quests", qlines), ("chains", pre)):
    out += "ns.world_%s = (function() return {\n%s\n} end)()\n\n" % (name, "\n".join(body))
open(f"{ADDON}/Data_World.lua", "w", encoding="utf-8").write(out)
print(f"recipes={len(rlines)} npcs={len(nlines)} quests={len(qlines)} questrecipes={len(spell_quests)} trainerrecipes={len(trainers)}")
