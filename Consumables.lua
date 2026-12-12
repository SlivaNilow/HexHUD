-- Place one button per eligible consumable on a native keyboard/mouse bar.
local _, ns = ...
local CONSUMABLE = Enum and Enum.ItemClass and Enum.ItemClass.Consumable or 0
local FOOD, DRINK, POTIONS = 1, 2, 3
local placementButton
local watchedPlacementBars = {}

-- Food and drink share an item subclass. Potion types come after both.
local KINDS = {
  [5] = { segment = FOOD, order = 1 },
  [1] = { segment = POTIONS, order = 1 }, -- potions
  [2] = { segment = POTIONS, order = 2 }, -- elixirs
  [3] = { segment = POTIONS, order = 3 }, -- flasks
  [7] = { segment = POTIONS, order = 4, setting = "consumBandages" },
  [4] = { segment = POTIONS, order = 5, setting = "consumScrolls" },
}
local DRINK_KIND = { segment = DRINK, order = 1 }

function ns.BagList()
  local list = {}
  local lastBag = NUM_BAG_SLOTS or 4
  for bag = 0, lastBag do list[#list + 1] = bag end
  local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if reagent and reagent > lastBag and (NUM_REAGENTBAG_SLOTS or 0) > 0 then list[#list + 1] = reagent end
  return list
end

function ns.NumBagSlots(bag)
  local fn = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
  local ok, n = pcall(fn, bag)
  return ok and n or 0
end

function ns.BagSlotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then
      return info.itemID, info.stackCount, info.iconFileID, info.quality, info.isLocked, info.hasNoValue, info.hyperlink
    end
  elseif _G.GetContainerItemInfo then
    local icon, count, locked, quality, _, _, link, _, noValue, id = _G.GetContainerItemInfo(bag, slot)
    return id, count, icon, quality, locked, noValue, link
  end
end

local function ItemClass(itemID)
  local fn = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
  local ok, _, _, _, _, _, classID, subclassID = pcall(fn, itemID)
  if ok then return classID, subclassID end
end

-- Food and drink share one item subclass; the difference is the spell they cast ("Food" / "Drink"). The
-- names come from the game itself (spell 433 = Food, 430 = Drink), so they match any client language.
local function SpellName(id)
  local ok, name = pcall(function()
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return (GetSpellInfo(id))
  end)
  return ok and name or nil
end
local DRINK_NAME = SpellName(430)

local drinkCache = {} -- itemID -> true (drink) / false (food), once the item's spell is known
local function IsDrink(itemID)
  local known = drinkCache[itemID]
  if known ~= nil then return known end
  local ok, spellName = pcall(function()
    local fn = (C_Item and C_Item.GetItemSpell) or _G.GetItemSpell
    return (fn(itemID))
  end)
  if not (ok and spellName) then return false end
  local drink = DRINK_NAME ~= nil and spellName == DRINK_NAME
  drinkCache[itemID] = drink
  return drink
end

local function Kind(itemID)
  local classID, subclassID = ItemClass(itemID)
  if classID ~= CONSUMABLE then return end
  local kind = KINDS[subclassID]
  if not kind or (kind.setting and not ns.db[kind.setting]) then return end
  if subclassID == 5 and IsDrink(itemID) then return DRINK_KIND end
  return kind
end

-- Deduplicate item IDs, keeping the location of an unlocked stack.
local function Scan()
  local byID, list = {}, {}
  for _, bag in ipairs(ns.BagList()) do
    for slot = 1, ns.NumBagSlots(bag) do
      local id, _, _, _, locked = ns.BagSlotItem(bag, slot)
      if id then
        local item = byID[id]
        if not item then
          local kind = Kind(id)
          if kind then
            item = { id = id, kind = kind }
            byID[id] = item
            list[#list + 1] = item
          end
        end
        if item and not item.bag and not locked then item.bag, item.slot = bag, slot end
      end
    end
  end
  table.sort(list, function(a, b)
    if a.kind.segment ~= b.kind.segment then return a.kind.segment < b.kind.segment end
    if a.kind.order ~= b.kind.order then return a.kind.order < b.kind.order end
    return a.id < b.id
  end)
  return list
end

local function ConsumableBar()
  return ns.GetDesktopActionBar(tonumber(ns.db.consumableActionBar) or 0)
end

local function ConsumableSlotAction(slot)
  local action, id = GetActionInfo(slot)
  if issecretvalue and (issecretvalue(action) or issecretvalue(id)) then return "unavailable" end
  return action, id
end

local function ReadConsumableBar(bar)
  local free, itemsOnBar, seen = {}, {}, {}
  local actionButtons = bar.actionButtons or {}
  local count = math.min(bar.numButtonsShowable or #actionButtons, #actionButtons)
  for i = 1, count do
    local button = actionButtons[i]
    local slot = button.CalculateAction and button:CalculateAction() or button.action
    if not (issecretvalue and issecretvalue(slot)) and type(slot) == "number" and slot > 0 and not seen[slot] then
      seen[slot] = true
      local action, id = ConsumableSlotAction(slot)
      if action == "item" and type(id) == "number" then
        itemsOnBar[id] = true
      elseif not action then
        free[#free + 1] = slot
      end
    end
  end
  return free, itemsOnBar
end

local function PlaceConsumables()
  if InCombatLockdown() then return end
  local bar = ConsumableBar()
  -- a secret visibility of the game's bar is not tested (H29): it counts as hidden, and the click places nothing, as
  -- on a hidden bar (H51)
  local visible = bar and bar:IsVisible()
  if not bar or ns.AnySecret(visible) or not visible then return end
  if SecureCmdOptionParse("[vehicleui][overridebar][possessbar][shapeshift][petbattle] special") then
    return ns.Print("Размещение недоступно на временной панели.")
  end
  if GetCursorInfo() then return ns.Print("Освободи курсор перед размещением расходников.") end
  local pickup = C_Container and C_Container.PickupContainerItem or PickupContainerItem
  local place = PlaceAction or (C_ActionBar and C_ActionBar.PutActionInSlot)
  if not (pickup and place) then return ns.Print("Размещение расходников недоступно в этом клиенте.") end

  local free, itemsOnBar = ReadConsumableBar(bar)
  local list = Scan()
  local placed, missing, nextSlot = 0, 0, 1
  for _, item in ipairs(list) do
    if not itemsOnBar[item.id] then
      missing = missing + 1
      while free[nextSlot] and ConsumableSlotAction(free[nextSlot]) do nextSlot = nextSlot + 1 end
      local slot = free[nextSlot]
      if slot and item.bag then
        local id, _, _, _, locked = ns.BagSlotItem(item.bag, item.slot)
        if id == item.id and not locked then
          local picked = pcall(pickup, item.bag, item.slot)
          local cursorType, cursorID = GetCursorInfo()
          if picked and cursorType == "item" and cursorID == item.id and not ConsumableSlotAction(slot) then
            pcall(place, slot)
            local action, actionID = ConsumableSlotAction(slot)
            if action == "item" and actionID == item.id then placed = placed + 1 end
          end
          if GetCursorInfo() then ClearCursor() end
        end
      end
    end
  end
  if missing == 0 then
    ns.Print("В сумках нет новых расходников для этой панели.")
  elseif #free == 0 then
    ns.Print("На панели нет свободных ячеек.")
  elseif placed == 0 then
    ns.Print("Не удалось разместить расходники.")
  else
    ns.Print(("Добавлено видов расходников: %d из %d."):format(placed, missing))
  end
end

-- The fourth value is true when a button's shown state, place or scale is secret: then nothing is placed this time.
local function ConsumableButtonBounds(bar)
  local buttons = bar.actionButtons or {}
  local count = math.min(bar.numButtonsShowable or #buttons, #buttons)
  local left, right, bottom, top
  for i = 1, count do
    local button = buttons[i]
    local shown = button:IsShown()
    if ns.AnySecret(shown) then return nil, nil, nil, true end
    if shown then
      local x, y, width, height = button:GetRect()
      local scale = button:GetEffectiveScale()
      if ns.AnySecret(x, y, width, height, scale) then return nil, nil, nil, true end
      if x and y then
        left = math.min(left or math.huge, x * scale)
        right = math.max(right or -math.huge, (x + width) * scale)
        bottom = math.min(bottom or math.huge, y * scale)
        top = math.max(top or -math.huge, (y + height) * scale)
      end
    end
  end
  if left then return left, right, (bottom + top) / 2 end
end

function ns.RefreshConsumablePlacement()
  if not placementButton then return end
  local bar = ConsumableBar()
  local barVisible = bar and bar:IsVisible()
  -- a secret visibility of the game's bar is not tested, and SetShown takes none (H29): the button stays as it is
  -- until the next refresh, as for a secret shown state, place or scale below (H50)
  if ns.AnySecret(barVisible) then return end
  placementButton:SetShown(barVisible or false)
  if InCombatLockdown() then
    placementButton:Disable()
    placementButton:SetAlpha(0.5)
    return
  end
  if not bar then return end
  if not watchedPlacementBars[bar] then
    watchedPlacementBars[bar] = true
    local function RefreshVisibility()
      if ConsumableBar() == bar then ns.RefreshConsumablePlacement() end
    end
    local visibilityHook = ns.Guard("consumable button", RefreshVisibility)
    bar:HookScript("OnShow", visibilityHook)
    bar:HookScript("OnHide", visibilityHook)
  end
  placementButton:Enable()
  placementButton:SetAlpha(1)
  -- the bar's place and scale are read before the button moves: if one is secret, it stays where it was until the
  -- next refresh
  local barScale, uiScale, uiWidth = bar:GetEffectiveScale(), UIParent:GetEffectiveScale(), UIParent:GetWidth()
  local barX, barY = bar:GetCenter()
  -- its strata and level too: a secret one is not set (H29), the button keeps its own this pass (H51, H52)
  local barStrata, barLevel = bar:GetFrameStrata(), bar:GetFrameLevel()
  local left, right, centerY, secret = ConsumableButtonBounds(bar)
  if secret or ns.AnySecret(barScale, uiScale, uiWidth, barX, barY) then return end
  placementButton:SetScale(barScale / uiScale)
  if not ns.AnySecret(barStrata) then placementButton:SetFrameStrata(barStrata) end
  if not ns.AnySecret(barLevel) then placementButton:SetFrameLevel(barLevel + 10) end
  placementButton:ClearAllPoints()
  if not (barX and barY and left) then
    placementButton:SetPoint("LEFT", bar, "RIGHT", 6, 0)
    return
  end
  local scale = placementButton:GetEffectiveScale()
  local y = (centerY - barY * barScale) / scale
  if right + (placementButton:GetWidth() + 6) * scale > uiWidth * uiScale then
    placementButton:SetPoint("RIGHT", bar, "CENTER", (left - barX * barScale) / scale - 6, y)
  else
    placementButton:SetPoint("LEFT", bar, "CENTER", (right - barX * barScale) / scale + 6, y)
  end
end

local function InitPlacement()
  placementButton = CreateFrame("Button", "HexHUDConsumablePlacement", UIParent)
  local size = 26
  placementButton:SetSize(size, size)
  ns.Tex(placementButton, "BACKGROUND", "hex", size, size, 0.06, 0.07, 0.1, 1)
  ns.Tex(placementButton, "OVERLAY", ns.HexBorder(size), size, size, 0.89, 0.66, 0.32)
  ns.Tex(placementButton, "ARTWORK", "glyph_refresh", 22, 22, 1, 0.87, 0.53)
  ns.Tex(placementButton, "HIGHLIGHT", "hex", size, size, 1, 0.77, 0.3, 0.2, "ADD")
  placementButton:RegisterForClicks("LeftButtonUp")
  placementButton:SetClampedToScreen(true)
  placementButton:SetScript("OnClick", PlaceConsumables)
  placementButton:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Разместить расходники")
    GameTooltip:AddLine("Добавляет еду, питьё, зелья, эликсиры и настои в свободные ячейки панели.", 1, 1, 1, true)
    if ns.db.consumBandages then GameTooltip:AddLine("Добавляет бинты.") end
    if ns.db.consumScrolls then GameTooltip:AddLine("Добавляет свитки.") end
    GameTooltip:Show()
  end)
  placementButton:SetScript("OnLeave", function()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)
  -- the events and the timer read the game's bar and hook it: the same guard as those hooks (ns.Guard, Core.lua)
  local refreshHook = ns.Guard("consumable button", ns.RefreshConsumablePlacement)
  for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "UI_SCALE_CHANGED", "GAME_PAD_ACTIVE_CHANGED", "CVAR_UPDATE" }) do
    ns.On(event, refreshHook)
  end
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, refreshHook) end)
  ns.On("ADDON_LOADED", function(_, addon)
    if addon == "EllesmereUIActionBars" then refreshHook() end
  end)
  ns.RefreshConsumablePlacement()
end

-- /hexhud consum: what is in the bags and how HexHUD classifies it (also saved as HexHUDDB.consumDump)
local SEGMENT_NAMES = { "food", "drink", "potions" }
function ns.DumpConsumables()
  local lines = {}
  for _, bag in ipairs(ns.BagList()) do
    for slot = 1, ns.NumBagSlots(bag) do
      local id, count = ns.BagSlotItem(bag, slot)
      if id then
        local classID, subclassID = ItemClass(id)
        local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or tostring(id)
        local kind = Kind(id)
        lines[#lines + 1] = ("bag %d slot %d: %s (%d) x%d, class %s/%s%s"):format(bag, slot, tostring(name), id,
          count or 1, tostring(classID), tostring(subclassID), kind and ("  -> " .. SEGMENT_NAMES[kind.segment]) or "")
      end
    end
  end
  for _, line in ipairs(lines) do print("  " .. line) end
  ns.db.consumDump = { time = date("%Y-%m-%d %H:%M:%S"), lines = lines }
  ns.Print(("%d bag items listed; saved as %s.consumDump after you log out."):format(#lines, ns.SAVED_KEY))
end

function ns.InitConsumables()
  InitPlacement()
end
