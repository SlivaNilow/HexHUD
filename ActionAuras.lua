local _, ns = ...
local UA = C_UnitAuras or {}
local CAB = C_ActionBar or {}
local GetActionInfo = _G.GetActionInfo or CAB.GetActionInfo
local aurasOnButton = {}
local slotSpells = {}
local present = { 0.3, 1, 0.52 }
local missing = { 1, 0.16, 0.12 }
local catalog, nativeItems = {}, {}
local CV = C_CooldownViewer or {}
local personalBuffs, warlockDebuffs = {}, {}

local function Plain(value)
  return not (issecretvalue and issecretvalue(value))
end

local function Number(value)
  if Plain(value) and type(value) == "number" then return value end
end

local function ReadableTable(value)
  return Plain(value) and type(value) == "table" and (not canaccesstable or canaccesstable(value))
end

local function ActionSpell(slot)
  if not Number(slot) then return end
  local ok, kind, id, subtype = pcall(GetActionInfo, slot)
  if not ok or not (Plain(kind) and Plain(id)) then return slotSpells[slot], true end
  local spell
  if kind == "spell" then
    spell = Number(id)
  elseif kind == "macro" and Number(id) and Plain(subtype) and subtype ~= "item" then
    if subtype == "spell" then
      spell = id
    else
      local getSpell = (C_Macro and C_Macro.GetMacroSpell) or GetMacroSpell
      if getSpell then
        local read, first, _, third = pcall(getSpell, id)
        if read then spell = Number(third) or Number(first) end
      end
    end
  end
  slotSpells[slot] = spell
  return slotSpells[slot]
end

local function AuraList(unit, filter, kind)
  return { unit = unit, filter = filter, kind = kind, instances = {}, dirty = true }
end

local playerBuffs = AuraList("player", "HELPFUL", "buff")
local targetBuffs = AuraList("target", "HELPFUL", "buff")
local targetDebuffs = AuraList("target", "HARMFUL|PLAYER", "debuff")

local function IndexAura(list, aura, instance, previous, knownName)
  if not ReadableTable(aura) then aura = nil end
  instance = instance or (aura and Number(aura.auraInstanceID))
  local old = instance and previous[instance]
  local spell = (aura and Number(aura.spellId)) or (old and old.spell)
  local name = aura and aura.name
  if not Plain(knownName) then knownName = nil end
  if not Plain(name) or not name then name = knownName or (old and old.name) end
  if not spell and not name then
    list.complete = false
    return
  end
  local match = { spell = spell, name = name, instance = instance, list = list }
  match.duration = aura and Number(aura.duration)
  match.expiration = aura and Number(aura.expirationTime)
  if old and not match.duration then
    match.duration, match.expiration = old.duration, old.expiration
  end
  if instance then list.instances[instance] = match end
  if spell then list.bySpell[spell] = list.bySpell[spell] or match end
  if name then list.byName[name] = list.byName[name] or match end
  return match
end

local function RefreshList(list)
  if not list.dirty then return end
  list.dirty = false
  local previous = list.instances
  list.instances, list.bySpell, list.byName, list.queried, list.complete = {}, {}, {}, {}, true
  -- This is the bulk API the Forever viewer uses. It can return public fields on
  -- individual records even when the single-aura query is restricted.
  if UA.GetUnitAuras then
    local ok, auras = pcall(UA.GetUnitAuras, list.unit, list.filter)
    if ok and ReadableTable(auras) then
      for _, aura in ipairs(auras) do IndexAura(list, aura, nil, previous) end
      if list.complete then return end
    end
  end
  if UA.GetUnitAuraInstanceIDs and UA.GetAuraDataByAuraInstanceID then
    local ok, ids = pcall(UA.GetUnitAuraInstanceIDs, list.unit, list.filter)
    if ok and ReadableTable(ids) then
      local readableIDs = true
      list.complete = true
      for _, id in ipairs(ids) do
        if Number(id) then
          if not list.instances[id] then
            local read, aura = pcall(UA.GetAuraDataByAuraInstanceID, list.unit, id)
            if not read then aura = nil end
            IndexAura(list, aura, id, previous)
          end
        else
          readableIDs = false
          list.complete = false
        end
      end
      if readableIDs then return end
    end
  end
  -- Only an authoritative end of enumeration can establish that an effect is missing.
  if UA.GetAuraDataByIndex then
    for i = 1, 255 do
      local ok, aura = pcall(UA.GetAuraDataByIndex, list.unit, i, list.filter)
      if not ok or not Plain(aura) then break end
      if not aura then return end
      IndexAura(list, aura, nil, previous)
    end
  end
  list.complete = false
  -- A failed snapshot does not cancel a previously confirmed running timer. Removed
  -- instance IDs and target changes invalidate these entries before the next scan.
  local now = GetTime()
  for id, old in pairs(previous) do
    if not list.instances[id] and old.expiration and old.expiration > now then
      IndexAura(list, nil, id, previous)
    end
  end
end

-- Only classify a button as an aura from actual observations or the client's spell
-- catalogue. Ordinary heals, direct attacks and cooldown-only spells need no red rim.
local function ReadCatalog()
  wipe(catalog)
  -- The Forever spellbook has ranks. Its localized names also cover higher
  -- ranks when the cooldown catalogue only contains the first rank or no entry.
  for _, id in ipairs({ 168, 687, 706, 1463, 6117, 6229, 7302, 11426 }) do
    personalBuffs[id] = true
    local name = C_Spell.GetSpellName(id)
    if name then personalBuffs[name] = true end
  end
  for _, id in ipairs({ 172, 702, 704, 980, 1490 }) do
    warlockDebuffs[id] = id
    local name = C_Spell.GetSpellName(id)
    if name then warlockDebuffs[name] = id end
  end
  local categories = Enum and Enum.CooldownViewerCategory
  if not (categories and CV.GetCooldownViewerCategorySet and CV.GetCooldownViewerCooldownInfo) then return end
  for _, category in pairs(categories) do
    if type(category) == "number" and category >= 0 then
      local ok, entries = pcall(CV.GetCooldownViewerCategorySet, category)
      if ok and Plain(entries) and type(entries) == "table" then
        for _, cooldownID in ipairs(entries) do
          local info = CV.GetCooldownViewerCooldownInfo(cooldownID)
          if info and info.spellID and (info.hasAura or category == categories.TrackedBuff or category == categories.TrackedBar) then
            local ids = { info.spellID }
            if info.overrideSpellID then ids[#ids + 1] = info.overrideSpellID end
            if info.overrideTooltipSpellID then ids[#ids + 1] = info.overrideTooltipSpellID end
            for _, id in ipairs(info.linkedSpellIDs or {}) do ids[#ids + 1] = id end
            local entry = { ids = ids, selfAura = info.selfAura }
            if info.selfAura or (C_Spell.IsSpellHelpful and C_Spell.IsSpellHelpful(info.spellID)) then
              entry.kind = "buff"
            elseif C_Spell.IsSpellHarmful and C_Spell.IsSpellHarmful(info.spellID) then
              entry.kind = "debuff"
            end
            for _, id in ipairs(ids) do catalog[id] = entry end
          end
        end
      end
    end
  end
  for _, buff in ipairs(CV.GetGroupBuffItems and CV.GetGroupBuffItems() or {}) do
    if buff.isKnown then
      local entry = { kind = "buff", ids = { buff.spellID, buff.displaySpellID } }
      catalog[buff.spellID], catalog[buff.displaySpellID] = entry, entry
    end
  end
end

local viewerNames = { "BuffIconCooldownViewer", "BuffBarCooldownViewer", "EssentialCooldownViewer", "UtilityCooldownViewer" }
-- ComboGlow mirrors the running duration object handed to a native Cooldown. The
-- numeric getters on that same widget need not expose its remaining time to Lua.
local observedClocks = setmetatable({}, { __mode = "k" })
local function ObserveClock(frame)
  local cd = frame.Cooldown
  if not cd or observedClocks[cd] or not cd.SetCooldownFromDurationObject then return end
  local clock = {}
  observedClocks[cd] = clock
  local function Clear() clock.duration = nil end
  for _, method in ipairs({ "Clear", "SetCooldown", "SetCooldownDuration", "SetCooldownFromExpirationTime", "SetCooldownUNIX" }) do
    if cd[method] and not pcall(hooksecurefunc, cd, method, Clear) then return end
  end
  pcall(hooksecurefunc, cd, "SetCooldownFromDurationObject", function(_, duration)
    clock.duration = Plain(duration) and duration or nil
    clock.cooldownID = frame:GetCooldownID()
  end)
end

local function ReadNativeItems()
  wipe(nativeItems)
  for i, name in ipairs(viewerNames) do
    local viewer = _G[name]
    if viewer and viewer:IsShown() and viewer.itemFramePool and not (viewer.IsEditing and viewer:IsEditing()) then
      for frame in viewer.itemFramePool:EnumerateActive() do
        local info = frame.GetCooldownInfo and frame:GetCooldownInfo()
        if info and info.spellID then
          ObserveClock(frame)
          local item = { frame = frame, auraOnly = i <= 2, cooldownID = info.cooldownID }
          local function Index(key)
            local items = nativeItems[key] or {}
            nativeItems[key] = items
            if items[#items] ~= item then items[#items + 1] = item end
          end
          local function Add(id)
            if Number(id) then
              Index(id)
              local spellName = C_Spell.GetSpellName(id)
              if Plain(spellName) and spellName then Index(spellName) end
              local family = warlockDebuffs[id] or warlockDebuffs[spellName]
              if family then
                if item.family and item.family ~= family then item.grouped = true end
                item.family = family
              end
            end
          end
          Add(info.spellID)
          Add(info.overrideSpellID)
          Add(info.overrideTooltipSpellID)
          for _, id in ipairs(info.linkedSpellIDs or {}) do Add(id) end
        end
      end
    end
  end
end

local function CanLookUp(spell)
  if not (C_Secrets and C_Secrets.ShouldSpellAuraBeSecret) then return true end
  local restricted = C_Secrets.ShouldSpellAuraBeSecret(spell)
  return Plain(restricted) and not restricted
end

local function FindAura(list, spell, name, entry)
  local match = list.bySpell[spell] or (name and list.byName[name])
  if not match and entry then
    for _, id in ipairs(entry.ids) do
      match = list.bySpell[id]
      if match then break end
    end
  end
  if match and (not match.expiration or match.expiration == 0 or match.expiration > GetTime()) then return match end
  if list.queried[spell] == nil and UA.GetUnitAuraBySpellID then
    local absent = true
    local ids = entry and entry.ids or {}
    for i = 0, #ids do
      local id = i == 0 and spell or ids[i]
      if CanLookUp(id) then
        local ok, aura = pcall(UA.GetUnitAuraBySpellID, list.unit, id)
        if not ok or not Plain(aura) then
          absent = false
        elseif aura then
          -- A first match from another caster cannot establish absence for this filter.
          absent = false
          if ReadableTable(aura) and Number(aura.auraInstanceID) and UA.IsAuraFilteredOutByInstanceID then
            local read, excluded = pcall(UA.IsAuraFilteredOutByInstanceID, list.unit, aura.auraInstanceID, list.filter)
            if read and Plain(excluded) and excluded == false then
              return IndexAura(list, aura, nil, list.instances, C_Spell.GetSpellName(id))
            end
          end
        end
      else
        absent = false
      end
    end
    list.queried[spell] = absent
  end
  if name and list.byName[name] == nil and UA.GetAuraDataBySpellName then
    if CanLookUp(spell) then
      local ok, aura = pcall(UA.GetAuraDataBySpellName, list.unit, name, list.filter)
      if ok and ReadableTable(aura) then return IndexAura(list, aura, nil, list.instances, name) end
    end
    list.byName[name] = false
  end
end

local function TargetLists()
  if UnitExists("target") and not UnitIsDeadOrGhost("target") then
    if UnitCanAttack("player", "target") then return playerBuffs, targetDebuffs end
    if UnitIsEnemy("player", "target") then return playerBuffs end
    local self = UnitIsUnit("target", "player")
    if Plain(self) and self then return playerBuffs end
    return targetBuffs
  end
  return playerBuffs
end

local function MatchAura(spell, buffs, debuffs)
  local entry = catalog[spell]
  local name = C_Spell.GetSpellName(spell)
  if not Plain(name) then name = nil end
  local selfOnly = personalBuffs[spell] or personalBuffs[name]
    or (C_Spell.IsSelfBuff and C_Spell.IsSelfBuff(spell))
    or (not C_Spell.IsSelfBuff and entry and entry.selfAura)
  local targetOnly = warlockDebuffs[spell] or warlockDebuffs[name]
  if selfOnly then buffs = playerBuffs end
  if targetOnly and not debuffs then return nil, "noTarget" end
  local related = entry
  if targetOnly then related = nil end -- "Curses" can link several different debuffs on one viewer item.
  local match = not selfOnly and debuffs and FindAura(debuffs, spell, name, related)
  if not match and not targetOnly then match = FindAura(buffs, spell, name, entry) end
  local known = ns.db.actionAuraKinds
  if match then
    known[spell] = match.list.kind
    if match.duration and match.duration > 0 and match.expiration and match.expiration > GetTime() then return match end
  end
  if not targetOnly and not known[spell] and buffs == targetBuffs and FindAura(playerBuffs, spell, name, entry) then
    known[spell] = "buff"
  end
  local kind = (targetOnly and "debuff") or (selfOnly and "buff") or known[spell] or (entry and entry.kind)
  local list
  if kind == "buff" then list = buffs elseif kind == "debuff" then list = debuffs end

  -- Read the stock viewer's published association, including auras first applied in
  -- combat. Use its cached unit: its default scan can pick the player before the target.
  local indicator, confirmed, sources
  -- Different ranks (and sometimes the cast and the aura) share only a name.
  -- Prefer an aura viewer even if a cooldown viewer has an exact ID match.
  for _, item in ipairs((name and nativeItems[name]) or nativeItems[spell] or {}) do
    local frame = item.frame
    local unit = frame.GetAuraDataUnit and frame:GetAuraDataUnit()
    local exact = true
    if targetOnly and item.grouped then
      local aura = frame.GetAuraDataCached and frame:GetAuraDataCached()
      local activeID = ReadableTable(aura) and Number(aura.spellId)
      exact = activeID and (warlockDebuffs[activeID] or warlockDebuffs[C_Spell.GetSpellName(activeID)]) == targetOnly
    end
    if exact and frame:GetCooldownID() == item.cooldownID then
      local source = list
      if not source and kind == nil then
        if Plain(unit) and unit == buffs.unit then source = buffs
        elseif Plain(unit) and debuffs and unit == "target" then source = debuffs end
      end
      if source and Plain(unit) and unit == source.unit then
        known[spell] = source.kind
        if not item.match or item.match.list ~= source then
          local aura = frame.GetAuraDataCached and frame:GetAuraDataCached()
          if not ReadableTable(aura) then aura = nil end
          local instance = frame.GetAuraSpellInstanceID and Number(frame:GetAuraSpellInstanceID())
          item.match = { list = source, instance = instance or (match and match.instance), native = true,
            viewer = frame, auraOnly = item.auraOnly,
            duration = (aura and Number(aura.duration)) or (match and match.duration),
            expiration = (aura and Number(aura.expirationTime)) or (match and match.expiration) }
        end
        confirmed = confirmed or item.match
        sources = sources or {}
        sources[#sources + 1] = item.match
      end
      if list and item.auraOnly and frame.IsActive and (not Plain(unit) or not unit) then
        if selfOnly or list == targetDebuffs then
          local candidate = { indicator = frame, viewer = frame, auraOnly = true, list = list }
          if not indicator or not indicator.indicator then indicator = candidate end
          sources = sources or {}
          sources[#sources + 1] = candidate
        elseif not indicator then
          indicator = { absentIfInactive = frame }
        end
      end
    end
  end
  local active = match or confirmed or (indicator and indicator.indicator and indicator)
  if active then
    if sources and (#sources > 1 or sources[1] ~= active) then
      if match then sources[#sources + 1] = match end
      return { list = active.list, native = active.native, indicator = active.indicator, sources = sources }
    end
    return active
  end
  if not list then return nil, kind and "noTarget" or "unclassified" end
  if list.complete or list.queried[spell] then return missing end
  if indicator then return indicator end
  return nil, "unreadable"
end

-- The source belongs to Blizzard. Forward its values into another StatusBar,
-- which can render them even when addon Lua cannot use them in arithmetic.
local function CopyTrackerProgress(rim)
  -- Tracker rows are pooled and can be reassigned between action-button updates.
  if not rim.owner or rim.owner:GetCooldownID() ~= rim.cooldownID then
    rim:Hide()
    rim.sourceBar, rim.owner = nil, nil
    return
  end
  local low, high = rim.sourceBar:GetMinMaxValues()
  rim:SetMinMaxValues(low, high)
  rim:SetValue(rim.sourceBar:GetValue())
end

local function CreateAuraArt(button, mask, outline)
  local art = CreateFrame("Frame", nil, button)
  art:SetAllPoints(mask or button)
  art:SetFrameLevel(button:GetFrameLevel() + 10)
  art:EnableMouse(false)

  -- The swipe and the steady indicator share the same rim; the icon stays clear.
  local texture = ns.MEDIA .. outline
  art.active = CreateFrame("Frame", nil, art)
  art.active:SetAllPoints()
  art.active:EnableMouse(false)
  art.full = art.active:CreateTexture(nil, "ARTWORK")
  art.full:SetAllPoints()
  art.full:SetTexture(texture)
  art.full:Hide()
  local rim = CreateFrame("StatusBar", nil, art.active)
  rim:SetAllPoints()
  rim:EnableMouse(false)
  local radial = Enum and Enum.StatusBarRenderMode and Enum.StatusBarRenderMode.Radial
  if radial and rim.SetRenderMode then
    rim:SetStatusBarTexture(texture)
    rim:SetRenderMode(radial)
    local fill = rim:GetStatusBarTexture()
    -- The tracker measures angles from six o'clock. Put the seam at twelve.
    fill:SetRadialProgressBarStartOffset(0.5)
    fill:SetRadialProgressBarEndOffset(0.5)
    fill:SetRadialProgressBarReverse(true)
    rim.mode = "trackerRadial"
  else
    -- Clients with only linear bars still drain the outline in step with the tracker.
    rim:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    rim:SetReverseFill(true)
    ns.Mask(rim, outline, rim:GetStatusBarTexture()):SetAllPoints(rim)
    rim.mode = "trackerMasked"
  end
  rim:SetStatusBarColor(present[1], present[2], present[3], 1)
  rim:Hide()
  rim:SetScript("OnUpdate", CopyTrackerProgress)
  art.trackerRim = rim
  art.absent = art:CreateTexture(nil, "ARTWORK")
  art.absent:SetAllPoints()
  art.absent:SetTexture(texture)
  art.absent:SetVertexColor(unpack(missing))
  art.absent:Hide()
  local timer = CreateFrame("Cooldown", nil, art.active, "CooldownFrameTemplate")
  timer:SetAllPoints()
  timer:SetSwipeTexture(texture)
  timer:SetReverse(false)
  timer:SetDrawSwipe(true)
  timer:SetDrawEdge(false)
  timer:SetDrawBling(false)
  if timer.SetUseAuraDisplayTime then timer:SetUseAuraDisplayTime(true) end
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

local function AuraClockFrame(match)
  local frame = match.viewer
  if frame and not match.auraOnly then
    local cd = frame.Cooldown
    local auraClock = cd and cd.GetUseAuraDisplayTime and cd:GetUseAuraDisplayTime()
    if not Plain(auraClock) or not auraClock then return end
  end
  return frame
end

local function ArmDuration(art, data, source)
  if not Plain(data) or not data or not art.timer.SetCooldownFromDurationObject then return end
  local zero = data.IsZero and data:IsZero()
  if Plain(zero) and zero then return "zeroDuration" end
  if pcall(art.timer.SetCooldownFromDurationObject, art.timer, data) then
    art.start = nil
    art.timer:Show()
    return source, data
  end
end

local function ArmAuraTimer(art, match)
  local timer, frame = art.timer, match.viewer
  local function FromStart(start, duration, rate, source)
    if not (Number(start) and Number(duration) and duration > 0 and start + duration > GetTime()) then return end
    rate = Number(rate) or 1
    if art.start ~= start or art.duration ~= duration or art.rate ~= rate then
      timer:SetCooldown(start, duration, rate)
      art.start, art.duration, art.rate = start, duration, rate
    end
    timer:Show()
    return source
  end

  if match.expiration and match.duration then
    local source = FromStart(match.expiration - match.duration, match.duration, nil, "auraTime")
    if source then return source end
  end

  -- A spell viewer can switch the same widget between the aura and the spell cooldown.
  -- Forever sets UseAuraDisplayTime on its Cooldown when it displays the aura.
  frame = AuraClockFrame(match)
  local clock = frame and frame.Cooldown and observedClocks[frame.Cooldown]
  if clock and clock.duration and clock.cooldownID == frame:GetCooldownID() then
    local source, data = ArmDuration(art, clock.duration, "trackerDuration")
    if data then return source, data end
  end
  local restricted = false
  if frame and frame.GetCooldownValues then
    local ok, expires, duration, rate = pcall(frame.GetCooldownValues, frame)
    if ok and Number(expires) and Number(duration) then
      local source = FromStart(expires - duration, duration, rate, "viewerTime")
      if source then return source end
    elseif ok then
      restricted = not Plain(expires) or not Plain(duration)
    end
  end
  local cd = frame and frame.Cooldown
  if cd and cd.GetCooldownTimes then
    local ok, startMS, durationMS = pcall(cd.GetCooldownTimes, cd)
    if ok and Number(startMS) and Number(durationMS) then
      local source = FromStart(startMS / 1000, durationMS / 1000, nil, "iconTime")
      if source then return source end
    elseif ok then
      restricted = restricted or not Plain(startMS) or not Plain(durationMS)
    end
  end
  local instance = match.instance
  if not instance and frame and frame.GetAuraSpellInstanceID then instance = Number(frame:GetAuraSpellInstanceID()) end
  if instance and UA.GetAuraDuration and timer.SetCooldownFromDurationObject then
    local ok, data = pcall(UA.GetAuraDuration, match.list.unit, instance)
    if ok then
      local source, duration = ArmDuration(art, data, "duration")
      if duration then return source, duration end
      if source == "zeroDuration" then return match.duration == 0 and "permanent" or source end
    end
  end
  if match.duration == 0 then return "permanent" end
  if restricted then return "timeRestricted" end
  return instance and "noDuration" or "noInstance"
end

local clockRuns = { duration = true, trackerDuration = true, auraTime = true, viewerTime = true, iconTime = true }
local function ViewerLabel(candidate)
  if not candidate or not candidate.viewer then return end
  if not candidate.auraOnly then return "панель способностей" end
  return candidate.viewer.Bar and "полоса эффектов" or "иконка эффектов"
end
local function ChooseClock(art, match)
  if not match.sources then
    local source, data = ArmAuraTimer(art, match)
    return source, data, ViewerLabel(match)
  end
  local failure, viewer
  for _, candidate in ipairs(match.sources) do
    local source, data = ArmAuraTimer(art, candidate)
    if clockRuns[source] then return source, data, ViewerLabel(candidate) end
    if not failure or source == "timeRestricted" then failure, viewer = source, ViewerLabel(candidate) end
  end
  return failure, nil, viewer
end

local function TrackerBar(candidate)
  local frame = candidate.viewer
  if not candidate.auraOnly or not frame or candidate.duration == 0 then return end
  local bar = frame.GetBarFrame and frame:GetBarFrame() or frame.Bar
  if bar and bar.GetMinMaxValues and bar.GetValue then
    local low, high = bar:GetMinMaxValues()
    if Plain(low) and Plain(high) and low == high then return end
    return bar, frame
  end
end

local function FindTrackerBar(match)
  if not match.sources then return TrackerBar(match) end
  for _, candidate in ipairs(match.sources) do
    local bar, owner = TrackerBar(candidate)
    if bar then return bar, owner end
  end
end

local function UpdateAuraArt(art, match)
  if art.match == match and not (match and (match.sources or match.viewer or match.absentIfInactive)) then return end
  art.match = match
  art.full:Hide()
  art.absent:Hide()
  art.full:SetAlpha(1)
  local timer = art.timer
  timer:SetAlpha(1)
  local rim = art.trackerRim
  local sourceBar, owner
  if match and match ~= missing then sourceBar, owner = FindTrackerBar(match) end
  if not sourceBar then
    rim:Hide()
    rim.sourceBar, rim.owner = nil, nil
  end
  art.timeSource, art.clockViewer = nil, nil
  if not match or match == missing or match.absentIfInactive then
    timer:Clear()
    art.start = nil
    if not match then art:Hide(); return end
    art.absent:SetAlpha(1)
    if match.absentIfInactive then
      local active = match.absentIfInactive:IsActive()
      if not Plain(active) then
        if not art.absent.SetAlphaFromBoolean then art:Hide(); return end
        art.absent:SetAlphaFromBoolean(active, 0, 1)
      elseif active ~= false then art:Hide(); return end
    end
    art.absent:Show()
    art:Show()
    return
  end

  art.full:SetVertexColor(unpack(present))
  timer:SetSwipeColor(present[1], present[2], present[3], 1)
  if sourceBar then
    local cooldownID = owner:GetCooldownID()
    if rim.sourceBar ~= sourceBar or rim.cooldownID ~= cooldownID then
      rim.sourceBar, rim.owner, rim.cooldownID = sourceBar, owner, cooldownID
      art.start = nil
      timer:Clear()
      CopyTrackerProgress(rim)
    end
    rim:Show()
    art.timeSource, art.clockViewer = rim.mode, "полоса эффектов"
  else
    local source, data, viewer = ChooseClock(art, match)
    art.timeSource, art.clockViewer = source, viewer
    if clockRuns[source] then
      -- A zero duration object represents a permanent aura and has no drawable swipe.
      if data and data.IsZero and art.full.SetAlphaFromBoolean then
        art.full:SetAlphaFromBoolean(data:IsZero(), 1, 0)
        art.full:Show()
      end
    else
      art.start = nil
      timer:Clear()
      art.full:Show()
    end
  end
  if match.indicator then
    local active = match.indicator:IsActive()
    if Plain(active) and type(active) ~= "boolean" then art:Hide(); return end
    if art.active.SetAlphaFromBoolean and art.absent.SetAlphaFromBoolean then
      art.active:SetAlphaFromBoolean(active, 1, 0)
      art.absent:SetAlphaFromBoolean(active, 0, 1)
    elseif Plain(active) then
      art.active:SetAlpha(active and 1 or 0)
      art.absent:SetAlpha(active and 0 or 1)
    else
      art:Hide(); return
    end
    art.absent:Show()
  else
    art.active:SetAlpha(1)
  end
  art:Show()
end

local stateLabels = { aura = "эффект прочитан", viewerAura = "эффект виден в трекере", missing = "отсутствует",
  viewerState = "состояние ведёт трекер", unreadable = "данные недоступны", unclassified = "тип эффекта неизвестен",
  noTarget = "нет подходящей цели" }
local timeLabels = { duration = "таймер ауры", auraTime = "время ауры", viewerTime = "время эффекта из трекера",
  trackerRadial = "рамка по кругу от полосы Blizzard", trackerMasked = "рамка по заполнению полосы Blizzard",
  trackerDuration = "рамка по объекту таймера Blizzard",
  trackerText = "отсчёт с виджета Blizzard",
  iconTime = "таймер иконки", barTime = "таймер полосы", permanent = "без срока",
  noInstance = "нет доступного ID экземпляра", noDuration = "клиент не дал таймер экземпляра",
  timeRestricted = "время трекера скрыто", zeroDuration = "клиент вернул нулевую длительность" }

local function RecordDebuff(trace, spell, state, clock, clockViewer)
  local name = C_Spell.GetSpellName(spell)
  local entries = (name and nativeItems[name]) or nativeItems[spell]
  local viewer = clockViewer or "нет записи в показанном трекере"
  if not clockViewer and entries then
    local item = entries[1]
    if item.grouped then viewer = "общая запись проклятий"
    elseif item.auraOnly then viewer = item.frame.Bar and "полоса эффектов" or "иконка эффектов"
    else viewer = "панель способностей" end
  end
  local info = trace.spells[spell]
  if not info then
    info = { changes = {} }
    trace.spells[spell] = info
  end
  local read = CanLookUp(spell) and "разрешён" or "ограничен"
  local sample = { state = state, clock = clock, viewer = viewer, lookup = read, complete = targetDebuffs.complete }
  local last = info.changes[#info.changes]
  if last and last.state == state and last.clock == clock and last.viewer == viewer
    and last.lookup == read and last.complete == sample.complete then return end
  sample.at = math.floor(GetTime() - trace.start)
  if #info.changes >= 8 then table.remove(info.changes, 1) end
  info.changes[#info.changes + 1] = sample
  if clock or not info.display or not info.display.clock then info.display = sample end
end

local function PrintDebuffTrace(trace, brief)
  if not trace then return end
  local spells, castSeen = {}, false
  for id in pairs(trace.spells) do
    spells[#spells + 1] = id
    if trace.casts[id] then castSeen = true end
  end
  table.sort(spells)
  local written = 0
  for _, id in ipairs(spells) do
    if not brief or (written < 3 and (not castSeen or trace.casts[id])) then
      local info = trace.spells[id]
      for _, sample in ipairs(brief and { info.display } or info.changes) do
        local description = stateLabels[sample.state] or sample.state
        local details = timeLabels[sample.clock] or sample.viewer
        if not brief then
          details = ("%s, %s, поиск по ID %s, полный список %s"):format(sample.viewer,
            timeLabels[sample.clock] or "таймер не запрошен", sample.lookup, sample.complete and "да" or "нет")
        end
        ns.Print(("%s (%d), +%d с — %s, %s"):format(C_Spell.GetSpellName(id) or id, id, sample.at, description, details))
      end
      written = written + 1
    end
  end
  if trace.blocked then ns.Print("WoW заблокировал вызов HexHUD — " .. trace.blocked) end
end

function ns.InitActionAuras()
  if not GetActionInfo or not (UA.GetUnitAuras or UA.GetAuraDataBySpellName or UA.GetAuraDataByIndex or UA.GetUnitAuraInstanceIDs) then return end
  local _, desktopBars = ns.DesktopBarOptions(1)
  local found, visited = {}, {}
  local catalogDirty, warmSlots, nextSnapshot = true, true, 0
  local trace
  local function WarmSlots()
    for _, set in ipairs({ "none", "friend", "enemy" }) do
      for _, layer in ipairs({ "base", "L", "R", "LR" }) do
        for index = 1, #ns.SLOTS do ActionSpell(ns.GamepadPageSlot(set, layer, index)) end
      end
    end
  end
  local function Update()
    local canCreate = not InCombatLockdown()
    if catalogDirty then ReadCatalog(); catalogDirty = false end
    if warmSlots and canCreate then WarmSlots(); warmSlots = false end
    local buffs, debuffs = TargetLists()
    local poll = not canCreate and GetTime() >= nextSnapshot
    if poll then
      playerBuffs.dirty, buffs.dirty = true, true
      if debuffs then debuffs.dirty = true end
    end
    if poll or playerBuffs.dirty or buffs.dirty or (debuffs and debuffs.dirty) then
      ReadNativeItems()
    end
    RefreshList(playerBuffs)
    if buffs == targetBuffs then RefreshList(buffs) end
    if debuffs then RefreshList(debuffs) end
    local snapshot
    if poll then
      snapshot = { spells = {}, unresolvedSlots = {} }
      local context = debuffs and "enemy" or (buffs == targetBuffs and "friend" or "self")
      ns.db.actionAuraCombat[context] = snapshot
      nextSnapshot = GetTime() + 1
    end
    wipe(found)
    wipe(visited)
    local function Visit(button, mask, outline, slot, visible)
      if not button or visited[button] or (button.IsForbidden and button:IsForbidden()) then return end
      visited[button] = true
      local art = aurasOnButton[button]
      if not art and canCreate then art = CreateAuraArt(button, mask, outline) end
      if not art then return end
      local shown = visible and button:IsVisible()
      local id, restricted
      if shown then id, restricted = ActionSpell(slot) end
      if id and found[id] == nil then
        local match, reason = MatchAura(id, buffs, debuffs)
        found[id] = match or false
        UpdateAuraArt(art, match)
        if snapshot or (trace and debuffs) then
          local state = reason or (match == missing and "missing")
            or ((match.absentIfInactive or match.indicator) and "viewerState") or (match.native and "viewerAura") or "aura"
          if snapshot then snapshot.spells[id] = state end
          if trace and debuffs and (ns.db.actionAuraKinds[id] == "debuff" or warlockDebuffs[id]
            or warlockDebuffs[C_Spell.GetSpellName(id)] or (catalog[id] and catalog[id].kind == "debuff")) then
            RecordDebuff(trace, id, state, art.timeSource, art.clockViewer)
          end
        end
        return
      elseif restricted and snapshot and not id then
        snapshot.unresolvedSlots[slot] = true
      end
      UpdateAuraArt(art, id and found[id] or nil)
    end

    -- Bindings can switch panels in combat. Prepare the artwork on inactive buttons beforehand.
    local custom = ns.EnginePanelVisible
    for _, button in ipairs(ns.EngineDisplayButtons or {}) do
      Visit(button, nil, "hex_border_s", button.eslot or button.actionSlot, custom)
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
  local function AuraChanged(list, changes)
    list.dirty = true
    if not ReadableTable(changes) then return end
    local removed = changes.removedAuraInstanceIDs
    if ReadableTable(removed) then
      for _, id in ipairs(removed) do
        if Number(id) then list.instances[id] = nil end
      end
    end
  end
  ns.On("UNIT_AURA", function(_, unit, changes)
    if not Plain(unit) then RefreshAll(); return end
    if unit == "player" then AuraChanged(playerBuffs, changes) end
    if unit == "target" then AuraChanged(targetBuffs, changes); AuraChanged(targetDebuffs, changes) end
  end)
  ns.On("PLAYER_TARGET_CHANGED", TargetChanged)
  ns.On("ACTIONBAR_SLOT_CHANGED", function(_, slot)
    if Number(slot) and slot > 0 then slotSpells[slot] = nil; ActionSpell(slot) end
    warmSlots = true
  end)
  ns.On("PLAYER_ENTERING_WORLD", function()
    wipe(slotSpells)
    catalogDirty, warmSlots = true, true
    playerBuffs.instances, playerBuffs.dirty = {}, true
    TargetChanged()
  end)
  for _, event in ipairs({ "SPELLS_CHANGED", "COOLDOWN_VIEWER_DATA_LOADED", "COOLDOWN_VIEWER_TABLE_HOTFIXED",
    "COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED" }) do
    ns.On(event, function() catalogDirty, warmSlots = true, true end)
  end
  ns.On("PLAYER_REGEN_DISABLED", function()
    wipe(ns.db.actionAuraCombat)
    trace = { start = GetTime(), spells = {}, casts = {} }
    ns.db.actionAuraTrace = trace
    nextSnapshot = 0
    RefreshAll()
  end)
  ns.On("UNIT_SPELLCAST_SUCCEEDED", function(event, unit, castGUID, spell)
    if trace and Plain(unit) and unit == "player" and Number(spell) then trace.casts[spell] = true end
  end)
  ns.RecordAuraBlock = function(func)
    if trace and Plain(func) and type(func) == "string" then trace.blocked = func end
  end
  ns.On("PLAYER_REGEN_ENABLED", function()
    RefreshAll()
    if ns.db.auraAutoReport then PrintDebuffTrace(trace, true) end
    trace = nil
  end)
  C_Timer.NewTicker(0.2, Update)
  Update()
end

function ns.PrintAuraCombat()
  PrintDebuffTrace(ns.db.actionAuraTrace, false)
  local contexts = { self = "на себе", friend = "союзник", enemy = "противник" }
  if not next(ns.db.actionAuraCombat) then ns.Print("Ещё нет записи о подсветке в бою."); return end
  for _, key in ipairs({ "self", "friend", "enemy" }) do
    local snapshot = ns.db.actionAuraCombat[key]
    if snapshot then
      ns.Print("Последний бой — " .. contexts[key])
      local lines = {}
      for spell, state in pairs(snapshot.spells) do
        local name = C_Spell.GetSpellName(spell) or tostring(spell)
        lines[#lines + 1] = name .. " (" .. spell .. ") — " .. stateLabels[state]
      end
      table.sort(lines)
      for _, line in ipairs(lines) do print(line) end
      for slot in pairs(snapshot.unresolvedSlots) do print("Слот " .. slot .. " — заклинание недоступно") end
      if #lines == 0 and not next(snapshot.unresolvedSlots) then print("На видимых кнопках нет распознанных заклинаний.") end
    end
  end
end
