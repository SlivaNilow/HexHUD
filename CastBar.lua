-- HexHUD artwork on Blizzard's cast bars. The game owns timing, visibility,
-- placement, and the visual feedback for spellcast states.
local _, ns = ...

local CAST_COLOR = { 1, 0.77, 0.3 }
local CHANNEL_COLOR = { 0.35, 1, 0.55 }
local TARGET_COLOR = { 1, 0.45, 0.25 }
local LOCKED_COLOR = { 0.62, 0.64, 0.70 }

local function StyleCastBar(bar, target, boss)
  if not bar then return end
  local crop = target and not boss and ns.L.targetCastCrop
  local shape = crop and "hp_r" or "cast"
  local outline = crop and "hp_border_r" or "cast_border"

  local bg = ns.Tex(bar, "BACKGROUND", shape, 1, 1, 0.04, 0.05, 0.08, 0.9)
  bg:SetAllPoints(bar)
  local border = ns.Tex(bar, "OVERLAY", outline, 1, 1)
  border:SetAllPoints(bar)
  local mask = bar:CreateMaskTexture()
  mask:SetTexture(ns.MEDIA .. shape, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(bar)
  local bottomEdge
  if crop then
    bg:SetTexCoord(unpack(crop))
    border:SetTexCoord(unpack(crop))
    mask:SetTexCoord(unpack(crop))
    bottomEdge = bar:CreateTexture(nil, "OVERLAY")
    bottomEdge:SetColorTexture(1, 1, 1, 1)
    bottomEdge:SetHeight(0.85)
    bottomEdge:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT")
    bottomEdge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -4, 0)
  end

  local previous
  local function ApplyArtwork()
    local fill = bar:GetStatusBarTexture()
    if fill and fill ~= previous then
      if previous then previous:RemoveMaskTexture(mask) end
      if bar.BorderMask then pcall(fill.RemoveMaskTexture, fill, bar.BorderMask) end
      fill:AddMaskTexture(mask)
      previous = fill
    end
    for _, key in ipairs({ "Background", "Border", "TextBorder" }) do
      local region = bar[key]
      if region and region:GetAlpha() ~= 0 then region:SetAlpha(0) end
    end
    local color = bar.channeling and CHANNEL_COLOR or CAST_COLOR
    if target then
      color = bar.BorderShield and bar.BorderShield:IsShown() and LOCKED_COLOR or TARGET_COLOR
    end
    border:SetVertexColor(color[1], color[2], color[3], 0.9)
    if bottomEdge then bottomEdge:SetVertexColor(color[1], color[2], color[3], 0.9) end
  end

  local text, time = bar.Text, bar.CastTimeText
  if text then
    text:ClearAllPoints()
    text:SetPoint("LEFT", bar, "LEFT", 11, 0.5)
    text:SetPoint("RIGHT", bar, "RIGHT", time and -38 or -11, 0.5)
    text:SetFont(STANDARD_TEXT_FONT, target and 9 or 10, "OUTLINE")
    text:SetJustifyH("CENTER")
    text:SetWordWrap(false)
  end
  if time then
    time:ClearAllPoints()
    time:SetPoint("RIGHT", bar, "RIGHT", -10, 0.5)
    time:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  end

  bar:HookScript("OnShow", ApplyArtwork)
  bar:HookScript("OnEvent", ApplyArtwork)
  ApplyArtwork()
end

local function AlignBossCastBar(frame, bar)
  local content = frame.TargetFrameContent
  local main = content and content.TargetFrameContentMain
  local healthContainer = main and main.HealthBarsContainer
  local health = healthContainer and healthContainer.HealthBar
  if not health then return end
  local power = main.ManaBar

  local function Align()
    if InCombatLockdown() and bar:IsProtected() then return end
    local width = health:GetWidth() * health:GetEffectiveScale() / bar:GetEffectiveScale()
    if width > 0 and math.abs(bar:GetWidth() - width) > 0.01 then bar:SetWidth(width) end
    local point, relative, relativePoint, x, y = "RIGHT", health, "LEFT", -6, 0
    if not bar.castBarOnSide then
      local bottom = power and power:IsShown() and power or health
      point, relative, relativePoint, x, y = "TOPRIGHT", bottom, "BOTTOMRIGHT", 0, -3
    end
    local oldPoint, oldRelative, oldRelativePoint, oldX, oldY = bar:GetPoint(1)
    if oldPoint == point and oldRelative == relative and oldRelativePoint == relativePoint
      and oldX == x and oldY == y and bar:GetNumPoints() == 1 then return end
    bar:ClearAllPoints()
    bar:SetPoint(point, relative, relativePoint, x, y)
  end

  if bar.AdjustPosition then hooksecurefunc(bar, "AdjustPosition", Align) end
  bar:HookScript("OnShow", Align)
  health:HookScript("OnSizeChanged", Align)
  if power then
    power:HookScript("OnShow", Align)
    power:HookScript("OnHide", Align)
  end
  ns.On("PLAYER_REGEN_ENABLED", Align)
  Align()
end

function ns.InitCastBar()
  if ns.db.castBar then
    StyleCastBar(PlayerCastingBarFrame)
    StyleCastBar(OverlayPlayerCastingBarFrame)
  end
  if ns.db.units and ns.db.targetCast then
    StyleCastBar(TargetFrame and TargetFrame.spellbar or TargetFrameSpellBar, true)
    StyleCastBar(FocusFrame and FocusFrame.spellbar or FocusFrameSpellBar, true)
    local container = BossTargetFrameContainer
    for _, frame in ipairs(container and container.BossTargetFrames or {}) do
      local bar = frame.spellbar
      if bar then
        StyleCastBar(bar, true, true)
        AlignBossCastBar(frame, bar)
      end
    end
  end
end
