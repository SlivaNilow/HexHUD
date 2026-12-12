-- Style Blizzard's health bar directly so its fill, threat colors and clicks
-- stay synchronized as the client reuses nameplates.
local _, ns = ...
local visible, overlays = {}, setmetatable({}, { __mode = "k" })
local pending = {}
local BAR_SHAPE = "hp_l"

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
  overlay:SetFrameLevel(math.max(unitFrame:GetFrameLevel(), health:GetFrameLevel()) + 8)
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
  for _, key in ipairs({ "bgTexture", "selectedBorder", "deselectedOverlay" }) do
    local region = health[key]
    if region then
      if bar.hidden[region] == nil then bar.hidden[region] = region:GetAlpha() end
      region:SetAlpha(0)
    end
  end
  bar.track:Show()
  bar.sheen:Show()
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
  ns.On("NAME_PLATE_UNIT_ADDED", function(_, unit)
    if Active() then QueueAdd(unit) end
  end)
  ns.On("NAME_PLATE_UNIT_REMOVED", function(_, unit) Remove(unit) end)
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
  ns.On("PLAYER_ENTERING_WORLD", ns.RefreshPlateSkin)
  ns.On("ADDON_LOADED", function(_, name)
    if name == "EllesmereUINameplates" then ns.RefreshPlateSkin() end
  end)
  ns.RefreshPlateSkin()
end
