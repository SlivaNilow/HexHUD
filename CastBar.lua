-- Slim hexagon-ended cast bars: the player's above the zone name, the target's above the target frame
-- (Blizzard's target cast bar is a child of the target frame, so it went transparent with it).
-- The game's own cast bars keep working untouched; Hider.lua only makes the player's transparent.

local _, ns = ...
local L, root = ns.L, ns.root

local COLORS = {
  cast = { 1, 0.77, 0.3 },          -- player cast
  channel = { 0.35, 1, 0.55 },      -- player channel
  hostile = { 1, 0.45, 0.25 },      -- target cast you can interrupt
  locked = { 0.62, 0.64, 0.70 },    -- target cast that cannot be interrupted
}

local function CreateCastBar(unit, name, style)
  local w, h = style.w, style.h
  local crop = style.texCoords
  local bar = CreateFrame("StatusBar", name, root)
  bar:SetSize(w, h)
  if unit == "target" then
    ns.AnchorForUnitPlacement(bar, style.x, style.y)
  elseif ns.mapInCorner then
    ns.OnUnitPlacement(function(placement)
      local y = placement == "middle" and 64 or style.y
      bar:ClearAllPoints()
      bar:SetPoint("CENTER", root, "CENTER", 0, y)
    end)
  else
    bar:SetPoint("CENTER", root, "CENTER", 0, style.y)
  end
  bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  local shape = crop and "hp_r" or "cast"
  local bg = ns.Tex(bar, "BACKGROUND", shape, w, h, 0.04, 0.05, 0.08, 0.9)
  local fillMask = ns.Mask(bar, shape, bar:GetStatusBarTexture())
  fillMask:SetAllPoints(bar)
  local over = CreateFrame("Frame", nil, bar)
  over:SetAllPoints()
  over:SetFrameLevel(bar:GetFrameLevel() + 2)
  bar.border = ns.Tex(over, "OVERLAY", crop and "hp_border_r" or "cast_border", w, h, 1, 0.77, 0.3, 0.9)
  if crop then
    bg:SetTexCoord(unpack(crop))
    bar.border:SetTexCoord(unpack(crop))
    fillMask:SetTexCoord(unpack(crop))

    -- The crop already has the HP bar's top and sides. Close its new bottom edge.
    local edge = over:CreateTexture(nil, "OVERLAY")
    edge:SetColorTexture(1, 1, 1, 1)
    edge:SetHeight(0.85)
    edge:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT")
    edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -style.bottomInset, 0)
    bar.cropBorder = edge
  end
  bar.text = over:CreateFontString(nil, "OVERLAY")
  bar.text:SetFont(STANDARD_TEXT_FONT, h >= 14 and 10 or 9, "OUTLINE")
  bar.text:SetPoint("CENTER", -6, 0.5)
  bar.text:SetWidth(w - 44) -- leaves room for the time on the right
  bar.text:SetWordWrap(false)
  bar.time = over:CreateFontString(nil, "OVERLAY")
  bar.time:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  bar.time:SetPoint("RIGHT", -10, 0.5)
  bar:Hide()

  -- The bar runs from 0 to the cast's length in seconds, filled every frame from GetTime().
  -- If the cast times are secret, the client fills the bar itself from the cast's duration object.
  local DIR = Enum and Enum.StatusBarTimerDirection or {}
  local IMMEDIATE = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
  local channel, startT, length, duration

  local function Refresh()
    if not UnitExists(unit) then
      bar:Hide()
      return
    end
    local isChannel, locked = false, false
    local spell, _, _, s, e, _, _, notInterruptible = UnitCastingInfo(unit)
    if not spell then
      spell, _, _, s, e, _, notInterruptible = UnitChannelInfo(unit)
      isChannel = true
    end
    if not spell then
      bar:Hide()
      return
    end
    pcall(function() locked = notInterruptible and true or false end)
    local color
    if unit == "player" then
      color = isChannel and COLORS.channel or COLORS.cast
    else
      color = locked and COLORS.locked or COLORS.hostile
    end
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar.border:SetVertexColor(color[1], color[2], color[3], 0.9)
    if bar.cropBorder then bar.cropBorder:SetVertexColor(color[1], color[2], color[3], 0.9) end
    pcall(bar.text.SetText, bar.text, spell)

    channel, duration = isChannel, nil
    local ok = s and e and pcall(function()
      startT, length = s / 1000, (e - s) / 1000
      bar:SetMinMaxValues(0, length > 0 and length or 1)
    end)
    if not ok then
      startT = nil
      local fn = isChannel and UnitChannelDuration or UnitCastingDuration
      local d = fn and bar.SetTimerDuration and fn(unit)
      local dir = isChannel and (DIR.RemainingTime or 1) or (DIR.ElapsedTime or 0)
      if d and pcall(bar.SetTimerDuration, bar, d, IMMEDIATE, dir) then duration = d end
      if not duration then
        bar:Hide()
        return
      end
    end
    bar:Show()
  end

  local wait = 0
  bar:SetScript("OnUpdate", function(self, elapsed)
    if startT then
      local done = GetTime() - startT
      if done >= length then
        self:Hide()
        return
      end
      -- casts fill up, channels drain
      self:SetValue(channel and (length - done) or done)
      self.time:SetFormattedText("%.1f", length - done)
    elseif duration then
      wait = wait - elapsed
      if wait > 0 then return end
      wait = 0.05
      if not pcall(function() self.time:SetFormattedText("%.1f", duration:GetRemainingDuration()) end) then
        self.time:SetText("")
      end
    else
      self:Hide()
    end
  end)

  local ev = CreateFrame("Frame")
  for _, e in ipairs({
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE",
    "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
  }) do
    pcall(ev.RegisterUnitEvent, ev, e, unit)
  end
  ev:SetScript("OnEvent", Refresh)
  ns.On("PLAYER_ENTERING_WORLD", Refresh)
  if unit == "target" then ns.On("PLAYER_TARGET_CHANGED", Refresh) end
  ns.FadeRegister("units", bar)
end

function ns.InitCastBar()
  if ns.db.castBar then
    CreateCastBar("player", "HexHUDCastBar", L.cast)
  end
  if ns.db.units and ns.db.targetCast then
    CreateCastBar("target", "HexHUDTargetCastBar", L.targetCast)
  end
end
