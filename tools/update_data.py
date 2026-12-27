#!/usr/bin/env python3
"""Corrects and completes Data_Vanilla.lua from the game data. Safe to run again.

- learn skill of trainer recipes   classic-db npc_trainer
- yellow= / gray= (skill-up)       SkillLineAbility of the Classic Era client
- train= / buy= (price in copper)  classic-db npc_trainer / item_template
- drops deprecated recipes and deprecated recipe items, tidies source notes

Inputs (not shipped with the addon):
  full.sql              from https://github.com/cmangos/classic-db  (GPL-3.0)
  SkillLineAbility.csv  https://wago.tools/db2/SkillLineAbility/csv?product=wow_classic_era
Usage: update_data.py <full.sql> <SkillLineAbility.csv> <addon dir>
Run gen_world.py afterwards.
"""
import collections, csv, os, re, sys

SQL, SLA, ADDON = sys.argv[1:4]
PROF = {171: "Alchemy", 164: "Blacksmithing", 185: "Cooking", 333: "Enchanting", 202: "Engineering",
        129: "First Aid", 356: "Fishing", 165: "Leatherworking", 186: "Mining", 197: "Tailoring"}

# reuse the SQL dump reader of gen_world.py
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen_world.py"), encoding="utf-8").read()
exec("TOKEN = " + src.split("TOKEN = ")[1].split("text = open(")[0])

WANT = {"npc_trainer", "npc_trainer_template", "item_template", "spell_template"}
text = open(SQL, encoding="utf-8", errors="replace").read()
cols, rows = {}, collections.defaultdict(list)
for m in re.finditer(r"^CREATE TABLE `(\w+)` \((.*?)^\) ENGINE", text, re.M | re.S):
    if m.group(1) in WANT:
        cols[m.group(1)] = re.findall(r"^\s*`(\w+)`", m.group(2), re.M)
for m in re.finditer(r"^INSERT INTO `(\w+)` VALUES", text, re.M):
    if m.group(1) in WANT:
        for r in parse_values(text, m.end()):
            rows[m.group(1)].append(dict(zip(cols[m.group(1)], r)))
del text

spells = {s["Id"]: s for s in rows["spell_template"]}
items = {i["entry"]: i for i in rows["item_template"]}

trainer = collections.defaultdict(list)     # spell learned -> [(skill, cost)]
for t in rows["npc_trainer"] + rows["npc_trainer_template"]:
    s = spells.get(t["spell"])
    taught = [s[f"EffectTriggerSpell{i}"] for i in (1, 2, 3) if s and s.get(f"Effect{i}") == 36]
    for sp in taught or [t["spell"]]:
        trainer[sp].append((t.get("reqskillvalue") or 0, t.get("spellcost") or 0))

prof_id = {v: k for k, v in PROF.items()}
ability = {}
for x in csv.DictReader(open(SLA, encoding="utf-8")):
    ability[(int(x["SkillLine"]), int(x["Spell"]))] = (
        int(x["TrivialSkillLineRankLow"]), int(x["TrivialSkillLineRankHigh"]))


def common(values):
    return collections.Counter(values).most_common(1)[0][0]


def deprecated(item):
    return item in items and items[item]["name"].startswith("Deprecated")


def tidy(line):
    line = re.sub(r',e="\+\d+ more trainers"', "", line)
    line = re.sub(r"world drop: (\d+) creature types in CMaNGOS loot tables",
                  r"can drop from many creatures (\1 kinds)", line)
    return line.replace("gameobject loot (chest/object)", "found in chests and objects")


stats = collections.Counter()


def fix(line, prof):
    m = re.match(r"\s*\{spell=(\d+),", line)
    spell = int(m.group(1))
    item = re.search(r",item=(\d+),", line)
    if item and deprecated(int(item.group(1))):
        stats["deprecated recipe removed"] += 1
        return None
    line = tidy(re.sub(r",(yellow|gray|train|buy)=\d+", "", line))
    recipe = re.search(r",recipe=(\d+),", line)
    if recipe and deprecated(int(recipe.group(1))):
        line = line.replace(recipe.group(0), ",", 1)
        recipe = None
        stats["deprecated recipe item removed"] += 1
    skill = int(re.search(r",skill=(\d+),", line).group(1))
    extra = ""
    from_trainer = 't="trainer"' in line
    if not recipe:
        need = [s for s, _ in trainer.get(spell, []) if s]
        if need and skill not in need:
            skill = common(need)
            line = re.sub(r",skill=\d+,", f",skill={skill},", line, count=1)
            stats["skill corrected"] += 1
    low, high = ability.get((prof_id[prof], spell), (0, 0))
    if high:
        extra += f",yellow={max(skill, low)},gray={max(skill, high)}"
    if from_trainer and trainer.get(spell):
        cost = common([c for _, c in trainer[spell]])
        if cost:
            extra += f",train={cost}"
    if recipe and 't="vendor"' in line:
        price = items.get(int(recipe.group(1)), {}).get("BuyPrice")
        if price:
            extra += f",buy={price}"
    return re.sub(r"(,skill=\d+)", r"\1" + extra, line, count=1)


path = os.path.join(ADDON, "Data_Vanilla.lua")
out, block, prof = [], [], None


def flush():
    block.sort(key=lambda l: int(re.search(r",skill=(\d+)", l).group(1)))   # stable
    out.extend(block)
    block.clear()


for line in open(path, encoding="utf-8").read().split("\n"):
    if re.match(r"\s*\{spell=\d+,", line):
        new = fix(line, prof)
        if new:
            block.append(new)
        continue
    flush()
    for name in PROF.values():
        if re.match(r'\s*(\["%s"\]|%s)\s*=\s*\{' % (name, name), line) or \
           re.match(r'\s*ns\.vanilla(\["%s"\]|\.%s)\s*=' % (name, name), line):
            prof = name
    out.append(line)
flush()
open(path, "w", encoding="utf-8", newline="\n").write("\n".join(out))
print(dict(stats))
