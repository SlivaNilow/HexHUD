-- HexHUD artwork on Blizzard's cast bars. The game owns timing, visibility,
-- placement, and the visual feedback for spellcast states.
local _, ns = ...

local CAST_COLOR = { 1, 0.77, 0.3 }
local CHANNEL_COLOR = { 0.35, 1, 0.55 }
local TARGET_COLOR = { 1, 0.45, 0.25 }
local LOCKED_COLOR = { 0.62, 0.64, 0.70 }
local TARGET_RGBA = CreateColor(TARGET_COLOR[1], TARGET_COLOR[2], TARGET_COLOR[3], 0.9)
local LOCKED_RGBA = CreateColor(LOCKED_COLOR[1], LOCKED_COLOR[2], LOCKED_COLOR[3], 0.9)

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
  local hidden = {} -- the game's art made transparent -> its own alpha, given back if the look stops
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
      if region then
        local alpha = region:GetAlpha()
        -- a secret alpha cannot be tested and is not kept (a kept secret is refused when given back, H47): a region
        -- with none kept is left as it is; one kept already, it goes to 0 all the same (H48)
        local secret = issecretvalue and issecretvalue(alpha)
        if not secret and alpha ~= 0 and hidden[region] == nil then hidden[region] = alpha end
        if hidden[region] ~= nil and (secret or alpha ~= 0) then region:SetAlpha(0) end
      end
    end
    local color = bar.channeling and CHANNEL_COLOR or CAST_COLOR
    if target then
      color = TARGET_COLOR
      -- The shield follows the cast's interrupt status, which the game keeps secret from addons, in combat or not
      -- (a city NPC's cast did it too). A test on it is an error on every cast event; a burst of them opens the
      -- game's "too many errors" popup, and its gamepad handling, run from this tainted path, was blocked (H29).
      -- The game picks the color from it instead.
      local locked = bar.BorderShield and bar.BorderShield:IsShown()
      if issecretvalue and issecretvalue(locked) then
        if border.SetVertexColorFromBoolean then
          border:SetVertexColorFromBoolean(locked, LOCKED_RGBA, TARGET_RGBA)
          if bottomEdge then bottomEdge:SetVertexColorFromBoolean(locked, LOCKED_RGBA, TARGET_RGBA) end
          return
        end
      elseif locked then
        color = LOCKED_COLOR
      end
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

  -- If the look stops on an error (ns.Guard, Core.lua), the bar gets the game's art back; its text keeps HexHUD's
  -- font and place.
  local function Unstyle()
    if previous then previous:RemoveMaskTexture(mask) end
    previous = nil
    for region, alpha in pairs(hidden) do region:SetAlpha(alpha) end
    bg:Hide()
    border:Hide()
    if bottomEdge then bottomEdge:Hide() end
  end
  local hook = ns.Guard("cast bar art", ApplyArtwork, Unstyle)
  bar:HookScript("OnShow", hook)
  bar:HookScript("OnEvent", hook)
  hook()
end

function ns.InitCastBar()
  if ns.db.castBar then
    StyleCastBar(PlayerCastingBarFrame)
    StyleCastBar(OverlayPlayerCastingBarFrame)
  end
  if ns.db.units and ns.db.targetCast then
    StyleCastBar(TargetFrame and TargetFrame.spellbar or TargetFrameSpellBar, true)
    StyleCastBar(FocusFrame and FocusFrame.spellbar or FocusFrameSpellBar, true)
    -- boss cast bars stay where the game puts them (owner's decision): only HexHUD's look
    local container = BossTargetFrameContainer
    for _, frame in ipairs(container and container.BossTargetFrames or {}) do
      StyleCastBar(frame.spellbar, true, true)
    end
  end
end
