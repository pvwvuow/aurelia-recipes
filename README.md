<p align="center"><img src="docs/img/cover.jpg" alt="Recipe Tracker for Alts: Aurelia" width="100%"></p>

# Recipe Tracker for Alts: Aurelia

<img src="docs/img/poster.jpg" alt="poster" width="280" align="right">

**Does one of my alts already know this pattern?** Hover it.

Recipe Tracker remembers the professions of every character you play and answers the two questions
every crafter asks: who knows this recipe, and who can make this item.

## Features

- **Recipe tooltips**: Known by, Can learn now (with skill), Needs more skill (skill/required), for
  every character you play
- **Crafted items**: who can craft it, right in the item tooltip
- **All Recipes browser** (Vanilla/Classic Era): every recipe of a profession, learned or
  missing on this character, with skill, reagents and where it comes from - trainer, vendor,
  drop, quest or reputation, with NPC, quest name, zone, coordinates and faction. Names are
  coloured by item quality (Epic is purple), hovering a recipe or item icon shows the real
  game tooltip, and shift-click links the item in chat
- **Any alt in the browser**: pick a character to see what they learned or can learn
- **Skill-up colours** (orange, yellow, green, grey), trainer cost and vendor price
- **Shopping list**: the reagents for everything on your Wanted list
- **Search** every recipe your characters know
- **Professions overview**: skill and recipe count per character
- Classic Era Enchanting included
- **Where to go**: quest giver, turn-in and prerequisite chain, every trainer and vendor, with
  coordinates and distance - click to mark them on the world map
- **Wanted list**, "Can learn now" and source filters, reagent counts, full keyboard control

## Commands

| command | does |
|---|---|
| `/recipes` | opens the window |
| `/recipes browse <profession>` | browse all Vanilla recipes of a profession |
| `/recipes find <name>` | which characters know a recipe |
| `/recipes where <name>` | marks where a recipe comes from on the map |
| `/recipes clear` | removes all map marks |
| `/recipes shopping` | reagents for your Wanted recipes |
| `/recipes forget <character>` | removes a deleted or renamed character |
| `/recipes tooltip`, `/recipes minimap` | tooltip lines / minimap button on or off |

**Key bindings** (Options > Keybindings > AddOns): open the window, search, clear marks.
With the mouse over the window: Up/Down, Page Up/Down, Home/End select, Enter shows on the map,
Tab switches tabs, Ctrl+F searches, Esc closes.

**Development:** `python3 tests/run.py` (needs `pip install lupa`). `Data_World.lua` is rebuilt with
`tools/gen_world.py`; skill levels, skill-up colours and prices in `Data_Vanilla.lua` are
corrected and filled in by `tools/update_data.py` (run it before `gen_world.py`).

`Kit.lua` is copied in from addon-hub. Run the tests after every sync: an outdated copy there has
overwritten fixes in this addon before.

Open each profession window once per character and it is recorded.

Map positions are Vanilla data: on Retail, zones reshaped since then may differ. NPCs inside
dungeons are listed but cannot be marked.

## Game versions

Retail, Classic Era, the Anniversary and progression Classic realms, and WoW Forever, from one zip.

## Install

CurseForge app, or unzip into `World of Warcraft/<flavor>/Interface/AddOns/`.

<br clear="right">

---

<img src="docs/img/aurelia-logo.png" alt="Aurelia" width="88" align="left">

**Aurelia** is a small family of quiet, well-made addons: Mouse Cursor, Emote Wheel, Bag Notebook,
Alt Tracker, Addon Profiler, Reset Timers, Recipe Tracker and Character Journal.
One look, no libraries, no clutter.

<br clear="left">

## Credits and licences

The addon code is MIT licensed (see `LICENSE`).

`Data_Vanilla.lua`, the Vanilla recipe database, is **GPL-3.0**: it is derived from the
[CMaNGOS classic-db](https://github.com/cmangos/classic-db) database (GPL-3.0), with NPC
zone coordinates and factions from [pfQuest](https://github.com/shagu/pfQuest) (MIT).
Skill-up levels come from the Classic Era client's SkillLineAbility table via
[wago.tools](https://wago.tools). Item and spell names and IDs are Blizzard's. `Data_World.lua` (NPCs,
quests, coordinates) comes from the same two sources and is also **GPL-3.0**. The data file keeps its own licence; it does
not relicense the rest of the addon.
