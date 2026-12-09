# Changelog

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
