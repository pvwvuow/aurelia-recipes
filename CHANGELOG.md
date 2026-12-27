# Changelog

## 1.2.0

### New
- Character dropdown in the All Recipes browser: see what any of your alts has learned or can learn.
- Skill-up colours (orange, yellow, green, grey) on the skill column, with the exact numbers in
  the detail pane.
- Trainer cost and vendor price of recipes.
- Shopping list for wanted recipes (Wanted filter, or `/recipes shopping`).
- `/recipes forget <character>` removes a deleted or renamed character.

### Fixed
- A Kit sync had again overwritten the taint-free Escape and confirm dialog and the in-window keys.
- Wrong learn skill of 16 Blacksmithing recipes (for example Copper Mace is 15, not 30, and
  Runed Copper Bracers is 90, not 65).
- Removed the deprecated BKP "Impact" Shot and a deprecated recipe item on Elixir of Minor Fortitude.
- A filtered Enchanting window could make a scan forget recipes.
- Developer wording in drop notes.

## 1.1.0

### New
- Quests show who **gives** them, who you **turn them in** to, level, faction and the full
  prerequisite chain, with zone and coordinates.
- Every trainer and vendor of a recipe (no more "+12 more trainers"), nearest first with distance,
  filtered to your faction ("Both factions" shows the rest).
- World map marks: click a person, "Show on map", "Mark all", or `/recipes where <name>`.
  The game waypoint and TomTom arrows are used where available. New "Map marks" tab.
- Filters: Can learn now, Wanted, and by source. The search also finds zones, NPCs and quests.
- Wanted list (right-click a recipe). Reagents show how many you have.
- Key bindings (open, search, clear marks) and in-window keys while the mouse is over the window:
  Up/Down, Page Up/Down, Home/End, Enter, Tab, Ctrl+F, Esc.
- Recipes in the Known and Professions tabs open in the browser.

### Fixed
- The taint-free Escape and confirm dialog of 1.0.3 had been overwritten by a later Kit sync.
- Colour codes of item quality were broken and could raise an error in the detail pane.
- Classic: scanning could rescan for as long as the profession window was open.
- Non-English clients: learned recipes showed as missing.
- Classic: professions and skill are now known right after login.
- A subclass or slot filter could make a scan forget recipes.
- Item names could stay "item #123"; the detail pane jumped to the top on every update.
- The window's keyboard handling no longer calls locked functions in combat.

## 1.0.3

- New All Recipes tab: browse every Vanilla (Classic Era) recipe by profession - 1,243
  recipes across Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, First Aid,
  Fishing, Leatherworking, Mining and Tailoring. Learned recipes are green, missing ones
  grey; filter All / Learned / Missing, search by name, and click a recipe for its skill,
  reagents and where it comes from (trainer, vendor, drop, quest, reputation) with NPC,
  quest name, zone, coordinates, faction and limited-supply/reputation notes, shown
  complete at the top of the detail pane. The old search is now the Known tab.
- Recipe names are coloured by item quality (Epic recipes are purple and tagged), and
  hovering a recipe, its crafted/recipe item icons or a reagent icon shows the real game
  tooltip. Shift-click links the item in chat, ctrl-click dresses it up.
- Recipe data derived from CMaNGOS classic-db (GPL-3.0) with pfQuest (MIT) coordinates;
  see the credits in the README. The addon code stays MIT.
- Fixed: windows no longer write into Blizzard's UISpecialFrames or StaticPopupDialogs
  tables (a taint source that can block protected actions). Escape and the confirm dialog
  are handled by the addon itself.
- Classic profession scans put your own filters back afterwards, and recipes a complete
  scan no longer sees are forgotten (for example after unlearning a profession).

## 1.0.2

- Fixed: on some clients opening a profession window recorded nothing, so the search stayed empty.
  Collapsed categories and the "have materials" filter no longer hide recipes either.
- Professions and skill levels are known right after login, without opening any window.
- A profession is never forgotten by itself any more (Mining and Smelting, expansion names).
- The search finds every word in any order, and the window says how many recipes are recorded
  and what to do when there are none yet.
- The Aurelia minimap button has its own gold ring and no longer raises an error while you drag it.
- Tooltips keep working on clients that hide tooltip data from addons.

## 1.0.1

- One round Aurelia button on the minimap (the A with the sun) for all your Aurelia addons. Hover it to see
  every addon at a glance, click to open one, drag to move it. Showing, hiding and moving it is shared.
- `/aurelia test` checks every installed Aurelia addon in your own game and gives a report to copy.
- `/aurelia minimap` shows or hides the button. The addon list shows the Aurelia icon.

## 1.0.0

- First release: records the recipes of every character when a profession window is opened.
- Recipe tooltips: which characters know it, which can learn it now, which need more skill.
- Crafted item tooltips: which characters can craft it.
- Search all known recipes across characters; list of professions with skill and recipe counts.
- Classic Era Enchanting (craft window) included. Works on Retail, Classic and WoW Forever.
