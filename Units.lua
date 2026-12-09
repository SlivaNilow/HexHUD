-- Player (left) and target (right): hexagon portrait, health bar with the power bar attached below it,
-- level badge, and small portraits for the pet and target-of-target. Same design as HexPad.
-- Clicks: secure unit buttons over them (target / the game's menu), the game's frames are made click-through
-- while transparent (Hider.lua). Health can be a secret value on
-- some clients: it is only passed to SetValue / SetText, and anything that can fail is in a pcall.

local _, ns = ...
local T = ns.Translate
local L, root = ns.L, ns.root

local SMOOTH = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local blocks = {}

-- Mouse click areas: left-click targets the unit, right-click opens the game's menu for it, hovering shows the
-- tooltip. Secure unit buttons anchored to the root (not to the block, which is shown and hidden in combat).
-- Units other than the player follow their unit through RegisterUnitWatch, also in combat.
local function ClickArea(unit, w, h, level, x, y)
  local b = CreateFrame("Button", nil, root, "SecureUnitButtonTemplate")
  b:SetSize(w, h)
  if x then ns.AnchorForUnitPlacement(b, x, y) end
  b:SetFrameLevel(level)
  b:SetAttribute("unit", unit)
  b:SetAttribute("*type1", "target")
  b:SetAttribute("*type2", "togglemenu")
  b:RegisterForClicks("AnyUp")
  b:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip_SetDefaultAnchor(GameTooltip, self)
    GameTooltip:SetUnit(unit)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)
  if unit ~= "player" then RegisterUnitWatch(b) end
  return b
end

local function SetBar(bar, cur, max)
  pcall(bar.SetMinMaxValues, bar, 0, max)
  if not (SMOOTH and pcall(bar.SetValue, bar, cur, SMOOTH)) then pcall(bar.SetValue, bar, cur) end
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

local function CreateBlock(unit, side)
  local P, H, W = L.portrait, L.health, L.power
  local f = CreateFrame("Frame", nil, root)
  f:SetAllPoints()
  f.unit, f.side = unit, side

  -- health
  local hp = CreateStatusBar(f, H.w, H.h, side, "hp")
  ns.AnchorForUnitPlacement(hp, side * H.x, H.y)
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
  ns.AnchorForUnitPlacement(pw, side * W.x, W.y)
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
  ns.AnchorForUnitPlacement(pf, side * P.x, P.y)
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

  -- portrait, health and power can be clicked
  local level = pf.over:GetFrameLevel() + 5
  ClickArea(unit, size, size, level, side * P.x, P.y)
  ClickArea(unit, H.w, H.h, level, side * H.x, H.y)
  ClickArea(unit, W.w, W.h, level, side * W.x, W.y)

  blocks[unit] = f
  ns.FadeRegister("units", f, nil, pf)
  ns.FadeRegister("units", hp, function() end, hp) -- hp only counts for mouse-over; f fades it
  return f
end

local function UpdateHealth(f)
  local unit, hp = f.unit, f.health
  local health = UnitHealth(unit)
  SetBar(hp, health, UnitHealthMax(unit))
  if UnitIsDeadOrGhost(unit) then
    hp.text:SetText(UnitIsGhost(unit) and T("Ghost") or T("Dead"))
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
  SetBar(pw, UnitPower(unit, ptype), UnitPowerMax(unit, ptype))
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

local function UpdateTarget()
  local f = blocks.target
  if UnitExists("target") then
    f:Show()
    UpdateInfo(f)
  else
    f:Hide()
  end
end

-- ---------- small units: target of target and pet ----------
-- A small hexagon portrait above the big one, with name and a thin health bar towards the middle:
-- target of target on the right, the pet on the left (Blizzard's pet frame is a child of the player frame,
-- so it went transparent with it). There are no reliable events for "the target's target changed", so both
-- are checked a few times per second.

-- pet happiness (hunters on clients that have it): unhappy red, content yellow, happy green
local HAPPINESS = { { 0.95, 0.30, 0.30 }, { 1.00, 0.82, 0.25 }, { 0.35, 1.00, 0.55 } }
local function PetColor()
  local ok, happiness = pcall(function() return GetPetHappiness and GetPetHappiness() end)
  local c = ok and happiness and HAPPINESS[happiness]
  if c then return c[1], c[2], c[3] end
  return UnitColor("pet")
end

local function CreateSmallUnit(unit, side, colorFn)
  local P = L.portrait
  local size, barW = 34, 96
  colorFn = colorFn or function() return UnitColor(unit) end

  local f = CreateFrame("Frame", nil, root)
  f:SetAllPoints()
  f.unit = unit

  local pf = ns.HexFrame(f, size)
  pf.over:SetFrameLevel(pf:GetFrameLevel() + 3)
  pf.portrait = pf:CreateTexture(nil, "ARTWORK")
  pf.portrait:SetSize(size - 6, size - 6)
  pf.portrait:SetPoint("CENTER")
  ns.Mask(pf, "hex", pf.portrait)
  pf.glow:SetAlpha(0.35)
  f.portrait = pf

  local portraitEdge = side > 0 and "RIGHT" or "LEFT"
  local barNearEdge = side > 0 and "LEFT" or "RIGHT"
  local barGap = 4
  local hp = CreateFrame("StatusBar", nil, f)
  hp:SetSize(barW, 6)
  hp:SetPoint(barNearEdge, pf, portraitEdge, side * barGap, 0)
  hp:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  hp:SetReverseFill(side < 0)
  hp.bg = hp:CreateTexture(nil, "BACKGROUND")
  hp.bg:SetAllPoints()
  hp.bg:SetColorTexture(0.04, 0.05, 0.08, 0.9)
  f.health = hp

  f.name = f:CreateFontString(nil, "OVERLAY")
  f.name:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
  f.name:SetPoint("BOTTOM" .. barNearEdge, hp, "TOP" .. barNearEdge, 0, 3)
  f.name:SetWidth(barW)
  f.name:SetJustifyH(barNearEdge)
  f.name:SetWordWrap(false)

  local level = pf.over:GetFrameLevel() + 5
  local portraitClick = ClickArea(unit, size, size, level)
  local barOffset = size / 2 + barGap
  local barClick = ClickArea(unit, barW, 22, level)

  local bevelNormalX = math.sqrt(3) / 2
  local bevelClearance = (P.r + size / 2) * bevelNormalX + 3
  local placement, parentY, mainX, fittedX, fittedWidth
  local function FitPortrait()
    if InCombatLockdown() then return end
    local centerX = root:GetCenter()
    if not centerX then return end
    local screenWidth = UIParent:GetWidth() * UIParent:GetEffectiveScale() / root:GetEffectiveScale()
    local space = (side < 0 and centerX or screenWidth - centerX) - 6
    local portraitX, portraitY = mainX, parentY + 64
    if placement ~= "bottom" then
      -- On narrow screens, slide along the bevel before shortening the outward bar.
      local idealX = mainX + bevelClearance * bevelNormalX
      portraitX = math.min(idealX, math.max(mainX, space - barOffset - 20))
      portraitY = parentY + 2 * (bevelClearance - (portraitX - mainX) * bevelNormalX)
    end
    local width = math.max(1, math.min(barW, space - portraitX - barOffset))
    if portraitX == fittedX and width == fittedWidth then return end
    fittedX, fittedWidth = portraitX, width

    pf:ClearAllPoints()
    pf:SetPoint("CENTER", root, "CENTER", side * portraitX, portraitY)
    portraitClick:ClearAllPoints()
    portraitClick:SetPoint("CENTER", root, "CENTER", side * portraitX, portraitY)
    barClick:ClearAllPoints()
    barClick:SetPoint("CENTER", root, "CENTER", side * (portraitX + barOffset + width / 2), portraitY + 4)
    barClick:SetWidth(width)
    hp:SetWidth(width)
    f.name:SetWidth(width)
  end

  ns.OnUnitPlacement(function(mode, mainY)
    placement, parentY = mode, mainY
    mainX = ns.UnitX(P.x)
    fittedX, fittedWidth = nil, nil
    FitPortrait()
  end)

  local last
  local function Update()
    if not UnitExists(unit) then
      f:Hide()
      last = nil
      return
    end
    f:Show()
    FitPortrait()
    local r, g, b = colorFn()
    hp:SetStatusBarColor(r, g, b)
    pf.border:SetVertexColor(r, g, b)
    pf.glow:SetVertexColor(r, g, b)
    SetBar(hp, UnitHealth(unit), UnitHealthMax(unit))
    -- name and portrait only when the unit changes
    local ok, guid = pcall(UnitGUID, unit)
    local key = (ok and guid) or UnitName(unit)
    if not pcall(function() return key == last end) or key ~= last then
      last = key
      SetPortraitTexture(pf.portrait, unit)
      pcall(f.name.SetText, f.name, ns.FullName(unit))
    end
  end

  local wait = 0
  local ticker = CreateFrame("Frame", nil, root)
  ticker:SetScript("OnUpdate", function(_, elapsed)
    wait = wait - elapsed
    if wait > 0 then return end
    wait = 0.2
    Update()
  end)
  local function Changed() last = nil; Update() end
  ns.On(unit == "pet" and "UNIT_PET" or "PLAYER_TARGET_CHANGED", Changed)
  Update()

  blocks[unit] = f
  ns.FadeRegister("units", f, nil, pf)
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
-- Small hexes just below the outer end of the target's power bar, lit per combo point on the target.
-- Shown only while there are combo points (Blizzard put them on its target portrait).
local function ComboPoints()
  local ok, n = pcall(function()
    if GetComboPoints then return GetComboPoints("player", "target") end
    return UnitPower("player", Enum.PowerType.ComboPoints)
  end)
  return (ok and type(n) == "number") and n or 0
end

local function CreateComboPips()
  local MAX, size, gap = 5, 12, 2
  local f = CreateFrame("Frame", nil, root)
  f:SetAllPoints()
  f:Hide()
  local pips = {}
  for i = 1, MAX do
    local p = CreateFrame("Frame", nil, f)
    p:SetSize(size, size)
    ns.AnchorForUnitPlacement(p, 250 + (i - 1) * (size + gap) + size / 2, L.targetCast.y + 27)
    p.bg = ns.Tex(p, "BACKGROUND", "hex", size, size, 0.05, 0.06, 0.09, 0.9)
    p.fill = ns.Tex(p, "ARTWORK", "hex", size - 3, size - 3, 1, 0.82, 0.25, 1)
    p.border = ns.Tex(p, "OVERLAY", ns.HexBorder(size), size, size, 0.36, 0.39, 0.48, 1)
    pips[i] = p
  end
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
  ns.On("UNIT_POWER_FREQUENT", function(_, unit) if unit == "player" then Update() end end)
  Update()
  ns.FadeRegister("units", f)
end

-- ---------- nameplates: your pet's narrower, other players' pets hidden ----------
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

local function IsOtherPlayersPet(unit)
  local ok, result = pcall(function()
    if UnitIsOtherPlayersPet then return UnitIsOtherPlayersPet(unit) and true or false end
    return UnitPlayerControlled(unit) and not UnitIsPlayer(unit) and not UnitIsUnit(unit, "pet") and true or false
  end)
  if not ok or not result then return false end
  local okFriend, friend = pcall(function() return UnitIsFriend("player", unit) and true or false end)
  return okFriend and friend -- an enemy player's pet stays visible (PvP)
end

local function SetupNameplates()
  local narrowed = {} -- plate -> its unit frame, narrowed by HexHUD
  local hidden = {}   -- plate -> its unit frame, made transparent by HexHUD

  local function Usable(uf)
    return type(uf) == "table" and uf.SetPoint and not (uf.IsForbidden and uf:IsForbidden())
      and not (uf:IsProtected() and InCombatLockdown())
  end

  local function Restore(plate)
    local uf = narrowed[plate]
    if uf then
      narrowed[plate] = nil
      if Usable(uf) then
        uf:ClearAllPoints()
        uf:SetAllPoints(plate)
      end
    end
    uf = hidden[plate]
    if uf then
      hidden[plate] = nil
      uf:SetAlpha(1)
    end
  end

  local function Narrow(plate)
    local uf = plate.UnitFrame
    if not Usable(uf) then return end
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
    elseif ns.db.hideOtherPets and IsOtherPlayersPet(unit) and not hidden[plate] then
      plate.UnitFrame:SetAlpha(0)
      hidden[plate] = plate.UnitFrame
    end
  end

  local function OnAdded(unit)
    Apply(unit)
    -- the game lays the plate out on the same event; make sure HexHUD's change comes after it
    C_Timer.After(0, function() Apply(unit) end)
  end

  local function OnRemoved(unit)
    local plate = PlateFor(unit)
    if plate then Restore(plate) end
  end

  -- every plate on screen again (after a setting changed)
  function ns.RefreshNameplates()
    for plate in pairs(narrowed) do Restore(plate) end
    for plate in pairs(hidden) do Restore(plate) end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or type(plates) ~= "table" then return end
    for _, plate in ipairs(plates) do
      local unit = plate.GetUnit and plate:GetUnit()
      if unit then Apply(unit) end
    end
  end

  ns.On("NAME_PLATE_UNIT_ADDED", function(_, unit) OnAdded(unit) end)
  ns.On("NAME_PLATE_UNIT_REMOVED", function(_, unit) OnRemoved(unit) end)
  ns.On("UNIT_PET", function(_, owner) if owner == "player" then ns.RefreshNameplates() end end)
  ns.RefreshNameplates()
end

function ns.InitUnits()
  if not ns.db.units then return end
  local player = CreateBlock("player", -1)
  local target = CreateBlock("target", 1)
  AddIndicators(player)
  AddIndicators(target)

  local function onUnit(handler)
    return function(unit)
      local f = blocks[unit]
      if f and f:IsShown() then handler(f) end
    end
  end
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_FACTION",
    "UNIT_CLASSIFICATION_CHANGED" }) do
    pcall(ev.RegisterUnitEvent, ev, e, "player", "target")
  end
  local health, power, info = onUnit(UpdateHealth), onUnit(UpdatePower), onUnit(UpdateInfo)
  ev:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
      health(unit)
    elseif event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
      power(unit)
    else
      info(unit)
    end
  end)

  local function Indicators()
    UpdateIndicators(player)
    UpdateIndicators(target)
  end
  ns.On("PLAYER_TARGET_CHANGED", function()
    UpdateTarget()
    UpdateIndicators(target)
  end)
  ns.On("PLAYER_ENTERING_WORLD", function()
    UpdateInfo(player)
    UpdateTarget()
    Indicators()
  end)
  for _, e in ipairs({ "RAID_TARGET_UPDATE", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_UPDATE_RESTING",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    ns.On(e, Indicators)
  end
  ns.On("UNIT_FLAGS", function(_, unit) if unit == "player" then UpdateIndicators(player) end end)
  UpdateInfo(player)
  UpdateTarget()
  Indicators()

  if ns.db.targetTarget then CreateSmallUnit("targettarget", 1) end
  if ns.db.pet then CreateSmallUnit("pet", -1, PetColor) end
  if ns.db.comboPoints then CreateComboPips() end
  if ns.db.petPlate or ns.db.hideOtherPets then SetupNameplates() end
end
