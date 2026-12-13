-- HexHUD artwork on Blizzard's cast bars. The game owns timing, visibility,
-- placement, and the visual feedback for spellcast states. The target's bar is the exception: HexHUD shows its own
-- under its power bar, a copy of the game's (H56, below).
local _, ns = ...

local CAST_COLOR = { 1, 0.77, 0.3 }
local CHANNEL_COLOR = { 0.35, 1, 0.55 }
local TARGET_COLOR = { 1, 0.45, 0.25 }
local LOCKED_COLOR = { 0.62, 0.64, 0.70 }
local TARGET_RGBA = CreateColor(TARGET_COLOR[1], TARGET_COLOR[2], TARGET_COLOR[3], 0.9)
local LOCKED_RGBA = CreateColor(LOCKED_COLOR[1], LOCKED_COLOR[2], LOCKED_COLOR[3], 0.9)

-- source: the game's bar a copy (HexHUD's own target bar) takes its shield and events from; else the bar itself.
-- Returns the look's update (through ns.Guard), for a copy to call when its fill changes.
local function StyleCastBar(bar, target, boss, source)
  if not bar then return end
  local shieldOf = source or bar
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
      local locked = shieldOf.BorderShield and shieldOf.BorderShield:IsShown()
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
  shieldOf:HookScript("OnEvent", hook)
  hook()
  return hook
end

-- ---------- the target's cast bar: HexHUD's own, under HexHUD's power bar (H56, Q31) ----------
-- The game puts its bar under its own target frame, larger than HexHUD's block, and 46 px lower still with the
-- target's target shown; it puts it there again on each cast, and in combat HexHUD may not move it (the boss's, Q13).
-- So HexHUD shows a bar of its own right under its power bar (under the target's aura rows while they are below it,
-- Auras.lua), a copy of the game's made each frame while that one is shown: the cast's progress (a secret value is
-- only handed on), its text, fill, icon, shield, spark and fade. The game's bar keeps working where it is, its
-- regions at alpha 0; its frame's alpha is left alone: its fade-out reads it before it hides the bar.
local GAME_REGIONS = { "TextBorder", "Background", "BorderShield", "Icon", "Border", "Spark", "Flash", "Text" }

-- A region of the copy shown as the game's is; a secret shown state shows it, its alpha from that state (H49).
local function FollowShown(source, region)
  local shown = source:IsShown()
  if ns.AnySecret(shown) then
    region:Show()
    region:SetAlphaFromBoolean(shown, 1, 0)
  else
    region:SetShown(shown)
    region:SetAlpha(1)
  end
end

local function MirrorTargetCastBar(game)
  local block = ns.GetUnitBlock and ns.GetUnitBlock("target")
  if not (game and block and block.power and game.Text and game.Icon and game.BorderShield and game.Spark) then
    return false
  end
  local bar = CreateFrame("StatusBar", "HexHUDTargetCastBar", block)
  bar:Hide()
  bar:EnableMouse(false)
  bar.Text = bar:CreateFontString(nil, "OVERLAY")
  local icon = bar:CreateTexture(nil, "ARTWORK", nil, 1)
  local shield = bar:CreateTexture(nil, "BACKGROUND")
  local spark = bar:CreateTexture(nil, "OVERLAY", nil, 7)
  local shieldAtlas, sparkAtlas = game.BorderShield:GetAtlas(), game.Spark:GetAtlas()
  -- a secret value is tested for secrecy first: any other test on it is an error (H29)
  if not ns.AnySecret(shieldAtlas) and shieldAtlas then shield:SetAtlas(shieldAtlas) end
  if not ns.AnySecret(sparkAtlas) and sparkAtlas then spark:SetAtlas(sparkAtlas) end
  local restyle = StyleCastBar(bar, true, false, game)

  -- The sizes and places of the game's templates (TargetSpellBarTemplate, SmallCastingBarFrameTemplate), in the
  -- scale of HexHUD's block: the icon left of the bar, the shield around it, the spark on the fill's end. A secret
  -- scale keeps the last (H29).
  local A = ns.L.auras
  local step, k = A.size + A.gap, 1
  local function Place()
    local gameScale, ownScale = game:GetEffectiveScale(), block:GetEffectiveScale()
    if not ns.AnySecret(gameScale, ownScale) and ownScale > 0 then k = gameScale / ownScale end
    bar:SetSize(150 * k, 10 * k)
    icon:SetSize(20 * k, 20 * k)
    icon:ClearAllPoints()
    icon:SetPoint("RIGHT", bar, "LEFT", -2 * k, -5 * k)
    shield:SetSize(29 * k, 33 * k)
    shield:ClearAllPoints()
    shield:SetPoint("TOPLEFT", bar, "TOPLEFT", -27 * k, 4 * k)
    spark:SetSize(6 * k, 16 * k)
    bar:ClearAllPoints()
    bar:SetPoint("TOPRIGHT", block.power, "BOTTOMRIGHT", 0, -3 - (block.auraRowsBelow or 0) * step)
  end

  -- the fill: the game's atlas (or texture) when it changes, its colour each frame
  local fillAsset
  local function CopyFill()
    local fill = game:GetStatusBarTexture()
    if not fill then return end
    fill:SetAlpha(0)
    local asset = fill:GetAtlas()
    if ns.AnySecret(asset) then asset = nil elseif asset == nil then asset = fill:GetTexture() end
    if ns.AnySecret(asset) then asset = nil end
    if asset and asset ~= fillAsset then
      fillAsset = asset
      bar:SetStatusBarTexture(asset)
      spark:ClearAllPoints()
      spark:SetPoint("CENTER", bar:GetStatusBarTexture(), "RIGHT")
      if restyle then restyle() end
    end
    bar:SetStatusBarColor(game:GetStatusBarColor())
  end

  -- each frame while shown: no closures or tables (H11)
  local function Update()
    for i = 1, #GAME_REGIONS do
      local region = game[GAME_REGIONS[i]]
      if region then region:SetAlpha(0) end
    end
    CopyFill()
    bar:SetMinMaxValues(game:GetMinMaxValues())
    bar:SetValue(game:GetValue())
    bar.Text:SetText(game.Text:GetText())
    icon:SetTexture(game.Icon:GetTexture())
    FollowShown(game.Icon, icon)
    FollowShown(game.BorderShield, shield)
    FollowShown(game.Spark, spark)
    bar:SetAlpha(game:GetAlpha())
  end

  -- An error stops the copy (ns.Guard, Core.lua): it hides, and the game's bar gets its regions back where it is
  -- (the flash excepted: the game sets its alpha itself).
  local kept = {}
  for _, key in ipairs(GAME_REGIONS) do
    local region = game[key]
    local alpha = region and key ~= "Flash" and region:GetAlpha()
    if not ns.AnySecret(alpha) and alpha then kept[region] = alpha end
  end
  local function GiveBack()
    bar:Hide()
    for region, alpha in pairs(kept) do region:SetAlpha(alpha) end
    local fill = game:GetStatusBarTexture()
    if fill then fill:SetAlpha(1) end
  end
  local GUARD = "target cast bar"
  bar:SetScript("OnUpdate", ns.Guard(GUARD, Update, GiveBack))
  -- post-hooks on the game's bar that only show or hide HexHUD's own (H29)
  local show = ns.Guard(GUARD, function() Place(); bar:Show(); Update() end)
  game:HookScript("OnShow", show)
  game:HookScript("OnHide", ns.Guard(GUARD, function() bar:Hide() end))
  ns.PlaceTargetCastBar = ns.Guard(GUARD, Place)
  Place()
  if ns.ShownNotSecret(game) then show() end
  return true
end

function ns.InitCastBar()
  if ns.db.castBar then
    StyleCastBar(PlayerCastingBarFrame)
    StyleCastBar(OverlayPlayerCastingBarFrame)
  end
  if ns.db.units and ns.db.targetCast then
    local targetBar = TargetFrame and TargetFrame.spellbar or TargetFrameSpellBar
    if not MirrorTargetCastBar(targetBar) then StyleCastBar(targetBar, true) end
    StyleCastBar(FocusFrame and FocusFrame.spellbar or FocusFrameSpellBar, true)
    -- boss cast bars stay where the game puts them (owner's decision): only HexHUD's look
    local container = BossTargetFrameContainer
    for _, frame in ipairs(container and container.BossTargetFrames or {}) do
      StyleCastBar(frame.spellbar, true, true)
    end
  end
end
