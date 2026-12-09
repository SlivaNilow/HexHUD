-- HexHUD's button engine (beta, off by default: /hexhud engine on).
--
-- The game's gamepad bar has 3 pages of 4 layers (base, L2, R2, L2+R2): 12 panels. The engine picks the page
-- by your target and the layer by the triggers, in combat too:
--   page 1: no target (or a dead one)    page 2: a living enemy    page 3: a friendly target (player or NPC)
-- A page with nothing bound on it falls back to the one before (friend -> enemy -> no target), so with
-- nothing set up you always get the base.
-- On every panel each of the eight keys (D-pad, X / Y / B / A) can hold a spell / macro (an action slot) or
-- one of the game's four standard actions: jump, interact, back (cancel), target menu. The base layer's
-- X / Y / B / A have no slots of their own in the game; they start as those four actions, and get a HexHUD
-- slot (action bars 6-7) if you put a spell there. Bind everything in the binds window (/hexhud binds).
--
-- How (tested with /hexhud probe): plain (non-priority) override bindings from a secure header win over the
-- Gamepad UI's own bindings. L2 / R2 are bound to two secure buttons that switch the layer in the header on
-- press / release (they cannot act as Shift / Ctrl: the Gamepad UI keeps them). The standard actions are the
-- game's own: JUMP, and clicks on its top bar's interact / target menu / back buttons. Bindings change only
-- in restricted code. The engine lets go of every key while one of the game's special bars is shown
-- (targeting on LB / RB, stance, possess, shortcuts), in a vehicle or pet battle, or while a game window /
-- binding screen is open. LB / RB, and the pet and stance wheels on LB+LT / RB+RT, stay the game's.

local _, ns = ...
local T = ns.Translate

local KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" } -- ns.SLOTS order
local SETS = { none = 1, enemy = 2, friend = 3 }      -- set -> page of the game's gamepad bar
local SET_ORDER = { "none", "enemy", "friend" }
local LAYERS = { base = "topBar", L = "leftBar", R = "rightBar", LR = "bottomBar" }
local LAYER_ORDER = { "base", "L", "R", "LR" }
local CONDITION = "[vehicleui][overridebar][possessbar][petbattle] game; [@target,harm,nodead] enemy;"
  .. " [@target,help,nodead] friend; none"
-- the game's standard actions; the top bar's face buttons do them (X interact, Y menu, B back, A jump)
local SPECIALS = { "jump", "interact", "cancel", "menu" }
local SPECIAL_FACE = { interact = 5, menu = 6, cancel = 7, jump = 8 }  -- ns.SLOTS index of that game button
local SPECIAL_NAMES = { jump = "Jump", interact = "Interact", cancel = "Cancel", menu = "Target menu" }
local BASE_DEFAULT = { [5] = "interact", [6] = "menu", [7] = "cancel", [8] = "jump" }
-- HexHUD's own slots for the base layer's X / Y / B / A (action bars 6 and 7)
local POOL_FIRST, POOL_LAST = 145, 168
local SET_COLORS = { friend = "friendly", enemy = "hostile", none = 1 }
local SET_NAMES = { friend = "FRIEND", enemy = "ENEMY", none = "NO TARGET" }
local LAYER_NAMES = { base = "", L = " L2", R = " R2", LR = " L2+R2" }

local header
local slots, specials = {}, {}   -- by panel key ("enemy-L"): [i] = slot number (0 = none) / special name
local use = {}                   -- set -> the set really used (an empty set falls back to the one before)

ns.ENGINE_SETS, ns.ENGINE_SET_ORDER, ns.ENGINE_LAYER_ORDER = SETS, SET_ORDER, LAYER_ORDER
ns.ENGINE_SPECIALS, ns.ENGINE_SPECIAL_NAMES, ns.ENGINE_SPECIAL_FACE = SPECIALS, SPECIAL_NAMES, SPECIAL_FACE

-- ---------- the game's pages ----------

local function PageStep()
  local c = Constants and Constants.GamepadActionBarConstants
  local pageable = c and c.NUM_PAGEABLE_SLOTS_PER_GAMEPAD_ACTION_BAR_PAGE_UNIT_STANDARD_PAGE
  local reserved = c and c.NUM_RESERVED_SLOTS_PER_GAMEPAD_ACTION_BAR_PAGE_UNIT
  if not (pageable and reserved) then return end
  return pageable - reserved
end

-- the storage slot of a button of the game's gamepad bar on a given page (1-3), worked out from the page
-- shown now with the game's own page formula; nil if it cannot be worked out
function ns.GamepadPageSlot(barKey, i, page)
  local pu = ns.GamepadPageUnit and ns.GamepadPageUnit()
  local bar = pu and pu.actionBars and pu.actionBars[barKey]
  local btn = bar and ns.GameButton(bar, ns.SLOTS[i])
  local slot = btn and ns.ButtonSlot(btn)
  if not slot then return end
  local current = tonumber(pu.PageTracker and pu.PageTracker.currentPage) or 1
  if page ~= current then
    local step = PageStep()
    if not step or current > 3 then return end
    slot = slot + step * (page - current)
  end
  local valid = C_GamepadUI and C_GamepadUI.IsValidGamepadActionStorageSlotIndex
  if valid and not valid(slot) then return end
  return slot
end

-- ---------- settings ----------

local function DB()
  local e = ns.db.engine
  if type(e) ~= "table" then e = {}; ns.db.engine = e end
  if type(e.special) ~= "table" then e.special = {} end   -- [panel][i] = special name, or false = none
  if type(e.own) ~= "table" then e.own = {} end           -- [panel][i] = HexHUD slot (base X / Y / B / A)
  return e
end

local function PanelKey(set, layer) return set .. "-" .. layer end
ns.EnginePanelKey = PanelKey

-- the special on a key: the saved choice, else the base layer's defaults
local function SpecialOf(set, layer, i)
  local saved = DB().special[PanelKey(set, layer)]
  local v = saved and saved[i]
  if v == false then return nil end
  if v ~= nil then return v end
  if layer == "base" then return BASE_DEFAULT[i] end
end

-- the storage slot of a key: the game's gamepad slot, or for the base X / Y / B / A HexHUD's own
local function SlotOf(set, layer, i)
  if layer == "base" and i > 4 then
    local own = DB().own[PanelKey(set, layer)]
    return own and tonumber(own[i]) or 0
  end
  return ns.GamepadPageSlot(LAYERS[layer], i, SETS[set]) or 0
end
ns.EngineSlotOf = SlotOf
ns.EngineSpecialOf = SpecialOf

local function Read()
  local has = C_ActionBar and C_ActionBar.HasAction or HasAction
  local previous
  for _, set in ipairs(SET_ORDER) do
    local filled = false
    local saved = DB().special
    for _, layer in ipairs(LAYER_ORDER) do
      local key = PanelKey(set, layer)
      slots[key], specials[key] = slots[key] or {}, specials[key] or {}
      for i = 1, 8 do
        specials[key][i] = SpecialOf(set, layer, i)
        slots[key][i] = SlotOf(set, layer, i) or 0
        -- anything of yours here: a spell / macro, or a standard action you chose (not the base defaults)
        if slots[key][i] > 0 and has(slots[key][i]) then filled = true end
        if saved[key] and saved[key][i] ~= nil then filled = true end
      end
    end
    use[set] = (filled or not previous) and set or use[previous]
    previous = set
  end
end
function ns.EngineSetInUse(set) return use[set] or set end

-- a free HexHUD slot for a base X / Y / B / A
local function FreeSlot()
  local used = {}
  for _, t in pairs(DB().own) do for _, s in pairs(t) do used[s] = true end end
  local has = C_ActionBar and C_ActionBar.HasAction or HasAction
  for slot = POOL_FIRST, POOL_LAST do
    if not used[slot] and not has(slot) then return slot end
  end
end

-- binds window: a key gets a spell (returns the slot to place it in) ...
function ns.EngineSlotForSpell(set, layer, i)
  local e, key = DB(), PanelKey(set, layer)
  e.special[key] = e.special[key] or {}
  e.special[key][i] = false
  local slot = SlotOf(set, layer, i)
  if (not slot or slot == 0) and layer == "base" and i > 4 then
    slot = FreeSlot()
    if not slot then ns.Print(T("No free action slot left (%d–%d)."):format(POOL_FIRST, POOL_LAST)) return end
    e.own[key] = e.own[key] or {}
    e.own[key][i] = slot
  end
  return slot
end

-- ... or a standard action (nil: nothing)
function ns.EngineSetSpecial(set, layer, i, special)
  local e, key = DB(), PanelKey(set, layer)
  e.special[key] = e.special[key] or {}
  e.special[key][i] = special or false
end

-- ---------- the secure part ----------

local UPDATE = [[
  local mode = self:GetAttribute("state-mode") or "none"
  local l2, r2 = self:GetAttribute("state-l2"), self:GetAttribute("state-r2")
  local gameBar = false
  for i = 1, self:GetAttribute("gamebar-count") do
    local bar = self:GetFrameRef("gamebar" .. i)
    if bar and bar:IsShown() then gameBar = true end
  end
  self:ClearBindings()
  if not self:GetAttribute("enabled") or self:GetAttribute("yield") or mode == "game" or gameBar then
    self:SetAttribute("view", nil)
    return
  end
  local layer = "base"
  if l2 and r2 then layer = "LR" elseif l2 then layer = "L" elseif r2 then layer = "R" end
  local key = (self:GetAttribute("use-" .. mode) or mode) .. "-" .. layer
  self:SetBindingClick(false, "PADLTRIGGER", "HexHUDEngineL2")
  self:SetBindingClick(false, "PADRTRIGGER", "HexHUDEngineR2")
  for i = 1, 8 do
    local pad = self:GetAttribute("key" .. i)
    local special = self:GetAttribute("special-" .. key .. "-" .. i)
    local slot = self:GetAttribute("slot-" .. key .. "-" .. i) or 0
    if special == "jump" then
      self:SetBinding(false, pad, "JUMP")
    elseif special then
      local button = self:GetAttribute("gamebutton-" .. special)
      if button then self:SetBindingClick(false, pad, button) end
    elseif slot > 0 then
      self:GetFrameRef("button" .. i):SetAttribute("action", slot)
      self:SetBindingClick(false, pad, "HexHUDEngineButton" .. i)
    end
  end
  self:SetAttribute("view", key)
]]

local TRIGGER = [[
  self:GetFrameRef("header"):SetAttribute("state-" .. self:GetAttribute("layer"), down and true or false)
]]

local REFRESH = [[
  local h = self:GetFrameRef("header")
  h:SetAttribute("state-refresh", (h:GetAttribute("state-refresh") or 0) + 1)
]]

local function Push()
  for set in pairs(SETS) do header:SetAttribute("use-" .. set, use[set] or set) end
  for key, t in pairs(slots) do
    for i = 1, 8 do
      header:SetAttribute("slot-" .. key .. "-" .. i, t[i] or 0)
      header:SetAttribute("special-" .. key .. "-" .. i, specials[key][i])
    end
  end
end

local function Create()
  if header then return true end
  local pu = ns.GamepadPageUnit and ns.GamepadPageUnit()
  local bars = pu and pu.actionBars
  if not (bars and bars.topBar and SecureHandlerWrapScript and RegisterStateDriver) then return false end

  header = CreateFrame("Frame", "HexHUDEngine", UIParent, "SecureHandlerStateTemplate")
  header:SetAttribute("update", UPDATE)
  for _, name in ipairs({ "mode", "l2", "r2", "refresh" }) do
    header:SetAttribute("_onstate-" .. name, [[ self:RunAttribute("update") ]])
  end
  for i, key in ipairs(KEYS) do
    header:SetAttribute("key" .. i, key)
    local b = CreateFrame("Button", "HexHUDEngineButton" .. i, UIParent, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:SetAttribute("type", "action")
    b:SetAttribute("checkselfcast", true)
    b:SetAttribute("checkfocuscast", true)
    header:SetFrameRef("button" .. i, b)
  end
  -- the game's top bar buttons that interact / open the target menu / go back (clicked by a binding, as the
  -- game's own bindings do: secure)
  for special, index in pairs(SPECIAL_FACE) do
    local btn = ns.GameButton(bars.topBar, ns.SLOTS[index])
    local name = btn and btn:GetName()
    if name and _G[name] == btn then header:SetAttribute("gamebutton-" .. special, name) end
  end
  for _, t in ipairs({ { "l2", "HexHUDEngineL2" }, { "r2", "HexHUDEngineR2" } }) do
    local b = CreateFrame("Button", t[2], UIParent, "SecureHandlerClickTemplate")
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:SetFrameRef("header", header)
    b:SetAttribute("layer", t[1])
    b:SetAttribute("_onclick", TRIGGER)
  end
  -- the game's special bars: while one is shown every key is the game's. Each gets a small invisible secure
  -- child of HexHUD's own: it is shown / hidden with its bar, and its show / hide handlers (restricted code,
  -- also in combat) tell the header. (Wrapping the bars' own OnShow did not fire on this client.)
  local n = 0
  for _, key in ipairs({ "friendlyTargetingBar", "hostileTargetingBar", "stanceBar", "possessBar", "shortcutsBar" }) do
    local bar = bars[key]
    if bar then
      n = n + 1
      header:SetFrameRef("gamebar" .. n, bar)
      local watcher = CreateFrame("Frame", nil, bar, "SecureHandlerShowHideTemplate")
      watcher:SetSize(1, 1)
      watcher:SetFrameRef("header", header)
      watcher:SetAttribute("_onshow", REFRESH)
      watcher:SetAttribute("_onhide", REFRESH)
    end
  end
  header:SetAttribute("gamebar-count", n)
  RegisterStateDriver(header, "mode", CONDITION)
  return true
end

-- ---------- on / off ----------

local pending, yielding
function ns.ApplyEngine()
  if InCombatLockdown() then pending = true return end
  pending = nil
  local on = type(ns.db.engine) == "table" and ns.db.engine.enabled
  if not on and not header then return end
  if on and not Create() then
    ns.Print(T("The button engine could not start because the game's gamepad bar is missing."))
    return
  end
  Read()
  Push()
  yielding = nil -- worked out again on the next tick
  header:SetAttribute("state-l2", false)
  header:SetAttribute("state-r2", false)
  header:SetAttribute("enabled", on and true or false)
  header:Execute([[ self:RunAttribute("update") ]])
end

-- what the honeycomb shows: the engine's panel key ("enemy-L"), or nil (the game's bar)
function ns.EngineView()
  if not header then return end
  return header:GetAttribute("view")
end
function ns.EngineSlot(key, i) return slots[key] and slots[key][i] or 0 end
function ns.EngineSpecial(key, i) return specials[key] and specials[key][i] end
function ns.EngineColor(key)
  local set, layer = key:match("^(%a+)%-(%a+)$")
  if layer == "L" then return 2 elseif layer == "R" then return 3 elseif layer == "LR" then return 4 end
  return SET_COLORS[set] or 1
end
function ns.EngineName(key)
  local set, layer = key:match("^(%a+)%-(%a+)$")
  return (SET_NAMES[set] or set or "") .. (LAYER_NAMES[layer] or "")
end

-- While the game has more than its core gamepad bindings active (a window, the cursor, its "assign to the
-- action bar" screen) the engine lets go of every key, so the game sees L2 / R2 there. Bindings can only
-- change out of combat; in combat it stays as it was.
local function GameWantsInput()
  local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
  local ok, onlyCore = pcall(function() return manager:IsOnlyCoreBindingSetActive() end)
  if ok and onlyCore == false then return true end
  for _, area in ipairs({ "left", "center", "right", "doublewide", "fullscreen" }) do
    local okPanel, frame = pcall(GetUIPanel, area)
    if okPanel and frame then return true end
  end
  if _G.HexHUDBinds and _G.HexHUDBinds:IsShown() then return true end
  if _G.HexHUDOptions and _G.HexHUDOptions:IsShown() then return true end
  return false
end

-- spells assigned, the binds window changed something: take it all again
function ns.EngineChanged()
  if not header then return end
  if InCombatLockdown() then pending = true return end
  Read()
  Push()
  header:Execute([[ self:RunAttribute("update") ]])
end

local function Sync()
  if not header or InCombatLockdown() or not header:GetAttribute("enabled") then return end
  local want = GameWantsInput()
  if want ~= yielding then
    yielding = want
    header:SetAttribute("yield", want)
    if not want then Read(); Push() end -- after a window (the spellbook, the binds window) slots may have changed
    header:Execute([[ self:RunAttribute("update") ]])
  end
end

-- /hexhud enginedebug: prints when the game shows / hides its targeting bars, what the engine made of it,
-- and which bar the game has active while LB / RB is held. Read only (HookScript after the game's own).
local debugOn, debugHooked, debugLast
function ns.EngineDebug()
  debugOn = not debugOn
  ns.Print("engine debug " .. (debugOn and "on" or "off"))
  if not debugOn or debugHooked then return end
  debugHooked = true
  local pu = ns.GamepadPageUnit and ns.GamepadPageUnit()
  local bars = pu and pu.actionBars or {}
  local function Report(what)
    C_Timer.After(0, function()
      if not debugOn then return end
      ns.Print(("%s | engine view=%s enabled=%s yield=%s refresh=%s"):format(what,
        tostring(header and header:GetAttribute("view")), tostring(header and header:GetAttribute("enabled")),
        tostring(header and header:GetAttribute("yield")), tostring(header and header:GetAttribute("state-refresh"))))
    end)
  end
  for _, key in ipairs({ "friendlyTargetingBar", "hostileTargetingBar", "stanceBar", "possessBar", "shortcutsBar" }) do
    local bar = bars[key]
    if bar then
      bar:HookScript("OnShow", function() if debugOn then Report(key .. " shown") end end)
      bar:HookScript("OnHide", function() if debugOn then Report(key .. " hidden") end end)
    else
      ns.Print("no " .. key)
    end
  end
  C_Timer.NewTicker(0.1, function()
    if not debugOn or not pu then return end
    local lb, rb = IsKeyDown("PADLSHOULDER"), IsKeyDown("PADRSHOULDER")
    local active = pu.activeBar
    local name
    for key, bar in pairs(bars) do if bar == active then name = key end end
    local line = ("LB=%s RB=%s activeBar=%s shown=%s protected=%s"):format(tostring(lb), tostring(rb),
      tostring(name), tostring(active and active:IsShown()), tostring(active and active:IsProtected()))
    if (lb or rb) and line ~= debugLast then ns.Print(line) end
    debugLast = line
  end)
end

function ns.InitEngine()
  if type(ns.db.engine) == "table" and ns.db.engine.enabled then ns.ApplyEngine() end
  C_Timer.NewTicker(0.2, Sync)
  ns.On("PLAYER_REGEN_ENABLED", function() if pending then ns.ApplyEngine() end end)
  ns.On("ACTIONBAR_SLOT_CHANGED", function() if header and not InCombatLockdown() then Read(); Push() end end)
end
