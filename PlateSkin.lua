-- Style Blizzard's health bar directly so its fill, threat colors and clicks
-- stay synchronized as the client reuses nameplates. The cast bar goes under
-- it in the same look.
local _, ns = ...
local visible, overlays = {}, setmetatable({}, { __mode = "k" })
local pending = {}
local BAR_SHAPE = "hp_l"
local CAST_GAP, CAST_ICON_GAP, CAST_TEXT_INSET, CAST_FONT_SIZE = 3, 2, 10, 9
local CAST_SPARK_EXTRA = 8 -- the game's CAST_BAR_SPARK_EXTRA_HEIGHT (Blizzard_NamePlateUnitFrame.lua)
local CAST_HIDDEN = { "Background", "Border" }
-- "this cast is aimed at you": the game's outline in the bar's shape, its pink kept (owner's decision, Q29)
local CAST_TARGET_ATLAS, CAST_TARGET_COLOR = "ui-hud-nameplates-targetedbyenemy", { 1, 0.35, 0.45 }
local castFailed

local function Active()
  return ns.db.plateSkin
end

local function UnitFrame(plate)
  return plate.UnitFrame or plate.unitFrame or (plate.GetUnitFrame and plate:GetUnitFrame())
end

local function HealthBar(frame)
  local container = frame.HealthBarsContainer
  local bar = (container and (container.healthBar or container.HealthBar)) or frame.healthBar or frame.HealthBar
  return bar and (bar.HealthBar or bar.healthBar or bar)
end

local function NewOverlay(unitFrame, health)
  local overlay = CreateFrame("Frame", nil, health)
  -- a secret level of the plate is not counted with (H29): the new frame keeps the level it was made with, above
  -- the health bar (H51)
  local frameLevel, healthLevel = unitFrame:GetFrameLevel(), health:GetFrameLevel()
  if not ns.AnySecret(frameLevel, healthLevel) then
    overlay:SetFrameLevel(math.max(frameLevel, healthLevel) + 8)
  end
  overlay:EnableMouse(false)
  overlay:SetAllPoints(health)
  overlay:Hide()

  local track = ns.Tex(health, "BACKGROUND", BAR_SHAPE, 1, 1, 0.07, 0.08, 0.12, 1)
  track:SetAllPoints(health)
  track:Hide()
  local mask = health:CreateMaskTexture()
  mask:SetTexture(ns.MEDIA .. BAR_SHAPE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(health)

  local sheen = health:CreateTexture(nil, "ARTWORK", nil, 1)
  sheen:SetColorTexture(1, 1, 1, 1)
  sheen:SetGradient("VERTICAL", CreateColor(0.025, 0.03, 0.06, 0.65), CreateColor(1, 0.90, 0.66, 0.33))
  sheen:AddMaskTexture(mask)
  sheen:Hide()

  local edge = ns.Tex(overlay, "OVERLAY", "hp_border_l", 1, 1)
  edge:SetAllPoints(health)
  overlay.edge = edge
  overlay.bar = { health = health, track = track, sheen = sheen, mask = mask, hidden = {} }

  local target = ns.HexFrame(overlay, 19)
  target:SetPoint("RIGHT", overlay, "LEFT", -13, 0)
  target.border:SetVertexColor(1, 0.73, 0.25)
  target.glow:SetAlpha(0.4)
  ns.Tex(target.over, "OVERLAY", "glyph_arrow", 9, 9, 1, 0.83, 0.43)
  target:Hide()
  overlay.target = target

  -- The quest mark as EllesmereUI draws it (owner's decision): the game's quest icon, left of the name above the
  -- bar (the game sets the name's left edge 4 px in from the bar's).
  local quest = overlay:CreateTexture(nil, "OVERLAY")
  quest:SetAtlas("Crosshair_Quest_64")
  quest:SetSize(20, 20)
  quest:SetPoint("BOTTOMRIGHT", overlay, "TOPLEFT", 3, 0)
  quest:Hide()
  overlay.quest = quest
  overlays[health] = overlay
  return overlay
end

local function StyleHealth(bar, enabled)
  local health = bar.health
  if not enabled then
    if bar.fill then bar.fill:RemoveMaskTexture(bar.mask); bar.fill = nil end
    for region, alpha in pairs(bar.hidden) do
      region:SetAlpha(alpha)
      bar.hidden[region] = nil
    end
    bar.track:Hide()
    bar.sheen:Hide()
    return
  end

  local fill = health.GetStatusBarTexture and health:GetStatusBarTexture() or health.barTexture
  if not fill then return end
  if bar.fill ~= fill then
    if bar.fill then bar.fill:RemoveMaskTexture(bar.mask) end
    bar.fill = fill
    fill:AddMaskTexture(bar.mask)
    bar.sheen:ClearAllPoints()
    bar.sheen:SetAllPoints(fill)
  end
  -- A secret alpha is not kept to give back (a stored secret is refused later, H29): that region stays as it is
  -- until the plate is styled again; an alpha kept already is not written over.
  for _, key in ipairs({ "bgTexture", "selectedBorder", "deselectedOverlay" }) do
    local region = health[key]
    if region then
      if bar.hidden[region] == nil then
        local alpha = region:GetAlpha()
        if not ns.AnySecret(alpha) then bar.hidden[region] = alpha end
      end
      if bar.hidden[region] ~= nil then region:SetAlpha(0) end
    end
  end
  bar.track:Show()
  bar.sheen:Show()
end

-- ---------- cast bar: under the health bar, as wide and as tall, in its look (owner's decision) ----------
-- The fill and its colors stay the game's: they tell a cast that cannot be interrupted, which the game keeps secret
-- from addons. Nothing here reads the bar's state (shown, value, type, interrupt status), it is only placed and
-- drawn around (H29).

-- Gives the bar the game's look back. Its place and size stay HexHUD's until the game lays the plate out again for
-- its next unit: the game's layout run from addon code would taint the fields it writes (classicStyleCastBar,
-- HideIconWhenNotInterruptible), and the game's own tests on the secret interrupt status that read them would then
-- fail on every cast.
local function UnstyleCast(cast)
  cast.on = nil
  if cast.fill then cast.fill:RemoveMaskTexture(cast.mask); cast.fill = nil end
  for region, alpha in pairs(cast.hidden) do
    region:SetAlpha(alpha)
    cast.hidden[region] = nil
  end
  cast.track:Hide()
  cast.edge:Hide()
  local outline = cast.bar.CastTargetIndicator
  if outline and cast.outline then
    outline:SetAtlas(CAST_TARGET_ATLAS)
    outline:SetVertexColor(1, 1, 1, 1)
    cast.outline = nil
  end
  local text = cast.bar.Text
  if text and cast.font ~= nil then
    if cast.font then text:SetFontObject(cast.font) end
    text:SetJustifyH(cast.justify)
    text:SetWordWrap(cast.wrap and true or false)
    cast.font = nil
  end
end

-- An error stops the cast bar look for the session and gives every bar the game's look back: run from the game's
-- hooks it would repeat on every cast, and a burst of errors opens the game's popup, which blocked the gamepad (H29).
-- Why the cast bar look is off, kept in the saved settings to be read after a /reload: the look stopping on an
-- error, or a plate with no cast bar where the game's layout keeps it.
local function NoteCast(reason)
  if ns.db then ns.db.plateCastNote = { time = date("%Y-%m-%d %H:%M:%S"), reason = reason } end
end

local function CastCall(fn, ...)
  if castFailed then return end
  local ok, err = pcall(fn, ...)
  if ok then return end
  castFailed = true
  NoteCast("stopped: " .. tostring(err))
  for _, overlay in pairs(overlays) do
    if overlay.cast then pcall(UnstyleCast, overlay.cast) end
  end
  ns.Print(ns.OptionsText("MSG_PLATE_CAST_STOPPED"):format(tostring(err)))
end

local function CastArtwork(cast)
  local bar = cast.bar
  local fill = bar:GetStatusBarTexture()
  if fill and fill ~= cast.fill then
    if cast.fill then cast.fill:RemoveMaskTexture(cast.mask) end
    cast.fill = fill
    fill:AddMaskTexture(cast.mask)
  end
  -- as in StyleHealth: a secret alpha is not kept, that region stays as it is until the next pass (each cast)
  for _, key in ipairs(CAST_HIDDEN) do
    local region = bar[key]
    if region then
      if cast.hidden[region] == nil then
        local alpha = region:GetAlpha()
        if not ns.AnySecret(alpha) then cast.hidden[region] = alpha end
      end
      if cast.hidden[region] ~= nil then region:SetAlpha(0) end
    end
  end
  cast.track:Show()
  cast.edge:Show()
  -- the game still decides when the outline shows; only its look changes
  local outline = bar.CastTargetIndicator
  if outline and not cast.outline then
    outline:SetTexture(ns.MEDIA .. "hp_border_l")
    outline:SetTexCoord(0, 1, 0, 1)
    outline:SetVertexColor(CAST_TARGET_COLOR[1], CAST_TARGET_COLOR[2], CAST_TARGET_COLOR[3], 1)
    cast.outline = true
  end
end

-- The game puts the bar at the plate's bottom, wider than the health bar by the level frame and not as tall. The
-- edges follow the health bar itself, as its outline does (in the classic style it sits inside its container).
local function PlaceCast(cast)
  local bar, health = cast.bar, cast.health
  if InCombatLockdown() and bar:IsProtected() then return end
  local height = health:GetHeight()
  if not height or (issecretvalue and issecretvalue(height)) or height <= 0 then return end
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -CAST_GAP)
  bar:SetPoint("TOPRIGHT", health, "BOTTOMRIGHT", 0, -CAST_GAP)
  bar:SetHeight(height)
  local icon, text, target, spark = bar.Icon, bar.Text, bar.CastTargetNameText, bar.Spark
  if icon then
    -- placed and sized only: the game decides when it shows
    icon:ClearAllPoints()
    icon:SetPoint("RIGHT", bar, "LEFT", -CAST_ICON_GAP, 0)
    icon:SetSize(height, height)
  end
  if text then
    if cast.font == nil then
      cast.font, cast.justify, cast.wrap = text:GetFontObject() or false, text:GetJustifyH(), text:CanWordWrap()
    end
    text:ClearAllPoints()
    text:SetPoint("LEFT", bar, "LEFT", CAST_TEXT_INSET, 0)
    text:SetPoint("RIGHT", bar, "RIGHT", -CAST_TEXT_INSET, 0)
    text:SetFont(STANDARD_TEXT_FONT, CAST_FONT_SIZE, "OUTLINE")
    text:SetTextHeight(CAST_FONT_SIZE) -- the game sets its own text height on every layout
    text:SetJustifyH("CENTER")
    text:SetWordWrap(false)
  end
  if target then
    -- the spell's name fills the bar: the cast's target goes under its right end, where the game's classic style
    -- puts it
    target:ClearAllPoints()
    target:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -1)
  end
  -- the classic style keeps its bar height (its health bar is as tall) and its spark, a 32 px glow
  if spark and not bar.classicStyleCastBar then spark:SetHeight(height + CAST_SPARK_EXTRA) end
  if bar.CastTargetIndicator then
    bar.CastTargetIndicator:ClearAllPoints()
    bar.CastTargetIndicator:SetAllPoints(bar)
  end
end

local function ApplyCast(cast)
  CastArtwork(cast)
  PlaceCast(cast)
end

local function NewCast(frame, health, bar)
  local cast = { health = health, bar = bar, hidden = {} }
  cast.track = ns.Tex(bar, "BACKGROUND", BAR_SHAPE, 1, 1, 0.07, 0.08, 0.12, 1)
  cast.track:SetAllPoints(bar)
  cast.track:Hide()
  cast.mask = bar:CreateMaskTexture()
  cast.mask:SetTexture(ns.MEDIA .. BAR_SHAPE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  cast.mask:SetAllPoints(bar)
  -- the health bar's usual outline color, under the game's spark
  cast.edge = ns.Tex(bar, "OVERLAY", "hp_border_l", 1, 1, 0.62, 0.49, 0.34, 0.9)
  cast.edge:SetDrawLayer("OVERLAY", -1)
  cast.edge:SetAllPoints(bar)
  cast.edge:Hide()

  -- The game lays the bar out again for every new unit and option change. Its methods are copied into each frame,
  -- so the hooks go on this bar and its unit frame. The bar's layout runs inside the unit frame's, before the health
  -- bar is placed: the unit frame's hook catches a new health bar size. One set of hooks per bar, idle while the
  -- bar is not styled.
  local function Relayout()
    if cast.on and Active() then CastCall(ApplyCast, cast) end
  end
  if bar.ApplyStyleAndAnchoring then hooksecurefunc(bar, "ApplyStyleAndAnchoring", Relayout) end
  if frame.UpdateAnchors then hooksecurefunc(frame, "UpdateAnchors", Relayout) end
  -- the game sets the fill's texture on every cast: should it ever bring a new texture, it is masked before drawing
  bar:HookScript("OnShow", function()
    if cast.on and Active() then CastCall(CastArtwork, cast) end
  end)
  return cast
end

local function AddCast(overlay, frame, health)
  local container = frame.CastBarsContainer
  local bar = (container and container.castBar) or frame.castBar
  if not (bar and bar.GetStatusBarTexture) then
    return NoteCast(("no cast bar: container %s, castBar %s"):format(tostring(container ~= nil),
      tostring(frame.castBar ~= nil)))
  end
  if bar.IsForbidden and bar:IsForbidden() then return NoteCast("cast bar forbidden") end
  overlay.cast = overlay.cast or NewCast(frame, health, bar)
  overlay.cast.on = true
  ApplyCast(overlay.cast)
end

local function QuestMob(unit)
  local lineType = Enum and Enum.TooltipDataLineType
  if C_TooltipInfo and C_TooltipInfo.GetUnit and lineType and lineType.QuestObjective then
    local tooltip = C_TooltipInfo.GetUnit(unit)
    local id
    for _, line in ipairs(tooltip and tooltip.lines or {}) do
      if line.type == lineType.QuestTitle then
        id = line.questID or line.id
      elseif line.type == lineType.QuestObjective and line.completed ~= true then
        if not id or not (C_QuestLog and C_QuestLog.IsOnQuest) or C_QuestLog.IsOnQuest(id) then return true end
      end
    end
  end
  return UnitIsQuestBoss and UnitIsQuestBoss(unit) and true or false
end

local function RefreshQuest(unit, overlay)
  local ok, quest = pcall(QuestMob, unit)
  overlay.quest:SetShown(ok and quest and true or false)
end

local function RefreshTarget(unit, overlay)
  local ok, selected, focused = pcall(function()
    return UnitIsUnit(unit, "target") and true or false, UnitIsUnit(unit, "focus") and true or false
  end)
  selected, focused = ok and selected, ok and focused
  overlay.target:SetShown(selected)
  if selected then overlay.edge:SetVertexColor(1, 0.76, 0.28, 1)
  elseif focused then overlay.edge:SetVertexColor(0.45, 0.75, 1, 1)
  else overlay.edge:SetVertexColor(0.62, 0.49, 0.34, 0.9) end
end

local function Remove(unit)
  pending[unit] = nil
  local overlay = visible[unit]
  if not overlay then return end
  visible[unit] = nil
  overlay.unit = nil
  overlay:Hide()
  StyleHealth(overlay.bar, false)
  if overlay.cast then pcall(UnstyleCast, overlay.cast) end
end

local function Add(unit)
  if not Active() then return end
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  local frame = plate and UnitFrame(plate)
  if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
  local health = HealthBar(frame)
  if not health or not health.GetFrameLevel or (health.IsForbidden and health:IsForbidden()) then return end
  local overlay = overlays[health] or NewOverlay(frame, health)
  if overlay.unit and overlay.unit ~= unit then visible[overlay.unit] = nil end
  if visible[unit] and visible[unit] ~= overlay then Remove(unit) end
  visible[unit] = overlay
  overlay.unit = unit
  StyleHealth(overlay.bar, true)
  CastCall(AddCast, overlay, frame, health)
  RefreshTarget(unit, overlay)
  RefreshQuest(unit, overlay)
  overlay:Show()
  return true
end

local function QueueAdd(unit)
  local ticket = {}
  pending[unit] = ticket
  local function TryAgain(delay)
    if pending[unit] ~= ticket or not Active() then return end
    local ok, added = pcall(Add, unit)
    if not (ok and added) and delay then
      C_Timer.After(delay, TryAgain)
    else
      pending[unit] = nil
    end
  end
  C_Timer.After(0, function() TryAgain(0.1) end)
end

function ns.RefreshPlateSkin()
  if not (Active() and C_NamePlate and C_NamePlate.GetNamePlates) then
    for unit in pairs(visible) do Remove(unit) end
    for unit in pairs(pending) do pending[unit] = nil end
    return
  end
  for _, plate in pairs(C_NamePlate.GetNamePlates()) do
    pcall(function()
      local frame = UnitFrame(plate)
      local unit = plate.GetUnit and plate:GetUnit() or plate.unitToken or (frame and frame.unit)
      if unit then
        local ok, added = pcall(Add, unit)
        if not (ok and added) then QueueAdd(unit) end
      end
    end)
  end
end

function ns.InitPlateSkin()
  if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
  -- The events that style and unstyle the plates go through ns.Guard (Core.lua): an error stops them instead of
  -- repeating on every plate (H29), and every plate gets the game's look back.
  local GUARD = "nameplate look"
  local function UnstyleAll()
    wipe(pending) -- the plates queued to be styled are not
    for unit in pairs(visible) do pcall(Remove, unit) end
  end
  ns.On("NAME_PLATE_UNIT_ADDED", ns.Guard(GUARD, function(_, unit)
    if Active() then QueueAdd(unit) end
  end, UnstyleAll))
  ns.On("NAME_PLATE_UNIT_REMOVED", ns.Guard(GUARD, function(_, unit) Remove(unit) end))
  local function RefreshSelection()
    for unit, overlay in pairs(visible) do RefreshTarget(unit, overlay) end
  end
  ns.On("PLAYER_TARGET_CHANGED", RefreshSelection)
  ns.On("PLAYER_FOCUS_CHANGED", RefreshSelection)
  -- the quest log updates in bursts, and each quest mark reads the unit's tooltip: one pass after the burst,
  -- quest marks only
  local questsQueued
  local function RefreshQuests()
    questsQueued = nil
    for unit, overlay in pairs(visible) do RefreshQuest(unit, overlay) end
  end
  ns.On("QUEST_LOG_UPDATE", function()
    if questsQueued then return end
    questsQueued = true
    C_Timer.After(0.2, RefreshQuests)
  end)
  local refreshHook = ns.Guard(GUARD, ns.RefreshPlateSkin)
  ns.On("PLAYER_ENTERING_WORLD", refreshHook)
  ns.On("ADDON_LOADED", function(_, name)
    if name == "EllesmereUINameplates" then refreshHook() end
  end)
  ns.RefreshPlateSkin()
end
