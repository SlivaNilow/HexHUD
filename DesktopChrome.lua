-- Styling for native menu buttons, bag controls and status displays.
local _, ns = ...
local menuSkin, controlSkin, stripSkin, cooldownSkin = {}, {}, {}, {}
local progressSkin, progressFrames = {}, {}
local swingFrames = {}
local personalResourceArt = {}
local PERSONAL_RESOURCE_BACKGROUND = "UI-HUD-CoolDownManager-Bar-BG"
local damageMeterSkin, damageMeterArt = {}, {}
local damageMeterBackgrounds = {}
local DAMAGE_METER_BACKGROUND = "damagemeters-background"
local swingFrameNames = { "SwingTimerMainHandFrame", "SwingTimerOffHandFrame", "SwingTimerRangedFrame" }

local function Loaded(addon)
  local fn = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
  return fn and fn(addon)
end

local function SuppressArt(saved, region)
  if not region or not region.SetAlpha then return end
  local alpha = region:GetAlpha()
  -- a secret alpha cannot be tested and is not kept (a kept secret is refused when given back, H47): a region with
  -- none kept is left as it is; one kept already, it goes to 0 all the same (H48)
  local secret = issecretvalue and issecretvalue(alpha)
  if not secret and saved[region] == nil then saved[region] = alpha end
  if saved[region] ~= nil and (secret or alpha ~= 0) then region:SetAlpha(0) end
end

local function RestoreArt(saved)
  for region, alpha in pairs(saved) do
    region:SetAlpha(alpha)
    saved[region] = nil
  end
end

local function StyleProgress(bar, borderless)
  if not (bar and bar.GetStatusBarTexture) then return end
  local fill = bar:GetStatusBarTexture()
  if not fill then return end
  local style = progressSkin[bar]
  if not style then
    local shape = borderless and "personal_resource_shape" or "progress_shape"
    local bg = ns.Tex(bar, "BACKGROUND", shape, 1, 1, 0.035, 0.045, 0.07, 0.95)
    bg:SetDrawLayer("BACKGROUND", -1)
    bg:SetAllPoints()
    local sheen = bar:CreateTexture(nil, "ARTWORK", nil, -2)
    sheen:SetColorTexture(1, 1, 1, 1)
    sheen:SetGradient("VERTICAL", CreateColor(0.03, 0.04, 0.07, 0.35), CreateColor(1, 0.9, 0.67, 0.25))
    local mask = bar:CreateMaskTexture()
    mask:SetTexture(ns.MEDIA .. shape, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(bar)
    sheen:AddMaskTexture(mask)
    if bar.Underlay and bar.Underlay.AddMaskTexture then bar.Underlay:AddMaskTexture(mask) end
    if bar.Overlay and bar.Overlay.AddMaskTexture then bar.Overlay:AddMaskTexture(mask) end
    if borderless then
      for _, region in ipairs({ bg, mask }) do
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -2)
        region:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 2)
      end
    else
      local edge = ns.Tex(bar, "OVERLAY", "progress_border", 1, 1, 0.83, 0.62, 0.33, 0.95)
      edge:SetAllPoints(bar)
    end
    style = { sheen = sheen, mask = mask, hidden = {} }
    progressSkin[bar] = style
  end
  if style.fill ~= fill then
    if style.fill then style.fill:RemoveMaskTexture(style.mask) end
    style.fill = fill
    style.sheen:ClearAllPoints()
    if fill then
      fill:AddMaskTexture(style.mask)
      style.sheen:SetAllPoints(fill)
    end
  end
  SuppressArt(style.hidden, bar.Background)
  return style
end

local function UpdateSwingTimerSkin()
  for _, name in ipairs(swingFrameNames) do
    local frame = _G[name]
    if frame and StyleProgress(frame.StatusBar) then
      SuppressArt(swingFrames, frame.Background)
      SuppressArt(swingFrames, frame.Border)
    end
  end
end

local function StylePersonalResourceBar(bar, predictionTextures)
  local style = StyleProgress(bar, true)
  if not style then return end
  if not style.personalEffectsMasked then
    for _, texture in pairs(predictionTextures) do
      if texture.AddMaskTexture then texture:AddMaskTexture(style.mask) end
    end
    if bar.LeftText then
      bar.LeftText:ClearAllPoints()
      bar.LeftText:SetPoint("LEFT", bar, "LEFT", 14, 0)
    end
    for _, label in pairs({ bar.RightText, bar.TextString }) do
      label:ClearAllPoints()
      label:SetPoint("RIGHT", bar, "RIGHT", -14, 0)
    end
    style.personalEffectsMasked = true
  end
  for _, region in ipairs({ bar:GetRegions() }) do
    if region.GetAtlas then
      local atlas = region:GetAtlas()
      if (not issecretvalue or not issecretvalue(atlas)) and atlas == PERSONAL_RESOURCE_BACKGROUND then
        SuppressArt(personalResourceArt, region)
      end
    end
  end
end

local function UpdatePersonalResourceSkin()
  local display = PersonalResourceDisplayFrame
  if not display then return end
  local container = display.HealthBarsContainer
  local health = container and container.healthBar
  local power = display.PowerBar
  if health then
    local loss = container.TempMaxHealthLoss
    StylePersonalResourceBar(health, {
      health.myHealPrediction, health.otherHealPrediction, health.myHealAbsorb,
      health.totalAbsorb, health.totalAbsorbOverlay, loss and loss.TempMaxHealthLossTexture,
    })
  end
  if power then StylePersonalResourceBar(power, { power.ManaCostPredictionBar }) end
end

local function UpdateProgressSkin()
  local manager = StatusTrackingBarManager
  local indices = StatusTrackingBarInfo and StatusTrackingBarInfo.BarsEnum
  for _, container in ipairs(manager and manager.barContainers or {}) do
    local bars = container.bars
    local xp = indices and bars and bars[indices.Experience]
    local rep = indices and bars and bars[indices.Reputation]
    StyleProgress(xp and xp.StatusBar)
    StyleProgress(rep and rep.StatusBar)
    local shown = container:GetShownBar()
    if shown and (shown == xp or shown == rep) then
      SuppressArt(progressFrames, container.BarFrameTexture)
    elseif container.BarFrameTexture and progressFrames[container.BarFrameTexture] ~= nil then
      local texture = container.BarFrameTexture
      texture:SetAlpha(progressFrames[texture])
      progressFrames[texture] = nil
    end
  end
end

local function MenuButton(button, on)
  local style = menuSkin[button]
  if not style then
    if not on then return end
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
    bg:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
    bg:SetColorTexture(0.055, 0.066, 0.09, 0.96)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(bg)
    highlight:SetColorTexture(1, 0.78, 0.36, 0.22)
    style = { bg = bg, highlight = highlight, hidden = {} }
    menuSkin[button] = style
  end
  style.bg:SetShown(on)
  style.highlight:SetShown(on)
  if not on then RestoreArt(style.hidden); return end
  SuppressArt(style.hidden, button:GetNormalTexture())
  SuppressArt(style.hidden, button:GetPushedTexture())
  SuppressArt(style.hidden, button:GetDisabledTexture())
  SuppressArt(style.hidden, button:GetHighlightTexture())
  -- Some menu templates split button art into regions without a parent key.
  for _, region in ipairs({ button:GetRegions() }) do
    if region ~= style.bg and region ~= style.highlight and region:IsObjectType("Texture") then
      SuppressArt(style.hidden, region)
    end
  end
end

local MICRO_BUTTONS = { "CharacterMicroButton", "SpellbookMicroButton", "TalentMicroButton", "QuestLogMicroButton",
  "SocialsMicroButton", "GuildMicroButton", "MainMenuMicroButton", "HelpMicroButton", "LFDMicroButton",
  "CollectionsMicroButton", "AchievementMicroButton", "WorldMapMicroButton", "ProfessionMicroButton",
  "PlayerSpellsMicroButton", "HousingMicroButton", "LegacyMicroButton", "EJMicroButton", "StoreMicroButton" }
local BAG_BUTTONS = { "MainMenuBarBackpackButton", "CharacterBag0Slot", "CharacterBag1Slot", "CharacterBag2Slot",
  "CharacterBag3Slot", "CharacterReagentBag0Slot", "BagBarExpandToggle", "BagsBarExpandToggle", "KeyRingButton" }

local function MaskControlArt(style, region)
  if not region or not region.AddMaskTexture or style.masked[region] then return end
  region:AddMaskTexture(style.mask)
  style.masked[region] = true
end

local function StyleControl(button, bag)
  local on = ns.db.styleDesktopChrome
  local style = controlSkin[button]
  if not style then
    if not on then return end
    local hex = ns.Tex(button, "BACKGROUND", "hexv", 1, 1, 0.055, 0.066, 0.09, 0.96)
    local mask = button:CreateMaskTexture()
    mask:SetTexture(ns.MEDIA .. "hexv", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(hex)
    style = { hex = hex, mask = mask, hidden = {}, masked = {} }
    controlSkin[button] = style
  end
  style.hex:SetShown(on)
  if not on then
    for region in pairs(style.masked) do
      region:RemoveMaskTexture(style.mask)
      style.masked[region] = nil
    end
    RestoreArt(style.hidden)
    return
  end
  local width, height = button:GetWidth(), button:GetHeight()
  if ns.AnySecret(width, height) then return end -- a secret size: the button keeps its last look this pass
  local size = math.min(width, height)
  if size ~= style.size then
    style.size = size
    style.hex:SetSize(size, size)
  end

  if bag then
    local icon = button.Icon or button.icon or button.IconTexture or _G[button:GetName() .. "IconTexture"]
    MaskControlArt(style, icon)
    if icon then
      SuppressArt(style.hidden, button:GetNormalTexture())
    else
      MaskControlArt(style, button:GetNormalTexture())
    end
    for _, key in ipairs({ "SlotBackground", "Background", "SlotArt", "Border", "IconBorder" }) do
      SuppressArt(style.hidden, button[key])
    end
    MaskControlArt(style, button.GetCheckedTexture and button:GetCheckedTexture())
  else
    MaskControlArt(style, button:GetNormalTexture())
    MaskControlArt(style, button.Portrait)
    for _, key in ipairs({ "Background", "PushedBackground", "Shadow", "PushedShadow" }) do
      SuppressArt(style.hidden, button[key])
    end
  end
  MaskControlArt(style, button:GetPushedTexture())
  MaskControlArt(style, button:GetDisabledTexture())
  MaskControlArt(style, button:GetHighlightTexture())
end

local function SuppressBagDividers(bags)
  if not ns.db.styleDesktopChrome then return end
  if bags.HorizontalDividersPool then
    for divider in bags.HorizontalDividersPool:EnumerateActive() do SuppressArt(stripSkin, divider) end
  end
  if bags.VerticalDividersPool then
    for divider in bags.VerticalDividersPool:EnumerateActive() do SuppressArt(stripSkin, divider) end
  end
end

local function UpdateControls()
  for _, name in ipairs(MICRO_BUTTONS) do
    if _G[name] then StyleControl(_G[name], false) end
  end
  for _, name in ipairs(BAG_BUTTONS) do
    if _G[name] then StyleControl(_G[name], true) end
  end
  if ns.db.styleDesktopChrome then
    if BagsBar then SuppressBagDividers(BagsBar) end
    for _, name in ipairs({ "MicroMenu", "MicroMenuContainer", "BagsBar" }) do
      local frame = _G[name]
      if frame then
        SuppressArt(stripSkin, frame.BorderArt)
        SuppressArt(stripSkin, frame.BackgroundArt)
      end
    end
  else
    RestoreArt(stripSkin)
  end
end

local function UpdateMenu(frame)
  local skin = _G.EllesmereUI
  local ellesmereOwnsMenu = skin and skin.GameMenuWindowStyle and skin.GameMenuWindowStyle() == "eui"
  if not ns.db.styleDesktopChrome or ellesmereOwnsMenu then
    for button in pairs(menuSkin) do MenuButton(button, false) end
    return
  end
  if frame.buttonPool then
    for button in frame.buttonPool:EnumerateActive() do MenuButton(button, true) end
  end
  if _G.HexHUD_GameMenuButton then MenuButton(_G.HexHUD_GameMenuButton, true) end
end

local function StyleDamageMeterHeader(original)
  if not (original and original.GetTexture) then return end
  local parts = damageMeterSkin[original]
  if not parts then
    local parent = original:GetParent()
    local fill = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    fill:SetAllPoints(original)
    fill:SetColorTexture(0.10, 0.12, 0.17, 0.98)
    local edge = parent:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT", original, "BOTTOMLEFT")
    edge:SetPoint("BOTTOMRIGHT", original, "BOTTOMRIGHT")
    edge:SetHeight(1)
    edge:SetColorTexture(0.90, 0.67, 0.34, 0.90)
    parts = { fill, edge }
    damageMeterSkin[original] = parts
  end

  -- The parts follow the header's shown state. SetShown takes no secret value from addon code (H29): a secret one
  -- shows the parts and picks their alpha, 1 or 0; a readable one shows or hides them with their alpha at 1 (H49)
  local shown = original:IsShown()
  local secret = ns.AnySecret(shown)
  for _, part in ipairs(parts) do
    if secret then
      part:Show()
      part:SetAlphaFromBoolean(shown, 1, 0)
    else
      part:SetAlpha(1)
      part:SetShown(shown)
    end
  end
  SuppressArt(damageMeterArt, original)
end

local function StyleDamageMeterBackground(background)
  if not (background and background.GetAtlas) then return end
  local atlas = background:GetAtlas()
  if (not issecretvalue or not issecretvalue(atlas)) and atlas == DAMAGE_METER_BACKGROUND then
    background:SetColorTexture(0.045, 0.055, 0.08, 1)
    damageMeterBackgrounds[background] = true
  end
end

local function UpdateDamageMeterSkin()
  if not ns.db.styleDesktopChrome then
    for _, parts in pairs(damageMeterSkin) do
      for _, part in ipairs(parts) do part:Hide() end
    end
    RestoreArt(damageMeterArt)
    for background in pairs(damageMeterBackgrounds) do
      background:SetAtlas(DAMAGE_METER_BACKGROUND)
      damageMeterBackgrounds[background] = nil
    end
    return
  end

  local meter = DamageMeter
  if not (meter and meter.GetSessionWindow and meter.GetMaxSessionWindowCount) then return end
  for index = 1, meter:GetMaxSessionWindowCount() do
    local window = meter:GetSessionWindow(index)
    if window then
      local body = window.MinimizeContainer
      StyleDamageMeterHeader(window.Header)
      StyleDamageMeterBackground(body and body.Background)
    end
  end
end

function ns.RefreshDesktopChrome()
  if InCombatLockdown() then return end
  UpdateControls()
  UpdateDamageMeterSkin()
  -- a secret shown state of the menu counts as hidden (H29): its own hooks (Layout, InitButtons) style it (H50)
  if GameMenuFrame and (ns.ShownNotSecret(GameMenuFrame) or not ns.db.styleDesktopChrome) then
    UpdateMenu(GameMenuFrame)
  end
end

local COOLDOWN_OVERLAY = "UI-HUD-CoolDownManager-IconOverlay"
local COOLDOWN_OVERLAY_FILE = 6707800
local COOLDOWN_STOCK_SWIPE = "Interface\\HUD\\UI-HUD-CoolDownManager-Icon-Swipe"

local function RestoreCooldownIcon(skin)
  if not skin.icon then return end
  skin.icon:RemoveMaskTexture(skin.mask)
  skin.icon = nil
  skin.bg:Hide()
  skin.rim:Hide()
  if skin.cooldown then
    pcall(skin.cooldown.SetSwipeTexture, skin.cooldown, skin.swipe)
    skin.cooldown, skin.swipe = nil, nil
  end
  RestoreArt(skin.hidden)
end

local function StyleCooldownIcon(frame)
  local icon = frame.Icon or frame.icon
  if not (icon and icon.AddMaskTexture) then return end
  local skin = cooldownSkin[frame]
  if not skin then
    local mask = frame:CreateMaskTexture()
    mask:SetTexture(ns.MEDIA .. "hex", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    local bg = ns.Tex(frame, "BACKGROUND", "hex", 1, 1, 0.05, 0.06, 0.09, 0.9)
    local rim = ns.Tex(frame, "OVERLAY", "hex_border_s", 1, 1, 0.92, 0.74, 0.43)
    rim:SetDrawLayer("OVERLAY", 5)
    skin = { mask = mask, bg = bg, rim = rim, hidden = {} }
    cooldownSkin[frame] = skin
  end
  if skin.icon ~= icon then
    RestoreCooldownIcon(skin)
    skin.icon = icon
    skin.mask:ClearAllPoints()
    skin.bg:ClearAllPoints()
    skin.rim:ClearAllPoints()
    skin.mask:SetAllPoints(icon)
    skin.bg:SetAllPoints(icon)
    skin.rim:SetAllPoints(icon)
    icon:AddMaskTexture(skin.mask)
    skin.bg:Show()
    skin.rim:Show()
    local cd = frame.Cooldown
    if cd and cd.SetSwipeTexture then
      local swipe = COOLDOWN_STOCK_SWIPE
      if cd.GetSwipeTexture then
        local ok, texture = pcall(cd.GetSwipeTexture, cd)
        if ok and not (issecretvalue and issecretvalue(texture))
          and (type(texture) == "string" or type(texture) == "number") then swipe = texture end
      end
      if pcall(cd.SetSwipeTexture, cd, ns.MEDIA .. "hex") then skin.cooldown, skin.swipe = cd, swipe end
    end
  end
  for _, region in ipairs({ frame:GetRegions() }) do
    if region ~= icon and region:GetObjectType() == "Texture" then
      local atlas, file = region:GetAtlas(), region:GetTexture()
      if (not (issecretvalue and issecretvalue(atlas)) and atlas == COOLDOWN_OVERLAY)
        or (not (issecretvalue and issecretvalue(file)) and file == COOLDOWN_OVERLAY_FILE) then
        SuppressArt(skin.hidden, region)
      end
    end
  end
end

function ns.RefreshCooldownSkin()
  if InCombatLockdown() then return end
  if not ns.db.skinCooldownIcons or Loaded("EllesmereUICooldownManager") then
    for _, skin in pairs(cooldownSkin) do RestoreCooldownIcon(skin) end
    return
  end
  for _, name in ipairs(ns.COOLDOWN_VIEWERS) do
    local viewer = _G[name]
    if name ~= "BuffBarCooldownViewer" and viewer then
      local pool = viewer.itemFramePool
      if pool and pool.EnumerateActive then
        for item in pool:EnumerateActive() do StyleCooldownIcon(item) end
      end
    end
  end
end

function ns.InitDesktopChrome()
  if BagsBar and BagsBar.UpdateDividers then
    hooksecurefunc(BagsBar, "UpdateDividers", ns.Guard("bag bar dividers", SuppressBagDividers))
  end
  if GameMenuFrame and GameMenuFrame.buttonPool and GameMenuFrame.Layout then
    local function RefreshMenu(frame)
      if not InCombatLockdown() then UpdateMenu(frame) end
    end
    local menuHook = ns.Guard("game menu look", RefreshMenu)
    hooksecurefunc(GameMenuFrame, "Layout", menuHook)
    if GameMenuFrame.InitButtons then hooksecurefunc(GameMenuFrame, "InitButtons", menuHook) end
  end
  local function Apply()
    if InCombatLockdown() then return end
    UpdateProgressSkin()
    UpdateSwingTimerSkin()
    UpdatePersonalResourceSkin()
    ns.RefreshDesktopChrome()
    ns.RefreshCooldownSkin()
  end
  -- once a second and on events, through ns.Guard (Core.lua): an error stops the look instead of repeating
  local applyHook = ns.Guard("desktop chrome look", Apply)
  ns.On("PLAYER_REGEN_ENABLED", applyHook)
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, applyHook) end)
  C_Timer.NewTicker(1, applyHook)
  Apply()
end
