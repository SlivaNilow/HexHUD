-- Party frames in HexHUD's look (hexagon portrait, class-colored health bar, power bar, level badge), used
-- instead of the game's party frames while those are not in the raid style (Edit Mode: "Use Raid-Style Party
-- Frames" off; with it on, the game's raid-style frames are left alone). The game's party frames are only made
-- transparent and click-through (Hider.lua), never hidden or moved. Clicks: secure unit buttons (left-click
-- targets, right-click opens the game's menu), shown by the game's unit watch, also in combat.
-- Drag the column while the HUD is unlocked. /hexhud party on|off, then /reload.

local _, ns = ...
local T = ns.Translate
local root = ns.root

local N = 4
local PORTRAIT, BAR_W, HP_H, PW_H, GAP = 40, 128, 12, 5, 54
local members = {}
local column, handle

-- the game's option "Use Raid-Style Party Frames"
local function RaidStyle()
  local ok, v = pcall(function() return EditModeManagerFrame:UseRaidStylePartyFrames() end)
  if ok and v ~= nil then return v and true or false end
  local ok2, c = pcall(C_CVar.GetCVarBool, "useCompactPartyFrames")
  return ok2 and c and true or false
end

local function Wanted()
  return column ~= nil and ns.db.partyFrames and not IsInRaid() and not RaidStyle()
end
ns.PartyFramesWanted = Wanted

local function ClassColor(unit)
  local ok, r, g, b = pcall(function()
    local _, class = UnitClass(unit)
    local c = class and C_ClassColor and C_ClassColor.GetClassColor(class) or (class and RAID_CLASS_COLORS[class])
    if c then return c.r, c.g, c.b end
  end)
  if ok and r then return r, g, b end
  return 0.25, 0.85, 0.45
end

local function PowerColor(unit)
  local ok, r, g, b = pcall(function()
    local _, token = UnitPowerType(unit)
    local c = token and PowerBarColor and PowerBarColor[token]
    if c then return c.r, c.g, c.b end
  end)
  if ok and r then return r, g, b end
  return 0.2, 0.4, 1
end

local function Bar(parent, w, h)
  local bar = CreateFrame("StatusBar", nil, parent)
  bar:SetSize(w, h)
  bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  bar.bg = bar:CreateTexture(nil, "BACKGROUND")
  bar.bg:SetAllPoints()
  bar.bg:SetColorTexture(0.04, 0.05, 0.08, 0.9)
  return bar
end

local function SetBar(bar, cur, max)
  pcall(bar.SetMinMaxValues, bar, 0, max)
  pcall(bar.SetValue, bar, cur)
end

local function CreateMember(i)
  local unit = "party" .. i
  local m = CreateFrame("Frame", nil, column)
  m:SetSize(PORTRAIT + 6 + BAR_W, PORTRAIT)
  m:SetPoint("TOPLEFT", column, "TOPLEFT", 0, -(i - 1) * GAP)
  m.unit = unit
  m:Hide()

  local pf = ns.HexFrame(m, PORTRAIT)
  pf:SetPoint("LEFT")
  pf.portrait = pf:CreateTexture(nil, "ARTWORK")
  pf.portrait:SetSize(PORTRAIT - 6, PORTRAIT - 6)
  pf.portrait:SetPoint("CENTER")
  ns.Mask(pf, "hex", pf.portrait)
  pf.glow:SetAlpha(0.35)
  m.pf = pf

  -- level badge bottom-left, like the player portrait's
  local badge = ns.HexFrame(pf.over, 18)
  badge:SetPoint("CENTER", pf, "BOTTOMLEFT", 5, 5)
  badge:SetFrameLevel(pf.over:GetFrameLevel() + 2)
  badge.text = badge.over:CreateFontString(nil, "OVERLAY")
  badge.text:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  badge.text:SetPoint("CENTER", 0, 0)
  m.level = badge

  local hp = Bar(m, BAR_W, HP_H)
  hp:SetPoint("LEFT", pf, "RIGHT", 6, -2)
  m.health = hp
  local pw = Bar(m, BAR_W, PW_H)
  pw:SetPoint("TOPLEFT", hp, "BOTTOMLEFT", 0, -2)
  m.power = pw

  local over = CreateFrame("Frame", nil, hp)
  over:SetAllPoints()
  over:SetFrameLevel(hp:GetFrameLevel() + 2)
  m.hpText = over:CreateFontString(nil, "OVERLAY")
  m.hpText:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  m.hpText:SetPoint("RIGHT", -3, 0)

  m.name = m:CreateFontString(nil, "OVERLAY")
  m.name:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
  m.name:SetPoint("BOTTOMLEFT", hp, "TOPLEFT", 0, 3)
  m.name:SetWidth(BAR_W)
  m.name:SetJustifyH("LEFT")
  m.name:SetWordWrap(false)

  -- clicks: one secure unit button over portrait and bars. Anchored to the column, not to m: a frame a
  -- secure button is anchored to becomes protected too, and m:Show() / m:Hide() would be blocked in combat.
  local click = CreateFrame("Button", nil, column, "SecureUnitButtonTemplate")
  click:SetSize(PORTRAIT + 6 + BAR_W, PORTRAIT)
  click:SetPoint("TOPLEFT", column, "TOPLEFT", 0, -(i - 1) * GAP)
  click:SetFrameLevel(pf.over:GetFrameLevel() + 6)
  click:SetAttribute("unit", unit)
  click:SetAttribute("*type1", "target")
  click:SetAttribute("*type2", "togglemenu")
  click:RegisterForClicks("AnyUp")
  click:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip_SetDefaultAnchor(GameTooltip, self)
    GameTooltip:SetUnit(unit)
    GameTooltip:Show()
  end)
  click:SetScript("OnLeave", function()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)
  click:Hide()
  m.click = click
  return m
end

local function UpdateMember(m)
  local unit = m.unit
  if not UnitExists(unit) then
    if m:IsShown() then m:Hide() end
    m.key = nil
    return
  end
  if not m:IsShown() then m:Show() end
  local r, g, b = ClassColor(unit)
  m.health:SetStatusBarColor(r, g, b)
  m.pf.border:SetVertexColor(r, g, b)
  m.pf.glow:SetVertexColor(r, g, b)
  SetBar(m.health, UnitHealth(unit), UnitHealthMax(unit))
  m.power:SetStatusBarColor(PowerColor(unit))
  SetBar(m.power, UnitPower(unit), UnitPowerMax(unit))

  local connected = UnitIsConnected(unit)
  local dead = UnitIsDeadOrGhost(unit)
  if not connected then
    m.hpText:SetText(T("Offline"))
  elseif dead then
    m.hpText:SetText(T("Dead"))
  else
    pcall(function()
      local max = UnitHealthMax(unit)
      m.hpText:SetText(max and max > 0 and math.floor(UnitHealth(unit) / max * 100 + 0.5) .. "%" or "")
    end)
  end
  m.pf.portrait:SetDesaturated(not connected or dead)

  -- out of range: faded (UnitInRange can be secret or unknown: only a clear "false" fades)
  local alpha = 1
  pcall(function()
    local inRange, checked = UnitInRange(unit)
    if checked and inRange == false then alpha = 0.5 end
  end)
  if not connected then alpha = 0.5 end
  m:SetAlpha(alpha)

  local ok, guid = pcall(UnitGUID, unit)
  local key = (ok and guid) or UnitName(unit)
  if not pcall(function() return key == m.key end) or key ~= m.key then
    m.key = key
    SetPortraitTexture(m.pf.portrait, unit)
    pcall(m.name.SetText, m.name, ns.FullName and ns.FullName(unit) or UnitName(unit))
  end
  local level = UnitLevel(unit)
  m.level.text:SetText(level and level > 0 and level or "??")
end

local active
-- on / off with the raid-style option (out of combat: the click buttons are secure)
local function ApplyActive()
  if InCombatLockdown() then return end
  local want = Wanted()
  if want == active then return end
  active = want
  for _, m in ipairs(members) do
    if want then
      RegisterUnitWatch(m.click)
    else
      UnregisterUnitWatch(m.click)
      m.click:Hide()
    end
  end
  column:SetShown(want)
  ns.ApplyHider()
end

local function Place()
  if InCombatLockdown() then return end
  local p = ns.db.partyPos
  column:ClearAllPoints()
  column:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p.x, p.y)
end

local function CreateHandle()
  handle = CreateFrame("Frame", nil, column, "BackdropTemplate")
  handle:SetFrameLevel(column:GetFrameLevel() + 60)
  handle:SetPoint("TOPLEFT", column, "TOPLEFT", -4, 4)
  handle:SetPoint("BOTTOMRIGHT", column, "TOPLEFT", PORTRAIT + 6 + BAR_W + 4, -(N - 1) * GAP - PORTRAIT - 4)
  handle:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  handle:SetBackdropColor(0.35, 0.7, 1, 0.12)
  handle:SetBackdropBorderColor(0.35, 0.7, 1, 0.9)
  handle:EnableMouse(true)
  handle:Hide()
  local text = handle:CreateFontString(nil, "OVERLAY")
  text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  text:SetPoint("TOP", handle, "BOTTOM", 0, -2)
  text:SetText(T("Party"))
  local drag
  handle:SetScript("OnMouseDown", function()
    if InCombatLockdown() then return end
    local mx, my = GetCursorPosition()
    drag = { mx = mx, my = my, x = ns.db.partyPos.x, y = ns.db.partyPos.y }
  end)
  handle:SetScript("OnUpdate", function()
    if not drag then return end
    if InCombatLockdown() then drag = nil return end
    local scale = column:GetEffectiveScale()
    local mx, my = GetCursorPosition()
    ns.db.partyPos = { x = math.floor(drag.x + (mx - drag.mx) / scale + 0.5), y = math.floor(drag.y + (my - drag.my) / scale + 0.5) }
    Place()
  end)
  handle:SetScript("OnMouseUp", function() drag = nil end)
end

function ns.SetPartyUnlocked(unlocked)
  if handle then handle:SetShown(unlocked and active or false) end
end

function ns.InitParty()
  if not ns.db.partyFrames then return end
  column = CreateFrame("Frame", "HexHUDParty", root)
  column:SetSize(PORTRAIT + 6 + BAR_W, (N - 1) * GAP + PORTRAIT)
  for i = 1, N do members[i] = CreateMember(i) end
  CreateHandle()
  Place()
  ApplyActive()
  ns.SetPartyUnlocked(not ns.db.locked)

  local wait = 0
  local ticker = CreateFrame("Frame", nil, column)
  ticker:SetScript("OnUpdate", function(_, elapsed)
    wait = wait - elapsed
    if wait > 0 then return end
    wait = 0.15
    for _, m in ipairs(members) do UpdateMember(m) end
  end)
  local function Changed(_, unit)
    for _, m in ipairs(members) do
      if not unit or m.unit == unit then m.key = nil; UpdateMember(m) end
    end
  end
  ns.On("UNIT_PORTRAIT_UPDATE", Changed)
  ns.On("UNIT_NAME_UPDATE", Changed)
  for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do
    ns.On(e, function() Changed(); ApplyActive() end)
  end
  -- the raid-style option can change in Edit Mode: check now and then (out of combat)
  ns.On("PLAYER_REGEN_ENABLED", ApplyActive)
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, ApplyActive) end)
  C_Timer.NewTicker(2, ApplyActive)
  ns.FadeRegister("units", column)
end
