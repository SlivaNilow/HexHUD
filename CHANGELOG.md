# Changelog

## 2.0.1

- Aura diagnostics (Appearance tab) record a combat only while **Report after combat** is on, and it is off by
  default. Before, every combat was recorded into the saved settings.
- README: the gamepad panels are edited on the Bindings tab.

## 2.0.0

HexHUD 2.0 styles the game's own frames instead of drawing its own copies. After updating, restart the game client:
2.0 adds files that `/reload` does not load. Settings that no longer exist are removed at login.

### Gamepad panels

- HexHUD panels by target (the former button engine) are switched on from the Bindings tab.
- Layouts on the Settings tab: Grid (Single panel, Cross, Base above) and Matrix (Column, Cross, Base above,
  Stacked sides). All but Single panel show the base, LT, RT and LT+RT layers at once.
- Custom layout editor with guides and undo (hold Shift to move without snapping), saved as named profiles.
- Panel appearance: border color (class color too), hide panel labels, gamepad bar scale.
- **Own panel for enemies** and **Own panel for allies** check boxes on the Bindings tab, off by default: without
  them every target uses the No Target panel. Your Enemy and Ally actions are kept for when you turn them on.
- In stealth or a form one layer of every set plays the game's stance bar, as the game's own bar does; the layer
  follows the game's stance bar setting in the gamepad options. Pick a form on the Bindings tab to edit its actions.
- With HexHUD panels on, the mouse works on every cell, in combat too: click to use, drag an action off (hold
  Shift while action bars are locked), drop spells and items on a cell; tooltips and a hover highlight.
- While a game window is open (bags, spellbook), the cells show your target's panel, and what you drop on them
  lands there.
- The layout stays in place while LB / RB hold the game's targeting bar and while looting.
- Auto attack and auto shot flash red on their cells, like the game's buttons.
- A cell's rim shows the time left on the buff or debuff from its spell.
- No countdown numbers on the cells.
- HexHUD keeps its own actions on action bar 8 (slots 169-180); actions in slots 145-168 from earlier versions
  move there by themselves.

### Glow (new tab)

- Animated glows on the cells, with a choice of look: Retail, Sparks or Simple.
- Glow rules: light up an action when combo points, mana, rage, energy, focus, Holy Power or Soul Shards reach
  a threshold (Glow → My Rules, or `/hexhud glow`).
- **Hide tracker** makes the game's cooldown tracker invisible; it stays on for the aura outlines (also
  `/hexhud cdm on`).

### Frames and minimap

- The player, target, focus, pet, target of target, party and boss frames are the game's own in the HexHUD look.
  Move them, the player cast bar and the minimap in the game's Edit Mode; boss frames can be previewed there.
- Target and focus cast bars in the HexHUD look; the target's sits right under its power bar.
- Target auras follow the game's "Buffs on top" setting.
- The minimap is the game's own in a hexagon, with HexHUD's coordinates, XP ring and add-on tray. It no longer
  sits in the middle of the HUD: the top, middle and bottom layouts follow where you put it.
- `/hexhud unlock` now moves only the gamepad HUD and the LB+LT / RB+RT buttons, with HexHUD panels on.

### Nameplates (new)

- HexHUD look for the game's nameplates (Appearance → Nameplates): beveled health bar, current target marker,
  the game's quest icon for quest mobs, and a cast bar right under the health bar with an outline when the cast
  is aimed at you.

### Consumables

- The HexHUD consumables strip is gone. Choose one of the game's action bars on the PC Bars tab
  (`/hexhud bars`) and click the refresh icon beside it to fill its free slots with food, drinks, potions,
  elixirs and flasks (bandages and scrolls when turned on).

### Keyboard and mouse

- New PC Bars tab: page rules for the game's action bars by target, mouseover or modifier keys while the
  Gamepad UI is off.

### Other

- Optional HexHUD look for the Esc menu, micro menu and bags, and hexagonal cooldown tracker icons
  (Appearance → Interface).
- Settings tabs are now Appearance, Visibility, Settings, Bindings, PC Bars and Glow.
- New commands: `/hexhud bars`, `/hexhud glow`, `/hexhud cdm`, `/hexhud tot`, `/hexhud info`.
- An error in one of HexHUD's hooks on a game frame now turns that hook off instead of repeating; `/hexhud dump`
  lists it.
- Less work every frame.
- Controller glyphs follow the connected controller: the glyph choice (`/hexhud glyphs`, `/hexhud icons`) is
  removed, and a choice made in 1.x is reset.
- Removed: the settings reset (`/hexhud reset`), `/hexhud minimap`, `/hexhud layersreset`, `/hexhud gamepadbar`,
  `/hexhud frames` and `/hexhud gamecast`.

## 1.1.3

- Moved the language selector next to the HexHUD title, above the tabs. It is available on every settings tab.

## 1.1.2

- Added English and Russian localization for HexHUD settings, tooltips and command help.
- Choose your language under General → HexHUD language. Auto uses Russian on Russian clients and English
  on other clients. Reload the UI to apply the change.

## 1.1.1

- Fixed "ADDON_ACTION_BLOCKED: Frame:Show()" errors from the party frames when someone joined, left or
  went offline during combat.

## 1.1.0

- New optional button engine (beta, off by default, turn it on in the Appearance tab): 12 panels picked by
  your target (none, enemy, friend) and the triggers, with Jump, Interact, Cancel and the target menu
  available on any button.
- New Binds tab in the settings: drag spells and macros onto the buttons, spells grouped like the
  spellbook, with ranks and tooltips.
- The settings window works with the gamepad: D-pad, A, B, and LB / RB for tabs.
- HexHUD button in the game menu, and a scale slider for the settings window.
- Removed the experimental pet panels; the game's pet wheels are used.

## 1.0.2

- Choose when each HUD element appears, including in a party, in a raid, in combat, or out of combat.
- Choose which controller button to hold to show an element. Existing LB and Select settings carry over.
- The Visibility tab remembers the last section you selected after /reload.
- This release supports WoW Forever 1.60.1.

## 1.0.1

- Add visibility conditions for normal parties, raids, and being out of combat.
- Let each HUD element use a chosen controller button as a show condition. Preserve existing LB and Select settings.
- Remember the selected Visibility section across UI reloads and identify the section next to the button setting.

## 1.0.0

First public release.

- Honeycomb mirror of the game's gamepad action bar: layers, pages, targeting bars, cooldowns, charges,
  usability, procs; clickable with the mouse.
- LB+LT / RB+RT class buttons as two small hexes, each movable, with default spots for all six layouts.
- Player, target, target of target, pet and party frames in the hexagon look.
- Hexagon minimap (middle or corner) with zone, clock, coordinates, XP ring, mail / tracking / calendar and
  an addon button tray.
- Consumables strip as a row or a column, with its own spot per layout.
- Per-part fading on combat, target, casting, mouse over, LB, Select and chat messages; chat and the quest
  list (also EllesmereUI's) hidden until LB.
- Select opens the world map while no other window is open.
- Hexagon look for the standard action bars when the Gamepad UI is off.
- Experimental pet panels on LB+LT / RB+RT instead of the game's pet wheels (off by default).
