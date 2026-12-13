local _, ns = ...
local T = ns.OptionsText

local modules = {
  units = { "OPT_UNITS", "units" },
  pet = { "OPT_PET", "pet" },
  partyFrames = { "OPT_PARTY", "party" },
  comboPoints = { "OPT_COMBO_POINTS", "combo" },
  castBar = { "OPT_CAST_BAR", "castbar" },
  targetCast = { "OPT_TARGET_CAST", "tcast" },
  targetAuras = { "OPT_TARGET_AURAS", "auras" },
  skinBuffs = { "OPT_BUFF_SKIN", "buffskin" },
  xpRing = { "OPT_XP_RING", "xp" },
  mapButtonTray = { "OPT_MAP_BUTTON_TRAY", "mapbuttontray" },
  skinBars = { "OPT_BAR_SKIN", "barskin" },
}
if ns.isRetail then modules.coords = { "OPT_COORDS", "coords" } end

local GAMEPAD_SETTINGS_TAB, BINDS_TAB, DESKTOP_TAB, GLOW_TAB = 3, 4, 5, 6

local fadeParts = {
  { "FADE_PART_PORTRAITS", "units" }, { "FADE_PART_MINIMAP", "minimap" },
  { "FADE_PART_CHAT", "chat" }, { "FADE_PART_QUESTS", "quests" },
  { "FADE_PART_BARS", "actionbars" },
  { "FADE_PART_BUFFS", "buffs" }, { "FADE_PART_TRACKER", "cooldowns" },
}

local fadeConditions = {
  { "FADE_ALWAYS", "always" }, { "FADE_HOVER", "hover" }, { "FADE_TARGET", "target" },
  { "FADE_CASTING", "casting" }, { "FADE_MESSAGES", "messages" },
  { "FADE_COMBAT", "combat" }, { "FADE_OUT_OF_COMBAT", "outofcombat" }, { "FADE_PARTY", "party" },
  { "FADE_RAID", "raid" },
}

local panel, reload, status, profileDeletePrompt, holdButtonMenu
local loadedModules = {}
local refreshers = {}
local refreshing
local fadeKey = "units"

local function Text(parent, value, style)
  local label = parent:CreateFontString(nil, "OVERLAY", style or "GameFontHighlight")
  label:SetText(T(value))
  return label
end

local function Button(parent, value, width)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, 24)
  button:SetText(T(value))
  return button
end

local function Command(command, value)
  if value ~= nil then command = command .. " " .. tostring(value) end
  ns.RunConfigCommand(command, true)
end

local function UpdateFooter()
  local languageChanged = ns.ResolveOptionsLanguage(ns.db.optionsLanguage) ~= ns.OptionsLanguage()
  local changed = languageChanged
  for key in pairs(modules) do
    if ns.db[key] ~= loadedModules[key] then
      changed = true
      break
    end
  end
  local inCombat = InCombatLockdown()
  reload:SetEnabled(changed and not inCombat)
  if changed then
    if inCombat then
      status:SetText(T("OPT_RELOAD_AFTER_COMBAT"))
    else
      status:SetText(T(languageChanged and "OPT_RELOAD_LANGUAGE"
        or "OPT_RELOAD_TO_APPLY"))
    end
  else
    status:SetText("")
  end
end

function ns.RefreshOptions()
  if not panel or not panel:IsShown() then return end
  refreshing = true
  -- each refresher on its own: one that fails reports its error, the others and the footer still update
  for _, refresh in ipairs(refreshers) do xpcall(refresh, geterrorhandler()) end
  refreshing = false
  UpdateFooter()
end

-- available (optional): false hides the control; usable (optional, Check and Slider): false shows it greyed out,
-- without input (Nav.lua skips it too)
local function Check(parent, x, y, name, read, write, available, usable)
  local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  check:SetSize(26, 26)
  check:SetPoint("TOPLEFT", x, y)
  check:SetHitRectInsets(0, -201, 0, 0)
  local label = Text(check, name)
  label:SetPoint("LEFT", check, "RIGHT", 4, 0)
  check:SetScript("OnClick", function(self)
    write(self:GetChecked() and true or false)
    ns.RefreshOptions()
  end)
  refreshers[#refreshers + 1] = function()
    local enabled = not available or available()
    check:SetShown(enabled)
    if enabled then check:SetChecked(read()) end
    if usable then
      local on = usable() and true or false
      check:SetEnabled(on)
      label:SetAlpha(on and 1 or 0.5)
    end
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

local function Slider(parent, x, y, name, min, max, step, format, read, write, usable)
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
      write(amount)
      UpdateFooter()
    end
  end)
  refreshers[#refreshers + 1] = function()
    local amount = read()
    slider:SetValue(amount)
    value:SetFormattedText(format, amount)
    if usable then
      local on = usable() and true or false
      slider:SetEnabled(on)
      for _, part in ipairs({ slider, label, value }) do part:SetAlpha(on and 1 or 0.5) end
    end
  end
end

local function Dropdown(parent, x, y, label, choices, read, write)
  Text(parent, label):SetPoint("TOPLEFT", x, y)
  local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  dropdown:SetPoint("TOPLEFT", x, y - 17)
  dropdown:SetWidth(224)
  dropdown:SetupMenu(function(_, description)
    for _, choice in ipairs(choices) do
      description:CreateRadio(T(choice[2]), function(value) return read() == value end, write, choice[1])
    end
  end)
  refreshers[#refreshers + 1] = function()
    if dropdown.GenerateMenu then dropdown:GenerateMenu() end
  end
end

local function BuildDesktop(page)
  local index = 1
  local _, bars, rules = ns.DesktopBarOptions(index)
  local choices, sources = {}, { { 0, "DESKTOP_KEEP_PAGE" } }
  local consumableBars = { { 0, "DESKTOP_CONSUMABLES_OFF" } }
  for i, bar in ipairs(bars) do
    choices[i] = { i, bar[1] }
    sources[#sources + 1] = choices[i]
    consumableBars[#consumableBars + 1] = choices[i]
  end
  local function Config() return ns.DesktopBarOptions(index) end
  local function Apply() ns.ApplyDesktopBars(); ns.RefreshOptions() end
  Dropdown(page, 0, -2, "DESKTOP_BAR", choices, function() return index end,
    function(value) index = value; ns.RefreshOptions() end)
  Check(page, 0, -56, "DESKTOP_GRID", function() return ns.db.desktopBars.grid ~= false end,
    function(value) ns.db.desktopBars.grid = value end)
  Dropdown(page, 0, -84, "DESKTOP_CONSUMABLES_BAR", consumableBars, function() return ns.db.consumableActionBar end,
    function(value)
      ns.db.consumableActionBar = value
      ns.RefreshConsumablePlacement()
    end)

  for i, rule in ipairs(rules) do
    local key, label = rule[1], rule[2]
    Dropdown(page, 288, -2 - (i - 1) * 51, label, sources,
      function() return Config().rules[key] or 0 end,
      function(value) Config().rules[key] = value ~= 0 and value or nil; Apply() end)
  end
end

local function BuildGeneral(page)
  local right = 266
  local function Section(x, y, title)
    Text(page, title, "GameFontNormal"):SetPoint("TOPLEFT", x, y)
  end
  local function ModuleRows(x, y, keys)
    for index, key in ipairs(keys) do
      local module = modules[key]
      Toggle(page, x, y - (index - 1) * 27, module[1], key, module[2])
    end
  end
  local function Number(x, y, name, key, command, min, max, step, format)
    Slider(page, x, y, name, min, max, step, format, function() return ns.db[key] end,
      function(value) Command(command, value) end)
  end
  Section(0, -5, "OPT_SECTION_FRAMES")
  ModuleRows(0, -24, { "units", "pet", "partyFrames" })
  Toggle(page, 0, -105, "OPT_TARGET_INFO", "targetInfo", "info")
  Number(0, -137, "OPT_TARGET_INFO_SCALE", "targetInfoScale", "infoscale", 0.6, 2, 0.05, "%.2f")

  Section(0, -183, "OPT_SECTION_COMBAT")
  ModuleRows(0, -203, { "comboPoints", "castBar", "targetCast", "targetAuras", "skinBuffs" })

  Section(0, -345, "OPT_SECTION_CONSUMABLES")
  Toggle(page, 0, -363, "OPT_BANDAGES", "consumBandages", "bandages")
  Toggle(page, 0, -390, "OPT_SCROLLS", "consumScrolls", "scrolls")
  Check(page, 0, -417, "OPT_SELL_JUNK", function() return ns.db.autoSellJunk end,
    function(checked) ns.db.autoSellJunk = checked end)

  Section(right, -5, "OPT_SECTION_NAMEPLATES")
  Check(page, right, -24, "OPT_PLATE_SKIN", function() return ns.db.plateSkin end,
    function(value) ns.db.plateSkin = value; ns.RefreshPlateSkin() end)
  Check(page, right, -51, "OPT_HIDE_OTHER_PETS",
    function() return ns.db.hideOtherPets end,
    function(checked) Command("otherpets", checked and "off" or "on") end)
  Toggle(page, right, -78, "OPT_PET_PLATE", "petPlate", "petplate")
  Number(right, -112, "OPT_PET_PLATE_WIDTH", "petPlateWidth", "petwidth", 20, 200, 1, "%.0f")

  Section(right, -157, "OPT_SECTION_MINIMAP")
  ModuleRows(right, -177, { "xpRing", "mapButtonTray" })
  if ns.isRetail then
    ModuleRows(right, -231, { "coords" })
  else
    Toggle(page, right, -231, "OPT_SELECT_MAP", "selectMap", "selectmap")
  end

  Section(right, -274, "OPT_SECTION_INTERFACE")
  ModuleRows(right, -294, { "skinBars" })
  Toggle(page, right, -321, "OPT_CHAT_BG", "hideChatBg", "chatbg", nil, true)
  Toggle(page, right, -348, "OPT_HIDE_XP_BAR", "xpBar", "xpbar", "hide")
  Check(page, right, -374, "OPT_COOLDOWN_ICONS", function() return ns.db.skinCooldownIcons end,
    function(value)
      ns.db.skinCooldownIcons = value
      ns.RefreshCooldownSkin()
    end)
  Check(page, right, -401, "OPT_DESKTOP_CHROME", function() return ns.db.styleDesktopChrome end,
    function(value) ns.db.styleDesktopChrome = value; ns.RefreshDesktopChrome() end)
  if ns.PrintAuraCombat then
    Section(right, -432, "OPT_AURA_DIAGNOSTICS")
    Check(page, right, -450, "OPT_AURA_AUTO_REPORT", function() return ns.db.auraAutoReport end,
      function(checked) ns.db.auraAutoReport = checked end)
    local report = Button(page, "OPT_AURA_LAST_REPORT", 205)
    report:SetPoint("TOPLEFT", right, -480)
    report:SetScript("OnClick", function() ns.PrintAuraCombat() end)
  end
end

local function CustomGamepadPanelsEnabled()
  return type(ns.db.engine) == "table" and ns.db.engine.enabled == true
end

local function GamepadEngineToggle(page, y)
  Check(page, 0, y, "BINDS_ENGINE", CustomGamepadPanelsEnabled,
    function(checked) Command("engine", checked and "on" or "off") end)
end

local function BuildBorderPalette(page, y)
  Text(page, "PANEL_BORDER_COLOR"):SetPoint("TOPLEFT", 0, y - 5)
  for i, choice in ipairs(ns.GAMEPAD_BORDER_COLORS) do
    local id, caption = unpack(choice)
    local isClass = id == "class"
    local button
    if isClass then
      button = Button(page, caption, 146)
    else
      button = CreateFrame("Button", nil, page, "BackdropTemplate")
      button:SetSize(24, 24)
      button:EnableMouse(true)
      button:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
      button:SetBackdropColor(0.07, 0.08, 0.11, 1)
    end
    button:SetPoint("TOPLEFT", 108 + (i - 1) * 29, y)
    local swatch = button:CreateTexture(nil, "ARTWORK")
    local _, color = ns.GetGamepadBorderColor(id)
    swatch:SetColorTexture(color[1], color[2], color[3], 1)
    if isClass then
      swatch:SetSize(12, 12)
      swatch:SetPoint("LEFT", 10, 0)
    else
      swatch:SetPoint("TOPLEFT", 3, -3)
      swatch:SetPoint("BOTTOMRIGHT", -3, 3)
      button:SetScript("OnEnter", function(self)
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(T(caption))
        GameTooltip:Show()
      end)
      button:SetScript("OnLeave", function()
        if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
      end)
    end
    button:SetScript("OnClick", function()
      ns.db.gamepadBorderColor = id
      ns.ApplyGamepadBorderColor()
      ns.RefreshOptions()
    end)
    refreshers[#refreshers + 1] = function()
      local selected = ns.GetGamepadBorderColor() == id
      if isClass then
        if selected then button:LockHighlight() else button:UnlockHighlight() end
      elseif selected then
        button:SetBackdropBorderColor(1, 0.77, 0.3, 1)
      else
        button:SetBackdropBorderColor(0.34, 0.35, 0.4, 1)
      end
    end
  end
end

local function SettingsDivider(page, y)
  local divider = page:CreateTexture(nil, "ARTWORK")
  divider:SetColorTexture(0.55, 0.43, 0.24, 0.55)
  divider:SetPoint("TOPLEFT", 0, y)
  divider:SetPoint("TOPRIGHT", 0, y)
  divider:SetHeight(1)
end

local function BuildGamepadProfiles(page, SelectLayout)
  SettingsDivider(page, -224)
  Text(page, "PROFILE_LIST", "GameFontNormalLarge"):SetPoint("TOPLEFT", 0, -239)
  local function EditLayout(profileID)
    if ns.BeginPanelPlacement(profileID) then panel:Hide() end
  end
  local create = Button(page, "PROFILE_NEW", 140)
  create:SetPoint("TOPLEFT", 262, -232)
  create:SetScript("OnClick", function() EditLayout() end)
  local edit = Button(page, "PROFILE_EDIT", 140)
  edit:SetPoint("LEFT", create, "RIGHT", 8, 0)
  edit:SetScript("OnClick", function()
    local id = ns.SelectedGamepadProfile()
    if id then EditLayout(id) end
  end)

  local columns, stepX, stepY = 3, 174, 29
  local list = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
  list:SetPoint("TOPLEFT", 0, -265)
  list:SetSize(518, 87)
  local content = CreateFrame("Frame", nil, list)
  content:SetSize(518, 1)
  list:SetScrollChild(content)
  local empty = Text(page, "")
  empty:SetPoint("TOPLEFT", 0, -269)
  local buttons, lastSelected = {}, nil

  local prompt = CreateFrame("Frame", nil, page)
  prompt:SetAllPoints()
  prompt:SetFrameLevel(page:GetFrameLevel() + 60)
  prompt:EnableMouse(true)
  prompt:Hide()
  profileDeletePrompt = prompt
  page:HookScript("OnHide", function() prompt:Hide() end)

  local dialog = CreateFrame("Frame", nil, prompt, "BackdropTemplate")
  dialog:SetSize(364, 100)
  dialog:SetPoint("CENTER")
  dialog:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  dialog:SetBackdropColor(0.06, 0.07, 0.10, 1)
  dialog:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  local question = Text(dialog, "", "GameFontNormalLarge")
  question:SetPoint("TOP", 0, -13)
  question:SetWidth(334)
  question:SetWordWrap(true)
  local cancel = Button(dialog, "PROFILE_DELETE_CANCEL", 113)
  cancel:SetPoint("BOTTOM", -62, 12)
  cancel:SetScript("OnClick", function() prompt:Hide() end)
  local confirm = Button(dialog, "PROFILE_DELETE", 113)
  confirm:SetPoint("BOTTOM", 62, 12)
  local pendingID, pendingProfile
  prompt:SetScript("OnHide", function() pendingID, pendingProfile = nil, nil end)
  confirm:SetScript("OnClick", function()
    local id, profile = pendingID, pendingProfile
    prompt:Hide()
    local profiles = ns.db.gamepadCustomProfiles
    if InCombatLockdown() or not id or profiles[id] ~= profile then return end
    local selected = ns.SelectedGamepadProfile()
    table.remove(profiles, id)
    if selected == id then
      SelectLayout(profile.layout)
    elseif selected and selected > id then
      SelectLayout("custom", selected - 1)
    else
      ns.RefreshOptions()
    end
  end)

  local function ProfileButton(id)
    local index = id - 1
    local button = Button(content, "", 138)
    button:SetPoint("TOPLEFT", (index % columns) * stepX, -math.floor(index / columns) * stepY)
    local caption = button:GetFontString()
    caption:SetWidth(126)
    caption:SetWordWrap(false)
    button:SetScript("OnClick", function() SelectLayout("custom", id) end)
    button:SetScript("OnEnter", function(self)
      if GameTooltip:IsForbidden() then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.profileName)
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
      if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
    end)
    local remove = Button(button, "×", 24)
    remove:SetPoint("LEFT", button, "RIGHT", 4, 0)
    remove:SetScript("OnClick", function()
      local profile = ns.db.gamepadCustomProfiles[id]
      if not profile or InCombatLockdown() then return end
      pendingID, pendingProfile = id, profile
      question:SetText(T("PROFILE_DELETE_CONFIRM"):format(ns.GamepadProfileName(profile)))
      prompt:Show()
    end)
    button.remove = remove
    return button
  end

  refreshers[#refreshers + 1] = function()
    local enabled = CustomGamepadPanelsEnabled()
    local selected = ns.SelectedGamepadProfile()
    local profiles = ns.db.gamepadCustomProfiles
    create:SetEnabled(enabled)
    edit:SetEnabled(enabled and selected ~= nil)
    list:SetShown(#profiles > 0)
    empty:SetShown(#profiles == 0)
    empty:SetText(T(enabled and "PROFILE_EMPTY_HINT"
      or "PROFILE_ENABLE_HINT"))
    for id, profile in ipairs(profiles) do
      local button = buttons[id] or ProfileButton(id)
      buttons[id] = button
      button.profileName = ns.GamepadProfileName(profile)
      button:SetText(button.profileName)
      button:SetEnabled(enabled)
      button.remove:SetEnabled(not InCombatLockdown())
      if id == selected then button:LockHighlight() else button:UnlockHighlight() end
      button:Show()
    end
    for i = #profiles + 1, #buttons do buttons[i]:Hide() end
    content:SetHeight(math.max(1, math.ceil(#profiles / columns) * stepY))
    if selected and selected ~= lastSelected then
      local top = math.floor((selected - 1) / columns) * stepY
      local current = list:GetVerticalScroll()
      if top < current or top + stepY > current + list:GetHeight() then
        list:SetVerticalScroll(math.max(0, math.min(top, content:GetHeight() - list:GetHeight())))
      end
    end
    lastSelected = selected
  end
end

local function BuildGamepadSettings(page)
  if ns.isRetail then return end
  Text(page, "PANEL_LAYOUT", "GameFontNormalLarge"):SetPoint("TOPLEFT", 0, 0)
  local function SelectLayout(layout, profileID)
    ns.db.gamepadPanelLayout = layout
    ns.db.gamepadCustomProfileID = profileID
    ns.ApplyGamepadPanelLayout()
    ns.RefreshOptions()
  end
  local function ChoiceRow(label, y, choices, read, select)
    Text(page, label):SetPoint("TOPLEFT", 0, y - 4)
    for i, choice in ipairs(choices) do
      local value, caption = unpack(choice)
      local button = Button(page, caption, 99)
      button:SetPoint("TOPLEFT", 92 + (i - 1) * 105, y)
      button:SetScript("OnClick", function() select(value) end)
      refreshers[#refreshers + 1] = function()
        if read() == value then button:LockHighlight() else button:UnlockHighlight() end
      end
    end
  end
  local function SelectedLayout() return ns.db.gamepadPanelLayout end
  ChoiceRow("PANEL_GRID", -26, { { "single", "PANEL_SINGLE" }, { "cross", "PANEL_CROSS" },
    { "raised", "PANEL_RAISED" } }, SelectedLayout, SelectLayout)
  ChoiceRow("PANEL_MATRIX", -54, { { "matrix", "PANEL_COLUMN" }, { "matrixCross", "PANEL_CROSS" },
    { "matrixRaised", "PANEL_RAISED" }, { "matrixSides", "PANEL_SIDES" } }, SelectedLayout, SelectLayout)

  SettingsDivider(page, -94)
  Text(page, "PANEL_APPEARANCE", "GameFontNormalLarge"):SetPoint("TOPLEFT", 0, -105)
  Check(page, 266, -124, "PANEL_HIDE_LABELS",
    function() return ns.db.hideGamepadPanelLabels end,
    function(checked)
      ns.db.hideGamepadPanelLabels = checked
      ns.ApplyGamepadPanelLabels()
    end)
  local scaleHint = Text(page, "", "GameFontHighlightSmall")
  scaleHint:SetPoint("TOPLEFT", 0, -164)
  local function RefreshScaleHint()
    local actual = ns.GetAppliedGamepadScale()
    local limited = not InCombatLockdown() and actual + 0.005 < ns.GetGamepadScale()
    scaleHint:SetText(limited and T("PANEL_SCALE_ON_SCREEN"):format(actual * 100) or "")
  end
  Slider(page, 0, -130, "PANEL_SCALE", 75, 175, 5, "%.0f%%",
    function() return ns.GetGamepadScale() * 100 end,
    function(percent)
      ns.db.gamepadScale = percent / 100
      ns.ApplyGamepadScale()
      RefreshScaleHint()
    end)
  refreshers[#refreshers + 1] = RefreshScaleHint
  BuildBorderPalette(page, -184)
  BuildGamepadProfiles(page, SelectLayout)
end

local function BuildGamepadBinds(page)
  if ns.isRetail then return end
  GamepadEngineToggle(page, 0)
  -- a target of this kind switches to its own panel; off, it gets No Target's (H63)
  for i, choice in ipairs({ { "enemy", "BINDS_PANEL_ENEMY" }, { "friend", "BINDS_PANEL_ALLY" } }) do
    local set = choice[1]
    Check(page, 266 + (i - 1) * 210, 0, choice[2], function() return ns.GamepadPageSwitches(set) end,
      function(checked) ns.SetGamepadPageSwitches(set, checked) end, nil, CustomGamepadPanelsEnabled)
  end
  local binds = CreateFrame("Frame", nil, page)
  binds:SetPoint("TOPLEFT", 0, -38)
  binds:SetPoint("BOTTOMRIGHT")
  if ns.BuildBindsPage then ns.BuildBindsPage(binds) end
  local hint = Text(page, "BINDS_ENABLE_HINT")
  hint:SetPoint("TOPLEFT", 0, -43)

  refreshers[#refreshers + 1] = function()
    local enabled = CustomGamepadPanelsEnabled()
    binds:SetShown(enabled)
    hint:SetShown(not enabled)
  end
end

-- usable(): false greys the picker out, without input (Nav.lua skips it too), as for Check and Slider
local function BuildHoldButton(parent, partNames, usable)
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
  holdButtonMenu = menu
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
      ns.RefreshOptions()
      ns.UpdateFade()
    end)
  end
  AddChoice(1, nil, "FADE_BUTTON_NONE")
  for i, choice in ipairs(ns.FADE_BUTTONS) do AddChoice(i + 1, choice[1], choice[2]) end
  refreshers[#refreshers + 1] = function()
    menu:Hide()
    local cfg = ns.db.fadeCfg[fadeKey]
    local buttons = {}
    if ns.FADE_BUTTON_NAMES[cfg.holdButton] then buttons[#buttons + 1] = T(ns.FADE_BUTTON_NAMES[cfg.holdButton]) end
    if cfg.lb and cfg.holdButton ~= "PADLSHOULDER" then buttons[#buttons + 1] = "LB / L1" end
    if cfg.select and cfg.holdButton ~= "PADBACK" then buttons[#buttons + 1] = "Select" end
    label:SetText(T("FADE_SHOW_BUTTON"):format(partNames[fadeKey]))
    picker:SetText(#buttons > 0 and table.concat(buttons, T("FADE_BUTTON_OR")) or T("FADE_BUTTON_NONE"))
    local on = usable() and true or false
    picker:SetEnabled(on)
    label:SetAlpha(on and 1 or 0.5)
  end
end

local function BuildVisibility(page)
  local partNames = {}
  refreshers[#refreshers + 1] = function()
    local savedPart = ns.db.visibilityPart
    fadeKey = partNames[savedPart] and savedPart or fadeParts[1][2]
  end
  -- The tracker hidden by the check box on the glow tab (GlowOptions.lua) stays at alpha 0 (Hider.lua): its show
  -- conditions, its opacity when hidden, its hide delay and its show button do nothing then, and are greyed out.
  local function TrackerFadeUsable() return not (fadeKey == "cooldowns" and ns.db.hideCooldownTracker) end
  local trackerButton
  for i, part in ipairs(fadeParts) do
    local key = part[2]
    partNames[key] = T(part[1])
    local offset = i - 1
    local button = Button(page, part[1], 99)
    button:SetPoint("TOPLEFT", (offset % 4) * 105, -6 - math.floor(offset / 4) * 30)
    button:SetScript("OnClick", function()
      ns.db.visibilityPart = key
      ns.RefreshOptions()
    end)
    refreshers[#refreshers + 1] = function() button:SetEnabled(key ~= fadeKey) end
    if key == "cooldowns" then trackerButton = button end
  end
  -- why they are greyed out: in the free place of the parts' second row, after the tracker's button
  local trackerNote = Text(page, "FADE_TRACKER_HIDDEN", "GameFontHighlightSmall")
  trackerNote:SetPoint("LEFT", trackerButton, "RIGHT", 8, 0)
  trackerNote:SetPoint("RIGHT", page, "RIGHT")
  trackerNote:SetJustifyH("LEFT")
  refreshers[#refreshers + 1] = function() trackerNote:SetShown(not TrackerFadeUsable()) end
  local title = Text(page, "FADE_ANY_CONDITION", "GameFontNormal")
  title:SetPoint("TOPLEFT", 0, -76)
  for i, condition in ipairs(fadeConditions) do
    local key = condition[2]
    local x = i <= 5 and 0 or 266
    local y = -94 - ((i - 1) % 5) * 27
    Check(page, x, y, condition[1], function() return ns.db.fadeCfg[fadeKey][key] end, function(checked)
      ns.db.fadeCfg[fadeKey][key] = checked
      ns.UpdateFade()
    end, function() return key ~= "messages" or fadeKey == "chat" end, TrackerFadeUsable)
  end
  Slider(page, 0, -235, "FADE_OPACITY", 0, 1, 0.05, "%.2f",
    function() return ns.db.fadeCfg[fadeKey].faded end, function(value)
      ns.db.fadeCfg[fadeKey].faded = value
      ns.UpdateFade()
    end, TrackerFadeUsable)
  Slider(page, 266, -235, "FADE_DELAY", 0, 60, 1, "%.0f",
    function() return ns.db.fadeCfg[fadeKey].delay end, function(value)
      ns.db.fadeCfg[fadeKey].delay = value
      ns.UpdateFade()
    end, TrackerFadeUsable)
  BuildHoldButton(page, partNames, TrackerFadeUsable)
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
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -3, -3)
  close:SetScript("OnClick", function() panel:Hide() end)

  Text(header, "LANG_LABEL"):SetPoint("TOPLEFT", 99, -16)
  -- "auto" first, then every registered language by its own name (OptionsLocale.lua)
  local languages = { { "auto" } }
  for _, choice in ipairs(ns.OptionsLanguages()) do languages[#languages + 1] = choice end
  local languageButton = Button(header, "", 130)
  languageButton:SetPoint("TOPLEFT", 158, -8)
  local function LanguageIndex()
    for i, choice in ipairs(languages) do
      if ns.db.optionsLanguage == choice[1] then return i end
    end
    return 1
  end
  languageButton:SetScript("OnClick", function()
    ns.db.optionsLanguage = languages[LanguageIndex() % #languages + 1][1]
    ns.RefreshOptions()
  end)
  refreshers[#refreshers + 1] = function()
    languageButton:SetText(languages[LanguageIndex()][2] or T("LANG_AUTO"))
  end

  -- window size (db.optionsScale), applied when the slider is let go (the window would slide away under the
  -- mouse while dragging); above the header strip like the binds button
  local function Scale() return math.min(2, math.max(0.8, tonumber(ns.db.optionsScale) or 1)) end
  -- the scale on screen is kept down so the current tab fits the screen's height with a small margin; the saved
  -- size stays as the player chose it
  local function ApplyScale()
    local height, screenHeight = panel:GetHeight(), UIParent:GetHeight()
    if ns.AnySecret(height, screenHeight) then return end
    local fit = height > 0 and screenHeight * 0.95 / height or Scale()
    panel:SetScale(math.min(Scale(), fit))
  end
  ApplyScale()
  for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
    ns.On(event, function() C_Timer.After(0, ApplyScale) end)
  end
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
  local function ShowScale(v) scaleLabel:SetText(T("OPT_WINDOW_SCALE"):format(math.floor(v * 100 + 0.5))) end
  slider:SetValue(Scale())
  ShowScale(Scale())
  slider:SetScript("OnValueChanged", function(_, v) ShowScale(v) end)
  slider:SetScript("OnMouseUp", function(self)
    local v = math.floor(self:GetValue() * 20 + 0.5) / 20
    ns.db.optionsScale = v
    ApplyScale()
  end)

  local tabs, pages = {}, {}
  local selected = 1
  local mode
  local function TabVisible(index)
    if index == GAMEPAD_SETTINGS_TAB or index == BINDS_TAB then return mode ~= false end
    if index == DESKTOP_TAB then return mode ~= true end
    return true
  end
  local function RefreshTabs()
    mode = ns.IsGamepadUIMode()
    if not TabVisible(selected) then selected = selected == DESKTOP_TAB and GAMEPAD_SETTINGS_TAB or DESKTOP_TAB end
    if selected == GAMEPAD_SETTINGS_TAB then
      panel:SetSize(610, 492)
    elseif selected == BINDS_TAB then
      local enabled = CustomGamepadPanelsEnabled()
      panel:SetSize(enabled and 740 or 556, enabled and 705 or 240)
    elseif selected == DESKTOP_TAB then panel:SetSize(570, 675)
    elseif selected == GLOW_TAB then panel:SetSize(556, 600) -- the tracker check box under the list (GlowOptions.lua)
    elseif selected == 1 then panel:SetSize(556, 634)
    else panel:SetSize(556, 540) end
    ApplyScale()
    local visibleCount = 0
    for i = 1, #tabs do
      if TabVisible(i) then visibleCount = visibleCount + 1 end
    end
    local step = math.min(104, math.floor((panel:GetWidth() - 32) / visibleCount))
    local shown = 0
    for i, page in ipairs(pages) do
      local tab = tabs[i]
      local visible = TabVisible(i)
      tab:SetShown(visible)
      if visible then
        tab:SetWidth(step - 4)
        tab:SetPoint("TOPLEFT", 18 + shown * step, -44)
        shown = shown + 1
      end
      page:SetShown(i == selected)
      tab:SetEnabled(i ~= selected)
    end
  end
  local function Select(index)
    selected = index
    RefreshTabs()
    ns.RefreshOptions()
  end
  local entries = {
    { "TAB_APPEARANCE", BuildGeneral }, { "TAB_VISIBILITY", BuildVisibility },
    { "TAB_SETTINGS", BuildGamepadSettings }, { "TAB_BINDS", BuildGamepadBinds },
    { "TAB_DESKTOP", BuildDesktop },
  }
  if ns.BuildGlowOptions then
    entries[#entries + 1] = { "TAB_GLOW", function(page) ns.BuildGlowOptions(page, Text, Button, Check) end }
  end
  for i, entry in ipairs(entries) do
    local index = i
    local page = CreateFrame("Frame", nil, panel)
    page:SetPoint("TOPLEFT", 20, -78)
    page:SetPoint("BOTTOMRIGHT", -20, 50)
    -- a tab that fails to build reports its error; the other tabs, the footer and the gamepad keys still work
    xpcall(entry[2], geterrorhandler(), page)
    pages[i] = page
    local tab = Button(panel, entry[1], 100)
    tab:SetScript("OnClick", function() Select(index) end)
    tabs[i] = tab
  end
  if not ns.isRetail then
    function ns.IsGamepadLayoutPreviewShown()
      return pages[GAMEPAD_SETTINGS_TAB]:IsVisible() or pages[BINDS_TAB]:IsVisible()
    end
    -- the preview shows HexHUD's panel: its follower wakes, it may sleep with the game's bar hidden (Buttons.lua)
    for _, index in ipairs({ GAMEPAD_SETTINGS_TAB, BINDS_TAB }) do
      pages[index]:HookScript("OnShow", function() if ns.WakeGamepadPanel then ns.WakeGamepadPanel() end end)
    end
  end

  -- gamepad: D-pad / A / B, LB / RB for the tabs (Nav.lua)
  -- LB / RB: the next visible tab.
  panel.navTab = function(delta)
    local index = selected
    for _ = 1, #pages do
      index = (index - 1 + delta) % #pages + 1
      if TabVisible(index) then break end
    end
    Select(index)
  end
  refreshers[#refreshers + 1] = RefreshTabs
  panel.navMenu = function()
    if profileDeletePrompt and profileDeletePrompt:IsVisible() then return profileDeletePrompt end
    if holdButtonMenu and holdButtonMenu:IsVisible() then return holdButtonMenu end
    return ns.BindsMenu and ns.BindsMenu()
  end
  ns.ShowOptionsTab = function(index)
    if not panel:IsShown() then panel:Show() end
    Select(index)
  end

  status = Text(panel, "", "GameFontNormalSmall")
  status:SetPoint("BOTTOMLEFT", 20, 43)
  reload = Button(panel, "OPT_RELOAD_UI", 192)
  reload:SetPoint("BOTTOMRIGHT", -18, 12)
  reload:SetScript("OnClick", function()
    if not InCombatLockdown() then ReloadUI() end
  end)
  panel:SetScript("OnShow", function()
    if ns.CancelPanelPlacement then ns.CancelPanelPlacement() end
    ns.RefreshOptions()
  end)
  local modeElapsed = 0
  panel:HookScript("OnUpdate", function(_, elapsed)
    modeElapsed = modeElapsed + elapsed
    if modeElapsed < 0.2 then return end
    modeElapsed = 0
    if ns.IsGamepadUIMode() ~= mode then ns.RefreshOptions() end
  end)
  panel:SetScript("OnHide", function()
    panel:StopMovingOrSizing()
    if not ns.isRetail and ns.ApplyGamepadPanelLayout then C_Timer.After(0, ns.ApplyGamepadPanelLayout) end
  end)
  -- after the window's own show / hide scripts, which would replace its hooks (Nav.lua)
  if ns.NavAttach then ns.NavAttach(panel) end
  Select(1)
end

function ns.ToggleOptions()
  if not panel then CreateOptions() end
  panel:SetShown(not panel:IsShown())
end

local function ShowTab(index)
  if not panel then CreateOptions() end
  ns.ShowOptionsTab(index)
end

function ns.ShowGamepadSettings()
  ShowTab(GAMEPAD_SETTINGS_TAB)
end

function ns.ToggleBinds()
  ShowTab(BINDS_TAB)
end

function ns.ToggleDesktopOptions()
  ShowTab(DESKTOP_TAB)
end

function ns.ShowGlowOptions()
  if not ns.BuildGlowOptions then return end
  ShowTab(GLOW_TAB)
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
  -- if this stops on an error (ns.Guard, Core.lua), the button hides: the game's next layout of the menu puts its
  -- own buttons and height back
  hooksecurefunc(gm, "Layout", ns.Guard("game menu button", function()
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
    -- the sizes and places are read before anything moves: if one is secret, this layout of the menu stays the
    -- game's (the button hides) and the next one tries again
    local w, h = shop:GetWidth(), shop:GetHeight()
    local menuHeight = gm:GetHeight()
    if ns.AnySecret(w, h, menuHeight) then btn:Hide() return end
    local moves = {}
    local shopIndex = shop.layoutIndex
    if shopIndex then
      for menuBtn in gm.buttonPool:EnumerateActive() do
        local idx = menuBtn.layoutIndex
        if idx and idx > shopIndex then
          local p, rel, rp, x, y = menuBtn:GetPoint(1)
          if ns.AnySecret(p, rel, rp, x, y) then btn:Hide() return end
          if p then moves[menuBtn] = { p, rel, rp, x, (y or 0) - 40 } end
        end
      end
    end
    if w and w > 0 then btn:SetSize(w, h or 35) end
    btn:ClearAllPoints()
    btn:SetPoint("TOP", above, "BOTTOM", 0, above == shop and -12 or -4)
    btn:Show()
    for menuBtn, point in pairs(moves) do
      menuBtn:ClearAllPoints()
      menuBtn:SetPoint(unpack(point, 1, 5))
    end
    -- EllesmereUI sets the height again on every layout; without it, keep our own base
    if _G.EllesmereUI_GameMenuButton then
      gm:SetHeight(menuHeight + 40)
    else
      baseHeight = baseHeight or menuHeight
      gm:SetHeight(baseHeight + 40)
    end
  end, function() btn:Hide() end))
end

function ns.InitOptions()
  ns.OptionsLanguage()
  for key in pairs(modules) do
    loadedModules[key] = ns.db[key]
  end
  for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    ns.On(event, function()
      if panel and panel:IsShown() then UpdateFooter() end
    end)
  end
  pcall(AddGameMenuButton)

  if not Minimap then return end
  local button = CreateFrame("Button", "HexHUDMinimapButton", Minimap)
  local size = ns.L.mapControls.size
  button:SetSize(size, size)
  button:EnableMouse(true)
  ns.RegisterMinimapButtonDrag(button, "options", -60)
  ns.Tex(button, "BACKGROUND", "hex", size, size, 0.06, 0.07, 0.10, 1)
  ns.Tex(button, "OVERLAY", ns.HexBorder(size), size, size, 1, 0.77, 0.3)
  ns.Tex(button, "HIGHLIGHT", "hex", size, size, 1, 0.77, 0.3, 0.18, "ADD")
  local letter = Text(button, "H", "GameFontNormal")
  letter:SetPoint("CENTER")
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnClick", function(_, mouseButton)
    if ns.IsLayoutEditing() then return end
    if mouseButton == "RightButton" then
      if InCombatLockdown() then
        ns.Print(T("OPT_RELOAD_AFTER_COMBAT"))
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
    GameTooltip:SetText(T("MINIMAP_SETTINGS"))
    GameTooltip:AddLine(T("MINIMAP_DRAG_HINT"), 0.85, 0.88, 0.95)
    if not ns.IsLayoutEditing() then
      GameTooltip:AddLine(T("MINIMAP_LEFT_CLICK"), 0.85, 0.88, 0.95)
      GameTooltip:AddLine(T("MINIMAP_RIGHT_CLICK"), 0.85, 0.88, 0.95)
    end
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)
end
