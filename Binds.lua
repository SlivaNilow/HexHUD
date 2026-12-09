-- The binds window (/hexhud binds): the button engine's 12 panels (Engine.lua). Three tabs, one per target
-- (no target / enemy / friend = the game's gamepad pages 1 / 2 / 3), each with the four layers (base, L2,
-- R2, L2+R2) as rows of eight labelled buttons. On the left your spells and macros, and the game's four
-- standard actions (jump, interact, back, target menu), which can go on any button.
--   click a spell / macro / standard action on the left, then click a button (or drag a spell onto it)
--   drag a bound spell away to take it off, right-click a button to clear it, hover for its tooltip
-- A tab with nothing bound uses the tab before it (friend -> enemy -> no target), so the base always works.
-- Out of combat only (action slots cannot change in combat).

local _, ns = ...
local T = ns.Translate

local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD = { 1, 0.77, 0.3 }
local SIZE, GAP = 38, 8
local CAB = C_ActionBar or {}
local GetActionTexture = _G.GetActionTexture or CAB.GetActionTexture
local HasAction = _G.HasAction or CAB.HasAction
local PickupAction = _G.PickupAction or CAB.PickupAction
local PlaceAction = _G.PlaceAction or CAB.PutActionInSlot

local TABS = {
  { set = "none", title = "No target", color = 1 },
  { set = "enemy", title = "Enemy", color = "hostile" },
  { set = "friend", title = "Friendly", color = "friendly" },
}
local ROWS = {
  { layer = "base", title = "Base", desc = "no triggers held", color = 1 },
  { layer = "L", title = "L2", desc = "left trigger held", color = 2 },
  { layer = "R", title = "R2", desc = "right trigger held", color = 3 },
  { layer = "LR", title = "L2+R2", desc = "both triggers held", color = 4 },
}
local KEY_NAMES = { "Left", "Up", "Right", "Down", "X", "Y", "B", "A" }

local window, status, listChild, tabNote
local slotButtons, tabButtons, listRows = {}, {}, {}
local currentTab = 1
local listMode = "spells"
local menu                      -- the small menu a click on a button opens (game actions, clear)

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
    Say(T("You can't change binds in combat."), 1, 0.4, 0.3)
    return false
  end
  return true
end

local function Changed()
  if ns.EngineChanged then ns.EngineChanged() end
end

-- the game's top bar button that does a standard action (for its icon)
local function SpecialIcon(special)
  local pu = ns.GamepadPageUnit and ns.GamepadPageUnit()
  local bar = pu and pu.actionBars and pu.actionBars.topBar
  local btn = bar and ns.GameButton(bar, ns.SLOTS[ns.ENGINE_SPECIAL_FACE[special]])
  local src = btn and ((btn.SpecialActionIcon and btn.SpecialActionIcon:IsShown() and btn.SpecialActionIcon)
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

-- ---------- the buttons of a panel ----------

local function SlotName(b)
  return T(b.row.title) .. " · " .. b.key
end

local function Where(b)
  return TABS[currentTab].set, b.row.layer, b.index
end

local function UpdateSlot(b)
  local set, layer, i = Where(b)
  local special = ns.EngineSpecialOf and ns.EngineSpecialOf(set, layer, i)
  local slot = ns.EngineSlotOf and ns.EngineSlotOf(set, layer, i) or 0
  b.special, b.slot = special, slot
  b.label:SetText(special and T(ns.ENGINE_SPECIAL_NAMES[special]) or "")
  b.icon:Hide()
  if special then
    if SetIconFrom(b.icon, SpecialIcon(special)) then b.icon:Show() end
    b.icon:SetVertexColor(0.8, 0.8, 0.8)
  elseif slot > 0 and HasAction(slot) then
    b.icon:SetTexture(GetActionTexture(slot))
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon:SetVertexColor(1, 1, 1)
    b.icon:Show()
  end
end

local function RefreshTab()
  for _, b in ipairs(slotButtons) do UpdateSlot(b) end
  for i, t in ipairs(tabButtons) do
    local c = ns.LAYER_COLORS[TABS[i].color] or GOLD
    t:SetBackdropBorderColor(c[1], c[2], c[3], i == currentTab and 1 or 0.35)
    t.text:SetTextColor(i == currentTab and 1 or 0.6, i == currentTab and 1 or 0.6, i == currentTab and 1 or 0.6)
  end
  local set = TABS[currentTab].set
  local inUse = ns.EngineSetInUse and ns.EngineSetInUse(set) or set
  if inUse ~= set then
    for _, t in ipairs(TABS) do
      if t.set == inUse then tabNote:SetText(T("This panel is empty. Using \"%s\" for now."):format(T(t.title))) end
    end
  else
    tabNote:SetText("")
  end
end

local function PlaceOn(b)
  if not CanEdit() then return end
  local set, layer, i = Where(b)
  if not GetCursorInfo() then return end
  local slot = ns.EngineSlotForSpell(set, layer, i)
  if not slot or slot == 0 then ClearCursor() Say(T("This button is unavailable."), 1, 0.4, 0.3) return end
  PlaceAction(slot)
  ClearCursor()
  Say(T("%s assigned."):format(SlotName(b)))
  Changed()
  RefreshTab()
end

local function Clear(b)
  if not CanEdit() then return end
  local set, layer, index = Where(b)
  ns.EngineSetSpecial(set, layer, index, nil)
  if b.slot and b.slot > 0 and HasAction(b.slot) then
    ClearCursor()
    PickupAction(b.slot)
    ClearCursor()
  end
  Say(T("%s cleared."):format(SlotName(b)))
  Changed()
  RefreshTab()
end

-- HexHUD's own little menu (a Blizzard menu opened from addon code breaks the Gamepad UI)
local function ShowMenu(b)
  if not menu then
    menu = CreateFrame("Frame", "HexHUDBindsMenu", window, "BackdropTemplate")
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(window:GetFrameLevel() + 50) -- above the buttons' icons
    menu:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    menu:SetBackdropColor(0.05, 0.06, 0.09, 0.98)
    menu:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
    local entries = {}
    for _, special in ipairs(ns.ENGINE_SPECIALS) do
      entries[#entries + 1] = { text = T(ns.ENGINE_SPECIAL_NAMES[special]), special = special }
    end
    entries[#entries + 1] = { text = T("Clear"), clear = true }
    for n, e in ipairs(entries) do
      local item = CreateFrame("Button", nil, menu)
      item:SetSize(130, 22)
      item:SetPoint("TOPLEFT", 4, -4 - (n - 1) * 22)
      local t = Text(item, 11)
      t:SetPoint("LEFT", 6, 0)
      t:SetText(e.text)
      t:SetTextColor(e.clear and 1 or 1, e.clear and 0.55 or 0.9, e.clear and 0.45 or 0.6)
      local hl = item:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 1, 1, 0.1)
      item:SetScript("OnClick", function()
        local target = menu.target
        menu:Hide()
        if not (target and CanEdit()) then return end
        if e.clear then return Clear(target) end
        local set, layer, index = Where(target)
        ns.EngineSetSpecial(set, layer, index, e.special)
        Say(("%s: %s."):format(SlotName(target), e.text))
        Changed()
        RefreshTab()
      end)
    end
    menu:SetSize(138, 8 + #entries * 22)
    tinsert(UISpecialFrames, menu:GetName())
  end
  if menu:IsShown() and menu.target == b then menu:Hide() return end
  menu.target = b
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -16)
  menu:Show()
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
  b.navRightClick = true -- gamepad X clears it (Nav.lua)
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
    ShowMenu(self) -- nothing on the cursor: the game actions / clear
  end)
  b:SetScript("OnDragStart", function(self)
    if not CanEdit() or self.special or not (self.slot and self.slot > 0 and HasAction(self.slot)) then return end
    PickupAction(self.slot)
    Changed()
  end)
  b:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.special then
      GameTooltip:SetText(SlotName(self))
      GameTooltip:AddLine(T("Game action: %s"):format(T(ns.ENGINE_SPECIAL_NAMES[self.special])), 1, 1, 1)
    elseif self.slot and self.slot > 0 and HasAction(self.slot) then
      GameTooltip:SetAction(self.slot)
    else
      GameTooltip:SetText(SlotName(self))
      GameTooltip:AddLine(T("Empty. Drag a spell here or pick an action on the left."), 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if not GameTooltip:IsForbidden() then GameTooltip:Hide() end end)
  return b
end

-- ---------- spells, macros, standard actions ----------

-- Spells grouped as in the game's spellbook (general, the class's specs), and with "highest rank only"
-- (db.bindsTopRank, on by default) only the top rank of each spell. Header rows carry only a title.

local function TopRankOnly() return ns.db.bindsTopRank ~= false end

local function Spells()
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
          local e = { base = info.name, name = info.name, icon = info.iconID, spellID = info.spellID,
            rank = tonumber(sub:match("%d+")) or 0,
            tooltip = function() GameTooltip:SetSpellBookItem(i, bank) end,
            pickup = function() C_SpellBook.PickupSpellBookItem(i, bank) end }
          if sub ~= "" then e.name = info.name .. " (" .. sub .. ")" end
          local target = group
          local same = TopRankOnly() and target.byName[e.base]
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
  local entries = listMode == "spells" and Spells() or Macros()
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
        Say(T("\"%s\" is on the cursor. Click a button on the right."):format(self.entry.name))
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

local function Button(parent, label, width)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width, 24)
  b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
  b:SetBackdropColor(0.12, 0.10, 0.07, 0.95)
  b:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  b.text = Text(b, 11)
  b.text:SetPoint("CENTER")
  b.text:SetText(label)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.8, 0.4, 0.12)
  return b
end

-- The binds content lives on the settings window's Binds tab (Options.lua): one window, one gamepad
-- navigation. Its coordinates are those of the former 700 x 560 window, placed so its rows sit under the tabs.
local function Create(parent)
  window = CreateFrame("Frame", "HexHUDBinds", parent)
  window:SetSize(700, 560)
  window:SetPoint("TOPLEFT", parent, "TOPLEFT", -6, 36)

  -- left: spells / macros
  local spellsTab = Button(window, T("Spells"), 98)
  spellsTab:SetPoint("TOPLEFT", 14, -42)
  local macrosTab = Button(window, T("Macros"), 98)
  macrosTab:SetPoint("LEFT", spellsTab, "RIGHT", 4, 0)
  spellsTab:SetScript("OnClick", function() listMode = "spells"; RefreshList() end)
  macrosTab:SetScript("OnClick", function() listMode = "macros"; RefreshList() end)
  local top = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
  top:SetSize(22, 22)
  top:SetPoint("TOPLEFT", 12, -70)
  local topLabel = Text(top, 11)
  topLabel:SetPoint("LEFT", top, "RIGHT", 2, 0)
  topLabel:SetText(T("Highest rank only"))
  top:SetChecked(TopRankOnly())
  top:SetScript("OnClick", function(self)
    ns.db.bindsTopRank = self:GetChecked() and true or false
    RefreshList()
  end)
  local list = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
  list:SetPoint("TOPLEFT", 14, -96)
  list:SetSize(200, 416)
  listChild = CreateFrame("Frame", nil, list)
  listChild:SetSize(196, 1)
  list:SetScrollChild(listChild)

  -- No button to open the spellbook: opened from addon code, its window puts a tainted entry on the Gamepad
  -- UI's binding stack, which the game reads before SetPreferredGamepadInteractTarget (ADDON_ACTION_FORBIDDEN).
  -- Open it with the game's own button; the binds window sits on the right so the book stays visible.
  local help = Text(window, 13)
  help:SetPoint("TOPLEFT", 250, -440)
  help:SetWidth(430)
  help:SetJustifyH("LEFT")
  help:SetSpacing(2)
  help:SetTextColor(0.75, 0.77, 0.82)
  help:SetText(T("Drag a spell or macro from the list or spellbook onto a button.") .. "\n"
    .. T("Click a button for Jump, Interact, Cancel, Target Menu or Clear.") .. "\n"
    .. T("Right-click to clear a button. Drag a spell off a button to remove it."))

  -- right: tabs and the four panels
  local x0 = 250
  for i, tab in ipairs(TABS) do
    local t = Button(window, T(tab.title), 130)
    t:SetPoint("TOPLEFT", x0 + (i - 1) * 136, -42)
    t:SetScript("OnClick", function() currentTab = i; RefreshTab() end)
    tabButtons[i] = t
  end
  tabNote = Text(window, 12)
  tabNote:SetPoint("TOPLEFT", x0, -72)
  tabNote:SetTextColor(1, 0.75, 0.4)

  local y = -92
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
    for i = 1, 8 do
      local b = CreateSlot(window, row, i)
      local x = x0 + (i - 1) * (SIZE + GAP) + (i > 4 and 14 or 0)
      b:SetPoint("TOPLEFT", window, "TOPLEFT", x, y - 18)
      slotButtons[#slotButtons + 1] = b
    end
    y = y - 18 - SIZE - 28
  end

  status = Text(window, 12)
  status:SetPoint("BOTTOMLEFT", 250, 14)
  status:SetPoint("BOTTOMRIGHT", -290, 14)
  status:SetJustifyH("LEFT")
  Say("")

  window:SetScript("OnShow", function() RefreshList(); RefreshTab() end)
  window:SetScript("OnHide", function() if menu then menu:Hide() end end)
  window:SetScript("OnEvent", function(_, event)
    if not window:IsShown() then return end
    if event == "ACTIONBAR_SLOT_CHANGED" then RefreshTab() else RefreshList() end
  end)
  window:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
  window:RegisterEvent("UPDATE_MACROS")
  window:RegisterEvent("SPELLS_CHANGED")
end

-- built into the settings window's Binds tab
function ns.BuildBindsPage(page)
  if not window then Create(page) end
end

-- the click menu of a button, for the gamepad navigation (B closes it first)
function ns.BindsMenu() return menu end
