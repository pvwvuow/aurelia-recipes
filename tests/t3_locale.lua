-- A German client: translated profession names, English recipe data.
local ns = W.ns
local cur = AureliaRecipesDB.chars["Testchar-Testrealm"]
W.eq(ns.CanonProf("Schneiderei"), "Tailoring", "translated profession")
W.ok(cur.profs.Alchimie and cur.profs.Alchimie.rank == 42, "profession from the skill list")
W.tradeName = "Schneiderei"
W.fire("TRADE_SKILL_SHOW")
W.flush()
local set, rank = ns.LearnedHere("Tailoring")
W.eq(rank, 265, "rank under the translated name")
for _, r in ipairs(ns.vanilla.Tailoring) do
  if r.name == "Runecloth Bag" then
    set.names = {} -- the client's names would be German
    W.ok(ns.IsLearned(set, "Tailoring", r), "learned by crafted item")
    W.eq(#ns.WhoKnowsRecipe("Tailoring", r), 1, "who knows, by item")
  end
end
