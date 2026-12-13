-- HexHUD selects its own gamepad panel. The native page tracker is read only.
-- Sync, 10 times a second out of combat, gives the gamepad's keys to the game while it wants them (GameWantsInput).
-- An error stops it (ns.Guard): the game then keeps the keys until /reload, out of combat (GiveKeysBack, H51).
local _, ns = ...

local KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" }
local PAGES = { none = 1, enemy = 2, friend = 3 }
local LAYERS = { base = "topBar", L = "leftBar", R = "rightBar", LR = "bottomBar" }
local CONDITION = "[vehicleui][overridebar][possessbar][petbattle] game; [@target,harm,nodead] enemy;"
  .. " [@target,help,nodead] friend; none"
-- A bonus bar (stealth, a druid form, a warrior stance): the state is its number, so a switch from one form to
-- another also runs UPDATE and the mouse click target takes the new form's slot.
local FORM_CONDITION = "[bonusbar:1] 1; [bonusbar:2] 2; [bonusbar:3] 3; [bonusbar:4] 4; [bonusbar:5] 5;"
  .. " [bonusbar] 6; 0"
-- The bar the game's stance bar replaces (GamepadStanceBarOverride, Blizzard_GamepadActionBars/StanceBar.lua).
-- HexHUD takes only its layer and replaces it in all three sets; "None" replaces nothing (owner's decision).
local FORM_LAYERS = {
  Page1LeftBar = "L", Page1RightBar = "R", Page1BottomBar = "LR",
  Page2TopBar = "base", Page2LeftBar = "L", Page2RightBar = "R", Page2BottomBar = "LR",
  Page3TopBar = "base", Page3LeftBar = "L", Page3RightBar = "R", Page3BottomBar = "LR",
}
local SPECIAL_KEYS = { "interact", "menu", "cancel", "jump" }
local SPECIAL_FACE = { interact = 5, menu = 6, cancel = 7, jump = 8 }
local SPECIAL_LABEL = { interact = "BINDS_SPECIAL_INTERACT", menu = "BINDS_SPECIAL_MENU",
  cancel = "BINDS_SPECIAL_CANCEL", jump = "BINDS_SPECIAL_JUMP" }
local BASE_DEFAULT = { [5] = "interact", [6] = "menu", [7] = "cancel", [8] = "jump" }
-- The keyboard "bar 8" (MultiBar7, page 15): one slot for each of the 4 base keys in the 3 sets (owner's
-- decision). The pool used to be bars 6 and 7 (145-168); HexHUD's actions there are moved once.
local POOL_FIRST, POOL_LAST = 169, 180
local OLD_FIRST, OLD_LAST = 145, 168
local HAS_ACTION = _G.HasAction or (C_ActionBar and C_ActionBar.HasAction)
local GET_ACTION_INFO = _G.GetActionInfo or (C_ActionBar and C_ActionBar.GetActionInfo)
local PICKUP_ACTION = _G.PickupAction or (C_ActionBar and C_ActionBar.PickupAction)
local PLACE_ACTION = _G.PlaceAction or (C_ActionBar and C_ActionBar.PutActionInSlot)
local GET_BONUS_BAR_OFFSET = _G.GetBonusBarOffset or (C_ActionBar and C_ActionBar.GetBonusBarOffset)
local HAS_BONUS_BAR = _G.HasBonusActionBar or (C_ActionBar and C_ActionBar.HasBonusActionBar)
-- The stance bars' storage: 8 slots for each bonus bar, bar N from 265 + (N - 1) * 8 (in game: stealth, bar 1,
-- starts at 265; bear form, bar 3, at 281). The game gives the first slot only for the form the character is in.
local GAMEPAD_BARS = Constants and Constants.GamepadActionBarConstants
local STANCE_FIRST = 265
local STANCE_SLOTS = GAMEPAD_BARS and GAMEPAD_BARS.NUM_SLOTS_PER_GAMEPAD_ACTION_BAR or 8
local STANCE_BARS = GAMEPAD_BARS and GAMEPAD_BARS.NUM_GAMEPAD_STANCE_ACTION_BARS or 5

ns.ENGINE_KEYS = KEYS
ns.ENGINE_SPECIAL_KEYS, ns.ENGINE_SPECIAL_FACE, ns.ENGINE_SPECIAL_LABEL = SPECIAL_KEYS, SPECIAL_FACE, SPECIAL_LABEL

local header, pending, yielding, radialWatcher, formBar
local slotRefreshQueued, formRememberQueued, stanceFirst
local slots, specials = {}, {}
local mouseButtons = {}
local rowButtons = {} -- the full layouts' cells' buttons (H59)
local locksSet, lockedSeen
local formButtons = {}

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

-- Does a target of this kind (enemy / friend) switch to its own panel? The check boxes on the bindings tab (H63):
-- off, such a target gets the No Target panel (Push); its own page stays as it is, still edited there.
function ns.GamepadPageSwitches(set)
  local off = Setting("panelOff")
  return not (off and off[set] == true)
end

function ns.SetGamepadPageSwitches(set, on)
  if set == "none" or not PAGES[set] then return end
  Setting("panelOff", true)[set] = not on or nil
  ns.EngineChanged()
end

local function Panel(set, layer)
  return set .. "-" .. layer
end

-- An entry of db.engine.own is { slot = n, kind = k, id = i }: the pool slot and what HexHUD put there
-- (GetActionInfo). Entries saved before the contents were remembered are the bare slot number.
local function OwnSlot(entry)
  if type(entry) == "table" then return tonumber(entry.slot) end
  return tonumber(entry)
end

local function InPool(slot, first, last)
  return slot ~= nil and slot >= first and slot <= last
end

-- What a slot holds; nil when it is empty or cannot be read now.
local function ReadAction(slot)
  if not GET_ACTION_INFO then return end
  local kind, id = GET_ACTION_INFO(slot)
  if issecretvalue and (issecretvalue(kind) or issecretvalue(id)) then return end
  return kind, id
end

-- The slot of an own entry, if it still holds what HexHUD put there. Something else there means the player
-- used the slot: the entry goes and the slot is left alone. An empty slot holds nothing of the player's. An
-- entry with no remembered contents (saved by an older HexHUD, or just being filled) takes what the slot holds
-- now. A macro is compared by kind only: its id follows the spell the macro casts right now.
local function OwnPoolSlot(panel, index)
  local entry = panel[index]
  local slot = OwnSlot(entry)
  if not (InPool(slot, POOL_FIRST, POOL_LAST) or InPool(slot, OLD_FIRST, OLD_LAST)) then return end
  local kind, id = ReadAction(slot)
  if not kind then return slot end
  if type(entry) ~= "table" or entry.kind == nil then
    panel[index] = { slot = slot, kind = kind, id = id }
  elseif kind ~= entry.kind or (kind ~= "macro" and id ~= entry.id) then
    panel[index] = nil
    return
  end
  return slot
end

local function FreePoolSlot(own)
  local used = {}
  for _, panel in pairs(own) do
    if type(panel) == "table" then
      for _, entry in pairs(panel) do
        local slot = OwnSlot(entry)
        if slot then used[slot] = true end
      end
    end
  end
  for candidate = POOL_FIRST, POOL_LAST do
    if not used[candidate] and not HAS_ACTION(candidate) then return candidate end
  end
end

local function SetOwnContent(slot, kind, id)
  local own = Setting("own")
  if not own then return end
  for _, panel in pairs(own) do
    if type(panel) == "table" then
      for index, entry in pairs(panel) do
        if OwnSlot(entry) == slot then panel[index] = { slot = slot, kind = kind, id = id } end
      end
    end
  end
end

-- HexHUD puts another action into slot. Before PlaceAction the own entry that uses the slot forgets what it
-- held (PlaceAction's ACTIONBAR_SLOT_CHANGED can reach GamepadPageSlot before it returns); after it, the entry
-- remembers what the slot holds now.
function ns.EngineOwnSlotChanging(slot)
  SetOwnContent(slot)
end

function ns.EngineOwnSlotChanged(slot)
  local kind, id = ReadAction(slot)
  if kind then SetOwnContent(slot, kind, id) end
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
    if type(map) == "table" then return OwnPoolSlot(map, index) end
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
  local candidate = FreePoolSlot(own)
  if candidate then
    local key = Panel(set, layer)
    own[key] = type(own[key]) == "table" and own[key] or {}
    own[key][index] = { slot = candidate }
    return candidate, true
  end
end

function ns.EngineReleaseSlot(set, layer, index, slot)
  local own = Setting("own")
  local panel = own and own[Panel(set, layer)]
  if type(panel) == "table" and OwnSlot(panel[index]) == slot and HAS_ACTION and not HAS_ACTION(slot) then
    panel[index] = nil
  end
end

-- Moves HexHUD's actions from the old pool to bar 8, once: out of combat and with an empty cursor (Pickup and
-- Place go through it). Only own entries are moved. An entry with no free slot left on bar 8 stays where it is.
-- An empty old slot (it may only look empty while the action bars load) and a move that did not take are tried
-- again after the next loading screen.
local poolMovePending
local function MoveOldPool()
  if not poolMovePending or InCombatLockdown() then return end
  local engine = ns.db.engine
  if type(engine) ~= "table" or engine.poolMoved then
    poolMovePending = nil
    return
  end
  if GetCursorInfo() ~= nil or not (HAS_ACTION and PICKUP_ACTION and PLACE_ACTION) then return end
  poolMovePending = nil
  local waiting
  local own = Setting("own")
  if own then
    for _, panel in pairs(own) do
      if type(panel) == "table" then
        for index in pairs(panel) do
          local old = OwnPoolSlot(panel, index)
          if InPool(old, OLD_FIRST, OLD_LAST) then
            if not HAS_ACTION(old) then
              waiting = true
            else
              local new = FreePoolSlot(own)
              if new then
                pcall(PICKUP_ACTION, old)
                pcall(PLACE_ACTION, new)
                -- bar 8 did not take it: back where it was
                if not HAS_ACTION(new) and GetCursorInfo() ~= nil then pcall(PLACE_ACTION, old) end
                ClearCursor()
                if HAS_ACTION(new) then
                  local kind, id = ReadAction(new)
                  panel[index] = { slot = new, kind = kind, id = id }
                else
                  waiting = true
                end
              end
            end
          end
        end
      end
    end
  end
  if not waiting then engine.poolMoved = true end
  ns.EngineChanged()
end

function ns.EngineSetSpecial(set, layer, index, special)
  local saved, key = Setting("special", true), Panel(set, layer)
  saved[key] = type(saved[key]) == "table" and saved[key] or {}
  saved[key][index] = special or false
end

-- Trigger bindings have a different owner so layer changes never clear the
-- bindings used to deliver their release events.
local UPDATE = [[
  self:RunAttribute("rows")
  local mode = self:GetAttribute("state-mode") or "none"
  local triggers = self:GetFrameRef("triggers")
  local gameBar = false
  for i = 1, self:GetAttribute("gamebar-count") do
    local bar = self:GetFrameRef("gamebar" .. i)
    if bar and bar:IsShown() then gameBar = true end
  end
  local radial = self:GetFrameRef("radial")
  if radial and radial:IsVisible() then gameBar = true end
  self:ClearBindings()
  if not self:GetAttribute("enabled") or self:GetAttribute("yield") or mode == "game" or gameBar then
    if self:GetAttribute("triggers-bound") then
      triggers:ClearBindings()
      self:SetAttribute("triggers-bound", nil)
    end
    self:SetAttribute("l2", nil)
    self:SetAttribute("r2", nil)
    -- A window has the keys (yield): the single panel still shows the target's panel, its base layer, as the full
    -- layouts do, and its cells take the mouse on it (Q34). Else the mouse goes to the game.
    local shown = self:GetAttribute("enabled") and mode ~= "game" and not gameBar
    local key = (self:GetAttribute("use-" .. mode) or mode) .. "-base"
    local form = (tonumber(self:GetAttribute("state-form")) or 0) > 0 and self:GetAttribute("form-layer") == "base"
    for i = 1, 8 do
      local proxy = self:GetFrameRef("action" .. i)
      if shown then
        self:RunAttribute("cell", "action" .. i, key, i, form, proxy:GetAttribute("mouse-ready") == true)
      else
        proxy:EnableMouse(false)
      end
    end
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
  -- While a bonus bar is up the keys of the stance bar's layer press the stance bar's own buttons: the game
  -- replaces all 8, A/X/Y/B too, so the layer's special keys give way as well.
  local form = (tonumber(self:GetAttribute("state-form")) or 0) > 0 and self:GetAttribute("form-layer") == layer
  for i = 1, 8 do
    local pad = self:GetAttribute("key" .. i)
    local formButton = form and self:GetAttribute("formbutton" .. i)
    local special = not formButton and self:GetAttribute("special-" .. key .. "-" .. i)
    local proxy = self:GetFrameRef("action" .. i)
    self:RunAttribute("cell", "action" .. i, key, i, form, proxy:GetAttribute("mouse-ready") == true)
    if formButton then
      self:SetBindingClick(false, pad, formButton)
    elseif special == "jump" then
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

-- ---------- the mouse on the cells (H59) ----------
-- Each cell on screen has a secure button over it that does what the cell shows, as the game's gamepad buttons do:
-- a click uses the action (or puts what is on the cursor there: the template's UseAction), a drag picks it up (with
-- "Lock action bars" only with the pickup modifier), a drop puts the cursor's action in and picks up what was there.
-- The game does both drags (the secure wrap's "action" pickup), never HexHUD's PlaceAction / PickupAction: their
-- ACTIONBAR_SLOT_CHANGED is a synchronous event, and what the game's gamepad bar writes then would stay HexHUD's
-- (tainted) and later block its interact target (H29, H57). The single panel's are the key buttons themselves
-- (HexHUDEngineButton1-8), the full layouts' rows have their own; Buttons.lua draws the tooltip, hover and press.
local DRAG_OUT = [[
  local slot = self:GetAttribute("dragslot")
  if not slot or (self:GetAttribute("locked") and not IsModifiedClick("PICKUPACTION")) then return false end
  return "action", slot
]]

local DROP_IN = [[
  local slot = self:GetAttribute("dragslot")
  if kind and slot then return "action", slot end
  return false
]]

-- One cell's button, for key i of panel key: a form's key acts on the form's slot (the stance bar button's ID), a
-- special key presses and releases the game's top bar button that does it, as its key's binding click (a secure
-- /click macro: a frame handle in "clickbutton" is not a frame, and the template's click is the release only, which
-- the game's button skips with "ActionButtonUseKeyDown"); jump and a special without such a button do nothing; the
-- others use their slot.
local CELL = [[
  local ref, key, i, form, on = ...
  local button = self:GetFrameRef(ref)
  local formButton = form and self:GetAttribute("formbutton" .. i) and self:GetFrameRef("form" .. i)
  local special = not formButton and self:GetAttribute("special-" .. key .. "-" .. i)
  local slot = 0
  if formButton then
    slot = formButton:GetID() or 0
  elseif not special then
    slot = self:GetAttribute("slot-" .. key .. "-" .. i) or 0
  end
  local name = special and special ~= "jump" and self:GetAttribute("gamebutton-" .. special)
  button:SetAttribute("type", name and "macro" or (slot > 0 and "action") or nil)
  button:SetAttribute("macrotext", name and ("/click " .. name .. " LeftButton 1\n/click " .. name) or nil)
  button:SetAttribute("action", slot > 0 and slot or nil)
  button:SetAttribute("dragslot", slot > 0 and slot or nil)
  button:SetAttribute("special", special or nil)
  button:EnableMouse(on == true)
]]

-- The full layouts' rows, each its layer of the target's panel. The keys may be the game's (a window open): the
-- rows still show that panel and act on it. None takes the mouse while the game's gamepad bar is hidden (no Gamepad
-- UI: no panel either), in the game's Edit Mode (rows-blocked), after the panel's display stopped, in a vehicle or
-- pet battle, or with the possess or shortcuts bar or the Start radial up (the panel shows the game's bar then);
-- while LB/RB hold a targeting bar the base row shows that bar and takes none.
local ROWS = [[
  local mode = self:GetAttribute("state-mode") or "none"
  local main = self:GetFrameRef("main")
  local on = self:GetAttribute("enabled") and self:GetAttribute("full-layout") and mode ~= "game"
    and not self:GetAttribute("rows-blocked") and not self:GetAttribute("display-failed")
    and main and main:IsVisible()
  local targeting = false
  for i = 1, self:GetAttribute("gamebar-count") or 0 do
    local bar = self:GetFrameRef("gamebar" .. i)
    if bar and bar:IsShown() then
      if self:GetAttribute("gamebar-targeting" .. i) then targeting = true else on = false end
    end
  end
  local radial = self:GetFrameRef("radial")
  if radial and radial:IsVisible() then on = false end
  local use = self:GetAttribute("use-" .. mode) or mode
  local form = (tonumber(self:GetAttribute("state-form")) or 0) > 0 and self:GetAttribute("form-layer")
  for r = 1, 4 do
    local layer = self:GetAttribute("rowlayer" .. r)
    for i = 1, 8 do
      local ref = "row-" .. layer .. i
      if self:GetFrameRef(ref) then
        local rowOn = on and not (targeting and layer == "base")
        self:RunAttribute("cell", ref, use .. "-" .. layer, i, form == layer, rowOn)
      end
    end
  end
]]
local ROW_LAYERS = { "base", "L", "R", "LR" }

-- after the game's drag, or a click with something on the cursor: HexHUD's own entry for a pool slot remembers what
-- the slot holds now (a plain click or key press, in combat too, changes nothing and is left alone)
local function AfterDrag(self)
  local slot = self:GetAttribute("dragslot")
  if slot then ns.EngineOwnSlotChanged(slot) end
end

local function NoteCursor(self)
  self.cursorHeld = GetCursorInfo() ~= nil
end

local function AfterClick(self)
  if self.cursorHeld then AfterDrag(self) end
end

local function SetupMouse(button, cell)
  button:RegisterForDrag("LeftButton", "RightButton")
  SecureHandlerWrapScript(button, "OnDragStart", header, DRAG_OUT)
  SecureHandlerWrapScript(button, "OnReceiveDrag", header, DROP_IN)
  button:HookScript("OnDragStart", AfterDrag)
  button:HookScript("OnReceiveDrag", AfterDrag)
  button:HookScript("PreClick", NoteCursor)
  button:HookScript("OnClick", AfterClick)
  if ns.CellMouse then ns.CellMouse(button, cell) end
end

-- the game's "Lock action bars" for the drag out (DRAG_OUT); out of combat (Push, Sync)
local function SetLocks()
  local get = Settings and Settings.GetValue
  local ok, locked = false, nil
  if get then ok, locked = pcall(get, "lockActionBars") end
  locked = ok and not ns.AnySecret(locked) and locked == true or nil
  if locksSet and locked == lockedSeen then return end
  locksSet, lockedSeen = true, locked
  for _, button in ipairs(mouseButtons) do button:SetAttribute("locked", locked) end
  for _, button in ipairs(rowButtons) do button:SetAttribute("locked", locked) end
end

-- A page with nothing of the player's on it (no action, no special key chosen in the bindings window) is used
-- as the page before it, friend -> enemy -> none, as 1.1.3 did (owner's decision): an empty page left every
-- row blank. The bindings window still shows and edits the page itself.
local PAGE_ORDER = { "none", "enemy", "friend" }

local function PageFilled(set)
  local saved = Setting("special")
  for layer in pairs(LAYERS) do
    local key = Panel(set, layer)
    local panel = saved and saved[key]
    for i = 1, #KEYS do
      local slot = slots[key] and slots[key][i]
      if slot and slot > 0 and HAS_ACTION and HAS_ACTION(slot) then return true end
      if type(panel) == "table" and panel[i] ~= nil then return true end
    end
  end
  return false
end

-- The layer the game's stance bar replaces, read as the game reads it (GamepadOverrideBarMixin); nil for "None".
local function FormLayer()
  local enum = Enum and Enum.GamepadStanceBarOverride
  local value = GetCVar and tonumber(GetCVar("GamepadStanceBarOverride"))
  if not (enum and value) then return end
  for name, layer in pairs(FORM_LAYERS) do
    if enum[name] == value then return layer end
  end
end

local function Push()
  -- The single panel's key buttons take the mouse only in its layout: a full layout's cells cover theirs and have
  -- their own buttons (ROWS, H59).
  local mouseReady = ns.GamepadPanelAcceptsMouse()
  for _, button in ipairs(mouseButtons) do
    if button:GetAttribute("mouse-ready") ~= mouseReady then button:SetAttribute("mouse-ready", mouseReady) end
  end
  -- the full layouts take the mouse on their own rows instead (ROWS, H59)
  if header:GetAttribute("full-layout") ~= not mouseReady then header:SetAttribute("full-layout", not mouseReady) end
  local failed = ns.engineDisplayFailed or nil
  if header:GetAttribute("display-failed") ~= failed then header:SetAttribute("display-failed", failed) end
  SetLocks()
  header:SetAttribute("form-layer", FormLayer())
  for set in pairs(PAGES) do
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
  local use = {}
  for i, set in ipairs(PAGE_ORDER) do
    local inUse = ns.GamepadPageInUse(set)
    if i > 1 and inUse == set and not PageFilled(set) then inUse = use[PAGE_ORDER[i - 1]] end
    if i > 1 and not ns.GamepadPageSwitches(set) then inUse = use.none end
    use[set] = inUse
    header:SetAttribute("use-" .. set, inUse)
  end
end

local function Create()
  if header then return true end
  local pu = ns.GamepadPageUnit()
  local bars = pu and pu.actionBars
  if not (bars and bars.topBar and ns.EngineDisplayButtons and ns.EngineFullRows and RegisterStateDriver) then
    return false
  end

  header = CreateFrame("Frame", "HexHUDEngine", UIParent, "SecureHandlerStateTemplate")
  header:SetAttribute("update", UPDATE)
  header:SetAttribute("cell", CELL)
  header:SetAttribute("rows", ROWS)
  header:SetAttribute("_onstate-mode", [[ self:RunAttribute("update") ]])
  header:SetAttribute("_onstate-refresh", [[ self:RunAttribute("update") ]])
  header:SetAttribute("_onstate-form", [[ self:RunAttribute("update") ]])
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
      mouseButtons[#mouseButtons + 1] = button
      SetupMouse(button, cell)
    end
    button:EnableMouse(false)
    header:SetFrameRef("action" .. i, button)
  end
  -- the full layouts' cells: own buttons, set by ROWS (H59)
  for r, layer in ipairs(ROW_LAYERS) do
    header:SetAttribute("rowlayer" .. r, layer)
    local row = ns.EngineFullRows[layer]
    for i = 1, #KEYS do
      local cell = row and row[i]
      if cell then
        local button = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
        button:RegisterForClicks("AnyDown", "AnyUp")
        button:SetAttribute("checkselfcast", true)
        button:SetAttribute("checkfocuscast", true)
        button:SetAllPoints(cell)
        button:SetFrameStrata("MEDIUM")
        button:SetFrameLevel(30)
        button:EnableMouse(false)
        SetupMouse(button, cell)
        header:SetFrameRef("row-" .. layer .. i, button)
        rowButtons[#rowButtons + 1] = button
      end
    end
  end
  for special, i in pairs(SPECIAL_FACE) do
    local button = ns.GameButton(bars.topBar, ns.SLOTS[i])
    local name = button and button:GetName()
    if name and _G[name] == button then header:SetAttribute("gamebutton-" .. special, name) end
    header:SetAttribute("gameaction-" .. special, "GAMEPADACTIONBUTTON" .. i)
  end
  -- The stance bar's buttons take the active form's slots themselves (UpdateStanceBarState), in combat too.
  -- A key whose button has no usable name keeps its own action.
  formBar = bars.stanceBar
  for i = 1, #KEYS do
    local button = formBar and ns.GameButton(formBar, ns.SLOTS[i])
    local name = button and button:GetName()
    if name and _G[name] == button then
      header:SetAttribute("formbutton" .. i, name)
      header:SetFrameRef("form" .. i, button)
      formButtons[i] = button
    end
  end
  for _, trigger in ipairs({ { "l2", "HexHUDEngineL2" }, { "r2", "HexHUDEngineR2" } }) do
    local button = CreateFrame("Button", trigger[2], UIParent, "SecureHandlerClickTemplate")
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:SetFrameRef("header", header)
    button:SetAttribute("layer", trigger[1])
    button:SetAttribute("_onclick", TRIGGER)
  end

  -- The stance bar is not here: its layer is played through its buttons instead (UPDATE).
  local count = 0
  for _, key in ipairs({ "friendlyTargetingBar", "hostileTargetingBar", "possessBar", "shortcutsBar" }) do
    local bar = bars[key]
    if bar then
      count = count + 1
      header:SetFrameRef("gamebar" .. count, bar)
      if key == "friendlyTargetingBar" or key == "hostileTargetingBar" then
        header:SetAttribute("gamebar-targeting" .. count, true)
      end
      local watcher = CreateFrame("Frame", nil, bar, "SecureHandlerShowHideTemplate")
      watcher:SetSize(1, 1)
      watcher:SetFrameRef("header", header)
      watcher:SetAttribute("_onshow", REFRESH)
      watcher:SetAttribute("_onhide", REFRESH)
    end
  end
  header:SetAttribute("gamebar-count", count)
  -- the game's gamepad bar: hidden, no row takes the mouse (ROWS). Its watcher is referenced, as the radial's: it is
  -- protected, so its handle can be read in combat.
  local main = _G.GamepadMainActionBarFrame
  if main then
    local watcher = CreateFrame("Frame", nil, main, "SecureHandlerShowHideTemplate")
    watcher:SetSize(1, 1)
    watcher:SetFrameRef("header", header)
    watcher:SetAttribute("_onshow", REFRESH)
    watcher:SetAttribute("_onhide", REFRESH)
    header:SetFrameRef("main", watcher)
  end
  -- The Start radial menu takes the D-pad, B, the shoulders and the right stick, not A/X/Y, and Sync does not
  -- run in combat: its own watcher gives all the keys back to the game while it is open. The watcher is
  -- referenced instead of the radial: it is protected, so its handle can be read in combat.
  local radial = _G.GamepadRadial
  if radial then
    local watcher = CreateFrame("Frame", nil, radial, "SecureHandlerShowHideTemplate")
    watcher:SetSize(1, 1)
    watcher:SetFrameRef("header", header)
    watcher:SetAttribute("_onshow", REFRESH)
    watcher:SetAttribute("_onhide", REFRESH)
    header:SetFrameRef("radial", watcher)
    radialWatcher = watcher
  end
  RegisterStateDriver(header, "mode", CONDITION)
  RegisterStateDriver(header, "form", FORM_CONDITION)
  return true
end

-- A game window's visibility for the yield, read 10 times a second by Sync (ns.Guard). A secret one is not
-- tested (H29): it counts as shown, so a window that may be open keeps the gamepad's keys, as an open one does (H50)
local function WindowShown(frame)
  local visible = frame:IsVisible()
  return ns.AnySecret(visible) or visible
end

-- Set when Sync stops on an error (GiveKeysBack): no window could take the keys back from HexHUD any more, so the
-- game keeps them until /reload, as when the panel's display fails (H51)
local syncStopped

local function GameWantsInput()
  if ns.engineDisplayFailed or syncStopped then return true end
  if InputUtil and InputUtil.IsGamepadUIEnabled and not InputUtil.IsGamepadUIEnabled() then return true end
  if ns.IsLayoutEditing() then return true end
  if (GameMenuFrame and WindowShown(GameMenuFrame)) or (HexHUDOptions and HexHUDOptions:IsVisible()) then
    return true
  end
  local mode = GamepadMode
  if mode and mode.IsTargetingModifierDown and mode.IsTargetingModifierDown() then return true end
  local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
  -- While the Start radial is open its watcher gives the keys back (UPDATE), so its binding set is not counted:
  -- a yield taken from it would outlast the radial closed in combat, when Sync does not run (owner's decision).
  -- The watcher is the radial's child, so its visibility is the radial's: a secret one counts as open (H50).
  local radialOpen = radialWatcher and WindowShown(radialWatcher)
  if manager and not radialOpen and not manager:IsOnlyCoreBindingSetActive() then return true end
  for _, area in ipairs({ "left", "center", "right", "doublewide", "fullscreen" }) do
    local ok, frame = pcall(GetUIPanel, area)
    if ok and frame and WindowShown(frame) then return true end
  end
  return false
end

function ns.ApplyEngine()
  if ns.isRetail then return end
  -- the panels turned on or off: the panel's follower reads that again (it sleeps with them off, Buttons.lua)
  if ns.WakeGamepadPanel then ns.WakeGamepadPanel() end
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

-- a window has the gamepad's keys (Sync), or Sync stopped and gave them to the game: the panels show the target's
-- panel all the same (EnginePreviewView, Q34)
function ns.EngineYielding()
  return header ~= nil and header:GetAttribute("enabled") == true and yielding == true
end

function ns.EngineSlot(key, index)
  return slots[key] and slots[key][index]
end

function ns.EngineSpecial(key, index)
  return specials[key] and specials[key][index]
end

-- The layer the active form replaces, as UPDATE binds it; nil without a form or with "None".
function ns.EngineFormLayer()
  if not header or (tonumber(header:GetAttribute("state-form")) or 0) == 0 then return end
  return header:GetAttribute("form-layer")
end

-- The layer the game's stance bar replaces, from the game's setting, with a form up or not; nil with "None".
function ns.EngineFormLayerSetting()
  return FormLayer()
end

-- The first slot of the active form's storage; nil without a form or for a bonus bar the gamepad has none for.
local function ActiveStanceFirst()
  local offset = GET_BONUS_BAR_OFFSET and GET_BONUS_BAR_OFFSET()
  if not (offset and offset > 0 and (not HAS_BONUS_BAR or HAS_BONUS_BAR())) then return end
  local api = C_GamepadUI and C_GamepadUI.GetFirstGamepadActionBarStorageSlotIndexForActiveStance
  local first = api and api()
  if first then return first, offset end
end

-- Bonus bar 1's first slot: checked against the game whenever a form is up, else the last value seen.
local function StanceFirst()
  local first, offset = ActiveStanceFirst()
  if first then stanceFirst = first - (offset - 1) * STANCE_SLOTS end
  return stanceFirst or STANCE_FIRST
end

-- The slot of bonus bar bonusBar that key index plays in that form; nil if the key keeps its own action. The
-- stance bar's buttons are numbered in their actionButtons order (UpdateStanceBarState).
function ns.EngineBonusSlot(bonusBar, index)
  local button = formButtons[index]
  if not (button and formBar and formBar.actionButtons and bonusBar) then return end
  if bonusBar < 1 or bonusBar > STANCE_BARS then return end
  for position, candidate in ipairs(formBar.actionButtons) do
    if candidate == button then return StanceFirst() + (bonusBar - 1) * STANCE_SLOTS + position - 1 end
  end
end

-- The slot the stance bar's button for key index plays now; nil if the key keeps its own action. Worked out
-- from the bonus bar, so it does not wait for the game's handler of the form change; the bindings window edits
-- the same slots (EngineBonusSlot).
function ns.EngineFormSlot(index)
  local offset = GET_BONUS_BAR_OFFSET and GET_BONUS_BAR_OFFSET()
  local slot = offset and offset > 0 and ns.EngineBonusSlot(offset, index)
  if slot then return slot end
  local id = formButtons[index] and formButtons[index]:GetID()
  if id and id > 0 then return id end
end

-- The forms this character has been in, by bonus bar (owner's decision): the game names the bonus bar only of
-- the form the character is in now, so the bindings window offers a form once the character has entered it.
-- The saved variables are shared by the account: kept per character. A druid's cat form with and without
-- Prowl are two bonus bars, so stealth is kept with the form's spell.
local function CharacterKey()
  local name, realm = UnitName("player"), GetRealmName and GetRealmName()
  if type(name) == "string" and name ~= "" and type(realm) == "string" then return name .. "-" .. realm end
  local _, class = UnitClass("player")
  return class
end

local function RememberForm()
  local first, offset = ActiveStanceFirst()
  local key = CharacterKey()
  if not (first and key and offset <= STANCE_BARS) then return end
  StanceFirst()
  local forms = Setting("forms", true)
  forms[key] = type(forms[key]) == "table" and forms[key] or {}
  local form = GetShapeshiftForm and GetShapeshiftForm() or 0
  local spell = form > 0 and GetShapeshiftFormInfo and select(4, GetShapeshiftFormInfo(form)) or nil
  forms[key][offset] = { spell = spell, stealth = IsStealthed and IsStealthed() and true or nil }
end

-- { bar = n, spell = id or nil, stealth = true or nil }, in bonus bar order.
function ns.EngineForms()
  local forms = Setting("forms")
  local mine = forms and forms[CharacterKey()]
  local out = {}
  if type(mine) == "table" then
    for bar, form in pairs(mine) do
      if type(bar) == "number" and type(form) == "table" then
        out[#out + 1] = { bar = bar, spell = form.spell, stealth = form.stealth }
      end
    end
  end
  table.sort(out, function(a, b) return a.bar < b.bar end)
  return out
end

local function Sync()
  if InCombatLockdown() then return end
  MoveOldPool()
  if pending then return ns.ApplyEngine() end
  if not header or not header:GetAttribute("enabled") then return end
  SetLocks()
  -- the game's Edit Mode selects its own bars with the mouse: the rows give it way (ROWS)
  local blocked = ns.IsLayoutEditing() or nil
  if blocked ~= header:GetAttribute("rows-blocked") then
    header:SetAttribute("rows-blocked", blocked)
    header:Execute([[ self:RunAttribute("rows") ]])
  end
  local want = GameWantsInput()
  if want ~= yielding then
    yielding = want
    header:SetAttribute("yield", want)
    header:Execute([[ self:RunAttribute("update") ]])
  end
end

-- Sync's onStop (ns.Guard, InitEngine): the game gets the gamepad's keys as Sync gives them when a window opens, and
-- keeps them until /reload (syncStopped). The header changes only out of combat, as in Sync: a stop in combat waits
-- for its end (H51)
local giveBackPending
local function GiveKeysBack()
  syncStopped = true
  if InCombatLockdown() then
    giveBackPending = true
    return
  end
  giveBackPending = nil
  if not header then return end
  yielding = true
  header:SetAttribute("yield", true)
  header:Execute([[ self:RunAttribute("update") ]])
end

function ns.InitEngine()
  if ns.isRetail then return end
  ns.ApplyEngine()
  -- 10 times a second and after combat, through ns.Guard (Core.lua): an error stops the yield instead of repeating
  -- (H29), and GiveKeysBack gives the game its keys
  local syncHook = ns.Guard("gamepad key yield", Sync, GiveKeysBack)
  C_Timer.NewTicker(0.1, syncHook)
  -- the action bars are loaded by now; in combat or with something on the cursor Sync tries again
  ns.On("PLAYER_ENTERING_WORLD", function()
    poolMovePending = true
    MoveOldPool()
  end)
  ns.On("PLAYER_ENTERING_WORLD", ns.ApplyEngine)
  ns.On("PLAYER_REGEN_ENABLED", syncHook)
  ns.On("PLAYER_REGEN_ENABLED", function()
    if giveBackPending then GiveKeysBack() end
  end)
  -- the stance bar setting changed: Push reads its layer again (in combat after it)
  ns.On("GAMEPAD_STANCE_BAR_OVERRIDE_CHANGED", ns.EngineChanged)
  -- a form came or went: remembered once the game has settled on it. Entering and leaving Prowl changes the
  -- bonus bar and the stealth state with separate events; the later reading wins.
  local formEvents = { "UPDATE_BONUS_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM", "UPDATE_STEALTH", "PLAYER_ENTERING_WORLD" }
  for _, event in ipairs(formEvents) do
    ns.On(event, function()
      if formRememberQueued then return end
      formRememberQueued = true
      C_Timer.After(0, function()
        formRememberQueued = nil
        RememberForm()
      end)
    end)
  end
  ns.On("ACTIONBAR_SLOT_CHANGED", function()
    if not header or slotRefreshQueued then return end
    slotRefreshQueued = true
    C_Timer.After(0, function()
      slotRefreshQueued = nil
      ns.EngineChanged()
    end)
  end)
end
