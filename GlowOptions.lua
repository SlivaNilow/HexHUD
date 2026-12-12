local _, ns = ...
local T = ns.OptionsText
local powers = ns.RESOURCE_GLOW_POWERS

function ns.BuildGlowOptions(page, Text, Button, Check)
  local width, rowHeight = 220, 25
  local available, spells, rows = {}, {}, {}
  local selected, powerIndex, rulesOnly = nil, 1, next(ns.db.resourceGlow) ~= nil
  local chosenPower

  local allButton = Button(page, "Заклинания", 105)
  allButton:SetPoint("TOPLEFT", 0, -4)
  local rulesButton = Button(page, "Мои правила", 105)
  rulesButton:SetPoint("LEFT", allButton, "RIGHT", 6, 0)
  Text(page, "Поиск по имени или ID"):SetPoint("TOPLEFT", 0, -39)
  local search = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
  search:SetPoint("TOPLEFT", 4, -55)
  search:SetSize(width - 4, 22)
  search:SetAutoFocus(false)
  search:SetScript("OnEscapePressed", search.ClearFocus)

  local list = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
  list:SetPoint("TOPLEFT", 0, -87)
  list:SetSize(width, 280)
  local listChild = CreateFrame("Frame", nil, list)
  listChild:SetSize(width, 1)
  list:SetScrollChild(listChild)
  local empty = Text(page, "")
  empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -6)

  local spellName = Text(page, "Выберите заклинание", "GameFontNormalLarge")
  spellName:SetPoint("TOPLEFT", 266, -6)
  spellName:SetWidth(244)
  spellName:SetJustifyH("LEFT")
  local editor = CreateFrame("Frame", nil, page)
  editor:SetPoint("TOPLEFT", page, "TOPLEFT", 266, -63)
  editor:SetSize(244, 230)
  Text(editor, "Ресурс"):SetPoint("TOPLEFT")
  local powerButton = Button(editor, "", 230)
  powerButton:SetPoint("TOPLEFT", 0, -18)
  Text(editor, "Порог подсветки"):SetPoint("TOPLEFT", 0, -57)
  local amount = CreateFrame("EditBox", nil, editor, "InputBoxTemplate")
  amount:SetPoint("TOPLEFT", 40, -75)
  amount:SetSize(150, 24)
  amount:SetAutoFocus(false)
  amount:SetMaxLetters(14)
  amount:SetScript("OnEscapePressed", amount.ClearFocus)
  amount:SetScript("OnEnterPressed", amount.ClearFocus)
  local minus = Button(editor, "-", 30)
  minus:SetPoint("RIGHT", amount, "LEFT", -10, 0)
  local plus = Button(editor, "+", 30)
  plus:SetPoint("LEFT", amount, "RIGHT", 8, 0)
  local save = Button(editor, "Сохранить правило", 132)
  save:SetPoint("TOPLEFT", 0, -115)
  local remove = Button(editor, "Удалить", 90)
  remove:SetPoint("LEFT", save, "RIGHT", 8, 0)
  local status = Text(page, "", "GameFontNormalSmall")
  status:SetPoint("TOPLEFT", 266, -210)
  status:SetWidth(244)
  status:SetJustifyH("LEFT")

  -- The look of every glow (Buttons.lua), a row of choices like the layouts on the settings tab; it applies at
  -- once to the cells and the game's gamepad bar.
  Text(page, "Вид подсветки"):SetPoint("TOPLEFT", 266, -320)
  local styleButtons = {}
  local function RefreshStyle()
    local current = ns.GetGlowStyle()
    for value, button in pairs(styleButtons) do
      if value == current then button:LockHighlight() else button:UnlockHighlight() end
    end
  end
  for i, choice in ipairs(ns.GLOW_STYLES) do
    local value = choice[1]
    local button = Button(page, choice[2], 76)
    button:SetPoint("TOPLEFT", 266 + (i - 1) * 84, -338)
    button:SetScript("OnClick", function()
      ns.db.glowStyle = value
      ns.ApplyGlowStyle()
      RefreshStyle()
    end)
    styleButtons[value] = button
  end

  -- The game's Cooldown Manager made invisible (Hider.lua), on this tab (owner's decision). It stays on and shown:
  -- the outlines on the buttons take aura times from it when the game keeps an aura's data secret.
  Check(page, 0, -382, "Скрыть трекер", function() return ns.db.hideCooldownTracker end, function(checked)
    ns.db.hideCooldownTracker = checked
    ns.ApplyHider()
    ns.UpdateFade()
  end)
  local trackerNote = Text(page, "Трекер остаётся включённым: из него обводка на кнопках берёт время эффектов",
    "GameFontHighlightSmall")
  trackerNote:SetPoint("TOPLEFT", 30, -404)
  trackerNote:SetWidth(480)
  trackerNote:SetJustifyH("LEFT")
  -- shown while the game's own setting turns the tracker off (CVar cooldownViewerEnabled, only read here); its
  -- label comes from the game, in the client's language
  local trackerOff = Text(page, "", "GameFontNormalSmall")
  trackerOff:SetPoint("TOPLEFT", trackerNote, "BOTTOMLEFT", 0, -8)
  trackerOff:SetWidth(480)
  trackerOff:SetJustifyH("LEFT")
  local function RefreshTrackerOff()
    local get = C_CVar and C_CVar.GetCVarBool or GetCVarBool
    local ok, on = false, nil
    if get then ok, on = pcall(get, "cooldownViewerEnabled") end
    if not ok or (issecretvalue and issecretvalue(on)) or on ~= false then
      trackerOff:Hide()
      return
    end
    local setting = _G.ENABLE_COOLDOWN_VIEWER
    local text
    if type(setting) == "string" and setting ~= "" then
      text = T("Трекер перезарядок выключен — включите «%s» в настройках игры."):format(setting)
    else
      text = T("Трекер перезарядок выключен — включите его в настройках игры.")
    end
    trackerOff:SetText(text .. " " .. T("Иначе в бою обводка некоторых эффектов не работает."))
    trackerOff:Show()
  end

  local function SpellFor(id)
    if spells[id] then return spells[id] end
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
    return { spellID = id, name = info and info.name or (T("Заклинание %d"):format(id)), icon = info and info.iconID }
  end

  local function UpdatePowerLabel()
    powerButton:SetText(T(powers[powerIndex][3]) .. "  >")
  end

  local function SelectPower(id)
    powerIndex = 1
    for i, power in ipairs(powers) do
      if id == power[2] then powerIndex = i break end
    end
    UpdatePowerLabel()
  end

  local function SelectSpell(id)
    selected, chosenPower = id, false
    local rule = id and ns.db.resourceGlow[id]
    spellName:SetText(id and SpellFor(id).name or T("Выберите заклинание"))
    if id then SelectPower(rule and rule.power or ns.GetSuggestedGlowPower(id)) end
    amount:SetText(tostring(rule and rule.count or 1))
    remove:SetEnabled(rule ~= nil)
    editor:SetShown(id ~= nil)
    for _, row in ipairs(rows) do row.selection:SetShown(id ~= nil and row.spellID == id) end
  end

  local function CreateRow()
    local row = CreateFrame("Button", nil, listChild)
    row:SetSize(width, rowHeight)
    row.selection = row:CreateTexture(nil, "BACKGROUND")
    row.selection:SetAllPoints()
    row.selection:SetColorTexture(0.65, 0.45, 0.18, 0.35)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(0.9, 0.75, 0.48, 0.16)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(19, 19)
    row.icon:SetPoint("LEFT", 3, 0)
    row.name = Text(row, "", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnClick", function(self)
      search:ClearFocus()
      amount:ClearFocus()
      SelectSpell(self.spellID)
      status:SetText("")
    end)
    return row
  end

  local function RefreshList(resetScroll)
    local entries = available
    if rulesOnly then
      entries = {}
      for id in pairs(ns.db.resourceGlow) do
        if type(id) == "number" then entries[#entries + 1] = SpellFor(id) end
      end
      table.sort(entries, function(a, b) return a.name < b.name end)
    end
    local query = ns.FoldOptionsText(search:GetText() or "")
    local shown = 0
    for _, spell in ipairs(entries) do
      if query == "" or ns.FoldOptionsText(spell.name):find(query, 1, true) or tostring(spell.spellID):find(query, 1, true) then
        shown = shown + 1
        local row = rows[shown] or CreateRow()
        rows[shown] = row
        row:SetPoint("TOPLEFT", 0, -(shown - 1) * rowHeight)
        row.spellID = spell.spellID
        row.icon:SetTexture(spell.icon or 134400)
        row.name:SetText(spell.name)
        row.selection:SetShown(selected == spell.spellID)
        row:Show()
      end
    end
    for i = shown + 1, #rows do rows[i]:Hide() end
    listChild:SetHeight(math.max(1, shown * rowHeight))
    if resetScroll then list:SetVerticalScroll(0) end
    empty:SetText(T(rulesOnly and query == "" and "Нет сохранённых правил" or "Ничего не найдено"))
    empty:SetShown(shown == 0)
    allButton:SetEnabled(rulesOnly)
    rulesButton:SetEnabled(not rulesOnly)
  end

  local function UpdateSpells()
    wipe(available)
    wipe(spells)
    for _, spell in ipairs(ns.GetBindsSpells(false)) do
      if spell.spellID and not spells[spell.spellID] then
        spells[spell.spellID] = spell
        available[#available + 1] = spell
      end
    end
    table.sort(available, function(a, b) return a.name < b.name end)
  end

  local function ReadCount()
    local value = tonumber(((amount:GetText() or ""):gsub(",", ".")))
    if value and value >= 1 and value < math.huge then return value end
  end
  minus:SetScript("OnClick", function() amount:SetText(tostring(math.max(1, (ReadCount() or 1) - 1))) end)
  plus:SetScript("OnClick", function() amount:SetText(tostring((ReadCount() or 1) + 1)) end)
  powerButton:SetScript("OnClick", function()
    chosenPower = true
    powerIndex = powerIndex % #powers + 1
    UpdatePowerLabel()
  end)
  save:SetScript("OnClick", function()
    if not selected then return end
    local count = ReadCount()
    if not count then status:SetText(T("Введите порог от 1.")); return end
    ns.SetResourceGlowRule(selected, count, powers[powerIndex][2])
    amount:ClearFocus()
    remove:Enable()
    status:SetText(T("Правило сохранено."))
    RefreshList()
  end)
  remove:SetScript("OnClick", function()
    if not selected then return end
    ns.SetResourceGlowRule(selected)
    if rulesOnly then SelectSpell(nil) else SelectSpell(selected) end
    status:SetText(T("Правило удалено."))
    RefreshList()
  end)
  allButton:SetScript("OnClick", function() rulesOnly = false; RefreshList(true) end)
  rulesButton:SetScript("OnClick", function() rulesOnly = true; RefreshList(true) end)
  search:SetScript("OnTextChanged", function() RefreshList(true) end)
  editor:Hide()
  page:HookScript("OnShow", function()
    UpdateSpells()
    SelectSpell(selected)
    RefreshList(true)
    RefreshStyle()
    RefreshTrackerOff()
  end)
  ns.On("CVAR_UPDATE", function()
    if page:IsVisible() then RefreshTrackerOff() end
  end)
  page:HookScript("OnHide", function()
    search:ClearFocus()
    amount:ClearFocus()
  end)
  ns.On("SPELLS_CHANGED", function()
    if page:IsVisible() then
      UpdateSpells()
      RefreshList()
    end
  end)
  local function RefreshSuggestedPower(_, unit)
    if unit == "player" and page:IsVisible() and selected and not chosenPower and not ns.db.resourceGlow[selected] then
      SelectPower(ns.GetSuggestedGlowPower(selected))
    end
  end
  ns.On("UNIT_DISPLAYPOWER", RefreshSuggestedPower)
  ns.On("UNIT_MAXPOWER", RefreshSuggestedPower)
  ns.On("PLAYER_SPECIALIZATION_CHANGED", RefreshSuggestedPower)
end
