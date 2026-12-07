-- Automatic selection of the game's three standard gamepad pages.
local _, ns = ...

local PAGES = { none = 1, enemy = 2, friend = 3 }
local BARS = { base = "topBar", L = "leftBar", R = "rightBar", LR = "bottomBar" }
local TARGET_PAGE = "[@target,harm,nodead] enemy; [@target,help,nodead] friend; none"
local SPECIAL_MODE = "[vehicleui][overridebar][possessbar][petbattle] 1; 0"
local pageRetry, updateQueued

function ns.GamepadPageInheritance(set)
  if set == "none" or not PAGES[set] then return false end
  local engine = ns.db.engine
  local inheritance = type(engine) == "table" and engine.inherit
  local entry = type(inheritance) == "table" and inheritance[set]
  if type(entry) == "table" and PAGES[entry.source] and entry.source ~= set then
    return entry.enabled == true, entry.source
  end
  return false, "none"
end

local function ResolveSource(set, source)
  local seen = { [set] = true }
  while source do
    if seen[source] then return end
    seen[source] = true
    set = source
    local enabled, nextSource = ns.GamepadPageInheritance(set)
    source = enabled and nextSource or nil
  end
  return set
end

function ns.GamepadPageInUse(set)
  local enabled, source = ns.GamepadPageInheritance(set)
  if enabled then return ResolveSource(set, source) or set end
  return set
end

function ns.UseOwnGamepadPage(set)
  local engine = ns.db.engine
  local inheritance = type(engine) == "table" and engine.inherit
  if type(inheritance) == "table" then
    inheritance[set] = nil
  end
  ns.ApplyEngine()
end

-- The editor writes directly to the native storage slot, including pages that are not selected.
function ns.GamepadPageSlot(set, layer, index)
  local pu = ns.GamepadPageUnit()
  local bar = pu and pu.actionBars and pu.actionBars[BARS[layer]]
  local info = ns.SLOTS[index]
  local button = info and ns.GameButton(bar, info)
  local bindings = GamepadActionBarBindingUtil
  local page = PAGES[set]
  if not (page and button and button.GetGamepadPageUnitSlotID and bindings
    and bindings.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID) then return end

  local id = button:GetGamepadPageUnitSlotID()
  if id then return bindings.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID(page, id) end
end

local function Enabled()
  return not ns.isRetail and type(ns.db.engine) == "table" and ns.db.engine.enabled == true
end

function ns.ApplyEngine()
  if not Enabled() or InCombatLockdown() then return end
  local pu = ns.GamepadPageUnit()
  if not (pu and pu.GetCurrentPage and pu.SetCurrentPage) then return end

  local current = pu:GetCurrentPage()
  if not current or current > PAGES.friend or SecureCmdOptionParse(SPECIAL_MODE) == "1" then return end
  local targetSet = SecureCmdOptionParse(TARGET_PAGE)
  local desired = PAGES[ns.GamepadPageInUse(targetSet)]
  if not desired or desired == current then return end

  local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
  local menuOpen = (GameMenuFrame and GameMenuFrame:IsShown()) or (HexHUDOptions and HexHUDOptions:IsShown())
  local targeting = GamepadMode and (
    (GamepadMode.IsTargetingModifierDown and GamepadMode.IsTargetingModifierDown())
    or (GamepadMode.HasTargetingModifierVisualState and GamepadMode.HasTargetingModifierVisualState()))
  local defer = menuOpen and "menu" or targeting and "targeting"
    or (manager and not manager:IsOnlyCoreBindingSetActive() and "bindings")
  if defer then
    if not pageRetry then
      if ns.TraceGamepad then ns.TraceGamepad("page.deferred", current, desired, targetSet, defer) end
      pageRetry = C_Timer.NewTimer(0.2, function()
        pageRetry = nil
        ns.ApplyEngine()
      end)
    end
    return
  end
  if ns.TraceGamepadPage then ns.TraceGamepadPage("page.before", pu, desired, targetSet) end
  pu:SetCurrentPage(desired)
  if ns.TraceGamepadPage then ns.TraceGamepadPage("page.after", pu, desired, targetSet) end
end

local function AfterGameUpdate()
  if updateQueued or not Enabled() then return end
  updateQueued = true
  C_Timer.After(0, function()
    updateQueued = nil
    ns.ApplyEngine()
  end)
end

local function OnTargetStateChanged(_, unit)
  if unit == "target" then AfterGameUpdate() end
end

function ns.InitEngine()
  if ns.isRetail then return end
  ns.On("PLAYER_TARGET_CHANGED", AfterGameUpdate)
  ns.On("UNIT_HEALTH", OnTargetStateChanged)
  ns.On("UNIT_FLAGS", OnTargetStateChanged)
  ns.On("UNIT_FACTION", OnTargetStateChanged)
  ns.On("PLAYER_ENTERING_WORLD", AfterGameUpdate)
  ns.On("PLAYER_REGEN_ENABLED", AfterGameUpdate)
  ns.On("UPDATE_POSSESS_BAR", AfterGameUpdate)
  ns.On("UPDATE_OVERRIDE_ACTIONBAR", AfterGameUpdate)
  ns.On("UPDATE_VEHICLE_ACTIONBAR", AfterGameUpdate)
  ns.On("PET_BATTLE_CLOSE", AfterGameUpdate)
  ns.On("GAME_PAD_ACTIVE_CHANGED", AfterGameUpdate)
  ns.On("ADDON_LOADED", function(_, addon)
    if addon == "Blizzard_GamepadActionBars" then AfterGameUpdate() end
  end)
  AfterGameUpdate()
end
