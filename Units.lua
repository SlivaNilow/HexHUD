-- Artwork for Blizzard's unit frames, using their controls and layout.

local _, ns = ...
local L = ns.L

local SMOOTH = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local blocks = {}
local TARGET_OF_TARGET_CVAR = "showTargetOfTarget"

function ns.ShowTargetOfTarget()
  local get = C_CVar and C_CVar.GetCVarBool or GetCVarBool
  return get and get(TARGET_OF_TARGET_CVAR) or false
end

function ns.SetShowTargetOfTarget(shown)
  if InCombatLockdown() then return false end
  if ns.ShowTargetOfTarget() == shown then return true end
  local set = C_CVar and C_CVar.SetCVar or SetCVar
  if not set then return false end
  local ok = pcall(set, TARGET_OF_TARGET_CVAR, shown and "1" or "0")
  return ok and ns.ShowTargetOfTarget() == shown
end

local function MigrateTargetOfTarget()
  local previous = ns.db.targetTarget
  if type(previous) == "boolean" and ns.SetShowTargetOfTarget(previous) then ns.db.targetTarget = nil end
end

local function SetBar(bar, cur, max)
  pcall(bar.SetMinMaxValues, bar, 0, max)
  if not (SMOOTH and pcall(bar.SetValue, bar, cur, SMOOTH)) then pcall(bar.SetValue, bar, cur) end
end

local function CopyBarValue(bar, source, cur, max)
  if source then
    local _, maximum = source:GetMinMaxValues()
    SetBar(bar, source:GetValue(), maximum)
  else
    SetBar(bar, cur, max)
  end
end

local function Gradient(tex, r, g, b, reverse)
  local dark, light = CreateColor(r * 0.45, g * 0.45, b * 0.45, 1), CreateColor(r, g, b, 1)
  if reverse then tex:SetGradient("HORIZONTAL", light, dark) else tex:SetGradient("HORIZONTAL", dark, light) end
end

local function UnitColor(unit)
  local ok, r, g, b = pcall(function()
    if UnitIsPlayer(unit) then
      local _, class = UnitClass(unit)
      local c = class and C_ClassColor and C_ClassColor.GetClassColor(class) or (class and RAID_CLASS_COLORS[class])
      if c then return c.r, c.g, c.b end
    end
    if UnitIsTapDenied(unit) then return 0.55, 0.55, 0.55 end
    return UnitSelectionColor(unit)
  end)
  if ok and r then return r, g, b end
  return 0.25, 0.85, 0.45
end

-- shape: "hp" or "pw"; there are textures per side (_l = portrait on the left, _r = portrait on the right).
local function CreateStatusBar(parent, w, h, side, shape)
  local tex = shape .. (side < 0 and "_l" or "_r")
  local bar = CreateFrame("StatusBar", nil, parent)
  bar:SetSize(w, h)
  bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  bar:SetReverseFill(side > 0)
  bar.shape = tex
  bar.bg = ns.Tex(bar, "BACKGROUND", tex, w, h, 0.04, 0.05, 0.08, 0.9)
  -- anchor the mask to the bar itself, not to the fill texture (which shrinks with the value)
  ns.Mask(bar, tex, bar:GetStatusBarTexture()):SetAllPoints(bar)
  local over = CreateFrame("Frame", nil, bar)
  over:SetAllPoints()
  over:SetFrameLevel(bar:GetFrameLevel() + 2)
  bar.over = over
  bar.border = ns.Tex(over, "OVERLAY", shape .. "_border" .. (side < 0 and "_l" or "_r"), w, h, 1, 1, 1, 0.9)
  return bar
end

local function CreateBlock(unit, side, native)
  if not native then return end
  local P, H, W = L.portrait, L.health, L.power
  local width = P.x + P.r - L.bars.inner
  local height = P.r * 2
  local centerX = side * ((P.x + P.r + L.bars.inner) / 2)
  local f = CreateFrame("Frame", nil, native)
  f:SetSize(width, height)
  f:SetPoint("CENTER", native, "CENTER")
  f:EnableMouse(false)
  f.unit, f.side = unit, side

  -- health
  local hp = CreateStatusBar(f, H.w, H.h, side, "hp")
  hp:SetPoint("CENTER", f, "CENTER", side * H.x - centerX, H.y - P.y)
  hp.sheen = hp.over:CreateTexture(nil, "ARTWORK")
  hp.sheen:SetPoint("TOPLEFT")
  hp.sheen:SetPoint("TOPRIGHT")
  hp.sheen:SetHeight(H.h / 2)
  hp.sheen:SetColorTexture(1, 1, 1, 1)
  hp.sheen:SetGradient("VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.18))
  ns.Mask(hp.over, hp.shape, hp.sheen):SetAllPoints(hp)
  hp.text = hp.over:CreateFontString(nil, "OVERLAY")
  hp.text:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
  f.health = hp

  -- power: directly below health, shares health's bottom border
  local pw = CreateStatusBar(f, W.w, W.h, side, "pw")
  pw:SetPoint("CENTER", f, "CENTER", side * W.x - centerX, W.y - P.y)
  f.power = pw

  -- The name is on the portrait side and the numbers are on the opposite edge.
  f.name = hp.over:CreateFontString(nil, "OVERLAY")
  f.name:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
  f.name:SetWordWrap(false)
  local portraitEdge = side < 0 and "LEFT" or "RIGHT"
  local mapEdge = side < 0 and "RIGHT" or "LEFT"
  f.name:SetJustifyH(portraitEdge)
  hp.text:SetPoint(mapEdge, hp, mapEdge, side * 18, 0)
  f.name:SetPoint(portraitEdge, hp, portraitEdge, -side * 18, 0)
  f.name:SetPoint(mapEdge, hp.text, portraitEdge, side * 10, 0)

  -- portrait (above the bar)
  local size = P.r * 2
  local pf = ns.HexFrame(f, size)
  pf:SetFrameLevel(hp:GetFrameLevel() + 4)
  pf.over:SetFrameLevel(pf:GetFrameLevel() + 3)
  pf:SetPoint("CENTER", f, "CENTER", side * P.x - centerX, 0)
  pf.portrait = pf:CreateTexture(nil, "ARTWORK")
  pf.portrait:SetSize(size - 8, size - 8)
  pf.portrait:SetPoint("CENTER")
  ns.Mask(pf, "hex", pf.portrait)
  pf.glow:SetAlpha(0.45)
  f.portrait = pf

  -- level badge
  local lb = ns.HexFrame(pf.over, 24)
  lb:SetPoint("CENTER", pf, "CENTER", side * 30, -30)
  lb.text = lb.over:CreateFontString(nil, "OVERLAY")
  lb.text:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  lb.text:SetPoint("CENTER", 0.5, 0)
  f.level = lb

  local function FitArtwork()
    if InCombatLockdown() then return end
    local w, h = native:GetSize()
    if ns.AnySecret(w, h) then return end
    if w > 0 and h > 0 then f:SetScale(math.min(w / width, h / height)) end
  end
  local fitHook = ns.Guard("unit frame size", FitArtwork)
  native:HookScript("OnSizeChanged", fitHook)
  ns.On("PLAYER_REGEN_ENABLED", fitHook)
  FitArtwork()

  blocks[unit] = f
  ns.FadeRegister("units", f, nil, native)
  return f
end

local function StockArtwork(native, unit)
  local content, portrait, main, contextual, manaArea, power
  if unit == "player" then
    content, portrait = native.PlayerFrameContent, native.PlayerFrameContainer
    main = content and content.PlayerFrameContentMain
    contextual = content and content.PlayerFrameContentContextual
    manaArea = main and main.ManaBarArea
    power = manaArea and manaArea.ManaBar
  else
    content, portrait = native.TargetFrameContent, native.TargetFrameContainer
    main = content and content.TargetFrameContentMain
    contextual = content and content.TargetFrameContentContextual
    power = main and main.ManaBar
  end

  local regions = {}
  local function Add(region)
    if region and region.SetAlpha then regions[region] = true end
  end
  local function AddArtwork(frame)
    if not frame then return end
    for _, region in ipairs({ frame:GetRegions() }) do
      if region:IsObjectType("Texture") and not region:IsObjectType("MaskTexture")
        or region:IsObjectType("FontString") then Add(region) end
    end
  end

  AddArtwork(portrait)
  AddArtwork(main)
  local healthContainer = main and main.HealthBarsContainer
  local health = healthContainer and healthContainer.HealthBar or native.healthbar
  power = power or native.manabar
  Add(healthContainer or health)
  Add(manaArea or power)
  if contextual then
    Add(contextual.LeaderIcon)
    Add(contextual.RaidTargetIcon)
    Add(contextual.HighLevelTexture)
    Add(contextual.BossIcon)
    Add(contextual.AttackIcon)
    Add(contextual.PlayerPortraitCornerIcon)
    Add(contextual.PlayerRestLoop)
    if unit == "target" and ns.db.targetAuras then Add(contextual.Auras) end
  end
  return regions, health, power
end

local function UpdateHealth(f)
  local unit, hp = f.unit, f.health
  local health = UnitHealth(unit)
  CopyBarValue(hp, f.stockHealth, health, UnitHealthMax(unit))
  if UnitIsDeadOrGhost(unit) then
    -- dead: the game's own word (DEAD, as for the ToT name below); the game has none for a ghost
    hp.text:SetText(UnitIsGhost(unit) and ns.OptionsText("FRAME_GHOST") or (DEAD or "Dead"))
    return
  end
  local ok = pcall(function()
    local abbreviate = AbbreviateNumbers or AbbreviateLargeNumbers
    hp.text:SetText(abbreviate(health))
  end)
  if not ok then pcall(hp.text.SetText, hp.text, health) end
end

local function UpdatePower(f)
  local unit, pw = f.unit, f.power
  local ptype, token = UnitPowerType(unit)
  local c = (token and PowerBarColor[token]) or PowerBarColor[ptype] or { r = 0.3, g = 0.5, b = 1 }
  Gradient(pw:GetStatusBarTexture(), c.r, c.g, c.b, f.side > 0)
  CopyBarValue(pw, f.stockPower, UnitPower(unit, ptype), UnitPowerMax(unit, ptype))
end

local CLASSIFICATION = { elite = "+", rareelite = "R+", rare = "R", worldboss = "B" }

local function UpdateInfo(f)
  local unit = f.unit
  local r, g, b = UnitColor(unit)
  Gradient(f.health:GetStatusBarTexture(), r, g, b, f.side > 0)
  f.health.border:SetVertexColor(r, g, b, 0.9)
  f.power.border:SetVertexColor(r, g, b, 0.9)
  f.portrait.border:SetVertexColor(r, g, b)
  f.portrait.glow:SetVertexColor(r, g, b)
  f.level.border:SetVertexColor(r, g, b)
  SetPortraitTexture(f.portrait.portrait, unit)
  pcall(f.name.SetText, f.name, ns.FullName(unit))
  local ok = pcall(function()
    local level = UnitLevel(unit)
    local text = (level and level > 0) and tostring(level) or "??"
    f.level.text:SetText(text .. (CLASSIFICATION[UnitClassification(unit)] or ""))
  end)
  if not ok then f.level.text:SetText("") end
  UpdateHealth(f)
  UpdatePower(f)
end

local function RefreshUnit(unit)
  local f = blocks[unit]
  if f and UnitExists(unit) then UpdateInfo(f) end
end

-- ---------- small units: target of target and pet ----------
-- Compact artwork that follows the native pet and target-of-target frames.

-- pet happiness (hunters on clients that have it): unhappy red, content yellow, happy green
local HAPPINESS = { { 0.95, 0.30, 0.30 }, { 1.00, 0.82, 0.25 }, { 0.35, 1.00, 0.55 } }
local function PetColor()
  local ok, happiness = pcall(function() return GetPetHappiness and GetPetHappiness() end)
  local c = ok and happiness and HAPPINESS[happiness]
  if c then return c[1], c[2], c[3] end
  return UnitColor("pet")
end

function ns.StyleUnitBar(bar, stockMask, shape, side)
  if not bar then return end
  local fill = bar:GetStatusBarTexture()
  if not fill then return end
  if stockMask then pcall(fill.RemoveMaskTexture, fill, stockMask) end
  local suffix = side == 1 and "_r" or "_l"
  local texture = shape and shape .. suffix or "progress_shape"
  local border = shape and shape .. "_border" .. suffix or "progress_border"
  local mask = ns.Mask(bar, texture, fill)
  mask:SetAllPoints(bar)
  local bg = ns.Tex(bar, "BACKGROUND", texture, 1, 1, 0.04, 0.05, 0.08, 0.9)
  bg:SetDrawLayer("BACKGROUND", -1)
  bg:SetAllPoints(bar)
  local edge = ns.Tex(bar, "OVERLAY", border, 1, 1, 0.66, 0.52, 0.34, 0.85)
  edge:SetAllPoints(bar)
  return edge
end

local function StyleBossFrames(artwork, bossThreat)
  local container = BossTargetFrameContainer
  for _, frame in ipairs(container and container.BossTargetFrames or {}) do
    local content = frame.TargetFrameContent
    local main = content and content.TargetFrameContentMain
    local contextual = content and content.TargetFrameContentContextual
    local backplate = frame.TargetFrameContainer
    local healthContainer = main and main.HealthBarsContainer
    local health = healthContainer and healthContainer.HealthBar
    local power = main and main.ManaBar
    if health then
      ns.StyleUnitBar(health, healthContainer.HealthBarMask, "hp", 1)
      ns.StyleUnitBar(power, power and power.ManaBarMask, "pw", 1)
      if health.Background then artwork[health.Background] = true end
      if power and power.Background then artwork[power.Background] = true end
      if main.ReputationColor then artwork[main.ReputationColor] = true end
      if backplate and backplate.FrameTexture then artwork[backplate.FrameTexture] = true end
      if backplate and backplate.BossPortraitFrameTexture then artwork[backplate.BossPortraitFrameTexture] = true end
      if frame.threatIndicator then
        artwork[frame.threatIndicator] = true
        local rim = ns.Tex(health, "OVERLAY", "hp_border_r", 1, 1)
        rim:SetAllPoints(health)
        bossThreat[rim] = frame.threatIndicator
      end
      if main.Name then
        local name = main.Name
        name:ClearAllPoints()
        name:SetPoint("BOTTOMLEFT", health, "TOPLEFT", 4, 1)
        name:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", -4, 1)
        name:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
        name:SetJustifyH("CENTER")
        name:SetWordWrap(false)
      end
      -- Forever draws the skull and the normal level in the same badge.
      local badge = main.LevelBackgroundCircle
      local skull = contextual and contextual.HighLevelTexture
      if badge then
        badge:ClearAllPoints()
        badge:SetPoint("LEFT", health, "RIGHT", 2, 0)
        if main.LevelText then
          main.LevelText:ClearAllPoints()
          main.LevelText:SetPoint("CENTER", badge, "CENTER")
        end
      end
      if skull then
        skull:ClearAllPoints()
        if badge then
          skull:SetPoint("CENTER", badge, "CENTER")
        else
          skull:SetPoint("LEFT", health, "RIGHT", 2, 0)
        end
      end
    end
  end
end

local function HideNativeCompactPortrait(native, artwork)
  local function Suppress(region)
    if not region then return end
    artwork[region] = true
    local alpha = region:GetAlpha()
    -- a secret alpha or shown state cannot be tested (H29): 0 is set, and out of combat Hide called, all the same
    if ns.AnySecret(alpha) or alpha ~= 0 then region:SetAlpha(0) end
    if not InCombatLockdown() then region:Hide() end
  end

  Suppress(native.Portrait)
  Suppress(native.FrameTexture)
  for _, region in ipairs({ native:GetRegions() }) do
    if region:IsObjectType("Texture") and not region:IsObjectType("MaskTexture")
      and region:GetDrawLayer() == "BACKGROUND" then
      Suppress(region)
    end
  end
end

local function StyleCompactUnit(native, unit, artwork)
  if not native then return end
  local pet = unit == "pet"
  local health = native.HealthBar or native.healthbar or (pet and PetFrameHealthBar)
  local mana = native.ManaBar or native.manabar or (pet and PetFrameManaBar)
  if not (health and mana) then return end
  local barEdge = pet and "RIGHT" or "LEFT"
  local portraitEdge = pet and "LEFT" or "RIGHT"
  local width, height = 120, 36
  local selfPreview = unit == "targettarget" and TargetFrame and EventRegistry
  local f = CreateFrame("Frame", nil, selfPreview and TargetFrame or native)
  f:SetSize(width, height)
  f:SetPoint("CENTER", native, "CENTER")
  f:EnableMouse(false)
  if selfPreview then
    -- a secret level of the game's frame is not counted with (H29): the new frame keeps the level it was made with,
    -- above TargetFrame (H51)
    local level = native:GetFrameLevel()
    if not ns.AnySecret(level) then f:SetFrameLevel(level + 1) end
  end
  f.unit, f.side = unit, pet and -1 or 1
  f.stockHealth, f.stockPower = health, mana

  local function FitArtwork()
    if InCombatLockdown() then return end
    local w, h = native:GetSize()
    local nativeScale, parentScale = native:GetEffectiveScale(), f:GetParent():GetEffectiveScale()
    if ns.AnySecret(w, h, nativeScale, parentScale) then return end
    if w > 0 and h > 0 then
      local relativeScale = nativeScale / parentScale
      f:SetScale(math.min(1, w / width, h / height) * relativeScale)
    end
  end
  local fitHook = ns.Guard("unit frame size", FitArtwork)
  native:HookScript("OnSizeChanged", fitHook)
  ns.On("PLAYER_REGEN_ENABLED", fitHook)
  FitArtwork()

  local hp = CreateStatusBar(f, 92, 14, f.side, "hp")
  hp:SetPoint(barEdge, f, barEdge, f.side, 2)
  local power = CreateStatusBar(f, 86, 5, f.side, "pw")
  power:SetPoint("TOP" .. barEdge, hp, "BOTTOM" .. barEdge, f.side * 3, 0)
  f.power = power
  local name = hp.over:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  name:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  name:SetTextColor(1, 1, 1)
  name:SetJustifyH("CENTER")
  name:SetWordWrap(false)
  name:SetPoint("LEFT", hp, "LEFT", pet and 10 or 7, 0)
  name:SetPoint("RIGHT", hp, "RIGHT", pet and -7 or -10, 0)

  local portrait = ns.HexFrame(f, 34)
  portrait:SetPoint(portraitEdge, f, portraitEdge)
  portrait:SetFrameLevel(hp.over:GetFrameLevel() + 1)
  portrait.over:SetFrameLevel(portrait:GetFrameLevel() + 2)
  portrait.glow:SetAlpha(0.32)
  local image = portrait:CreateTexture(nil, "ARTWORK")
  image:SetPoint("TOPLEFT", 3, -3)
  image:SetPoint("BOTTOMRIGHT", -3, 3)
  ns.Mask(portrait, "hex", image)

  local function UpdateHealthAndName()
    local displayUnit = f.unit
    if not UnitExists(displayUnit) then return end
    CopyBarValue(hp, f.stockHealth, UnitHealth(displayUnit), UnitHealthMax(displayUnit))
    pcall(function()
      name:SetText(UnitIsDeadOrGhost(displayUnit) and (DEAD or "Dead") or ns.FullName(displayUnit))
    end)
  end

  local function Refresh()
    if not pet then HideNativeCompactPortrait(native, artwork) end
    local displayUnit = f.unit
    if not UnitExists(displayUnit) then return end
    local r, g, b
    if pet then r, g, b = PetColor() else r, g, b = UnitColor(displayUnit) end
    Gradient(hp:GetStatusBarTexture(), r, g, b, f.side > 0)
    hp.border:SetVertexColor(r, g, b, 0.9)
    power.border:SetVertexColor(r, g, b, 0.9)
    portrait.border:SetVertexColor(r, g, b)
    portrait.glow:SetVertexColor(r, g, b)
    SetPortraitTexture(image, displayUnit)
    UpdateHealthAndName()
    UpdatePower(f)
  end

  f.stockHealth:HookScript("OnValueChanged", ns.Guard("unit frame health", UpdateHealthAndName))
  f.stockPower:HookScript("OnValueChanged", ns.Guard("unit frame power", function()
    if UnitExists(f.unit) then UpdatePower(f) end
  end))
  -- the hook, the events and the preview below make the game's portrait art transparent: one guard for them all
  local refreshHook = ns.Guard("small unit frame look", Refresh)
  native:HookScript("OnShow", refreshHook)
  local events = CreateFrame("Frame")
  if pet then
    events:RegisterUnitEvent("UNIT_PET", "player")
    pcall(events.RegisterUnitEvent, events, "UNIT_HAPPINESS", unit)
  else
    if unit == "focustarget" then
      events:RegisterUnitEvent("UNIT_TARGET", "focus")
      events:RegisterEvent("PLAYER_FOCUS_CHANGED")
    else
      events:RegisterUnitEvent("UNIT_TARGET", "target")
      events:RegisterEvent("PLAYER_TARGET_CHANGED")
    end
    ns.On("PLAYER_REGEN_ENABLED", ns.Guard("small unit frame look", function()
      HideNativeCompactPortrait(native, artwork)
    end))
  end
  for _, event in ipairs({ "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "UNIT_FACTION", "UNIT_NAME_UPDATE", "UNIT_DISPLAYPOWER" }) do
    pcall(events.RegisterUnitEvent, events, event, unit)
  end
  events:SetScript("OnEvent", refreshHook)
  ns.On("PLAYER_ENTERING_WORLD", refreshHook)

  if selfPreview then
    local preview = false
    -- SetShown takes no secret value from addon code, and f's alpha belongs to the fades (FadeRegister below), so a
    -- secret shown state of the game's frame cannot reach f (H29): that pass leaves f as it is, the next one reads
    -- it again (H49)
    local function UpdateVisibility()
      local shown = preview or native:IsShown()
      if ns.AnySecret(shown) then return end
      f:SetShown(shown)
    end
    local function UpdateSelfPreview()
      local show = false
      if ns.IsLayoutEditing() and ns.ShowTargetOfTarget() then
        local selfTarget = UnitIsUnit("target", "player")
        show = (not issecretvalue or not issecretvalue(selfTarget)) and selfTarget == true
      end
      if show == preview then return end
      preview = show
      -- The secure target-of-target button stays under the game's visibility rules.
      f.unit, f.stockHealth, f.stockPower = unit, health, mana
      if show then f.unit, f.stockHealth, f.stockPower = "player", nil, nil end
      UpdateVisibility()
      refreshHook()
    end
    local visibilityHook = ns.Guard("target of target preview", UpdateVisibility)
    native:HookScript("OnShow", visibilityHook)
    native:HookScript("OnHide", visibilityHook)
    local previewHook = ns.Guard("target of target preview", UpdateSelfPreview)
    EventRegistry:RegisterCallback("EditMode.Enter", previewHook, f)
    EventRegistry:RegisterCallback("EditMode.Exit", previewHook, f)
    ns.On("PLAYER_TARGET_CHANGED", previewHook)
    ns.On("PLAYER_REGEN_DISABLED", previewHook)
    ns.On("PLAYER_REGEN_ENABLED", previewHook)
    ns.On("CVAR_UPDATE", ns.Guard("target of target preview", function(_, name)
      if name == TARGET_OF_TARGET_CVAR then UpdateSelfPreview() end
    end))
    UpdateVisibility()
    UpdateSelfPreview()
  end

  artwork[health], artwork[mana] = true, true
  for _, key in ipairs({ "Portrait", "FrameTexture", "Name" }) do
    local region = native[key]
    if region then artwork[region] = true end
  end
  if pet then
    for _, key in ipairs({ "PetPortrait", "PetFrameTexture", "PetName", "PetFrameFlash", "PetAttackModeTexture" }) do
      local region = _G[key]
      if region then artwork[region] = true end
    end
  end
  ns.FadeRegister("units", f, nil, native)
  Refresh()
end


-- ---------- indicators on the big portraits ----------
-- What Blizzard's frames showed on their portraits: resting / in combat (player), group leader, raid marker.
-- Corners of the flat-top portrait: the level badge sits bottom-outer, the state icon top-outer, the leader
-- crown top-inner, the raid marker on the top edge.

local function AddIndicators(f)
  local pf, side = f.portrait, f.side
  local layer = CreateFrame("Frame", nil, pf.over)
  layer:SetAllPoints(pf)
  layer:SetFrameLevel(pf.over:GetFrameLevel() + 2)

  f.raid = layer:CreateTexture(nil, "OVERLAY")
  f.raid:SetSize(18, 18)
  f.raid:SetPoint("CENTER", pf, "CENTER", 0, 37)
  f.raid:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
  f.raid:Hide()

  f.leader = layer:CreateTexture(nil, "OVERLAY")
  f.leader:SetSize(15, 15)
  f.leader:SetPoint("CENTER", pf, "CENTER", -side * 29, 29)
  f.leader:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
  f.leader:Hide()

  if f.unit == "player" then
    f.state = layer:CreateTexture(nil, "OVERLAY")
    f.state:SetSize(22, 22)
    local nearPet = ns.db.pet
    f.state:SetPoint("CENTER", pf, "CENTER", side * (nearPet and 39 or 29), nearPet and -5 or 29)
    f.state:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
    f.state:Hide()
  end
end

local function UpdateIndicators(f)
  if not (f and f.raid) then return end
  local unit = f.unit
  if not pcall(function()
    local index = GetRaidTargetIndex(unit)
    if index then
      SetRaidTargetIconTexture(f.raid, index)
      f.raid:Show()
    else
      f.raid:Hide()
    end
  end) then f.raid:Hide() end
  if not pcall(function() f.leader:SetShown(UnitIsGroupLeader(unit) and true or false) end) then f.leader:Hide() end
  if f.state then
    if UnitAffectingCombat("player") then
      f.state:SetTexCoord(0.5, 1, 0, 0.484375) -- crossed swords
      f.state:Show()
    elseif IsResting() then
      f.state:SetTexCoord(0, 0.5, 0, 0.421875) -- zzz
      f.state:Show()
    else
      f.state:Hide()
    end
  end
end

-- ---------- combo points ----------
-- Small hexes centred above the target's health bar, lit per combo point on the target.
-- Shown only while there are combo points (Blizzard put them on its target portrait).
local function ComboPoints()
  local ok, n = pcall(function()
    if GetComboPoints then return GetComboPoints("player", "target") end
    return UnitPower("player", Enum.PowerType.ComboPoints)
  end)
  return (ok and type(n) == "number") and n or 0
end

local function CreateComboPips()
  local target = blocks.target
  if not target then return end
  local MAX, size, gap = 5, 12, 2
  local f = CreateFrame("Frame", nil, target)
  f:SetAllPoints(target)
  f:Hide()
  local pips = {}
  for i = 1, MAX do
    local p = CreateFrame("Frame", nil, f)
    p:SetSize(size, size)
    p:SetPoint("BOTTOM", target.health, "TOP", (i - (MAX + 1) / 2) * (size + gap), 3)
    p.bg = ns.Tex(p, "BACKGROUND", "hex", size, size, 0.05, 0.06, 0.09, 0.9)
    p.fill = ns.Tex(p, "ARTWORK", "hex", size - 3, size - 3, 1, 0.82, 0.25, 1)
    p.border = ns.Tex(p, "OVERLAY", ns.HexBorder(size), size, size, 0.36, 0.39, 0.48, 1)
    pips[i] = p
  end
  -- the height of this row above the health bar, kept free by the target's auras when they are above it (Auras.lua,
  -- H55): for the classes with combo points only, so the auras keep their place when the first point appears
  local _, class = UnitClass("player")
  if class == "ROGUE" or class == "DRUID" then target.comboRowHeight = 3 + size end
  local function Update()
    local n = UnitExists("target") and ComboPoints() or 0
    f:SetShown(n > 0)
    for i, p in ipairs(pips) do
      local lit = i <= n
      p.fill:SetShown(lit)
      if lit then p.border:SetVertexColor(1, 0.82, 0.25) else p.border:SetVertexColor(0.36, 0.39, 0.48) end
    end
  end
  for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UNIT_COMBO_POINTS", "COMBO_TARGET_CHANGED", "PLAYER_ENTERING_WORLD" }) do
    ns.On(e, Update)
  end
  -- the player's power only: on a frame of its own, so the client does not send it every unit's power (H11)
  local power = CreateFrame("Frame")
  pcall(power.RegisterUnitEvent, power, "UNIT_POWER_FREQUENT", "player")
  power:SetScript("OnEvent", Update)
  Update()
end

-- ---------- nameplates: your pet's narrower, other players' pets and companions hidden ----------
-- The game's nameplate draws its bars against the edges of its inner unit frame, which spans the whole
-- plate. For your pet that inner frame is narrowed around the plate's middle (width: /hexhud petwidth), so
-- the game's own plate, look and health bar included, just gets narrower. Other players' friendly pets
-- get a transparent plate. Plates are reused for other units: each one is put back as the game had it when
-- its unit goes away. Inside dungeons the game locks friendly nameplates away from addons: there they stay
-- as the game draws them.

local function PlateFor(unit)
  local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
  return ok and plate or nil
end

local function Is(unit, other)
  local ok, same = pcall(function() return UnitIsUnit(unit, other) and true or false end)
  return ok and same
end

local function IsOtherPlayersPetOrCompanion(unit)
  local ok, result = pcall(function()
    if UnitIsPlayer(unit) or UnitIsUnit(unit, "pet") or not UnitIsFriend("player", unit) then return false end
    if UnitIsOtherPlayersBattlePet and UnitIsOtherPlayersBattlePet(unit) then return true end
    if UnitIsOtherPlayersPet then return UnitIsOtherPlayersPet(unit) and true or false end
    return UnitPlayerControlled(unit) and true or false
  end)
  return ok and result
end

local function SetupNameplates()
  local narrowed = {} -- plate -> its unit frame, narrowed by HexHUD
  local hidden, hiddenUnits = {}, {} -- plate -> saved appearance, unit token -> plate
  local retry -- a plate could not be changed in combat: all plates are redone when it ends

  local function Usable(uf)
    return type(uf) == "table" and uf.SetPoint and not (uf.IsForbidden and uf:IsForbidden())
      and not (uf:IsProtected() and InCombatLockdown())
  end

  local function Restore(plate)
    local uf = narrowed[plate]
    if uf then
      if plate.UnitFrame ~= uf then
        -- the game took the unit frame back into its pool (that clears its anchors) or gave the plate
        -- another one, which it lays out itself: anchoring the old frame to this plate would misplace it
        narrowed[plate] = nil
      elseif Usable(uf) then
        uf:ClearAllPoints()
        uf:SetAllPoints(plate)
        narrowed[plate] = nil
      elseif InCombatLockdown() then
        retry = true -- the record stays until the width can be put back
      else
        narrowed[plate] = nil
      end
    end
    local saved = hidden[plate]
    if saved then
      hidden[plate] = nil
      hiddenUnits[saved.unit] = nil
      if not (saved.frame.IsForbidden and saved.frame:IsForbidden()) then
        saved.frame:SetAlpha(saved.alpha)
      end
    end
  end

  local function Narrow(plate)
    local uf = plate.UnitFrame
    if not Usable(uf) then
      if InCombatLockdown() then retry = true end
      return
    end
    uf:ClearAllPoints()
    uf:SetPoint("TOP", plate, "TOP")
    uf:SetPoint("BOTTOM", plate, "BOTTOM")
    uf:SetWidth(ns.db.petPlateWidth or 70)
    narrowed[plate] = uf
  end

  local function Apply(unit)
    local plate = PlateFor(unit)
    if not plate or not plate.UnitFrame then return end -- locked (dungeon) or gone
    if ns.db.petPlate and Is(unit, "pet") then
      Narrow(plate)
    elseif ns.db.hideOtherPets and IsOtherPlayersPetOrCompanion(unit) and not hidden[plate] then
      local uf = plate.UnitFrame
      if not (uf.IsForbidden and uf:IsForbidden()) then
        local alpha = uf:GetAlpha()
        if not (issecretvalue and issecretvalue(alpha)) then
          uf:SetAlpha(0)
          hidden[plate] = { frame = uf, alpha = alpha, unit = unit }
          hiddenUnits[unit] = plate
        end
      end
    end
  end

  local function RestoreAll()
    for plate in pairs(narrowed) do Restore(plate) end
    for plate in pairs(hidden) do Restore(plate) end
  end

  -- The events and the timer go through ns.Guard (Core.lua). If they stop on an error, every plate HexHUD changed
  -- is put back; a protected one in combat keeps its width until the game lays it out again.
  local GUARD = "pet nameplates"
  local applyLater = ns.Guard(GUARD, Apply, RestoreAll)

  local function OnAdded(unit)
    Apply(unit)
    -- the game lays the plate out on the same event; make sure HexHUD's change comes after it
    C_Timer.After(0, function() applyLater(unit) end)
  end

  local function OnRemoved(unit)
    local plate = hiddenUnits[unit] or PlateFor(unit)
    if plate then Restore(plate) end
  end

  -- every plate on screen again (after a setting changed)
  function ns.RefreshNameplates()
    RestoreAll()
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or type(plates) ~= "table" then return end
    for _, plate in pairs(plates) do
      local unit = plate.GetUnit and plate:GetUnit() or plate.unitToken or (plate.UnitFrame and plate.UnitFrame.unit)
      if unit then Apply(unit) end
    end
  end

  ns.On("NAME_PLATE_UNIT_ADDED", ns.Guard(GUARD, function(_, unit) OnAdded(unit) end))
  ns.On("NAME_PLATE_UNIT_REMOVED", ns.Guard(GUARD, function(_, unit) OnRemoved(unit) end))
  ns.On("UNIT_PET", ns.Guard(GUARD, function(_, owner) if owner == "player" then ns.RefreshNameplates() end end))
  ns.On("PLAYER_REGEN_ENABLED", ns.Guard(GUARD, function()
    if not retry then return end
    retry = nil
    ns.RefreshNameplates()
  end))
  ns.RefreshNameplates()
end

function ns.InitUnits()
  MigrateTargetOfTarget()
  ns.On("PLAYER_REGEN_ENABLED", MigrateTargetOfTarget)
  if C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlates then SetupNameplates() end
  if not ns.db.units then return end
  local player = CreateBlock("player", -1, PlayerFrame)
  local target = CreateBlock("target", 1, TargetFrame)
  local focus = CreateBlock("focus", 1, FocusFrame)
  local artwork, bossThreat = {}, {}
  local function BindArtwork(block, native)
    if not block then return end
    AddIndicators(block)
    local regions, health, power = StockArtwork(native, block.unit)
    block.stockHealth, block.stockPower = health, power
    if health then
      health:HookScript("OnValueChanged", ns.Guard("unit frame health", function() UpdateHealth(block) end))
    end
    if power then
      power:HookScript("OnValueChanged", ns.Guard("unit frame power", function() UpdatePower(block) end))
    end
    for region in pairs(regions) do artwork[region] = true end
  end
  BindArtwork(player, PlayerFrame)
  if player and PlayerFrame then
    local content = PlayerFrame.PlayerFrameContent
    local main = content and content.PlayerFrameContentMain
    local pulse = main and main.StatusTexture
    if pulse and pulse:IsObjectType("Texture") then
      local function HideStockPulse()
        pulse:Hide()
      end
      -- Blizzard rewrites this texture's alpha every frame while it is shown.
      if PlayerFrame_UpdateStatus then
        hooksecurefunc("PlayerFrame_UpdateStatus", ns.Guard("player status texture", HideStockPulse))
      end
      HideStockPulse()
    end
  end
  BindArtwork(target, TargetFrame)
  BindArtwork(focus, FocusFrame)
  StyleBossFrames(artwork, bossThreat)
  local function ReplaceArtwork()
    for region in pairs(artwork) do
      local alpha = region:GetAlpha()
      if (issecretvalue and issecretvalue(alpha)) or alpha ~= 0 then region:SetAlpha(0) end
    end
    for rim, indicator in pairs(bossThreat) do
      -- The boss's threat state can be secret from addons (UnitThreatSituation): no test on it, and SetShown takes
      -- no secret from addon code; the rim's alpha follows it instead. Its color is taken as it is.
      local shown = indicator:IsShown()
      if issecretvalue and issecretvalue(shown) then
        rim:Show()
        rim:SetAlphaFromBoolean(shown, 1, 0)
      else
        rim:SetAlpha(1)
        rim:SetShown(shown)
      end
      local r, g, b = indicator:GetVertexColor()
      rim:SetVertexColor(r, g, b)
    end
  end
  -- on a timer five times a second: an error here would repeat like one in a hook (H29); the events below use the
  -- same guard
  local replaceHook = ns.Guard("unit frame art", ReplaceArtwork)
  C_Timer.NewTicker(0.2, replaceHook)

  local function onUnit(handler)
    return function(unit)
      local f = blocks[unit]
      if f and f:IsVisible() then handler(f) end
    end
  end
  local ev, focusEvents = CreateFrame("Frame"), CreateFrame("Frame")
  for _, e in ipairs({ "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_FACTION",
    "UNIT_CLASSIFICATION_CHANGED" }) do
    pcall(ev.RegisterUnitEvent, ev, e, "player", "target")
    if focus then pcall(focusEvents.RegisterUnitEvent, focusEvents, e, "focus") end
  end
  local health, power, info = onUnit(UpdateHealth), onUnit(UpdatePower), onUnit(UpdateInfo)
  local function UnitChanged(_, event, unit)
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
      health(unit)
    elseif event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
      power(unit)
    else
      info(unit)
    end
  end
  ev:SetScript("OnEvent", UnitChanged)
  focusEvents:SetScript("OnEvent", UnitChanged)

  local function Indicators()
    UpdateIndicators(player)
    UpdateIndicators(target)
    UpdateIndicators(focus)
  end
  ns.On("PLAYER_TARGET_CHANGED", function()
    RefreshUnit("target")
    UpdateIndicators(target)
    replaceHook()
  end)
  ns.On("PLAYER_FOCUS_CHANGED", function()
    RefreshUnit("focus")
    UpdateIndicators(focus)
    replaceHook()
  end)
  ns.On("PLAYER_ENTERING_WORLD", function()
    RefreshUnit("player")
    RefreshUnit("target")
    RefreshUnit("focus")
    Indicators()
    replaceHook()
  end)
  for _, e in ipairs({ "RAID_TARGET_UPDATE", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_UPDATE_RESTING",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    ns.On(e, Indicators)
  end
  -- the player's flags only, on a frame of its own (H11)
  local flags = CreateFrame("Frame")
  pcall(flags.RegisterUnitEvent, flags, "UNIT_FLAGS", "player")
  flags:SetScript("OnEvent", function() UpdateIndicators(player) end)
  RefreshUnit("player")
  RefreshUnit("target")
  RefreshUnit("focus")
  Indicators()

  StyleCompactUnit(TargetFrame and TargetFrame.totFrame or TargetFrameToT, "targettarget", artwork)
  StyleCompactUnit(FocusFrame and FocusFrame.totFrame or FocusFrameToT, "focustarget", artwork)
  if ns.db.pet then StyleCompactUnit(PetFrame, "pet", artwork) end
  if ns.db.comboPoints then CreateComboPips() end
  ReplaceArtwork()
end

function ns.GetUnitBlock(unit) return blocks[unit] end
