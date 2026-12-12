-- Select (PADBACK) opens and closes the world map. In the Gamepad UI the game's own gamepad bindings win over
-- the key bindings from the settings, so a plain binding of Select to the map does nothing there. HexHUD sets a
-- priority override binding instead: Select -> the game's own TOGGLEWORLDMAP command (run by the game, so it
-- also works in combat and taints nothing). Only in the Gamepad UI (owner's decision) and only while no other
-- window is open: with a window open the binding is dropped and Select switches windows as before. Bindings can
-- only change out of combat, so in combat it stays as it was when the fight began. A press opens, the next press
-- closes (bindings cannot act on release).
-- /hexhud selectmap on|off.

local _, ns = ...

local owner = CreateFrame("Frame", "HexHUDSelectMap", UIParent)
local bound

local PANELS = { "left", "center", "right", "doublewide", "fullscreen" }

-- Windows the Gamepad UI tracks itself, as Blizzard asks it (RaidTargetDPAD.lua): bags, loot and popups are not
-- UI panels there. The open map is one of those windows and puts its own bindings on the stack, so with the map
-- open only the other windows count.
local function GamepadWindowOpen(map)
  local ok, open = pcall(function()
    local frames = GamepadMode and GamepadMode.FrameControlsManager
    local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    local count = frames and frames.GetShownFrameCount and frames:GetShownFrameCount() or 0
    if map and map:IsShown() then
      local shown = frames and frames.shownFrames
      if count > 0 and (type(shown) ~= "table" or tContains(shown, map)) then count = count - 1 end
      return count > 0
    end
    if count > 0 then return true end
    return manager and manager.IsOnlyCoreBindingSetActive and not manager:IsOnlyCoreBindingSetActive()
  end)
  return ok and open == true
end

-- another window open (the map itself does not count: Select closes it)
local function OtherWindowOpen()
  local map = _G.WorldMapFrame
  for _, area in ipairs(PANELS) do
    local ok, frame = pcall(GetUIPanel, area)
    if ok and frame and frame ~= map then return true end
  end
  -- Sync reads these 10 times a second (ns.Guard): a secret shown state is not tested (H29) and counts as open,
  -- so Select is left to the game, as with a window open (H50)
  for _, name in ipairs({ "GameMenuFrame", "SettingsPanel", "HexHUDOptions" }) do
    local f = _G[name]
    local shown = f and f.IsShown and f:IsShown()
    if ns.AnySecret(shown) or shown then return true end
  end
  return GamepadWindowOpen(map)
end

local function Sync()
  if InCombatLockdown() then return end
  local want = ns.db and ns.db.selectMap and ns.IsGamepadUIMode() == true and not OtherWindowOpen() or false
  if want == bound then return end
  bound = want
  if want then
    SetOverrideBinding(owner, true, "PADBACK", "TOGGLEWORLDMAP")
  else
    ClearOverrideBindings(owner)
  end
end

-- Sync's onStop (ns.Guard below): Select goes back to the game, as Sync gives it when a window opens. Bindings
-- change only out of combat, as in Sync: a stop in combat waits for its end (H51)
local releasePending
local function ReleaseSelect()
  if InCombatLockdown() then
    releasePending = true
    return
  end
  releasePending = nil
  bound = false
  ClearOverrideBindings(owner)
end

-- 10 times a second and from /hexhud selectmap, through ns.Guard (Core.lua): an error stops it instead of repeating
-- (H29), and ReleaseSelect gives Select back to the game
local syncHook = ns.Guard("select map key", Sync, ReleaseSelect)
ns.ApplySelectMap = syncHook

function ns.InitSelectMap()
  ns.On("PLAYER_REGEN_ENABLED", function()
    if releasePending then ReleaseSelect() end
  end)
  syncHook()
  C_Timer.NewTicker(0.1, syncHook)
end
