-- HexHUD selects its own gamepad panel. The native page tracker is read only.
local _, ns = ...

local KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" }
local PAGES = { none = 1, enemy = 2, friend = 3 }
local LAYERS = { base = "topBar", L = "leftBar", R = "rightBar", LR = "bottomBar" }
local SET_COLORS = { none = 1, enemy = "hostile", friend = "friendly" }
local LAYER_COLORS = { L = 2, R = 3, LR = 4 }
local CONDITION = "[vehicleui][overridebar][possessbar][petbattle] game; [@target,harm,nodead] enemy;"
  .. " [@target,help,nodead] friend; none"
local SPECIAL_KEYS = { "interact", "menu", "cancel", "jump" }
local SPECIAL_FACE = { interact = 5, menu = 6, cancel = 7, jump = 8 }
local SPECIAL_LABEL = { interact = "Взаимод.", menu = "Меню цели", cancel = "Отмена", jump = "Прыжок" }
local BASE_DEFAULT = { [5] = "interact", [6] = "menu", [7] = "cancel", [8] = "jump" }
local POOL_FIRST, POOL_LAST = 145, 168
local HAS_ACTION = _G.HasAction or (C_ActionBar and C_ActionBar.HasAction)

ns.ENGINE_KEYS = KEYS
ns.ENGINE_SPECIAL_KEYS, ns.ENGINE_SPECIAL_FACE, ns.ENGINE_SPECIAL_LABEL = SPECIAL_KEYS, SPECIAL_FACE, SPECIAL_LABEL

local header, pending, yielding
local slotRefreshQueued
local slots, specials = {}, {}

local function Setting(name, create)
  local engine = ns.db.engine
  if type(engine) ~= "table" then
    if not create then return end
    engine = {}
    ns.db.engine = engine
  end
  if type(engine[name]) == "table" then return engine[name] end
  if create then
    engine[name] = {}
    return engine[name]
  end
end

function ns.GamepadPageInheritance(set)
  if set == "none" or not PAGES[set] then return false end
  local inherit = Setting("inherit")
  local entry = inherit and inherit[set]
  if type(entry) == "table" and PAGES[entry.source] and entry.source ~= set then
    return entry.enabled == true, entry.source
  end
  return false, "none"
end

function ns.GamepadPageInUse(set)
  local seen, initial = {}, set
  while set and not seen[set] do
    seen[set] = true
    local enabled, source = ns.GamepadPageInheritance(set)
    if not enabled then return set end
    set = source
  end
  return initial
end

function ns.UseOwnGamepadPage(set)
  local inherit = Setting("inherit")
  if inherit then inherit[set] = nil end
  ns.EngineChanged()
end

local function Panel(set, layer)
  return set .. "-" .. layer
end

-- The ordinary slots are stored on the game's three pages. The four reserved
-- base keys use separate slots only if the player assigns a spell there.
function ns.GamepadPageSlot(set, layer, index)
  local page = PAGES[set]
  local barKey = LAYERS[layer]
  if not (page and barKey and ns.SLOTS[index]) then return end
  if layer == "base" and BASE_DEFAULT[index] then
    local own = Setting("own")
    local map = own and own[Panel(set, layer)]
    local slot = type(map) == "table" and tonumber(map[index])
    if slot and slot >= POOL_FIRST and slot <= POOL_LAST then return slot end
    return
  end

  local pu = ns.GamepadPageUnit()
  local bar = pu and pu.actionBars and pu.actionBars[barKey]
  local button = ns.GameButton(bar, ns.SLOTS[index])
  local bindings = GamepadActionBarBindingUtil
  if not (button and button.GetGamepadPageUnitSlotID and bindings
    and bindings.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID) then return end
  local id = button:GetGamepadPageUnitSlotID()
  if id then return bindings.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID(page, id) end
end

function ns.EngineSpecialOf(set, layer, index)
  local saved = Setting("special")
  local panel = saved and saved[Panel(set, layer)]
  local special = type(panel) == "table" and panel[index]
  if type(panel) == "table" and special == false then return end
  if SPECIAL_FACE[special] then return special end
  if layer == "base" then return BASE_DEFAULT[index] end
end

function ns.EngineSlotForSpell(set, layer, index)
  local slot = ns.GamepadPageSlot(set, layer, index)
  if slot or layer ~= "base" or not BASE_DEFAULT[index] or not HAS_ACTION or InCombatLockdown() then return slot end
  local own = Setting("own", true)
  local used = {}
  for _, panel in pairs(own) do
    if type(panel) == "table" then
      for _, value in pairs(panel) do
        local existing = tonumber(value)
        if existing then used[existing] = true end
      end
    end
  end
  for candidate = POOL_FIRST, POOL_LAST do
    if not used[candidate] and not HAS_ACTION(candidate) then
      local key = Panel(set, layer)
      own[key] = type(own[key]) == "table" and own[key] or {}
      own[key][index] = candidate
      return candidate, true
    end
  end
end

function ns.EngineReleaseSlot(set, layer, index, slot)
  local own = Setting("own")
  local panel = own and own[Panel(set, layer)]
  if type(panel) == "table" and panel[index] == slot and HAS_ACTION and not HAS_ACTION(slot) then
    panel[index] = nil
  end
end

function ns.EngineSetSpecial(set, layer, index, special)
  local saved, key = Setting("special", true), Panel(set, layer)
  saved[key] = type(saved[key]) == "table" and saved[key] or {}
  saved[key][index] = special or false
end

-- Trigger bindings have a different owner so layer changes never clear the
-- bindings used to deliver their release events.
local UPDATE = [[
  local mode = self:GetAttribute("state-mode") or "none"
  local triggers = self:GetFrameRef("triggers")
  local gameBar = false
  for i = 1, self:GetAttribute("gamebar-count") do
    local bar = self:GetFrameRef("gamebar" .. i)
    if bar and bar:IsShown() then gameBar = true end
  end
  self:ClearBindings()
  if not self:GetAttribute("enabled") or self:GetAttribute("yield") or mode == "game" or gameBar then
    if self:GetAttribute("triggers-bound") then
      triggers:ClearBindings()
      self:SetAttribute("triggers-bound", nil)
    end
    self:SetAttribute("l2", nil)
    self:SetAttribute("r2", nil)
    self:RunAttribute("mouse-row")
    for i = 1, 8 do self:GetFrameRef("action" .. i):EnableMouse(false) end
    self:SetAttribute("view", nil)
    return
  end

  if not self:GetAttribute("triggers-bound") then
    triggers:SetBindingClick(false, "PADLTRIGGER", "HexHUDEngineL2")
    triggers:SetBindingClick(false, "PADRTRIGGER", "HexHUDEngineR2")
    self:SetAttribute("triggers-bound", true)
  end
  local l2, r2 = self:GetAttribute("l2"), self:GetAttribute("r2")
  local layer = "base"
  if l2 and r2 then layer = "LR" elseif l2 then layer = "L" elseif r2 then layer = "R" end
  local key = (self:GetAttribute("use-" .. mode) or mode) .. "-" .. layer
  local full = self:GetAttribute("full-layout")
  self:RunAttribute("mouse-row", full and layer or nil)
  for i = 1, 8 do
    local pad = self:GetAttribute("key" .. i)
    local special = self:GetAttribute("special-" .. key .. "-" .. i)
    local proxy = self:GetFrameRef("action" .. i)
    local slot = not special and (self:GetAttribute("slot-" .. key .. "-" .. i) or 0) or 0
    proxy:SetAttribute("type", slot > 0 and "action" or nil)
    proxy:SetAttribute("action", slot > 0 and slot or nil)
    proxy:EnableMouse(not full and proxy:GetAttribute("mouse-ready") == true)
    if special == "jump" then
      self:SetBinding(false, pad, "JUMP")
    elseif special and self:GetAttribute("gamebutton-" .. special) then
      self:SetBindingClick(false, pad, self:GetAttribute("gamebutton-" .. special))
    elseif special then
      self:SetBinding(false, pad, self:GetAttribute("gameaction-" .. special))
    else
      self:SetBindingClick(false, pad, "HexHUDEngineButton" .. i)
    end
  end
  self:SetAttribute("view", key)
]]

-- The display rows keep fixed anchors. Only the live row delegates mouse clicks
-- to the same secure action buttons used by the controller.
local MOUSE_ROW = [[
  local layer = ...
  local previous = self:GetAttribute("mouse-layer")
  if layer == previous then return end
  for i = 1, 8 do
    local old = previous and self:GetFrameRef("mouse-" .. previous .. i)
    local new = layer and self:GetFrameRef("mouse-" .. layer .. i)
    if old then old:EnableMouse(false) end
    if new then new:EnableMouse(true) end
  end
  self:SetAttribute("mouse-layer", layer or nil)
]]

local TRIGGER = [[
  local owner = self:GetFrameRef("header")
  local layer = self:GetAttribute("layer")
  local pressed = down and true or nil
  if owner:GetAttribute("view") and owner:GetAttribute(layer) ~= pressed then
    owner:SetAttribute(layer, pressed)
    owner:RunAttribute("update")
  end
]]

local REFRESH = [[
  local owner = self:GetFrameRef("header")
  owner:SetAttribute("state-refresh", (owner:GetAttribute("state-refresh") or 0) + 1)
]]

local function Push()
  header:SetAttribute("full-layout", ns.GetGamepadPanelLayout() ~= "single")
  for set in pairs(PAGES) do
    header:SetAttribute("use-" .. set, ns.GamepadPageInUse(set))
    for layer in pairs(LAYERS) do
      local key = Panel(set, layer)
      slots[key], specials[key] = slots[key] or {}, specials[key] or {}
      for i = 1, #KEYS do
        local slot = ns.GamepadPageSlot(set, layer, i)
        local special = ns.EngineSpecialOf(set, layer, i)
        slots[key][i], specials[key][i] = slot, special
        header:SetAttribute("slot-" .. key .. "-" .. i, slot)
        header:SetAttribute("special-" .. key .. "-" .. i, special)
      end
    end
  end
end

local function Create()
  if header then return true end
  local pu = ns.GamepadPageUnit()
  local bars = pu and pu.actionBars
  if not (bars and bars.topBar and ns.EngineDisplayButtons and ns.EngineFullRows and RegisterStateDriver) then return false end

  header = CreateFrame("Frame", "HexHUDEngine", UIParent, "SecureHandlerStateTemplate")
  header:SetAttribute("update", UPDATE)
  header:SetAttribute("mouse-row", MOUSE_ROW)
  header:SetAttribute("_onstate-mode", [[ self:RunAttribute("update") ]])
  header:SetAttribute("_onstate-refresh", [[ self:RunAttribute("update") ]])
  header:SetFrameRef("triggers", CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate"))
  for i, key in ipairs(KEYS) do
    header:SetAttribute("key" .. i, key)
    local button = CreateFrame("Button", "HexHUDEngineButton" .. i, UIParent, "SecureActionButtonTemplate")
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:SetAttribute("useOnKeyDown", true)
    button:SetAttribute("checkselfcast", true)
    button:SetAttribute("checkfocuscast", true)
    local cell = ns.EngineDisplayButtons and ns.EngineDisplayButtons[i]
    if cell then
      button:SetAllPoints(cell)
      button:SetFrameStrata("MEDIUM")
      button:SetFrameLevel(30)
      button:SetAttribute("mouse-ready", true)
    end
    button:EnableMouse(false)
    header:SetFrameRef("action" .. i, button)
    for layer, row in pairs(ns.EngineFullRows) do
      local target = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
      target:SetAllPoints(row[i])
      target:SetFrameStrata("MEDIUM")
      target:SetFrameLevel(30)
      target:RegisterForClicks("AnyDown", "AnyUp")
      target:SetAttribute("useOnKeyDown", true)
      target:SetAttribute("type", "click")
      target:SetAttribute("clickbutton", button)
      target:EnableMouse(false)
      header:SetFrameRef("mouse-" .. layer .. i, target)
    end
  end
  for special, i in pairs(SPECIAL_FACE) do
    local button = ns.GameButton(bars.topBar, ns.SLOTS[i])
    local name = button and button:GetName()
    if name and _G[name] == button then header:SetAttribute("gamebutton-" .. special, name) end
    header:SetAttribute("gameaction-" .. special, "GAMEPADACTIONBUTTON" .. i)
  end
  for _, trigger in ipairs({ { "l2", "HexHUDEngineL2" }, { "r2", "HexHUDEngineR2" } }) do
    local button = CreateFrame("Button", trigger[2], UIParent, "SecureHandlerClickTemplate")
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:SetFrameRef("header", header)
    button:SetAttribute("layer", trigger[1])
    button:SetAttribute("_onclick", TRIGGER)
  end

  local count = 0
  for _, key in ipairs({ "friendlyTargetingBar", "hostileTargetingBar", "stanceBar", "possessBar", "shortcutsBar" }) do
    local bar = bars[key]
    if bar then
      count = count + 1
      header:SetFrameRef("gamebar" .. count, bar)
      local watcher = CreateFrame("Frame", nil, bar, "SecureHandlerShowHideTemplate")
      watcher:SetSize(1, 1)
      watcher:SetFrameRef("header", header)
      watcher:SetAttribute("_onshow", REFRESH)
      watcher:SetAttribute("_onhide", REFRESH)
    end
  end
  header:SetAttribute("gamebar-count", count)
  RegisterStateDriver(header, "mode", CONDITION)
  return true
end

local function GameWantsInput()
  if ns.engineDisplayFailed then return true end
  if InputUtil and InputUtil.IsGamepadUIEnabled and not InputUtil.IsGamepadUIEnabled() then return true end
  if ns.IsLayoutEditing() then return true end
  if (GameMenuFrame and GameMenuFrame:IsVisible()) or (HexHUDOptions and HexHUDOptions:IsVisible()) then return true end
  local mode = GamepadMode
  if mode and mode.IsTargetingModifierDown and mode.IsTargetingModifierDown() then return true end
  local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
  if manager and not manager:IsOnlyCoreBindingSetActive() then return true end
  for _, area in ipairs({ "left", "center", "right", "doublewide", "fullscreen" }) do
    local ok, frame = pcall(GetUIPanel, area)
    if ok and frame and frame:IsVisible() then return true end
  end
  return false
end

function ns.ApplyEngine()
  if ns.isRetail then return end
  if InCombatLockdown() then pending = true return end
  local on = type(ns.db.engine) == "table" and ns.db.engine.enabled == true
  pending = nil
  if not on and not header then return end
  if on and not Create() then pending = true return end
  Push()
  yielding = on and GameWantsInput() or false
  header:SetAttribute("yield", yielding)
  header:SetAttribute("enabled", on)
  header:Execute([[ self:RunAttribute("update") ]])
end

function ns.EngineChanged()
  if not header then return end
  if InCombatLockdown() then pending = true return end
  Push()
  header:Execute([[ self:RunAttribute("update") ]])
end

function ns.EngineView()
  return header and header:GetAttribute("view")
end

function ns.EnginePreviewView()
  if not header then return end
  local mode = header:GetAttribute("state-mode") or "none"
  if mode == "game" then mode = "none" end
  return (header:GetAttribute("use-" .. mode) or mode) .. "-base"
end

function ns.EngineSlot(key, index)
  return slots[key] and slots[key][index]
end

function ns.EngineSpecial(key, index)
  return specials[key] and specials[key][index]
end

function ns.EngineColor(key)
  local set, layer = key:match("^(%a+)%-(%a+)$")
  return LAYER_COLORS[layer] or SET_COLORS[set] or 1
end

local function Sync()
  if InCombatLockdown() then return end
  if pending then return ns.ApplyEngine() end
  if not header or not header:GetAttribute("enabled") then return end
  local want = GameWantsInput()
  if want ~= yielding then
    yielding = want
    header:SetAttribute("yield", want)
    header:Execute([[ self:RunAttribute("update") ]])
  end
end

function ns.InitEngine()
  if ns.isRetail then return end
  ns.ApplyEngine()
  C_Timer.NewTicker(0.1, Sync)
  ns.On("PLAYER_ENTERING_WORLD", ns.ApplyEngine)
  ns.On("PLAYER_REGEN_ENABLED", Sync)
  ns.On("ACTIONBAR_SLOT_CHANGED", function()
    if not header or slotRefreshQueued then return end
    slotRefreshQueued = true
    C_Timer.After(0, function()
      slotRefreshQueued = nil
      ns.EngineChanged()
    end)
  end)
end
