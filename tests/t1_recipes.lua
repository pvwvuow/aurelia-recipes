-- Recipe Tracker: scanning, tooltips for recipes and crafted items, search, unlearning.
local ns = W.ns
local db = AureliaRecipesDB
local key = "Testchar-Testrealm"
W.ok(type(db) == "table", "saved variables exist")
local c = db.chars[key]
W.ok(c and c.profs, "character saved")

W.fire("TRADE_SKILL_SHOW")
W.flush()
local t = c.profs.Tailoring
W.ok(t, "Tailoring recorded")
W.eq(t.recipes["Runecloth Bag"], 14046, "recipe with its crafted item")
W.eq(t.rank, 265, "skill rank")
W.eq(t.recipes["Tailoring"], nil, "headers are not recipes")
if W.retail then
  W.eq(t.recipes["Not Learned Yet"], nil, "unlearned recipes are skipped")
  W.eq(t.child, "Midnight Tailoring", "expansion skill line")
else
  W.fire("CRAFT_SHOW")
  W.flush()
  W.ok(c.profs.Enchanting and c.profs.Enchanting.recipes["Enchant Bracer - Minor Health"], "Enchanting from the craft window")
end

-- two alts: one can learn the pattern, one needs more skill
db.chars["Highalt-Testrealm"] = { name = "Highalt", realm = "Testrealm", class = "PRIEST", profs = { Tailoring = { rank = 280, max = 300, recipes = {} } } }
db.chars["Lowalt-Testrealm"] = { name = "Lowalt", realm = "Testrealm", class = "ROGUE", profs = { Tailoring = { rank = 200, max = 225, recipes = {} } } }
ns.Rebuild()
local out = ns.TooltipFor(14468, { "Pattern: Runecloth Bag", "Requires Tailoring (260)" })
local all = table.concat(out, "\n")
W.ok(all:find("Known by", 1, true) and all:find("Testchar", 1, true), "known by this character")
W.ok(all:find("Can learn now", 1, true) and all:find("Highalt", 1, true), "Highalt can learn it")
W.ok(all:find("Needs more skill", 1, true) and all:find("200/260", 1, true), "Lowalt needs more skill")

-- Retail names the expansion: "Requires Outland Tailoring (300)" must still find Tailoring
local exp = table.concat(ns.TooltipFor(14468, { "Pattern: Runecloth Bag", "Requires Outland Tailoring (300)" }), "\n")
W.ok(exp:find("Has the profession", 1, true) and exp:find("Highalt", 1, true) and exp:find("Lowalt", 1, true),
  "an expansion-qualified requirement still finds the profession")
W.ok(not exp:find("None of your characters", 1, true), "and does not claim nobody has it")

local lines = W.showItem(GameTooltip, 14468)
W.ok(table.concat(lines, "\n"):find("Highalt", 1, true), "the real tooltip shows it too")
local crafted = table.concat(ns.TooltipFor(14046, { "Runecloth Bag" }), "\n")
W.ok(crafted:find("Crafted by", 1, true) and crafted:find("Testchar", 1, true), "crafted item shows the crafter")

W.eq(#ns.Search("rune"), 1, "search finds the recipe")
W.eq(#ns.Search("r"), 0, "one letter is not a search")
W.slash("/recipes find rune")
W.ok(W.findText("Runecloth Bag"), "the window lists it")

-- unlearning: Retail drops professions the character no longer has
c.profs.Mining = { rank = 1, max = 75, recipes = {} }
W.fire("SKILL_LINES_CHANGED")
if W.retail then
  W.eq(c.profs.Mining, nil, "an unlearned profession is dropped")
  W.ok(c.profs.Tailoring, "a known profession stays")
else
  W.ok(c.profs.Mining, "Classic never drops (collapsed skill headers hide lines)")
end
ns.Forget(key, "Tailoring")
W.eq(c.profs.Tailoring, nil, "forget by hand")
W.eq(#ns.Search("rune"), 0, "and the index follows")
