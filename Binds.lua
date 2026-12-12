-- Edit HexHUD's three target sets, with four trigger layers per set.

local _, ns = ...
local T = ns.OptionsText

local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD = { 1, 0.77, 0.3 }
local SIZE, GAP = 38, 8
local CAB = C_ActionBar or {}
local GetActionTexture = _G.GetActionTexture or CAB.GetActionTexture
local GetActionInfo = _G.GetActionInfo or CAB.GetActionInfo
local HasAction = _G.HasAction or CAB.HasAction
local PickupAction = _G.PickupAction or CAB.PickupAction
local PlaceAction = _G.PlaceAction or CAB.PutActionInSlot

local TABS = {
  { set = "none", title = "Без цели", color = 1 },
  { set = "enemy", title = "Враг", color = "hostile" },
  { set = "friend", title = "Союзник", color = "friendly" },
}
local ROWS = {
  { layer = "base", title = "База", desc = "без триггеров", color = 1 },
  { layer = "L", title = "L2", desc = "зажат левый триггер", color = 2 },
  { layer = "R", title = "R2", desc = "зажат правый триггер", color = 3 },
  { layer = "LR", title = "L2+R2", desc = "зажаты оба триггера", color = 4 },
}
local KEY_NAMES = { "влево", "вверх", "вправо", "вниз", "X", "Y", "B", "A" }
local window, status, listChild
local copyButton, copyPicker, copyMenu
local formPicker, formMenu, formHint
local formChoices = {}
local currentForm -- the bonus bar shown on the stance bar's row; nil: the tab's own page
local actionMenu, ShowActionMenu
local copySources = {}
local copying
local slotButtons, tabButtons, listRows = {}, {}, {}
local currentTab = 1
local listMode = "spells"

local function Text(parent, size, layer)
  local t = parent:CreateFontString(nil, layer or "OVERLAY")
  t:SetFont(STANDARD_TEXT_FONT, size or 12, "OUTLINE")
  return t
end

local function Say(text, r, g, b)
  if status then
    status:SetText(text or "")
    status:SetTextColor(r or 0.8, g or 0.82, b or 0.88)
  end
end

local function CanEdit()
  if InCombatLockdown() then
    Say(T("В бою бинды менять нельзя."), 1, 0.4, 0.3)
    return false
  end
  return true
end

-- the game's top bar button that does a standard action (for its icon)
local function SpecialIcon(index)
  local pu = ns.GamepadPageUnit and ns.GamepadPageUnit()
  local bar = pu and pu.actionBars and pu.actionBars.topBar
  local btn = bar and ns.GameButton(bar, ns.SLOTS[index])
  local src = btn and ((btn.SpecialActionIcon and ns.ShownNotSecret(btn.SpecialActionIcon) and btn.SpecialActionIcon)
    or btn.icon or btn.Icon)
  return src
end

local function SetIconFrom(tex, src)
  local atlas = src and src.GetAtlas and src:GetAtlas()
  if atlas then
    tex:SetAtlas(atlas, false)
    tex:SetTexCoord(0, 1, 0, 1)
  elseif src and src:GetTexture() then
    tex:SetTexture(src:GetTexture())
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  else
    return false
  end
  return true
end

-- ---------- the forms (remembered by Engine.lua) ----------

local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"

local function FormOf(bar)
  for _, form in ipairs(ns.EngineForms and ns.EngineForms() or {}) do
    if form.bar == bar then return form end
  end
  return { bar = bar }
end

local function FormLabel(form)
  local name = form.spell and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(form.spell)
  if not name then return form.stealth and T("Стелс") or T("Форма %d"):format(form.bar) end
  return form.stealth and (name .. " (" .. T("стелс") .. ")") or name
end

local function FormIcon(form)
  return form.spell and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(form.spell) or QUESTION_MARK
end

-- a button of the form picker: form's icon and name, or "Обычный" for nil
local function ShowFormChoice(button, form)
  button.icon:SetShown(form ~= nil)
  if form then button.icon:SetTexture(FormIcon(form)) end
  button.text:ClearAllPoints()
  if form then
    button.text:SetPoint("LEFT", button.icon, "RIGHT", 4, 0)
  else
    button.text:SetPoint("LEFT", 8, 0)
  end
  button.text:SetPoint("RIGHT", -button.textRight, 0)
  button.text:SetText(form and FormLabel(form) or T("Обычный"))
end

-- the row and, on the stance bar's row, the form: for the status line
local function Where(b)
  if not b.formSlot then return T(b.row.title) end
  return T(b.row.title) .. ", " .. FormLabel(FormOf(currentForm))
end

-- ---------- the buttons of a panel ----------

-- form: the bonus bar shown on the stance bar's row, else nil. A form's slots are the game's own storage for
-- it: the same on the three tabs and with no special keys, as the game plays all 8 keys (owner's decision).
local function UpdateSlot(b, set, inherited, form)
  local layer, i = b.row.layer, b.index
  local formSlot = form and ns.EngineBonusSlot and ns.EngineBonusSlot(form, i) or nil
  if formSlot then inherited = false end
  local special = not formSlot and ns.EngineSpecialOf(set, layer, i) or nil
  local slot = formSlot or ns.GamepadPageSlot(set, layer, i)
  b.formSlot = formSlot
  b.special, b.slot, b.inherited = special, not special and slot or nil, inherited
  b.navSkip = inherited
  b.navRightClick = not inherited and (slot ~= nil or special ~= nil)
  b:SetAlpha(inherited and 0.7 or 1)
  b.label:SetText(special and T(ns.ENGINE_SPECIAL_LABEL[special]) or "")
  b.icon:Hide()
  if special then
    if SetIconFrom(b.icon, SpecialIcon(ns.ENGINE_SPECIAL_FACE[special])) then b.icon:Show() end
    b.icon:SetVertexColor(0.8, 0.8, 0.8)
  elseif slot and HasAction(slot) then
    b.icon:SetTexture(GetActionTexture(slot))
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon:SetVertexColor(1, 1, 1)
    b.icon:Show()
  end
end

local function RefreshTab()
  local set = TABS[currentTab].set
  local _, legacySource = ns.GamepadPageInheritance(set)
  local source = copySources[set] or legacySource
  local inUse = ns.GamepadPageInUse(set)
  copyButton:SetShown(source ~= nil)
  copyPicker:SetShown(source ~= nil)
  for _, tab in ipairs(TABS) do
    if tab.set == source then copyPicker.text:SetText(T(tab.title)) end
  end
  -- With a form chosen the stance bar's row shows that form (owner's decision). The layer is the game's setting;
  -- with "None" the game replaces no row and there is nothing to choose.
  local formLayer = ns.EngineFormLayerSetting and ns.EngineFormLayerSetting()
  if not formLayer then currentForm = nil end
  formPicker:SetShown(formLayer ~= nil)
  ShowFormChoice(formPicker, currentForm and FormOf(currentForm) or nil)
  for _, row in ipairs(ROWS) do
    local shared = currentForm and row.layer == formLayer
    row.descText:SetText(shared and (T(row.desc) .. " · " .. T("общий для всех целей")) or T(row.desc))
  end
  for _, b in ipairs(slotButtons) do
    UpdateSlot(b, inUse, inUse ~= set, b.row.layer == formLayer and currentForm or nil)
  end
  for i, t in ipairs(tabButtons) do
    local c = ns.LAYER_COLORS[TABS[i].color] or GOLD
    t:SetBackdropBorderColor(c[1], c[2], c[3], i == currentTab and 1 or 0.35)
    t.text:SetTextColor(i == currentTab and 1 or 0.6, i == currentTab and 1 or 0.6, i == currentTab and 1 or 0.6)
  end
end

local function PlaceOn(b)
  if not CanEdit() or not GetCursorInfo() then return end
  if b.formSlot then -- straight into the form's slot: no HexHUD pool, no special keys
    if not pcall(PlaceAction, b.formSlot) or not HasAction(b.formSlot) then
      return Say(T("Эта кнопка недоступна."), 1, 0.4, 0.3)
    end
    ClearCursor()
    Say(T("Назначена кнопка %s (%s)."):format(b.key, Where(b)))
    return RefreshTab()
  end
  if b.inherited then return Say(T("Скопируйте привязки, чтобы изменить их на этой вкладке."), 1, 0.8, 0.4) end
  local set, layer = TABS[currentTab].set, b.row.layer
  local slot, allocated = ns.EngineSlotForSpell(set, layer, b.index)
  if not slot then return Say(T("Эта кнопка недоступна."), 1, 0.4, 0.3) end
  ns.EngineOwnSlotChanging(slot)
  if not pcall(PlaceAction, slot) or not HasAction(slot) then
    if allocated then ns.EngineReleaseSlot(set, layer, b.index, slot) end
    return Say(T("Эта кнопка недоступна."), 1, 0.4, 0.3)
  end
  ClearCursor()
  ns.EngineOwnSlotChanged(slot)
  ns.EngineSetSpecial(set, layer, b.index, nil)
  ns.EngineChanged()
  Say(T("Назначена кнопка %s (%s)."):format(b.key, T(b.row.title)))
  RefreshTab()
end

local function Clear(b)
  if b.inherited or not CanEdit() or GetCursorInfo() then return end
  if b.formSlot then
    if HasAction(b.formSlot) then
      PickupAction(b.formSlot)
      ClearCursor()
    end
    Say(T("Очищена кнопка %s (%s)."):format(b.key, Where(b)))
    return RefreshTab()
  end
  local set, layer = TABS[currentTab].set, b.row.layer
  local slot = ns.GamepadPageSlot(set, layer, b.index)
  if slot and HasAction(slot) then
    PickupAction(slot)
    ClearCursor()
  end
  ns.EngineSetSpecial(set, layer, b.index, nil)
  if slot then ns.EngineReleaseSlot(set, layer, b.index, slot) end
  ns.EngineChanged()
  Say(T("Очищена кнопка %s (%s)."):format(b.key, T(b.row.title)))
  RefreshTab()
end

local function KeyBadge(parent, info)
  local badge = CreateFrame("Frame", nil, parent)
  badge:SetSize(16, 16)
  if info.arrow then
    local t = badge:CreateTexture(nil, "OVERLAY")
    t:SetAllPoints()
    t:SetTexture(ns.MEDIA .. "glyph_arrow")
    t:SetRotation(math.rad(info.arrow))
    t:SetVertexColor(0.87, 0.9, 0.96)
  else
    local colors = { X = { 0.25, 0.55, 1 }, Y = { 1, 0.82, 0.2 }, B = { 0.95, 0.3, 0.3 }, A = { 0.38, 0.85, 0.33 } }
    local c = colors[info.face]
    local t = Text(badge, 12)
    t:SetPoint("CENTER")
    t:SetText(info.face)
    t:SetTextColor(c[1], c[2], c[3])
  end
  return badge
end

local function CreateSlot(parent, row, i)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(SIZE, SIZE)
  b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
  b:SetBackdropColor(0.05, 0.06, 0.09, 0.95)
  local c = ns.LAYER_COLORS[row.color] or GOLD
  b:SetBackdropBorderColor(c[1], c[2], c[3], 0.8)
  b.row, b.index, b.key = row, i, T(KEY_NAMES[i])
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 2, -2)
  b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  b.label = Text(b, 9)
  b.label:SetPoint("BOTTOM", 0, 2)
  b.label:SetWidth(SIZE + 8)
  b.label:SetTextColor(1, 0.9, 0.6)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.12)
  KeyBadge(b, ns.SLOTS[i]):SetPoint("TOP", b, "BOTTOM", 0, -1)

  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnReceiveDrag", PlaceOn)
  b:SetScript("OnClick", function(self, button)
    if button == "RightButton" then return Clear(self) end
    if GetCursorInfo() then return PlaceOn(self) end
    if not self.inherited and CanEdit() then ShowActionMenu(self) end
  end)
  b:SetScript("OnDragStart", function(self)
    if self.inherited or not self.slot or not CanEdit() or not HasAction(self.slot) then return end
    PickupAction(self.slot)
    RefreshTab()
  end)
  b:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.special then
      GameTooltip:SetText(T(self.row.title) .. " (" .. self.key .. ")")
      GameTooltip:AddLine(T("Действие игры: %s"):format(T(ns.ENGINE_SPECIAL_LABEL[self.special])), 1, 1, 1)
    elseif self.slot and self.slot > 0 and HasAction(self.slot) then
      GameTooltip:SetAction(self.slot)
    else
      GameTooltip:SetText(T(self.row.title) .. " (" .. self.key .. ")")
      if not self.inherited then
        GameTooltip:AddLine(T("Пусто: перетащите сюда заклинание или выберите действие слева."), 1, 1, 1, true)
      end
    end
    if self.inherited then
      GameTooltip:AddLine(T("Скопируйте привязки, чтобы изменить их на этой вкладке."), 1, 0.8, 0.4, true)
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if not GameTooltip:IsForbidden() then GameTooltip:Hide() end end)
  return b
end

-- ---------- spells and macros ----------

-- Spells grouped as in the game's spellbook (general, the class's specs), and with "highest rank only"
-- (db.bindsTopRank, on by default) only the top rank of each spell. Header rows carry only a title.

local function TopRankOnly() return ns.db.bindsTopRank ~= false end

function ns.GetBindsSpells(topRankOnly)
  local out = {}
  if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and Enum and Enum.SpellBookSpellBank) then return out end
  local bank = Enum.SpellBookSpellBank.Player
  local groups = {}
  for tab = 1, C_SpellBook.GetNumSpellBookSkillLines() do
    local line = C_SpellBook.GetSpellBookSkillLineInfo(tab)
    if line and not line.shouldHide then
      local group = { title = line.name or "", list = {}, byName = {} }
      for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
        local info = C_SpellBook.GetSpellBookItemInfo(i, bank)
        if info and info.itemType == Enum.SpellBookItemType.Spell and not info.isPassive and not info.isOffSpec then
          local _, sub = C_SpellBook.GetSpellBookItemName(i, bank)
          sub = type(sub) == "string" and sub or ""
          local e = { base = info.name, name = info.name, icon = info.iconID, spellID = info.spellID, skillLine = tab,
            rank = tonumber(sub:match("%d+")) or 0,
            tooltip = function() GameTooltip:SetSpellBookItem(i, bank) end,
            pickup = function() C_SpellBook.PickupSpellBookItem(i, bank) end }
          if sub ~= "" then e.name = info.name .. " (" .. sub .. ")" end
          local target = group
          local same = topRankOnly and target.byName[e.base]
          if same then
            if e.rank > same.rank then -- keep the higher rank in the first one's place
              for k, v in pairs(e) do same[k] = v end
            end
          else
            target.list[#target.list + 1] = e
            target.byName[e.base] = e
          end
        end
      end
      if #group.list > 0 then groups[#groups + 1] = group end
    end
  end
  for _, g in ipairs(groups) do
    out[#out + 1] = { header = true, name = g.title }
    for _, e in ipairs(g.list) do out[#out + 1] = e end
  end
  return out
end

local function HighestRanks()
  local byID, highest = {}, {}
  for _, spell in ipairs(ns.GetBindsSpells(false)) do
    if spell.spellID and spell.rank > 0 then
      local family = spell.skillLine .. ":" .. spell.base
      byID[spell.spellID] = { family = family, rank = spell.rank }
      local best = highest[family]
      if not best or spell.rank > best.rank then highest[family] = spell end
    end
  end
  return byID, highest
end

local function ActionSpell(slot)
  local kind, id = GetActionInfo(slot)
  if issecretvalue and (issecretvalue(kind) or issecretvalue(id)) then return end
  if kind == "spell" then return id end
end

local function UpgradeRanks()
  if not CanEdit() then return end
  if GetCursorInfo() then
    Say(T("Освободите курсор перед обновлением рангов."), 1, 0.4, 0.3)
    return
  end
  if not (GetActionInfo and PlaceAction and ns.GamepadPageSlot) then
    Say(T("Обновление рангов недоступно."), 1, 0.4, 0.3)
    return
  end

  local byID, highest = HighestRanks()
  local seen, upgrades = {}, {}
  local function Consider(slot, form)
    if not slot or seen[slot] then return end
    seen[slot] = true
    local id = ActionSpell(slot)
    local current = id and byID[id]
    local best = current and highest[current.family]
    if best and best.rank > current.rank then
      upgrades[#upgrades + 1] = { slot = slot, original = id, spell = best, form = form }
    end
  end
  for _, tab in ipairs(TABS) do
    for _, row in ipairs(ROWS) do
      for i = 1, #KEY_NAMES do
        if not ns.EngineSpecialOf(tab.set, row.layer, i) then Consider(ns.GamepadPageSlot(tab.set, row.layer, i)) end
      end
    end
  end
  -- the remembered forms' slots as well; they are not in HexHUD's pool
  for _, form in ipairs(ns.EngineForms and ns.EngineForms() or {}) do
    for i = 1, #KEY_NAMES do Consider(ns.EngineBonusSlot(form.bar, i), true) end
  end

  local updated = 0
  for _, upgrade in ipairs(upgrades) do
    if InCombatLockdown() or GetCursorInfo() then break end
    if ActionSpell(upgrade.slot) == upgrade.original then
      local picked = pcall(upgrade.spell.pickup)
      if picked and GetCursorInfo() == "spell" then
        if not upgrade.form then ns.EngineOwnSlotChanging(upgrade.slot) end
        pcall(PlaceAction, upgrade.slot)
      end
      ClearCursor()
      if not upgrade.form then ns.EngineOwnSlotChanged(upgrade.slot) end
      if ActionSpell(upgrade.slot) == upgrade.spell.spellID then updated = updated + 1 end
    end
  end
  if #upgrades == 0 then
    Say(T("Низшие ранги не найдены."))
  elseif updated < #upgrades then
    Say(T("Обновлено рангов: %d из %d."):format(updated, #upgrades))
  else
    Say(T("Обновлено рангов: %d."):format(updated))
  end
  RefreshTab()
end

local function Macros()
  local out = {}
  local account, character = GetNumMacros()
  local function Add(index)
    local name, icon = GetMacroInfo(index)
    if name then
      out[#out + 1] = { name = name, icon = icon, pickup = function() PickupMacro(index) end,
        tooltip = function()
          GameTooltip:SetText(name)
          local body = GetMacroBody(index)
          if body and body ~= "" then GameTooltip:AddLine(body, 1, 1, 1, true) end
        end }
    end
  end
  for i = 1, account or 0 do Add(i) end
  for i = 1, character or 0 do Add((MAX_ACCOUNT_MACROS or 120) + i) end
  return out
end

local function RefreshList()
  local entries = listMode == "spells" and ns.GetBindsSpells(TopRankOnly()) or Macros()
  for i, e in ipairs(entries) do
    local r = listRows[i]
    if not r then
      r = CreateFrame("Button", nil, listChild)
      r:SetSize(196, 24)
      r:SetPoint("TOPLEFT", 0, -(i - 1) * 25)
      r.icon = r:CreateTexture(nil, "ARTWORK")
      r.icon:SetSize(22, 22)
      r.icon:SetPoint("LEFT", 1, 0)
      r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      r.text = Text(r, 11)
      r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
      r.text:SetWidth(162)
      r.text:SetJustifyH("LEFT")
      r.text:SetWordWrap(false)
      local hl = r:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 1, 1, 0.08)
      r:RegisterForDrag("LeftButton")
      local function Take(self)
        if self.entry.header or not CanEdit() then return end
        ClearCursor()
        self.entry.pickup()
        Say(T("«%s» на курсоре: щёлкните по кнопке справа."):format(self.entry.name))
      end
      r:SetScript("OnClick", Take)
      r:SetScript("OnDragStart", Take)
      -- the full tooltip: ranks and descriptions tell same-named spells apart
      r:SetScript("OnEnter", function(self)
        if GameTooltip:IsForbidden() or not self.entry or self.entry.header then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local ok = pcall(self.entry.tooltip)
        if not ok and self.entry.spellID then pcall(GameTooltip.SetSpellByID, GameTooltip, self.entry.spellID) end
        GameTooltip:Show()
      end)
      r:SetScript("OnLeave", function() if not GameTooltip:IsForbidden() then GameTooltip:Hide() end end)
      listRows[i] = r
    end
    r.entry = e
    r.navSkip = e.header -- section titles are not focused with the gamepad
    if e.header then
      r.icon:Hide()
      r.text:ClearAllPoints()
      r.text:SetPoint("LEFT", 2, -3)
      r.text:SetText(e.name)
      r.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
      r.icon:SetTexture(e.icon)
      r.icon:Show()
      r.text:ClearAllPoints()
      r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
      r.text:SetText(e.name)
      r.text:SetTextColor(1, 1, 1)
    end
    r:Show()
  end
  for i = #entries + 1, #listRows do listRows[i]:Hide() end
  listChild:SetHeight(math.max(1, #entries * 25))
end

-- ---------- the window ----------

local function ReadSlot(slot)
  local kind, id, subtype = GetActionInfo(slot)
  if issecretvalue and (issecretvalue(kind) or issecretvalue(id) or issecretvalue(subtype)) then return end
  if not kind then return false end
  return { kind = kind, id = id, subtype = subtype }
end

local function SameAction(a, b)
  return a == b or (a and b and a.kind == b.kind and a.id == b.id and a.subtype == b.subtype)
end

local function GetPickup(action)
  local kind, id, subtype = action.kind, action.id, action.subtype
  if id == nil then return end
  if kind == "spell" then return C_Spell and C_Spell.PickupSpell or PickupSpell, id end
  if kind == "macro" then return PickupMacro, id end
  if kind == "item" then
    if PlayerHasToy and PlayerHasToy(id) and C_ToyBox and C_ToyBox.PickupToyBoxItem then
      return C_ToyBox.PickupToyBoxItem, id
    end
    return C_Item and C_Item.PickupItem or PickupItem, id
  end
  if kind == "equipmentset" and C_EquipmentSet then
    local setID = type(id) == "number" and id or C_EquipmentSet.GetEquipmentSetID(id)
    if setID then return C_EquipmentSet.PickupEquipmentSet, setID end
  end
  if kind == "flyout" and C_SpellBook and Enum.SpellBookItemType.Flyout then
    local bank = Enum.SpellBookSpellBank.Player
    for which = 1, C_SpellBook.GetNumSpellBookSkillLines() do
      local line = C_SpellBook.GetSpellBookSkillLineInfo(which)
      if line then
        for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
          local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
          if info and info.itemType == Enum.SpellBookItemType.Flyout and info.actionID == id then
            return C_SpellBook.PickupSpellBookItem, slot, bank
          end
        end
      end
    end
  end
  if (kind == "mount" or kind == "summonmount" or (kind == "companion" and subtype == "MOUNT")) and C_MountJournal then
    if id == 268435455 then return C_MountJournal.Pickup, 0 end
    local mountID = kind == "companion" and C_MountJournal.GetMountFromSpell(id) or id
    for index = 1, C_MountJournal.GetNumDisplayedMounts() do
      if C_MountJournal.GetDisplayedMountID(index) == mountID then return C_MountJournal.Pickup, index end
    end
  end
  if (kind == "battlepet" or kind == "summonpet" or (kind == "companion" and subtype == "CRITTER"))
    and type(id) == "string" and C_PetJournal then
    return C_PetJournal.PickupPet, id
  end
  if kind == "outfit" and C_TransmogOutfitInfo then return C_TransmogOutfitInfo.PickupOutfit, id end
end

local function PickUpCopy(action)
  if not action.pickup then return false end
  local ok
  if action.bank then
    ok = pcall(action.pickup, action.pickupID, action.bank)
  else
    ok = pcall(action.pickup, action.pickupID)
  end
  return ok and GetCursorInfo() ~= nil
end

local function PrepareActionCopy(action)
  if not action then return true end
  action.pickup, action.pickupID, action.bank = GetPickup(action)
  local ready = PickUpCopy(action)
  ClearCursor()
  return ready
end

local function WriteSlot(slot, action)
  if SameAction(ReadSlot(slot), action) then return true end
  if InCombatLockdown() then return false end
  -- PickupAction removes a binding, so filled source slots are recreated from their original action.
  if action then
    if PickUpCopy(action) then
      ns.EngineOwnSlotChanging(slot)
      pcall(PlaceAction, slot)
    end
  else
    pcall(PickupAction, slot)
  end
  ClearCursor()
  ns.EngineOwnSlotChanged(slot)
  return SameAction(ReadSlot(slot), action)
end

local function CopyPage(source, target)
  if not CanEdit() or copying then return end
  if GetCursorInfo() then return Say(T("Освободите курсор перед копированием."), 1, 0.4, 0.3) end
  if not (GetActionInfo and PickupAction and PlaceAction) then
    return Say(T("Копирование привязок недоступно."), 1, 0.4, 0.3)
  end
  source = ns.GamepadPageInUse(source)
  if source == target then return end
  local changes = {}
  for _, row in ipairs(ROWS) do
    for i = 1, #KEY_NAMES do
      local layer = row.layer
      local from = ns.GamepadPageSlot(source, layer, i)
      local to = ns.GamepadPageSlot(target, layer, i)
      local oldSpecial = ns.EngineSpecialOf(target, layer, i)
      local special = ns.EngineSpecialOf(source, layer, i)
      if not (from and to) and (layer ~= "base" or i <= 4) then
        return Say(T("Копирование привязок недоступно."), 1, 0.4, 0.3)
      end
      local before, after = false, false
      if to then before = ReadSlot(to) end
      if from and not special then after = ReadSlot(from) end
      if before == nil or after == nil then
        return Say(T("Копирование привязок недоступно."), 1, 0.4, 0.3)
      end
      local write = not SameAction(before, after)
      if write and not (PrepareActionCopy(after) and PrepareActionCopy(before)) then
        return Say(T("Не удалось подготовить кнопку %s (%s) к копированию.")
          :format(T(KEY_NAMES[i]), T(row.title)), 1, 0.4, 0.3)
      end
      if write or special ~= oldSpecial then
        changes[#changes + 1] = { slot = to, before = before, after = after, special = special,
          write = write, layer = layer, index = i }
      end
    end
  end

  local function ReleaseNewSlots()
    for _, change in ipairs(changes) do
      if change.allocated then ns.EngineReleaseSlot(target, change.layer, change.index, change.slot) end
    end
  end
  for _, change in ipairs(changes) do
    if change.after and not change.slot then
      change.slot, change.allocated = ns.EngineSlotForSpell(target, change.layer, change.index)
      if not change.slot then
        ReleaseNewSlots()
        return Say(T("Недостаточно свободных ячеек для копирования."), 1, 0.4, 0.3)
      end
    end
  end

  copying = true
  for i, change in ipairs(changes) do
    if change.write and not WriteSlot(change.slot, change.after) then
      local recovered = true
      for j = i, 1, -1 do
        local previous = changes[j]
        if previous.write and not WriteSlot(previous.slot, previous.before) then recovered = false end
      end
      ReleaseNewSlots()
      copying = nil
      RefreshTab()
      if recovered then
        return Say(T("Копирование не удалось. Прежние привязки восстановлены."), 1, 0.4, 0.3)
      end
      return Say(T("Копирование прервано. Часть прежних привязок не удалось восстановить."), 1, 0.4, 0.3)
    end
  end
  for _, change in ipairs(changes) do
    ns.EngineSetSpecial(target, change.layer, change.index, change.special)
  end
  copying = nil
  ns.UseOwnGamepadPage(target)
  RefreshTab()
  Say(T("Привязки скопированы. Теперь их можно менять на этой вкладке."))
end

local function Button(parent, label, width)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width, 24)
  b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
  b:SetBackdropColor(0.12, 0.10, 0.07, 0.95)
  b:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  b.text = Text(b, 11)
  b.text:SetPoint("CENTER")
  b.text:SetText(T(label))
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.8, 0.4, 0.12)
  return b
end

local function CreateBindsMenu(parent, rows)
  local menu = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  menu:SetSize(138, 4 + rows * 26)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetFrameLevel(parent:GetFrameLevel() + 50)
  menu:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
  menu:SetBackdropColor(0.05, 0.06, 0.09, 0.98)
  menu:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  menu:EnableMouse(true)
  menu:Hide()
  return menu
end

ShowActionMenu = function(button)
  copyMenu:Hide()
  formMenu:Hide()
  if not actionMenu then
    actionMenu = CreateBindsMenu(window, #ns.ENGINE_SPECIAL_KEYS + 1)
    actionMenu.items = {}
    for i = 1, #ns.ENGINE_SPECIAL_KEYS + 1 do
      local special = ns.ENGINE_SPECIAL_KEYS[i]
      local item = Button(actionMenu, special and ns.ENGINE_SPECIAL_LABEL[special] or "Очистить", 130)
      item.special = special
      actionMenu.items[i] = item
      item:SetScript("OnClick", function()
        local target = actionMenu.target
        actionMenu:Hide()
        if not CanEdit() then return end
        if not special then return Clear(target) end
        ns.EngineSetSpecial(TABS[currentTab].set, target.row.layer, target.index, special)
        ns.EngineChanged()
        RefreshTab()
      end)
    end
  end
  if actionMenu:IsShown() and actionMenu.target == button then return actionMenu:Hide() end
  -- a form's slot takes no special keys: only "Очистить"
  local shown = 0
  for _, item in ipairs(actionMenu.items) do
    local show = not (button.formSlot and item.special)
    item:SetShown(show)
    if show then
      item:SetPoint("TOPLEFT", 4, -3 - shown * 26)
      shown = shown + 1
    end
  end
  actionMenu:SetHeight(4 + shown * 26)
  actionMenu.target = button
  actionMenu:ClearAllPoints()
  actionMenu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -10)
  actionMenu:Show()
end

local function BuildCopyControls(parent, x)
  copyButton = Button(parent, "Скопировать с", 114)
  copyButton:SetPoint("TOPLEFT", x, -73)
  copyPicker = Button(parent, "", 130)
  copyPicker:SetPoint("LEFT", copyButton, "RIGHT", 6, 0)
  copyPicker.text:SetPoint("CENTER", -7, 0)
  local arrow = copyPicker:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  arrow:SetSize(14, 14)
  arrow:SetPoint("RIGHT", -5, 0)

  copyMenu = CreateBindsMenu(parent, #TABS - 1)
  copyMenu:SetPoint("TOPLEFT", copyPicker, "BOTTOMLEFT", 0, -2)

  local choices = {}
  for i = 1, #TABS - 1 do
    local choice = Button(copyMenu, "", 130)
    choice:SetPoint("TOPLEFT", 4, -3 - (i - 1) * 26)
    choice:SetScript("OnClick", function(self)
      copyMenu:Hide()
      copySources[TABS[currentTab].set] = self.source
      Say("")
      RefreshTab()
    end)
    choices[i] = choice
  end

  copyButton:SetScript("OnClick", function()
    copyMenu:Hide()
    formMenu:Hide()
    if actionMenu then actionMenu:Hide() end
    local set = TABS[currentTab].set
    local _, legacySource = ns.GamepadPageInheritance(set)
    local source = copySources[set] or legacySource
    if source then CopyPage(source, set) end
  end)
  copyButton:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Заменяет привязки текущей вкладки во всех четырёх слоях."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  copyButton:SetScript("OnLeave", function() if not GameTooltip:IsForbidden() then GameTooltip:Hide() end end)
  copyPicker:SetScript("OnClick", function()
    if copyMenu:IsShown() then return copyMenu:Hide() end
    formMenu:Hide()
    if actionMenu then actionMenu:Hide() end
    local i = 1
    for index, tab in ipairs(TABS) do
      if index ~= currentTab then
        local choice = choices[i]
        choice.source = tab.set
        choice.text:SetText(T(tab.title))
        i = i + 1
      end
    end
    copyMenu:Show()
  end)
end

-- The form picker (owner's decision): "Обычный" or a form this character has been in. The stance bar's row then
-- shows and edits that form's actions, without entering the form.
local function FormButton(parent, width, right)
  local b = Button(parent, "", width)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(18, 18)
  b.icon:SetPoint("LEFT", 5, 0)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.text:SetJustifyH("LEFT")
  b.text:SetWordWrap(false)
  b.textRight = right
  return b
end

local function BuildFormControls(parent, x, y)
  formPicker = FormButton(parent, 174, 20)
  formPicker:SetPoint("TOPLEFT", x, y)
  local arrow = formPicker:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  arrow:SetSize(14, 14)
  arrow:SetPoint("RIGHT", -5, 0)

  formMenu = CreateBindsMenu(parent, 1)
  formMenu:SetWidth(182)
  formMenu:SetPoint("TOPRIGHT", formPicker, "BOTTOMRIGHT", 0, -2)
  formHint = Text(formMenu, 10)
  formHint:SetPoint("TOPLEFT", 8, -33)
  formHint:SetWidth(166)
  formHint:SetJustifyH("LEFT")
  formHint:SetTextColor(0.75, 0.77, 0.82)
  formHint:SetText(T("Форма появится здесь после первого входа в неё."))

  formPicker:SetScript("OnClick", function()
    if formMenu:IsShown() then return formMenu:Hide() end
    copyMenu:Hide()
    if actionMenu then actionMenu:Hide() end
    local choices = { false } -- false: the tab's own page
    for _, form in ipairs(ns.EngineForms and ns.EngineForms() or {}) do choices[#choices + 1] = form end
    for i, form in ipairs(choices) do
      local choice = formChoices[i]
      if not choice then
        choice = FormButton(formMenu, 174, 6)
        choice:SetPoint("TOPLEFT", 4, -3 - (i - 1) * 26)
        choice:SetScript("OnClick", function(self)
          formMenu:Hide()
          currentForm = self.bar
          Say("")
          RefreshTab()
        end)
        formChoices[i] = choice
      end
      choice.bar = form and form.bar or nil
      ShowFormChoice(choice, form or nil)
      local chosen = choice.bar == currentForm
      choice.text:SetTextColor(chosen and GOLD[1] or 1, chosen and GOLD[2] or 1, chosen and GOLD[3] or 1)
      choice:Show()
    end
    for i = #choices + 1, #formChoices do formChoices[i]:Hide() end
    -- no form seen yet: say how one gets here
    formHint:SetShown(#choices == 1)
    local height = 4 + #choices * 26
    if #choices == 1 then height = height + formHint:GetStringHeight() + 8 end
    formMenu:SetHeight(height)
    formMenu:Show()
  end)
end

-- The binds content lives on the settings window's "Бинды" tab (Options.lua): one window, one gamepad
-- navigation. Its coordinates are those of the former 700 x 560 window, placed so its rows sit under the tabs.
local function Create(parent)
  window = CreateFrame("Frame", "HexHUDBinds", parent)
  window:SetSize(700, 560)
  window:SetPoint("TOPLEFT", parent, "TOPLEFT", -6, 36)

  -- left: spells / macros
  local spellsTab = Button(window, "Заклинания", 98)
  spellsTab:SetPoint("TOPLEFT", 14, -42)
  local macrosTab = Button(window, "Макросы", 98)
  macrosTab:SetPoint("LEFT", spellsTab, "RIGHT", 4, 0)
  spellsTab:SetScript("OnClick", function() listMode = "spells"; RefreshList() end)
  macrosTab:SetScript("OnClick", function() listMode = "macros"; RefreshList() end)
  local top = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
  top:SetSize(22, 22)
  top:SetPoint("TOPLEFT", 12, -70)
  local topLabel = Text(top, 11)
  topLabel:SetPoint("LEFT", top, "RIGHT", 2, 0)
  topLabel:SetText(T("Только высший ранг"))
  top:SetChecked(TopRankOnly())
  top:SetScript("OnClick", function(self)
    ns.db.bindsTopRank = self:GetChecked() and true or false
    RefreshList()
  end)
  local upgrade = Button(window, "Выставить высшие ранги", 200)
  upgrade:SetPoint("TOPLEFT", 14, -97)
  upgrade:SetScript("OnClick", UpgradeRanks)
  local list = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
  list:SetPoint("TOPLEFT", 14, -128)
  list:SetSize(200, 384)
  listChild = CreateFrame("Frame", nil, list)
  listChild:SetSize(196, 1)
  list:SetScrollChild(listChild)

  -- No button to open the spellbook: opened from addon code, its window puts a tainted entry on the Gamepad
  -- UI's binding stack, which the game reads before SetPreferredGamepadInteractTarget (ADDON_ACTION_FORBIDDEN).
  -- Open it with the game's own button; the binds window sits on the right so the book stays visible.
  local help = Text(window, 13)
  help:SetPoint("TOPLEFT", 250, -454)
  help:SetWidth(430)
  help:SetJustifyH("LEFT")
  help:SetSpacing(2)
  help:SetTextColor(0.75, 0.77, 0.82)
  help:SetText(T("Перетащите заклинание или макрос (из списка или из книги заклинаний игры) на кнопку.") .. "\n"
    .. T("Правый клик — очистить. Перетащите заклинание с кнопки, чтобы снять его."))

  -- right: tabs and the four panels
  local x0 = 250
  for i, tab in ipairs(TABS) do
    local t = Button(window, tab.title, 130)
    t:SetPoint("TOPLEFT", x0 + (i - 1) * 136, -42)
    t:SetScript("OnClick", function()
      copyMenu:Hide()
      formMenu:Hide()
      if actionMenu then actionMenu:Hide() end
      currentTab = i
      Say("")
      RefreshTab()
    end)
    tabButtons[i] = t
  end
  BuildCopyControls(window, x0)
  BuildFormControls(window, x0 + 256, -73)
  local y = -106
  for _, row in ipairs(ROWS) do
    local c = ns.LAYER_COLORS[row.color] or GOLD
    local t = Text(window, 13)
    t:SetPoint("TOPLEFT", x0, y)
    t:SetText(T(row.title))
    t:SetTextColor(c[1], c[2], c[3])
    local d = Text(window, 10)
    d:SetPoint("LEFT", t, "RIGHT", 8, 0)
    d:SetText(T(row.desc))
    d:SetTextColor(0.6, 0.62, 0.68)
    row.descText = d
    for i = 1, 8 do
      local b = CreateSlot(window, row, i)
      local x = x0 + (i - 1) * (SIZE + GAP) + (i > 4 and 14 or 0)
      b:SetPoint("TOPLEFT", window, "TOPLEFT", x, y - 18)
      slotButtons[#slotButtons + 1] = b
    end
    y = y - 18 - SIZE - 28
  end

  status = Text(window, 12)
  status:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -8)
  status:SetPoint("TOPRIGHT", help, "BOTTOMRIGHT", 0, -8)
  status:SetJustifyH("LEFT")
  status:SetJustifyV("TOP")
  Say("")

  window:SetScript("OnShow", function() RefreshList(); RefreshTab() end)
  window:SetScript("OnHide", function()
    copyMenu:Hide()
    formMenu:Hide()
    if actionMenu then actionMenu:Hide() end
  end)
  window:SetScript("OnEvent", function(_, event)
    if not window:IsVisible() or copying then return end
    if event == "UPDATE_MACROS" or event == "SPELLS_CHANGED" then RefreshList() else RefreshTab() end
  end)
  window:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
  window:RegisterEvent("UPDATE_MACROS")
  window:RegisterEvent("SPELLS_CHANGED")
  -- the stance bar setting names the form's row; not every client has the event
  pcall(window.RegisterEvent, window, "GAMEPAD_STANCE_BAR_OVERRIDE_CHANGED")
  RefreshTab()
end

-- Built into the settings window's "Бинды" tab.
function ns.BuildBindsPage(page)
  if not window then Create(page) end
end

function ns.BindsMenu()
  if not window or not window:IsVisible() then return end
  if actionMenu and actionMenu:IsShown() then return actionMenu end
  if formMenu and formMenu:IsShown() then return formMenu end
  return copyMenu
end
