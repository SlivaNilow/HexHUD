local _, ns = ...
local UA = C_UnitAuras or {}
local CAB = C_ActionBar or {}
local GetActionInfo = _G.GetActionInfo or CAB.GetActionInfo
local aurasOnButton = {}
local slotSpells = {}
local helpful = { 0.3, 1, 0.52 }
local harmful = { 1, 0.35, 0.24 }

local function Plain(value)
  return not (issecretvalue and issecretvalue(value))
end

local function ActionSpell(slot)
  if not Plain(slot) or not slot then return end
  local ok, kind, id = pcall(GetActionInfo, slot)
  if not ok or not (Plain(kind) and Plain(id)) then return slotSpells[slot] end
  if kind == "spell" then
    slotSpells[slot] = id
    return id
  end
  slotSpells[slot] = nil
  if kind ~= "macro" or not id then return end
  local getSpell = (C_Macro and C_Macro.GetMacroSpell) or GetMacroSpell
  if getSpell then
    local ok, first, _, third = pcall(getSpell, id)
    if not ok then return end
    if Plain(third) and type(third) == "number" then return third end
    if Plain(first) and type(first) == "number" then return first end
  end
end

local function AuraList(unit, filter, color)
  return { unit = unit, filter = filter, color = color, instances = {}, dirty = true }
end

local playerBuffs = AuraList("player", "HELPFUL|PLAYER", helpful)
local targetBuffs = AuraList("target", "HELPFUL|PLAYER", helpful)
local targetDebuffs = AuraList("target", "HARMFUL|PLAYER", harmful)

-- Keep public spell identities only for instances still present on this unit and in this filter.
-- The client can conceal the spell name/ID in combat and still supply the instance's display timer.
local function IndexAura(list, aura, instance, previous, knownName)
  if not Plain(aura) then aura = nil end
  if not instance and aura and Plain(aura.auraInstanceID) then instance = aura.auraInstanceID end
  local old = instance and previous[instance]
  local spell = aura and aura.spellId
  local name = aura and aura.name
  if not Plain(spell) or not spell then spell = old and old.spell end
  if not Plain(name) or not name then name = knownName or (old and old.name) end
  if not spell and not name then return end
  local match = { spell = spell, name = name, aura = aura, instance = instance, list = list }
  if instance then list.instances[instance] = match end
  if spell and not list.bySpell[spell] then list.bySpell[spell] = match end
  if name and not list.byName[name] then list.byName[name] = match end
  return match
end

local function RefreshList(list)
  if not list.dirty then return end
  list.dirty = false
  local previous = list.instances
  list.instances, list.bySpell, list.byName = {}, {}, {}
  if UA.GetUnitAuraInstanceIDs and UA.GetAuraDataByAuraInstanceID then
    local ok, ids = pcall(UA.GetUnitAuraInstanceIDs, list.unit, list.filter)
    if ok and Plain(ids) and type(ids) == "table" then
      for _, instance in ipairs(ids) do
        if Plain(instance) then
          local read, aura = pcall(UA.GetAuraDataByAuraInstanceID, list.unit, instance)
          -- The filtered instance list establishes presence even if its details are unavailable.
          if not read then aura = nil end
          IndexAura(list, aura, instance, previous)
        end
      end
      return
    end
  end
  if UA.GetAuraDataByIndex then
    for i = 1, 255 do
      local ok, aura = pcall(UA.GetAuraDataByIndex, list.unit, i, list.filter)
      if not ok or (Plain(aura) and not aura) then break end
      if Plain(aura) then IndexAura(list, aura, nil, previous) end
    end
  end
end

local function FindAura(list, spell, name)
  local match = list.bySpell[spell] or (name and list.byName[name])
  if match then return match end
  -- Some ranks share a localized name. Keep the client's filtered name lookup as a fallback.
  if name and list.byName[name] ~= false and UA.GetAuraDataBySpellName then
    local ok, aura = pcall(UA.GetAuraDataBySpellName, list.unit, name, list.filter)
    if ok and Plain(aura) and aura then
      return IndexAura(list, aura, nil, list.instances, name)
    end
    list.byName[name] = false
  end
end

local function MatchAura(spell, hasTarget)
  local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell)
  if not Plain(name) then name = nil end
  return (hasTarget and FindAura(targetDebuffs, spell, name))
    or FindAura(playerBuffs, spell, name)
    or (hasTarget and FindAura(targetBuffs, spell, name))
end

local function CreateAuraArt(button, mask, outline)
  local art = CreateFrame("Frame", nil, button)
  art:SetAllPoints(mask or button)
  art:SetFrameLevel(button:GetFrameLevel() + 10)
  art:EnableMouse(false)

  -- The swipe and the steady indicator share the same rim; the icon stays clear.
  local texture = ns.MEDIA .. outline
  art.full = art:CreateTexture(nil, "ARTWORK")
  art.full:SetAllPoints()
  art.full:SetTexture(texture)
  art.full:Hide()
  local timer = CreateFrame("Cooldown", nil, art, "CooldownFrameTemplate")
  timer:SetAllPoints()
  timer:SetSwipeTexture(texture)
  timer:SetReverse(false)
  timer:SetDrawSwipe(true)
  timer:SetDrawEdge(false)
  timer:SetDrawBling(false)
  timer:SetHideCountdownNumbers(true)
  timer.noCooldownCount = true
  timer:EnableMouse(false)
  -- The controller glyph sits across the lower edge of each custom hex.
  if outline == "hex_border_s" and not mask and button.badge then
    button.badge:SetFrameLevel(timer:GetFrameLevel() + 1)
  end
  art.timer = timer
  art:Hide()
  aurasOnButton[button] = art
  return art
end

local function UpdateAuraArt(art, match)
  if art.match == match then return end
  art.match = match
  art.full:Hide()
  local timer = art.timer
  timer:Clear()
  if not match then art:Hide(); return end

  local unit, color = match.list.unit, match.list.color
  timer:SetSwipeColor(color[1], color[2], color[3], 1)
  art.full:SetVertexColor(color[1], color[2], color[3])
  local aura = match.aura
  local expiration, duration = aura and aura.expirationTime, aura and aura.duration
  if Plain(duration) and duration == 0 then
    art.full:SetAlpha(1)
    art.full:Show()
  elseif Plain(expiration) and Plain(duration) and type(expiration) == "number" and expiration > 0
    and type(duration) == "number" and duration > 0 then
    timer:SetCooldown(expiration - duration, duration)
  elseif match.instance and UA.GetAuraDuration and timer.SetCooldownFromDurationObject then
    local ok, data = pcall(UA.GetAuraDuration, unit, match.instance)
    local applied = ok and Plain(data) and data and pcall(timer.SetCooldownFromDurationObject, timer, data)
    if not applied then
      -- Presence was confirmed, but the client did not supply a usable countdown.
      art.full:SetAlpha(0.5)
      art.full:Show()
    elseif UA.DoesAuraHaveExpirationTime and art.full.SetAlphaFromBoolean then
      local read, expires = pcall(UA.DoesAuraHaveExpirationTime, unit, match.instance)
      if read and (not Plain(expires) or type(expires) == "boolean") then
        art.full:SetAlphaFromBoolean(expires, 0, 1)
        art.full:Show()
      end
    end
  else
    art.full:SetAlpha(0.5)
    art.full:Show()
  end
  art:Show()
end

function ns.InitActionAuras()
  if not GetActionInfo or not (UA.GetAuraDataBySpellName or UA.GetAuraDataByIndex or UA.GetUnitAuraInstanceIDs) then return end
  local _, desktopBars = ns.DesktopBarOptions(1)
  local found, visited = {}, {}
  local function Update()
    local canCreate = not InCombatLockdown()
    local exists, selfTarget = UnitExists("target"), UnitIsUnit("target", "player")
    local hasTarget = (not Plain(exists) or exists) and not (Plain(selfTarget) and selfTarget)
    RefreshList(playerBuffs)
    if hasTarget then
      RefreshList(targetDebuffs)
      RefreshList(targetBuffs)
    end
    wipe(found)
    wipe(visited)
    local function Visit(button, mask, outline, slot, visible)
      if not button or visited[button] or (button.IsForbidden and button:IsForbidden()) then return end
      visited[button] = true
      local art = aurasOnButton[button]
      if not art and canCreate then art = CreateAuraArt(button, mask, outline) end
      if not art then return end
      local id = visible and button:IsVisible() and ActionSpell(slot)
      if id and found[id] == nil then found[id] = MatchAura(id, hasTarget) or false end
      UpdateAuraArt(art, id and found[id] or nil)
    end

    -- Bindings can switch panels in combat. Prepare the artwork on inactive buttons beforehand.
    local custom = ns.EnginePanelVisible
    for _, button in ipairs(ns.EngineDisplayButtons or {}) do
      Visit(button, nil, "hex_border_s", button.actionSlot, custom)
    end
    local pu = ns.GamepadPageUnit()
    if pu then
      local function VisitGamepad(bar)
        for _, info in ipairs(ns.SLOTS) do
          local button = ns.GameButton(bar, info)
          if button and button.SquareMask then
            Visit(button, button.SquareMask, "hex_border_s", ns.ButtonSlot(button), not custom)
          end
        end
      end
      for _, bar in pairs(pu.actionBars or {}) do VisitGamepad(bar) end
      for _, bar in ipairs(pu.overrideBars or {}) do VisitGamepad(bar) end
      if pu.activeBar then VisitGamepad(pu.activeBar) end
    end
    local outline = ns.db.skinBars and "hex_border_sv" or "action_border_square"
    for _, bar in ipairs(desktopBars) do
      for i = 1, 12 do
        local button = _G[bar[3] .. i]
        if button then Visit(button, nil, outline, ns.ButtonSlot(button), true) end
      end
    end
    for button, art in pairs(aurasOnButton) do
      if not visited[button] then UpdateAuraArt(art, nil) end
    end
  end

  local function TargetChanged()
    targetBuffs.instances, targetDebuffs.instances = {}, {}
    targetBuffs.dirty, targetDebuffs.dirty = true, true
  end
  local function RefreshAll()
    playerBuffs.dirty, targetBuffs.dirty, targetDebuffs.dirty = true, true, true
  end
  ns.On("UNIT_AURA", function(_, unit)
    if unit == "player" then playerBuffs.dirty = true end
    if unit == "target" then targetBuffs.dirty, targetDebuffs.dirty = true, true end
  end)
  ns.On("PLAYER_TARGET_CHANGED", TargetChanged)
  ns.On("ACTIONBAR_SLOT_CHANGED", function(_, slot)
    if Plain(slot) and type(slot) == "number" and slot > 0 then slotSpells[slot] = nil else wipe(slotSpells) end
  end)
  ns.On("PLAYER_ENTERING_WORLD", function()
    wipe(slotSpells)
    playerBuffs.instances, playerBuffs.dirty = {}, true
    TargetChanged()
  end)
  ns.On("PLAYER_REGEN_DISABLED", RefreshAll)
  ns.On("PLAYER_REGEN_ENABLED", RefreshAll)
  C_Timer.NewTicker(0.2, Update)
  Update()
end
