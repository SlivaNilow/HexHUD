-- Page rules for Blizzard's keyboard/mouse action bars.
local _, ns = ...

local BARS = {
  { "DESKTOP_BAR_MAIN", 1, "ActionButton", "ACTIONBUTTON", "MainActionBar" },
  { "DESKTOP_BAR_2", 6, "MultiBarBottomLeftButton", "MULTIACTIONBAR1BUTTON", "MultiBarBottomLeft" },
  { "DESKTOP_BAR_3", 5, "MultiBarBottomRightButton", "MULTIACTIONBAR2BUTTON", "MultiBarBottomRight" },
  { "DESKTOP_BAR_4", 3, "MultiBarRightButton", "MULTIACTIONBAR3BUTTON", "MultiBarRight" },
  { "DESKTOP_BAR_5", 4, "MultiBarLeftButton", "MULTIACTIONBAR4BUTTON", "MultiBarLeft" },
  { "DESKTOP_BAR_6", 13, "MultiBar5Button", "MULTIACTIONBAR5BUTTON", "MultiBar5" },
  { "DESKTOP_BAR_7", 14, "MultiBar6Button", "MULTIACTIONBAR6BUTTON", "MultiBar6" },
  { "DESKTOP_BAR_8", 15, "MultiBar7Button", "MULTIACTIONBAR7BUTTON", "MultiBar7" },
}
local RULES = {
  { "shift", "Shift", "[mod:shift]", "SHIFT-" },
  { "ctrl", "Ctrl", "[mod:ctrl]", "CTRL-" },
  { "alt", "Alt", "[mod:alt]", "ALT-" },
  { "hoverFriend", "DESKTOP_RULE_HOVER_ALLY", "[@mouseover,help,nodead]" },
  { "hoverEnemy", "DESKTOP_RULE_HOVER_ENEMY", "[@mouseover,harm,nodead]" },
  { "friend", "DESKTOP_RULE_TARGET_ALLY", "[@target,help,nodead]" },
  { "enemy", "DESKTOP_RULE_TARGET_ENEMY", "[@target,harm,nodead]" },
}
local SPECIAL_ACTIONS = "[vehicleui][overridebar][possessbar][shapeshift][petbattle] "
local controller, ready, pending, available, editing, bindingSignature
local pagers = {}

local SET_BINDINGS = [[
  self:ClearBindings()
  if self:GetAttribute("state-mode") == "special" then return end
  for i = 1, self:GetAttribute("bind-count") or 0 do
    self:SetBindingClick(false, self:GetAttribute("key" .. i), self:GetAttribute("button" .. i), "LeftButton")
  end
]]

-- Clearing a local override lets the button inherit Blizzard's current page.
local SET_PAGE = [[
  local page = tonumber(newstate)
  for i = 1, 12 do
    local button = self:GetFrameRef("button" .. i)
    if button then
      button:SetAttribute("actionpage", page or self:GetAttribute("original-page" .. i))
    end
  end
]]

local function Config(index)
  local bars = ns.db.desktopBars.bars
  local c = bars[index]
  if type(c) ~= "table" then c = {}; bars[index] = c end
  if type(c.rules) ~= "table" then c.rules = {} end
  return c
end

function ns.DesktopBarOptions(index)
  return Config(index), BARS, RULES
end

local function PageCondition(c)
  local clauses = {}
  for _, rule in ipairs(RULES) do
    local source = BARS[tonumber(c.rules[rule[1]]) or 0]
    if source then clauses[#clauses + 1] = rule[3] .. " " .. source[2] end
  end
  if #clauses == 0 then return end
  return SPECIAL_ACTIONS .. "native; " .. table.concat(clauses, "; ") .. "; native"
end

local function CanManageDesktop()
  local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
  -- no closure: the ticker below asks 8 times a second (H11)
  local ok, gamepad = pcall(InputUtil and InputUtil.IsGamepadUIEnabled)
  return not (ok and gamepad) and not (loaded and loaded("EllesmereUIActionBars")) and true or false
end

function ns.GetDesktopActionBar(index)
  local info = BARS[index]
  if info and CanManageDesktop() then return _G[info[5]] end
end

local function RefreshBindings(enabled)
  local modified = {}
  if enabled then
    for index, bar in ipairs(BARS) do
      local rules = Config(index).rules
      for _, rule in ipairs(RULES) do
        if rule[4] and BARS[tonumber(rules[rule[1]]) or 0] then
          for i = 1, 12 do
            local button = _G[bar[3] .. i]
            if button then
              for _, key in ipairs({ GetBindingKey(bar[4] .. i) }) do
                if not key:match("^PAD") and not key:find("-", 1, true) then
                  local binding = rule[4] .. key
                  local command = GetBindingAction(binding)
                  if not command or command == "" or command:match("^ACTIONPAGE%d+$") then
                    modified[binding] = button:GetName()
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  local keys, signature = {}, {}
  for key in pairs(modified) do keys[#keys + 1] = key end
  table.sort(keys)
  for i, key in ipairs(keys) do signature[i] = key .. "=" .. modified[key] end
  local bindings = table.concat(signature, ";")
  if bindings == bindingSignature then return end
  bindingSignature = bindings
  for i, key in ipairs(keys) do
    controller:SetAttribute("key" .. i, key)
    controller:SetAttribute("button" .. i, modified[key])
  end
  controller:SetAttribute("bind-count", #keys)
  controller:Execute([[ self:RunAttribute("apply-bindings") ]])
end

local function ApplyPaging(index, condition)
  local pager = pagers[index]
  if not pager and not condition then return end
  if not pager then
    pager = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
    pager:SetAttribute("_onstate-page", SET_PAGE)
    pager.buttons = {}
    pagers[index] = pager
  end
  for i = 1, 12 do
    local button = _G[BARS[index][3] .. i]
    if button and not pager.buttons[i] then
      pager.buttons[i] = button
      pager:SetFrameRef("button" .. i, button)
      pager:SetAttribute("original-page" .. i, button:GetAttribute("actionpage"))
      local page = tonumber(pager:GetAttribute("state-page"))
      if page then button:SetAttribute("actionpage", page) end
    end
  end
  if condition == pager.condition then return end
  UnregisterStateDriver(pager, "page")
  if condition then
    RegisterStateDriver(pager, "page", condition)
  else
    pager:SetAttribute("state-page", "native")
  end
  pager.condition = condition
end

local function ApplyRules()
  pending = nil
  available = CanManageDesktop()
  local enabled = available and not editing
  for index in ipairs(BARS) do
    ApplyPaging(index, enabled and PageCondition(Config(index)) or nil)
  end
  RefreshBindings(enabled)
end

function ns.ApplyDesktopBars()
  if InCombatLockdown() then pending = true; return end
  if not ready then return end
  local ok, err = pcall(ApplyRules)
  if ok then return end
  ready = nil
  controller:SetAttribute("bind-count", 0)
  controller:Execute([[ self:RunAttribute("apply-bindings") ]])
  for index in pairs(pagers) do pcall(ApplyPaging, index) end
  ns.Print(ns.OptionsText("MSG_DESKTOP_RULES_FAILED"):format(tostring(err)))
end

local function RefreshEditMode()
  local active = ns.IsLayoutEditing()
  if active == editing then return end
  editing = active
  if active and not ns.db.locked then ns.SetLocked(true) end
  ns.RefreshLayoutHandles()
  ns.ApplyDesktopBars()
end

function ns.InitDesktopBars()
  if not (RegisterStateDriver and UnregisterStateDriver) then return end
  controller = CreateFrame("Frame", "HexHUDDesktopBindings", UIParent, "SecureHandlerStateTemplate")
  controller:Hide()
  controller:SetAttribute("apply-bindings", SET_BINDINGS)
  controller:SetAttribute("_onstate-mode", [[ self:RunAttribute("apply-bindings") ]])
  RegisterStateDriver(controller, "mode", SPECIAL_ACTIONS .. "special; normal")
  ready = true
  editing = ns.IsLayoutEditing()
  ns.RefreshLayoutHandles()
  ns.ApplyDesktopBars()
  if EventRegistry and EventRegistry.RegisterCallback then
    local function OnEditModeChanged() C_Timer.After(0, RefreshEditMode) end
    EventRegistry:RegisterCallback("EditMode.Enter", OnEditModeChanged, controller)
    EventRegistry:RegisterCallback("EditMode.Exit", OnEditModeChanged, controller)
  end
  ns.On("PLAYER_REGEN_DISABLED", RefreshEditMode)
  ns.On("PLAYER_REGEN_ENABLED", function() if pending then ns.ApplyDesktopBars() end end)
  ns.On("UPDATE_BINDINGS", ns.ApplyDesktopBars)
  ns.On("PLAYER_ENTERING_WORLD", ns.ApplyDesktopBars)
  ns.On("ADDON_LOADED", function(_, addon)
    if addon == "EllesmereUIActionBars" then ns.ApplyDesktopBars() end
  end)
  -- Edit Mode and the interface style (keyboard or gamepad), read again 8 times a second: through ns.Guard
  -- (Core.lua), an error stops it instead of repeating; the rules then stay as they are (H11)
  C_Timer.NewTicker(0.12, ns.Guard("keyboard bar rules", function()
    RefreshEditMode()
    if ready and CanManageDesktop() ~= available then ns.ApplyDesktopBars() end
  end))
end
