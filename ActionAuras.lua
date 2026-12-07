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
  local categories = Enum and Enum.CooldownViewerCategory
  if not (categories and CV.GetCooldownViewerCategorySet and CV.GetCooldownViewerCooldownInfo) then return end
  for _, category in pairs(categories) do
    if type(category) == "number" and category >= 0 then
      local ok, entries = pcall(CV.GetCooldownViewerCategorySet, category)
      if ok and Plain(entries) and type(entries) == "table" then
        for _, cooldownID in ipairs(entries) do
          local info = CV.GetCooldownViewerCooldownInfo(cooldownID)
          if info and info.hasAura and info.spellID then
            local ids = { info.spellID }
            if info.overrideSpellID then ids[#ids + 1] = info.overrideSpellID end
            if info.overrideTooltipSpellID then ids[#ids + 1] = info.overrideTooltipSpellID end
            for _, id in ipairs(info.linkedSpellIDs or {}) do ids[#ids + 1] = id end
            local entry = { ids = ids }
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
local function ReadNativeItems()
  wipe(nativeItems)
  for i, name in ipairs(viewerNames) do
    local viewer = _G[name]
    if viewer and viewer:IsShown() and viewer.itemFramePool and not (viewer.IsEditing and viewer:IsEditing()) then
      for frame in viewer.itemFramePool:EnumerateActive() do
        local info = frame.GetCooldownInfo and frame:GetCooldownInfo()
        if info and info.spellID and frame.GetAuraDataUnit and frame.GetAuraDataCached and frame.GetAuraSpellInstanceID then
          local function Add(id)
            if Number(id) then
              local items = nativeItems[id] or {}
              nativeItems[id] = items
              items[#items + 1] = { frame = frame, auraOnly = i <= 2, cooldownID = info.cooldownID }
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
  if not list.complete and list.queried[spell] == nil and UA.GetUnitAuraBySpellID then
    local absent = true
    local ids = entry and entry.ids or { spell }
    for _, id in ipairs(ids) do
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
  local match = debuffs and FindAura(debuffs, spell, name, entry)
  match = match or FindAura(buffs, spell, name, entry)
  local known = ns.db.actionAuraKinds
  if match then
    known[spell] = match.list.kind
    return match
  end
  if not known[spell] and buffs == targetBuffs and FindAura(playerBuffs, spell, name, entry) then
    known[spell] = "buff"
  end
  local kind = known[spell] or (entry and entry.kind)
  local list
  if kind == "buff" then list = buffs elseif kind == "debuff" then list = debuffs end

  -- Read the stock viewer's published association, including auras first applied in
  -- combat. Use its cached unit: its default scan can pick the player before the target.
  local inactive
  for _, item in ipairs(nativeItems[spell] or {}) do
    local frame = item.frame
    local unit = frame:GetAuraDataUnit()
    if Plain(unit) and frame:GetCooldownID() == item.cooldownID then
      local source = list
      if not source and kind == nil then
        if unit == buffs.unit then source = buffs elseif debuffs and unit == "target" then source = debuffs end
      end
      if source and unit == source.unit then
        known[spell] = source.kind
        if not item.match or item.match.list ~= source then
          local aura = frame:GetAuraDataCached()
          if not ReadableTable(aura) then aura = nil end
          item.match = { list = source, instance = Number(frame:GetAuraSpellInstanceID()), native = true,
            duration = aura and Number(aura.duration), expiration = aura and Number(aura.expirationTime) }
        end
        return item.match
      end
      if list and not unit and item.auraOnly then inactive = frame end
    end
  end
  if not list then return nil, kind and "noTarget" or "unclassified" end
  if list.complete or list.queried[spell] then return missing end
  if inactive then return { absentIfInactive = inactive } end
  return nil, "unreadable"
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
  -- Native viewer frames are pooled and their active flag can change in place.
  if art.match == match and not (match and match.absentIfInactive) then return end
  art.match = match
  art.full:Hide()
  local timer = art.timer
  timer:Clear()
  if not match then art:Hide(); return end

  art.full:SetAlpha(1)
  if match == missing or match.absentIfInactive then
    art.full:SetVertexColor(unpack(missing))
    if match.absentIfInactive then
      local active = match.absentIfInactive:IsActive()
      if not Plain(active) then
        if not art.full.SetAlphaFromBoolean then art:Hide(); return end
        art.full:SetAlphaFromBoolean(active, 0, 1)
      elseif active ~= false then
        art:Hide()
        return
      end
    end
    art.full:Show()
    art:Show()
    return
  end

  local unit = match.list.unit
  art.full:SetVertexColor(unpack(present))
  timer:SetSwipeColor(present[1], present[2], present[3], 1)
  local applied = false
  if match.instance and UA.GetAuraDuration and timer.SetCooldownFromDurationObject then
    local ok, data = pcall(UA.GetAuraDuration, unit, match.instance)
    if ok and Plain(data) and data then applied = pcall(timer.SetCooldownFromDurationObject, timer, data) end
  end
  if not applied and match.expiration and match.expiration > GetTime() and match.duration and match.duration > 0 then
    timer:SetCooldown(match.expiration - match.duration, match.duration)
    applied = true
  end
  if not applied or match.duration == 0 then
    art.full:Show()
  elseif match.instance and UA.DoesAuraHaveExpirationTime and art.full.SetAlphaFromBoolean then
    local ok, expires = pcall(UA.DoesAuraHaveExpirationTime, unit, match.instance)
    if ok and (not Plain(expires) or type(expires) == "boolean") then
      art.full:SetAlphaFromBoolean(expires, 0, 1)
      art.full:Show()
    end
  end
  art:Show()
end

function ns.InitActionAuras()
  if not GetActionInfo or not (UA.GetUnitAuras or UA.GetAuraDataBySpellName or UA.GetAuraDataByIndex or UA.GetUnitAuraInstanceIDs) then return end
  local _, desktopBars = ns.DesktopBarOptions(1)
  local found, visited = {}, {}
  local catalogDirty, warmSlots, nextSnapshot = true, true, 0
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
    if not canCreate and (poll or playerBuffs.dirty or buffs.dirty or (debuffs and debuffs.dirty)) then
      ReadNativeItems()
    elseif canCreate then
      wipe(nativeItems)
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
        if snapshot then
          snapshot.spells[id] = reason or (match == missing and "missing")
            or (match.absentIfInactive and "viewerState") or (match.native and "viewerAura") or "aura"
        end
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
    nextSnapshot = 0
    RefreshAll()
  end)
  ns.On("PLAYER_REGEN_ENABLED", RefreshAll)
  C_Timer.NewTicker(0.2, Update)
  Update()
end

function ns.PrintAuraCombat()
  local labels = { aura = "эффект есть", viewerAura = "эффект есть (панель Blizzard)", missing = "отсутствует",
    viewerState = "индикатор Blizzard", unreadable = "данные недоступны", unclassified = "тип эффекта неизвестен",
    noTarget = "нет подходящей цели" }
  local contexts = { self = "на себе", friend = "союзник", enemy = "противник" }
  if not next(ns.db.actionAuraCombat) then ns.Print("Ещё нет записи о подсветке в бою."); return end
  for _, key in ipairs({ "self", "friend", "enemy" }) do
    local snapshot = ns.db.actionAuraCombat[key]
    if snapshot then
      ns.Print("Последний бой — " .. contexts[key])
      local lines = {}
      for spell, state in pairs(snapshot.spells) do
        local name = C_Spell.GetSpellName(spell) or tostring(spell)
        lines[#lines + 1] = name .. " (" .. spell .. ") — " .. labels[state]
      end
      table.sort(lines)
      for _, line in ipairs(lines) do print(line) end
      for slot in pairs(snapshot.unresolvedSlots) do print("Слот " .. slot .. " — заклинание недоступно") end
      if #lines == 0 and not next(snapshot.unresolvedSlots) then print("На видимых кнопках нет распознанных заклинаний.") end
    end
  end
end
