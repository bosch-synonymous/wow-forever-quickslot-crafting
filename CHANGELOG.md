# Changelog

## 0.1.11

- Fixed a false ‘Another profession is active’ warning when the first recipe list finishes loading after a reload. Shortcuts can also use an already loaded local profession without closing it.

## 0.1.10

- After login or /reload, moving the mouse onto a shortcut can start loading its profession before the first click. Only a click can start crafting. If loading takes longer, hold the button briefly before releasing it.

## 0.1.9

- Crafting shortcuts on both bars stay visible and dim during combat. Counts still update, and the shortcuts ignore clicks until combat ends.

## 0.1.8

- Shortcuts recheck recipe availability and material costs before crafting, including when you confirm a quantity.
- If you start another cast, batch or targeting action, the quantity box waits for you to confirm again.
- Background professions recover from temporary errors during cleanup. A blocked profession load now has its own message in `/qsc`.

## 0.1.7

- Shift-left-click now brings up a crafting quantity box on both bars. Choose a number and click Craft or press Enter. Escape and Cancel dismiss it.
- If WoW blocks a craft, `/qsc` identifies the button or key used and the quantity requested.

## 0.1.6

- Both bars can now load the profession in the background for a single craft or a batch. If loading takes longer than your click, click again when prompted.
- Right-click to open a recipe, including recipes that need you to choose ingredients. Left-click keeps the profession window closed.
- New illustrated hammer and keycap icon in the AddOns list.

## 0.1.5

- Drag recipes from your professions onto empty Blizzard action buttons or a movable four-slot recipe bar.
- See how many crafts your bags can supply. The icon dims when you run short.
- Click to craft once, Shift-left-click to choose a batch size or right-click to open the recipe.
- Shift-drag a shortcut off its slot to clear it.
- Keep recipes and bar settings per character. Toggle the separate bar with `/qsc bar`.

Shortcuts are mouse-operated. Existing action bar keybindings stay with Blizzard.
