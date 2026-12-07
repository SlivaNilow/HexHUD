local _, ns = ...
local UA = C_UnitAuras or {}
local CAB = C_ActionBar or {}
local GetActionInfo = _G.GetActionInfo or CAB.GetActionInfo
local aurasOnButton = {}
local auraRevision = 0
local helpful = { 0.3, 1, 0.52 }
local harmful = { 1, 0.35, 0.24 }

local function Plain(value)
  return not (issecretvalue and issecretvalue(value))
end

local function ActionSpell(slot)
  if not slot then return end
  local kind, id = GetActionInfo(slot)
  if not (Plain(kind) and Plain(id)) then return end
  if kind == "spell" then return id end
  if kind ~= "macro" or not id then return end
  local getSpell = (C_Macro and C_Macro.GetMacroSpell) or GetMacroSpell
  if getSpell then
    local ok, first, _, third = pcall(getSpell, id)
    if not ok then return end
    if Plain(third) and type(third) == "number" then return third end
    if Plain(first) and type(first) == "number" then return first end
  end
end

local function FindAura(unit, filter, spellID, name)
  if name and UA.GetAuraDataBySpellName then
    local ok, aura = pcall(UA.GetAuraDataBySpellName, unit, name, filter)
    if ok and Plain(aura) then return aura end
  end
  if not UA.GetAuraDataByIndex then return end
  for i = 1, 40 do
    local ok, aura = pcall(UA.GetAuraDataByIndex, unit, i, filter)
    if not ok or not Plain(aura) or not aura then return end
    local id, auraName = aura.spellId, aura.name
    if (Plain(id) and id == spellID) or (name and Plain(auraName) and auraName == name) then return aura end
  end
end

local function MatchAura(spellID)
  local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
  if not Plain(name) then name = nil end
  local exists, isPlayer = UnitExists("target"), UnitIsUnit("target", "player")
  local hasTarget = Plain(exists) and exists and not (Plain(isPlayer) and isPlayer)
  if hasTarget then
    local aura = FindAura("target", "HARMFUL|PLAYER", spellID, name)
    if aura then return { aura = aura, unit = "target", color = harmful } end
  end
  local aura = FindAura("player", "HELPFUL|PLAYER", spellID, name)
  if aura then return { aura = aura, unit = "player", color = helpful } end
  if hasTarget then
    aura = FindAura("target", "HELPFUL|PLAYER", spellID, name)
    if aura then return { aura = aura, unit = "target", color = helpful } end
  end
end

local function CreateAuraArt(button, mask, hex)
  local art = CreateFrame("Frame", nil, button, "BackdropTemplate")
  art:SetAllPoints(mask or button)
  art:SetFrameLevel(button:GetFrameLevel() + 10)
  art:EnableMouse(false)

  local timer = CreateFrame("Cooldown", nil, art, "CooldownFrameTemplate")
  timer:SetAllPoints()
  timer:SetReverse(true)
  timer:SetDrawSwipe(true)
  timer:SetDrawEdge(false)
  timer:SetDrawBling(false)
  timer:SetSwipeColor(0, 0, 0, 0.36)
  timer:EnableMouse(false)
  if hex then timer:SetSwipeTexture(ns.MEDIA .. hex) end

  if hex then
    local border = hex == "hexv" and "hex_borderv" or "hex_border"
    art.border = ns.Tex(timer, "OVERLAY", border, 1, 1)
    art.border:ClearAllPoints()
    art.border:SetAllPoints()
  else
    art:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
  end
  art.timer = timer
  art.text = timer:CreateFontString(nil, "OVERLAY")
  art.text:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
  art.text:SetPoint("TOP", 0, -2)
  art:Hide()
  aurasOnButton[button] = art
  return art
end

local function UpdateAuraArt(art, match, now)
  if not match then art:Hide(); return end
  local aura, unit, color = match.aura, match.unit, match.color
  local expiration, duration = aura.expirationTime, aura.duration
  local plainTime = Plain(expiration) and Plain(duration)
    and type(expiration) == "number" and type(duration) == "number" and duration > 0 and expiration > 0
  if plainTime and expiration <= now then art:Hide(); return end

  if art.color ~= color then
    art.color = color
    if art.border then art.border:SetVertexColor(color[1], color[2], color[3], 1)
    else art:SetBackdropBorderColor(color[1], color[2], color[3], 1) end
    art.text:SetTextColor(color[1], color[2], color[3])
  end

  local timer = art.timer
  local instanceID = aura.auraInstanceID
  local instanceKey = Plain(instanceID) and instanceID or nil
  if plainTime then
    if art.expiration ~= expiration or art.duration ~= duration then
      timer:SetHideCountdownNumbers(true)
      timer:SetCooldown(expiration - duration, duration)
    end
    local seconds = math.ceil(expiration - now)
    if seconds >= 60 then
      art.text:SetFormattedText("%d:%02d", math.floor(seconds / 60), seconds % 60)
    else
      art.text:SetFormattedText("%d", seconds)
    end
    art.expiration, art.duration = expiration, duration
  else
    if art.expiration or art.revision ~= auraRevision or art.unit ~= unit or art.instanceID ~= instanceKey then
      timer:Clear()
      timer:SetHideCountdownNumbers(false)
      if type(instanceID) ~= "nil" and UA.GetAuraDuration and timer.SetCooldownFromDurationObject then
        local ok, data = pcall(UA.GetAuraDuration, unit, instanceID)
        if ok and type(data) ~= "nil" then pcall(timer.SetCooldownFromDurationObject, timer, data) end
      end
    end
    art.text:SetText("")
    art.expiration, art.duration = nil, nil
  end
  art.revision, art.unit, art.instanceID = auraRevision, unit, instanceKey
  art:Show()
end

function ns.InitActionAuras()
  if not GetActionInfo or not (UA.GetAuraDataBySpellName or UA.GetAuraDataByIndex) then return end
  local _, desktopBars = ns.DesktopBarOptions(1)
  local found, visited = {}, {}
  local function Update()
    local now = GetTime()
    local canCreate = not InCombatLockdown()
    wipe(found)
    wipe(visited)
    local function Visit(button, mask, hex, slot)
      if not button or visited[button] or (button.IsForbidden and button:IsForbidden()) then return end
      visited[button] = true
      local art = aurasOnButton[button]
      if not art and canCreate then art = CreateAuraArt(button, mask, hex) end
      if not art then return end
      local id = button:IsVisible() and ActionSpell(slot)
      if id and found[id] == nil then found[id] = MatchAura(id) or false end
      UpdateAuraArt(art, id and found[id], now)
    end

    local pu = ns.GamepadPageUnit()
    if ns.EnginePanelVisible then
      for _, button in ipairs(ns.EngineDisplayButtons) do
        Visit(button, button.SquareMask, "hex", button.actionSlot)
      end
    elseif pu then
      local function VisitGamepad(bar)
        for _, info in ipairs(ns.SLOTS) do
          local button = ns.GameButton(bar, info)
          if button and button.SquareMask then
            Visit(button, button.SquareMask, "hex", ns.ButtonSlot(button))
          end
        end
      end
      for _, bar in pairs(pu.actionBars or {}) do VisitGamepad(bar) end
      if pu.activeBar then VisitGamepad(pu.activeBar) end
    end
    for _, bar in ipairs(desktopBars) do
      for i = 1, 12 do
        local button = _G[bar[3] .. i]
        if button then Visit(button, nil, ns.db.skinBars and "hexv" or nil, ns.ButtonSlot(button)) end
      end
    end
    for button, art in pairs(aurasOnButton) do
      if not visited[button] then art:Hide() end
    end
  end

  ns.On("UNIT_AURA", function(_, unit)
    if unit == "player" or unit == "target" then auraRevision = auraRevision + 1 end
  end)
  ns.On("PLAYER_TARGET_CHANGED", function() auraRevision = auraRevision + 1 end)
  C_Timer.NewTicker(0.2, Update)
  Update()
end
