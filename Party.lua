-- The regular Blizzard party frames keep their secure controls and Edit Mode layout.
local _, ns = ...
local members = {}

-- The game shows the status and colors it by the member's debuffs: the client may keep that secret from addons.
-- A secret alpha is set to 0 all the same; a secret shown state reaches the rim through its alpha (SetShown takes
-- no secret value from addon code), a secret color through SetVertexColor, which takes it.
local function RefreshDebuffRim(style)
  local status, rim = style.status, style.debuffRim
  if not status then return end
  local alpha = status:GetAlpha()
  if (issecretvalue and issecretvalue(alpha)) or alpha ~= 0 then status:SetAlpha(0) end
  local shown = status:IsShown()
  if issecretvalue and issecretvalue(shown) then
    if not rim.SetAlphaFromBoolean then return end
    rim:Show()
    rim:SetAlphaFromBoolean(shown, 1, 0)
    style.rimByAlpha = true
    local r, g, b = status:GetVertexColor()
    rim:SetVertexColor(r, g, b)
    return
  end
  if style.rimByAlpha then
    rim:SetAlpha(1)
    style.rimByAlpha = nil
  end
  rim:SetShown(shown)
  if shown then
    local r, g, b = status:GetVertexColor()
    rim:SetVertexColor(r, g, b)
  end
end

local function StyleMember(frame)
  local portrait = frame.Portrait
  if not portrait then return end
  local healthContainer = frame.HealthBarContainer
  local health = healthContainer and healthContainer.HealthBar or frame.HealthBar
  local power = frame.ManaBar
  if frame.PortraitMask then pcall(portrait.RemoveMaskTexture, portrait, frame.PortraitMask) end
  local mask = ns.Mask(frame, "hex", portrait)
  mask:SetAllPoints(portrait)

  local edge = ns.Tex(frame, "OVERLAY", ns.HexBorder(40), 1, 1, 0.8, 0.65, 0.35)
  edge:SetAllPoints(portrait)
  local badge = ns.HexFrame(frame, 17)
  badge:SetPoint("CENTER", portrait, "BOTTOMLEFT", 4, 5)
  local level = badge.over:CreateFontString(nil, "OVERLAY")
  level:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  level:SetPoint("CENTER")
  local healthEdge = ns.StyleUnitBar(health, healthContainer and healthContainer.HealthBarMask, "hp")
  local powerEdge = ns.StyleUnitBar(power, power and power.ManaBarMask, "pw")
  if health and health.Background then health.Background:SetAlpha(0) end
  if power and power.Background then power.Background:SetAlpha(0) end
  if health and frame.Name then
    local name = frame.Name
    name:ClearAllPoints()
    name:SetPoint("BOTTOMLEFT", health, "TOPLEFT", 4, 1)
    name:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", -3, 1)
    name:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    name:SetTextColor(1, 1, 1)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
  end

  -- Use the native status only as a source for the debuff color and visibility.
  local style = { edge = edge, badge = badge, level = level, healthEdge = healthEdge, powerEdge = powerEdge }
  local status = frame.PartyMemberOverlay and frame.PartyMemberOverlay.Status
  if status then
    local debuffRim = ns.Tex(frame.PartyMemberOverlay, "OVERLAY", ns.HexBorder(40), 1, 1)
    debuffRim:SetPoint("TOPLEFT", portrait, "TOPLEFT", -2, 2)
    debuffRim:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", 2, -2)
    style.status, style.debuffRim = status, debuffRim
    -- if the rim stops on an error (ns.Guard, Core.lua), the game's status shows again (alpha 1 in its template)
    style.refreshRim = ns.Guard("party debuff rim", function() RefreshDebuffRim(style) end, function()
      debuffRim:Hide()
      status:SetAlpha(1)
    end)
    if frame.UpdateAurasInternal then hooksecurefunc(frame, "UpdateAurasInternal", style.refreshRim) end
  end

  members[frame] = style
  return style
end

local function RefreshMember(frame)
  local style = members[frame]
  if not style then
    if InCombatLockdown() then return end
    style = StyleMember(frame)
    if not style then return end
  end

  -- Reused members can switch between the normal and vehicle backplates.
  if frame.Texture then frame.Texture:SetAlpha(0) end
  if frame.VehicleTexture then frame.VehicleTexture:SetAlpha(0) end
  if frame.Flash then frame.Flash:SetAlpha(0) end
  if style.refreshRim then style.refreshRim() end
  local unit = frame.unit or frame:GetAttribute("unit")
  if not unit or not UnitExists(unit) then
    if not PartyFrame.isInEditMode then
      style.badge:Hide()
      return
    end
    unit = "player"
  end
  style.badge:Show()
  pcall(function()
    local _, class = UnitClass(unit)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then
      style.edge:SetVertexColor(color.r, color.g, color.b)
      style.badge.border:SetVertexColor(color.r, color.g, color.b)
      if style.healthEdge then style.healthEdge:SetVertexColor(color.r, color.g, color.b, 0.9) end
      if style.powerEdge then style.powerEdge:SetVertexColor(color.r, color.g, color.b, 0.9) end
    end
    local level = UnitLevel(unit)
    style.level:SetText(level > 0 and level or "??")
  end)
end

function ns.InitParty()
  if not (ns.db.partyFrames and PartyFrame and PartyFrame.PartyMemberFramePool) then return end
  local function Refresh()
    for frame in PartyFrame.PartyMemberFramePool:EnumerateActive() do RefreshMember(frame) end
  end
  -- the hook and the events style the same frames: one guard (ns.Guard, Core.lua)
  local refreshHook = ns.Guard("party frames", Refresh)
  if PartyFrame.UpdateMemberFrames then
    hooksecurefunc(PartyFrame, "UpdateMemberFrames", refreshHook)
  end
  ns.On("GROUP_ROSTER_UPDATE", refreshHook)
  ns.On("PLAYER_ENTERING_WORLD", refreshHook)
  ns.On("PLAYER_REGEN_ENABLED", refreshHook)
  -- levels of the members' units only, on a frame of its own (H11): partyN, partypetN in a vehicle, the player in
  -- Edit Mode (PartyMemberFrame UpdateMember / ToVehicleArt)
  local levels = CreateFrame("Frame")
  pcall(levels.RegisterUnitEvent, levels, "UNIT_LEVEL", "player", "party1", "party2", "party3", "party4",
    "partypet1", "partypet2", "partypet3", "partypet4")
  levels:SetScript("OnEvent", refreshHook)
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, refreshHook) end)
  Refresh()
end
