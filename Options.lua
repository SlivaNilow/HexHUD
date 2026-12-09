local _, ns = ...
local T = ns.Translate

local modules = {
  { "Player and target frames", "units", "units" },
  { "Target of target", "targetTarget", "tot" },
  { "Pet portrait", "pet", "pet" },
  { "Combo points", "comboPoints", "combo" },
  { "Target cast bar", "targetCast", "tcast" },
  { "Target auras", "targetAuras", "auras" },
  { "Target info", "targetInfo", "info" },
  { "Hexagonal player auras", "skinBuffs", "buffskin" },
  { "Minimap XP ring", "xpRing", "xp" },
  { "Clock", "clock", "clock" },
  { "Coordinates", "coords", "coords" },
  { "Mail, calendar and tracking", "mapIcons", "mapicons" },
  { "Player cast bar", "castBar", "castbar" },
  { "Consumables strip", "consumables", "consumables" },
  { "Addon icon tray", "mapButtonTray", "mapbuttontray" },
  { "Vertical consumables strip", "consumVertical", "consumvertical" },
  { "Hexagonal standard action bars", "skinBars", "barskin" },
  { "HexHUD party frames", "partyFrames", "party" },
  { "Minimap position", "minimapPlacement", "minimap" },
}

local fadeParts = {
  { "Buttons", "buttons" }, { "Portraits", "units" }, { "Minimap", "minimap" },
  { "Consumables", "consumables" }, { "Chat", "chat" }, { "Quests", "quests" },
  { "Minimap buttons", "mapbuttons" },
}

local fadeConditions = {
  { "Always", "always" }, { "On mouseover", "hover" }, { "When targeting", "target" },
  { "While casting", "casting" }, { "On new chat messages", "messages" },
  { "In combat", "combat" }, { "Out of combat", "outofcombat" }, { "In a party", "party" }, { "In a raid", "raid" },
}

local panel, reload, reset, status
local loadedModules = {}
local refreshers = {}
local refreshing, confirmReset
local fadeKey = "buttons"

local function Text(parent, value, style)
  local label = parent:CreateFontString(nil, "OVERLAY", style or "GameFontHighlight")
  label:SetText(value)
  return label
end

local function Button(parent, value, width)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, 24)
  button:SetText(value)
  return button
end

local function Command(command, value)
  if value ~= nil then command = command .. " " .. tostring(value) end
  ns.RunConfigCommand(command, true)
end

local function UpdateFooter()
  local changed = ns.IsLanguageChangePending()
  for _, module in ipairs(modules) do
    local key = module[2]
    if ns.db[key] ~= loadedModules[key] then
      changed = true
      break
    end
  end
  local inCombat = InCombatLockdown()
  reload:SetEnabled(changed and not inCombat)
  reset:SetEnabled(not inCombat)
  reset:SetText(confirmReset and T("Confirm reset") or T("Reset settings"))
  if confirmReset then
    status:SetText(T("Click again to restore the default settings."))
  elseif changed then
    status:SetText(inCombat and T("You can reload the UI after combat.") or T("Reload the UI to apply your changes."))
  else
    status:SetText("")
  end
end

function ns.RefreshOptions()
  if not panel or not panel:IsShown() then return end
  refreshing = true
  for _, refresh in ipairs(refreshers) do refresh() end
  refreshing = false
  UpdateFooter()
end

local function Check(parent, x, y, name, read, write, available)
  local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  check:SetSize(26, 26)
  check:SetPoint("TOPLEFT", x, y)
  check:SetHitRectInsets(0, -201, 0, 0)
  local label = Text(check, name)
  label:SetPoint("LEFT", check, "RIGHT", 4, 0)
  check:SetScript("OnClick", function(self)
    confirmReset = nil
    write(self:GetChecked() and true or false)
    ns.RefreshOptions()
  end)
  refreshers[#refreshers + 1] = function()
    local enabled = not available or available()
    check:SetShown(enabled)
    if enabled then check:SetChecked(read()) end
  end
end

local function Toggle(parent, x, y, name, key, command, group, inverted)
  Check(parent, x, y, name, function()
    local db = group and ns.db[group] or ns.db
    if inverted then return not db[key] end
    return db[key]
  end, function(checked)
    Command(command, checked and "on" or "off")
  end)
end

local function Slider(parent, x, y, name, min, max, step, format, read, write)
  local label = Text(parent, name)
  label:SetPoint("TOPLEFT", x, y)
  local value = Text(parent, "", "GameFontNormal")
  value:SetPoint("RIGHT", label, "LEFT", 220, 0)
  local slider = CreateFrame("Slider", nil, parent, "BackdropTemplate")
  slider:SetPoint("TOPLEFT", x, y - 18)
  slider:SetSize(220, 16)
  slider:SetOrientation("HORIZONTAL")
  slider:EnableMouse(true)
  slider:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", insets = { left = 0, right = 0, top = 6, bottom = 6 } })
  slider:SetBackdropColor(0.34, 0.36, 0.42, 1)
  local thumb = slider:CreateTexture(nil, "ARTWORK")
  thumb:SetTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  thumb:SetSize(22, 22)
  slider:SetThumbTexture(thumb)
  slider:SetMinMaxValues(min, max)
  slider:SetValueStep(step)
  if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
  slider:SetScript("OnValueChanged", function(_, amount)
    value:SetFormattedText(format, amount)
    if not refreshing then
      confirmReset = nil
      write(amount)
      UpdateFooter()
    end
  end)
  refreshers[#refreshers + 1] = function()
    local amount = read()
    slider:SetValue(amount)
    value:SetFormattedText(format, amount)
  end
end

local function CycleButton(parent, width, key, command, choices)
  local button = Button(parent, "", width)
  local function Current()
    for i, choice in ipairs(choices) do
      if ns.db[key] == choice[1] then return i end
    end
    return 1
  end
  button:SetScript("OnClick", function()
    confirmReset = nil
    Command(command, choices[Current() % #choices + 1][1])
    ns.RefreshOptions()
  end)
  refreshers[#refreshers + 1] = function()
    button:SetText(choices[Current()][2] .. "   ›")
  end
  return button
end

local function Cycle(parent, x, y, name, key, command, choices)
  local label = Text(parent, name)
  label:SetPoint("TOPLEFT", x, y)
  local button = CycleButton(parent, 220, key, command, choices)
  button:SetPoint("TOPLEFT", x, y - 18)
end

local function BuildGeneral(page)
  local right = 266
  local function Number(x, y, name, key, command, min, max, step, format)
    Slider(page, x, y, name, min, max, step, format, function() return ns.db[key] end,
      function(value) Command(command, value) end)
  end
  Number(0, -6, T("HUD scale"), "scale", "scale", 0.5, 2, 0.05, "%.2f")
  Number(right, -6, T("Target info scale"), "targetInfoScale", "infoscale", 0.6, 2, 0.05, "%.2f")
  Cycle(page, 0, -55, T("Controller type"), "glyphs", "glyphs",
    { { "auto", T("Auto") }, { "xbox", "Xbox" }, { "ps", "PlayStation" } })
  Cycle(page, right, -55, T("Controller button icons"), "glyphStyle", "icons",
    { { "color", T("Color") }, { "mono", T("Monochrome") }, { "small", T("Small") }, { "off", T("Off") } })

  Check(page, 0, -106, T("Unlock HUD to move it"), function() return not ns.db.locked end,
    function(checked)
      Command(checked and "unlock" or "lock")
      if checked then panel:Hide() end
    end)
  Toggle(page, 0, -133, T("Chat background"), "hideChatBg", "chatbg", nil, true)
  Toggle(page, 0, -160, T("Bandages in consumables strip"), "consumBandages", "bandages")
  Toggle(page, 0, -187, T("Scrolls in consumables strip"), "consumScrolls", "scrolls")
  Check(page, 0, -214, T("Auto-sell junk"), function() return ns.db.autoSellJunk end,
    function(checked) ns.db.autoSellJunk = checked end)
  Cycle(page, 0, -244, T("Minimap position"), "minimapPlacement", "minimap",
    { { "center", T("HUD center") }, { "corner", T("Top-right corner") } })
  Cycle(page, 0, -291, T("Player and target frame position"), "unitPlacement", "unitposition",
    { { "top", T("Top") }, { "middle", T("Middle") }, { "bottom", T("Bottom") } })
  Toggle(page, right, -321, T("Select opens the world map"), "selectMap", "selectmap")
  Check(page, right, -372, T("Target-based button engine (beta)"), function() return type(ns.db.engine) == "table" and ns.db.engine.enabled end,
    function(checked) Command("engine", checked and "on" or "off") end)

  Toggle(page, right, -106, T("Hide default gamepad bar"), "gamepadBar", "gamepadbar", "hide")
  Toggle(page, right, -133, T("Hide default unit frames"), "unitFrames", "frames", "hide")
  Toggle(page, right, -160, T("Hide default cast bar"), "castBar", "gamecast", "hide")
  Toggle(page, right, -187, T("Hide default XP bar"), "xpBar", "xpbar", "hide")
  Toggle(page, right, -214, T("Nameplates for other pets"), "hideOtherPets", "otherpets", nil, true)
  Toggle(page, right, -241, T("Narrow your pet's nameplate"), "petPlate", "petplate")
  Number(right, -274, T("Pet nameplate width"), "petPlateWidth", "petwidth", 20, 200, 1, "%.0f")
end

local function BuildModules(page)
  local info = Text(page, T("Reload the UI to apply changes on this tab."))
  info:SetPoint("TOPLEFT", 0, -6)
  for i, module in ipairs(modules) do
    local x = i <= 9 and 0 or 266
    local y = -35 - ((i - 1) % 9) * 30
    if module[2] ~= "minimapPlacement" then
      Toggle(page, x, y, T(module[1]), module[2], module[3])
    end
  end
end

local function BuildHoldButton(parent, partNames)
  local label = Text(parent, "")
  label:SetPoint("LEFT", parent, "TOPLEFT", 0, -288)
  local picker = Button(parent, "", 220)
  picker:SetPoint("TOPLEFT", 266, -276)

  local menu = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  menu:SetPoint("BOTTOMRIGHT", picker, "TOPRIGHT", 0, 3)
  menu:SetSize(486, 156)
  menu:SetFrameLevel(parent:GetFrameLevel() + 10)
  menu:EnableMouse(true)
  menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  menu:SetBackdropColor(0.06, 0.07, 0.10, 1)
  menu:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  menu:Hide()
  picker:SetScript("OnClick", function() menu:SetShown(not menu:IsShown()) end)
  parent:HookScript("OnHide", function() menu:Hide() end)

  local function AddChoice(index, key, name)
    local button = Button(menu, name, 154)
    local slot = index - 1
    button:SetPoint("TOPLEFT", 6 + (slot % 3) * 160, -6 - math.floor(slot / 3) * 24)
    button:SetScript("OnClick", function()
      local cfg = ns.db.fadeCfg[fadeKey]
      cfg.holdButton = key
      cfg.lb, cfg.select = false, false
      confirmReset = nil
      ns.RefreshOptions()
      ns.UpdateFade()
    end)
  end
  AddChoice(1, nil, T("Unassigned"))
  for i, choice in ipairs(ns.FADE_BUTTONS) do AddChoice(i + 1, choice[1], T(choice[2])) end
  refreshers[#refreshers + 1] = function()
    menu:Hide()
    local cfg = ns.db.fadeCfg[fadeKey]
    local buttons = {}
    if ns.FADE_BUTTON_NAMES[cfg.holdButton] then buttons[#buttons + 1] = T(ns.FADE_BUTTON_NAMES[cfg.holdButton]) end
    if cfg.lb and cfg.holdButton ~= "PADLSHOULDER" then buttons[#buttons + 1] = "LB / L1" end
    if cfg.select and cfg.holdButton ~= "PADBACK" then buttons[#buttons + 1] = "Select" end
    label:SetText(T("Show button · %s"):format(partNames[fadeKey]))
    picker:SetText(#buttons > 0 and table.concat(buttons, T(" or ")) or T("Unassigned"))
  end
end

local function BuildVisibility(page)
  local partNames = {}
  refreshers[#refreshers + 1] = function()
    local savedPart = ns.db.visibilityPart
    fadeKey = partNames[savedPart] and savedPart or fadeParts[1][2]
  end
  for i, part in ipairs(fadeParts) do
    local key = part[2]
    partNames[key] = T(part[1])
    local mapButtons = key == "mapbuttons"
    local button = Button(page, partNames[key], mapButtons and 145 or 82)
    if mapButtons then
      button:SetPoint("TOPLEFT", 0, -36)
    else
      button:SetPoint("TOPLEFT", (i - 1) * 86, -6)
    end
    button:SetScript("OnClick", function()
      confirmReset = nil
      ns.db.visibilityPart = key
      ns.RefreshOptions()
    end)
    refreshers[#refreshers + 1] = function() button:SetEnabled(key ~= fadeKey) end
  end
  Check(page, 160, -35, T("Match minimap opacity"), function() return ns.db.fadeCfg.mapbuttons.followMinimap end,
    function(checked)
      ns.db.fadeCfg.mapbuttons.followMinimap = checked
      ns.UpdateFade()
    end, function() return fadeKey == "mapbuttons" end)

  local controls = CreateFrame("Frame", nil, page)
  controls:SetAllPoints()
  refreshers[#refreshers + 1] = function()
    controls:SetShown(fadeKey ~= "mapbuttons" or not ns.db.fadeCfg.mapbuttons.followMinimap)
  end
  local title = Text(controls, T("Show when any selected condition is met"), "GameFontNormal")
  title:SetPoint("TOPLEFT", 0, -76)
  for i, condition in ipairs(fadeConditions) do
    local key = condition[2]
    local x = i <= 5 and 0 or 266
    local y = -94 - ((i - 1) % 5) * 27
    Check(controls, x, y, T(condition[1]), function() return ns.db.fadeCfg[fadeKey][key] end, function(checked)
      ns.db.fadeCfg[fadeKey][key] = checked
      ns.UpdateFade()
    end, function() return key ~= "messages" or fadeKey == "chat" end)
  end
  Slider(controls, 0, -235, T("Opacity while hidden"), 0, 1, 0.05, "%.2f",
    function() return ns.db.fadeCfg[fadeKey].faded end, function(value)
      ns.db.fadeCfg[fadeKey].faded = value
      ns.UpdateFade()
    end)
  Slider(controls, 266, -235, T("Hide delay (sec.)"), 0, 60, 1, "%.0f",
    function() return ns.db.fadeCfg[fadeKey].delay end, function(value)
      ns.db.fadeCfg[fadeKey].delay = value
      ns.UpdateFade()
    end)
  BuildHoldButton(controls, partNames)
end

local function CreateOptions()
  panel = CreateFrame("Frame", "HexHUDOptions", UIParent, "BackdropTemplate")
  panel:Hide()
  panel:SetSize(556, 540)
  panel:SetPoint("CENTER")
  panel:SetFrameStrata("FULLSCREEN_DIALOG") -- above the game menu it can be opened from
  panel:SetClampedToScreen(true)
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  panel:SetBackdropColor(0.06, 0.07, 0.10, 0.98)
  panel:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  tinsert(UISpecialFrames, panel:GetName())

  local header = CreateFrame("Frame", nil, panel)
  header:SetPoint("TOPLEFT", 0, 0)
  header:SetPoint("TOPRIGHT", -40, 0)
  header:SetHeight(42)
  header:EnableMouse(true)
  header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart", function() panel:StartMoving() end)
  header:SetScript("OnDragStop", function() panel:StopMovingOrSizing() end)
  local title = Text(header, "HexHUD", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 18, -16)
  local languageLabel = Text(header, T("Language"))
  languageLabel:SetPoint("LEFT", title, "RIGHT", 16, 0)
  local languageButton = CycleButton(header, 152, "language", "language",
    { { "auto", T("Auto (game language)") }, { "en", "English" }, { "ru", "Русский" } })
  languageButton:SetPoint("LEFT", languageLabel, "RIGHT", 6, 0)

  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -3, -3)
  close:SetScript("OnClick", function() panel:Hide() end)

  -- window size (db.optionsScale), applied when the slider is let go (the window would slide away under the
  -- mouse while dragging); above the header strip like the binds button
  local function Scale() return math.min(2, math.max(0.8, tonumber(ns.db.optionsScale) or 1)) end
  panel:SetScale(Scale())
  local slider = CreateFrame("Slider", nil, panel, "BackdropTemplate")
  slider:SetOrientation("HORIZONTAL")
  slider:SetSize(90, 10)
  slider:SetPoint("TOPRIGHT", -44, -20)
  slider:SetFrameLevel(header:GetFrameLevel() + 5)
  slider:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  slider:SetBackdropColor(0.10, 0.11, 0.14, 1)
  slider:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  local thumb = slider:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(1, 0.77, 0.3, 1)
  thumb:SetSize(8, 16)
  slider:SetThumbTexture(thumb)
  slider:SetMinMaxValues(0.8, 2)
  slider:SetValueStep(0.05)
  slider:SetObeyStepOnDrag(true)
  local scaleLabel = Text(panel, "")
  scaleLabel:SetPoint("RIGHT", slider, "LEFT", -8, 0)
  local function ShowScale(v) scaleLabel:SetText(T("Scale %d%%"):format(math.floor(v * 100 + 0.5))) end
  slider:SetValue(Scale())
  ShowScale(Scale())
  slider:SetScript("OnValueChanged", function(_, v) ShowScale(v) end)
  slider:SetScript("OnMouseUp", function(self)
    local v = math.floor(self:GetValue() * 20 + 0.5) / 20
    ns.db.optionsScale = v
    panel:SetScale(v)
  end)

  local tabs, pages = {}, {}
  local selected = 1
  local function Select(index)
    selected = index
    confirmReset = nil
    -- the binds tab needs room for the spell list and eight buttons a row
    if index == 4 then panel:SetSize(740, 660) else panel:SetSize(556, 540) end
    for i, page in ipairs(pages) do
      page:SetShown(i == index)
      tabs[i]:SetEnabled(i ~= index)
    end
    ns.RefreshOptions()
  end
  for i, entry in ipairs({
    { T("General"), BuildGeneral }, { T("Modules"), BuildModules }, { T("Visibility"), BuildVisibility },
    { T("Binds"), function(page) if ns.BuildBindsPage then ns.BuildBindsPage(page) end end },
  }) do
    local index = i
    local page = CreateFrame("Frame", nil, panel)
    page:SetPoint("TOPLEFT", 20, -78)
    page:SetPoint("BOTTOMRIGHT", -20, 50)
    entry[2](page)
    pages[i] = page
    local tab = Button(panel, entry[1], 125)
    tab:SetPoint("TOPLEFT", 18 + (i - 1) * 130, -44)
    tab:SetScript("OnClick", function(self)
      if self.locked then
        if status then status:SetText(T("Enable the button engine on the General tab to use Binds.")) end
        return
      end
      Select(index)
    end)
    tabs[i] = tab
  end

  -- gamepad: D-pad / A / B, LB / RB for the tabs (Nav.lua)
  -- LB / RB: the next shown tab (the binds tab is there only with the button engine on)
  panel.navTab = function(delta)
    local index = selected
    for _ = 1, #pages do
      index = (index - 1 + delta) % #pages + 1
      if not tabs[index].locked then break end
    end
    Select(index)
  end
  -- the binds tab is active only while the button engine is on (the general tab's checkbox); greyed otherwise
  refreshers[#refreshers + 1] = function()
    local on = type(ns.db.engine) == "table" and ns.db.engine.enabled and true or false
    tabs[4].locked = not on
    tabs[4]:SetAlpha(on and 1 or 0.4)
    if not on and selected == 4 then Select(1) end
  end
  panel.navMenu = function() return ns.BindsMenu and ns.BindsMenu() end
  ns.ShowOptionsTab = function(index)
    if not panel:IsShown() then panel:Show() end
    Select(index)
  end

  status = Text(panel, "", "GameFontNormalSmall")
  status:SetPoint("BOTTOMLEFT", 20, 43)
  reset = Button(panel, T("Reset settings"), 180)
  reset:SetPoint("BOTTOMLEFT", 18, 12)
  reset:SetScript("OnClick", function()
    if InCombatLockdown() then return end
    if confirmReset then
      confirmReset = nil
      Command("reset")
      ns.RefreshOptions()
    else
      confirmReset = true
      UpdateFooter()
    end
  end)
  reload = Button(panel, T("Reload UI"), 192)
  reload:SetPoint("BOTTOMRIGHT", -18, 12)
  reload:SetScript("OnClick", function()
    if not InCombatLockdown() then ReloadUI() end
  end)
  panel:SetScript("OnShow", ns.RefreshOptions)
  panel:SetScript("OnHide", function()
    panel:StopMovingOrSizing()
    confirmReset = nil
  end)
  -- after the window's own show / hide scripts, which would replace its hooks (Nav.lua)
  if ns.NavAttach then ns.NavAttach(panel) end
  Select(1)
end

function ns.ToggleOptions()
  if not panel then CreateOptions() end
  panel:SetShown(not panel:IsShown())
end

-- /hexhud binds: the settings window on its Binds tab
function ns.ToggleBinds()
  if not panel then CreateOptions() end
  ns.ShowOptionsTab(4)
end

-- A HexHUD button in the game menu (Esc / Start), under EllesmereUI's buttons when they are there, the way
-- EllesmereUI adds its own: a child of GameMenuFrame placed by a post-hook on its Layout, the buttons after it
-- moved down. It opens the settings on top of the menu; the menu is not closed from addon code (closing a
-- Blizzard panel from an addon taints the Gamepad UI's binding stack): B closes the settings, B again the menu.
local function AddGameMenuButton()
  local gm = _G.GameMenuFrame
  if not (gm and gm.buttonPool and gm.Layout) then return end
  local btn = CreateFrame("Button", "HexHUD_GameMenuButton", gm, "MainMenuFrameButtonTemplate")
  btn:SetSize(200, 35)
  btn:SetText("|cffffc54dHex|r|cffffffffHUD|r")
  btn:SetScript("OnClick", function()
    if InCombatLockdown() then return end
    ns.ToggleOptions()
  end)
  local baseHeight
  hooksecurefunc(gm, "Layout", function()
    if InCombatLockdown() then btn:Hide() return end
    -- the shop (or options) button: Blizzard's buttons after it move down
    local shop
    for menuBtn in gm.buttonPool:EnumerateActive() do
      local text = menuBtn:GetText()
      if text == BLIZZARD_STORE then shop = menuBtn break elseif text == GAMEMENU_OPTIONS then shop = menuBtn end
    end
    if not shop then btn:Hide() return end
    local above = shop
    for _, name in ipairs({ "EllesmereUI_UnlockMenuButton", "EllesmereUI_GameMenuButton" }) do
      local b = _G[name]
      if b and b:IsShown() then above = b break end
    end
    local w, h = shop:GetWidth(), shop:GetHeight()
    if w and w > 0 then btn:SetSize(w, h or 35) end
    btn:ClearAllPoints()
    btn:SetPoint("TOP", above, "BOTTOM", 0, above == shop and -12 or -4)
    btn:Show()
    local shopIndex = shop.layoutIndex
    if shopIndex then
      for menuBtn in gm.buttonPool:EnumerateActive() do
        local idx = menuBtn.layoutIndex
        if idx and idx > shopIndex then
          local p, rel, rp, x, y = menuBtn:GetPoint(1)
          if p then
            menuBtn:ClearAllPoints()
            menuBtn:SetPoint(p, rel, rp, x, (y or 0) - 40)
          end
        end
      end
    end
    -- EllesmereUI sets the height again on every layout; without it, keep our own base
    if _G.EllesmereUI_GameMenuButton then
      gm:SetHeight(gm:GetHeight() + 40)
    else
      baseHeight = baseHeight or gm:GetHeight()
      gm:SetHeight(baseHeight + 40)
    end
  end)
end

function ns.InitOptions()
  for _, module in ipairs(modules) do
    local key = module[2]
    loadedModules[key] = ns.db[key]
  end
  for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    ns.On(event, function()
      if panel and panel:IsShown() then UpdateFooter() end
    end)
  end
  pcall(AddGameMenuButton)

  local map = _G.HexHUDMap
  if not (map or Minimap) then return end
  local button = CreateFrame("Button", "HexHUDMinimapButton", map and ns.root or UIParent)
  local controls = ns.L.mapControls
  local size = controls.size
  button:SetSize(size, size)
  button:EnableMouse(true)
  button:SetFrameStrata("HIGH")
  if map then
    button:SetPoint("CENTER", map, "CENTER", ns.L.mapR * controls.x, ns.L.mapR * controls.y)
  else
    button:SetPoint("CENTER", Minimap, "TOPLEFT", 12, -12)
  end
  ns.Tex(button, "BACKGROUND", "hex", size, size, 0.06, 0.07, 0.10, 1)
  ns.Tex(button, "OVERLAY", ns.HexBorder(size), size, size, 1, 0.77, 0.3)
  ns.Tex(button, "HIGHLIGHT", "hex", size, size, 1, 0.77, 0.3, 0.18, "ADD")
  ns.FadeRegister("mapbuttons", button)
  local letter = Text(button, "H", "GameFontNormal")
  letter:SetPoint("CENTER")
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnClick", function(_, mouseButton)
    if mouseButton == "RightButton" then
      if InCombatLockdown() then
        ns.Print(T("You can reload the UI after combat."))
      else
        ReloadUI()
      end
    else
      ns.ToggleOptions()
    end
  end)
  button:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(T("HexHUD settings"))
    GameTooltip:AddLine(T("Left-click to open settings"), 0.85, 0.88, 0.95)
    GameTooltip:AddLine(T("Right-click to reload the UI"), 0.85, 0.88, 0.95)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)
end
