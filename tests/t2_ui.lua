-- Window, keys, sources, map marks, locale handling.
local ns = W.ns
local SILVERPINE = W.retail and 21 or 1421
local db = AureliaRecipesDB
local cur = db.chars["Testchar-Testrealm"]

if not W.retail then
  W.ok(cur.profs.Alchemy and cur.profs.Alchemy.rank == 42, "classic: professions known right after login")
  W.updates = 0
  W.fire("TRADE_SKILL_SHOW")
  W.flush()
  W.ok(W.updates < 20, "our own filter changes do not rescan for ever (" .. W.updates .. " updates)")
  W.eq(W.collapsed, true, "the collapsed header is put back")
  W.fire("CRAFT_SHOW")
  W.flush()
  W.eq(cur.profs.Enchanting.spells["Enchant Bracer - Minor Health"], 7418, "enchant spell id recorded")
end

local function recipe(prof, name)
  for _, r in ipairs(ns.vanilla[prof]) do
    if r.name == name then return r end
  end
end

-- every recipe of the data can be shown, listed, searched and marked without an error
local total, placed, quests, bad = 0, 0, 0, {}
for prof, list in pairs(ns.vanilla) do
  for _, r in ipairs(list) do
    total = total + 1
    local ok, err = pcall(function()
      ns.Sources(r, { both = true, expanded = { trainer = true, vendor = true } })
      ns.SearchText(r)
      if ns.BestPlace(r, true) then placed = placed + 1 end
      if ns.HasSource(r, "quest") then quests = quests + 1 end
    end)
    if not ok then bad[#bad + 1] = r.name .. ": " .. err end
  end
end
W.eq(#bad, 0, "all recipes resolve " .. (bad[1] or ""))
W.ok(total == 1242 and placed > 800 and quests >= 80, "coverage " .. total .. "/" .. placed .. "/" .. quests)
local unmapped = {}
for _, z in pairs(ns.world_npcs) do
  if z.z and z.x and not ns.ZONES[z.z] then unmapped[z.z] = true end
end
W.eq(next(unmapped), nil, "every zone with coordinates has a map id")

-- quest: giver and turn-in are different people
local potion = recipe("Alchemy", "Discolored Healing Potion")
W.faction = "Horde"
local roles = {}
for _, e in ipairs(ns.Sources(potion)) do
  if e.place then roles[e.place.role] = e.place end
end
W.eq(roles.Start and roles.Start.name, "Rane Yorick", "quest giver")
W.eq(roles["Turn in"] and roles["Turn in"].name, "Apothecary Renferrel", "quest turn-in")
W.eq(roles.Start and roles.Start.mapID, SILVERPINE, "Silverpine map id")
W.faction = "Alliance"
local hidden = true
for _, e in ipairs(ns.Sources(potion)) do
  if e.place and e.place.name == "Rane Yorick" then hidden = false end
end
W.ok(hidden, "Horde quest hidden for Alliance")

-- faction filter and lists of trainers
local mana = recipe("Alchemy", "Minor Mana Potion")
local horde, n = false, 0
for _, e in ipairs(ns.Sources(mana, { expanded = { trainer = true } })) do
  if e.place then
    n = n + 1
    if e.place.faction == "Horde" then horde = true end
  end
end
W.ok(n > 6 and not horde, "all own-faction trainers listed (" .. n .. ")")

-- the window
W.slash("/recipes browse alchemy")
W.ok(AureliaRecipesWindow.shown, "window open")
W.ok(W.findText("Elixir of Lion's Strength"), "list filled")
for _, f in ipairs(W.frames) do
  if f.kind == "FontString" and f.text:find("|cff|", 1, true) then W.ok(false, "broken colour code: " .. f.text) end
end

-- keys pass to the game unless the mouse is over the window
W.mouseOver = false
W.eq(W.key("DOWN"), "passed", "arrows stay with the game")
W.mouseOver = true
W.eq(W.key("DOWN"), "used", "down selects")
W.eq(db.ui.browse.spell, ns.vanilla.Alchemy[1].spell, "first recipe selected")
W.key("DOWN")
W.eq(db.ui.browse.spell, ns.vanilla.Alchemy[2].spell, "second")
W.key("END")
W.eq(db.ui.browse.spell, ns.vanilla.Alchemy[#ns.vanilla.Alchemy].spell, "End")
W.key("HOME")
W.key("PAGEDOWN")
W.eq(W.key("W"), "passed", "movement keys are never eaten")
W.ctrl = true
W.eq(W.key("F"), "used", "Ctrl+F")
W.ctrl = false
W.flush()
W.ok(W.focus and W.focus.kind == "EditBox", "search focused")
W.eq(W.key("TAB"), "used", "Tab switches tab")
W.shift = true
W.key("TAB")
W.shift = false

-- combat: no keyboard, no blocked calls
W.fire("PLAYER_REGEN_DISABLED")
W.combat = true
W.eq(W.key("DOWN"), "ignored", "keyboard off in combat")
AureliaRecipesWindow:Hide()
AureliaRecipesWindow:Show()
W.eq(AureliaRecipesWindow.keyboard, false, "reopened in combat: still off")
W.combat = false
W.fire("PLAYER_REGEN_ENABLED")
W.eq(AureliaRecipesWindow.keyboard, true, "back after combat")

W.mouseOver = false
W.eq(W.key("ESCAPE"), "used", "Escape closes")
W.eq(AureliaRecipesWindow.shown, false, "closed")
W.eq(#UISpecialFrames, 0, "nothing written into Blizzard tables")

-- map marks
W.faction = "Horde"
W.slash("/recipes where discolored healing")
W.eq(#db.ui.marks, 1, "where: quest giver marked")
W.eq(db.ui.marks[1].name, "Rane Yorick", "the giver")
W.eq(WorldMapFrame.mapID, SILVERPINE, "map opened on the zone")
W.ok(WorldMapFrame.shown, "world map shown")
ns.MarkAll(ns.Markable(potion), potion.name)
W.ok(#db.ui.marks >= 2, "mark all adds the turn-in")
local before = #db.ui.marks
ns.MarkAll(ns.Markable(potion), potion.name)
W.eq(#db.ui.marks, before, "no duplicates")
local pinned
for _, f in ipairs(W.frames) do
  if f.mark and f.shown then pinned = f end
end
W.ok(pinned, "a pin is drawn")
WorldMapFrame:SetMapID(1415)
local any = false
for _, f in ipairs(W.frames) do
  if f.mark and f.shown then any = true end
end
W.ok(any, "pins on the continent map")
ns.Unmark(db.ui.marks[1])
W.eq(#db.ui.marks, before - 1, "unmark")
W.slash("/recipes clear")
W.eq(#db.ui.marks, 0, "clear")

-- buttons of the detail pane
W.click("Want")
W.ok(db.ui.wanted[potion.spell], "wanted")
W.click("Show on map")
W.eq(#db.ui.marks, 1, "button marks")
W.click("Start:")
W.ok(#db.ui.marks >= 1, "clicking a person marks")
W.shift = true
ChatFrame_OpenChat = function(t) W.said = t end
W.click("Turn in:")
W.shift = false
W.ok(W.said and W.said:find("Apothecary Renferrel", 1, true), "shift-click puts it in chat")
W.click("Map marks")
W.ok(W.findText("Clear all marks"), "marks tab")
W.click("All Recipes")

-- item names that arrive late are redrawn
W.noItems = true
W.slash("/recipes browse tailoring")
AureliaRecipesWindow.shown = true
W.key("HOME")
W.mouseOver = true
W.key("HOME")
W.ok(W.findText("item #"), "placeholder while loading")
W.noItems = false
W.fire("GET_ITEM_INFO_RECEIVED")
W.flush()
W.ok(not W.findText("item #"), "names filled in")

-- known recipes open in the browser
if not W.retail then
  W.slash("/recipes find bracer")
  W.click("Enchant Bracer - Minor Health")
  W.ok(W.findText("Where it comes from"), "opened from Known")
end

-- skill-up colours
local mace = recipe("Blacksmithing", "Copper Mace")
W.eq(mace.skill, 15, "trainer skill of Copper Mace")
W.eq(ns.Difficulty(mace, 1), "locked", "too low")
W.eq(ns.Difficulty(mace, 15), "orange", "orange")
W.eq(ns.Difficulty(mace, 55), "yellow", "yellow")
W.eq(ns.Difficulty(mace, 75), "green", "green")
W.eq(ns.Difficulty(mace, 95), "gray", "gray")

-- shopping list adds up reagents
db.ui.wanted = { [mace.spell] = true, [recipe("Blacksmithing", "Copper Axe").spell] = true }
local list, n = ns.ShoppingList()
W.eq(n, 2, "two wanted")
W.eq(list[1][2], 12, "copper bars added up")
W.slash("/recipes shopping")
db.ui.wanted = {}
W.slash("/recipes shopping")

-- another character in the browser, then forgotten
db.chars["Alt-Testrealm"] = { name = "Alt", realm = "Testrealm", profs = {
  Alchemy = { rank = 100, recipes = { ["Elixir of Minor Defense"] = true } } } }
ns.Rebuild()
local set, rank = ns.LearnedHere("Alchemy", "Alt-Testrealm")
W.ok(rank == 100 and ns.IsLearned(set, "Alchemy", recipe("Alchemy", "Elixir of Minor Defense")), "alt's recipes")
W.eq(#ns.Characters(), 2, "two characters")
W.eq(ns.FindCharacter("alt"), "Alt-Testrealm", "found by name")
W.eq(ns.FindCharacter("testchar"), nil, "never the current character")
W.slash("/recipes browse alchemy")
W.slash("/recipes forget alt")
W.click("Yes")
W.eq(db.chars["Alt-Testrealm"], nil, "forgotten")

W.slash("/recipes help")
W.slash("/recipes tooltip")
W.slash("/recipes tooltip")
W.slash("/recipes minimap")
W.slash("/recipes minimap")
AureliaRecipes_Binding("toggle")
AureliaRecipes_Binding("toggle")
AureliaRecipes_Binding("search")
W.flush()
AureliaRecipes_Binding("clear")
for _, m in ipairs(W.chat) do
  if m:find("failed", 1, true) then W.ok(false, m) end
end
