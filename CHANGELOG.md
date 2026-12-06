# Changelog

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
