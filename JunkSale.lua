local _, ns = ...

local Container = C_Container or {}
local UseContainerItem = Container.UseContainerItem or _G.UseContainerItem
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
local QUEST_ITEM = Enum and Enum.ItemClass and Enum.ItemClass.Questitem or 12
local BIND_ON_EQUIP = Enum and Enum.ItemBind and Enum.ItemBind.OnEquip or 2
local STEP_DELAY = 0.15

local currentSale

local function CanSell()
  local merchant = _G.MerchantFrame
  local scrap = _G.Scrap_Sets
  -- a secret visibility of the vendor window is not tested (H29): it counts as closed, nothing is sold (H50)
  local open = merchant and merchant:IsVisible()
  if ns.AnySecret(open) then return false end
  return ns.db.autoSellJunk and not (scrap and scrap.sell)
    and open and (not merchant.selectedTab or merchant.selectedTab == 1)
    and not InCombatLockdown() and not GetCursorInfo()
end

local function IsQuestItem(bag, slot)
  if Container.GetContainerItemQuestInfo then
    local info = Container.GetContainerItemQuestInfo(bag, slot)
    return info and (info.isQuestItem or (info.questID or 0) > 0)
  end
  if _G.GetContainerItemQuestInfo then
    local isQuestItem, questID = _G.GetContainerItemQuestInfo(bag, slot)
    return isQuestItem or (questID or 0) > 0
  end
end

local function SlotMatches(item, id, count, link)
  return id == item.id and count == item.count and (not item.link or item.link == link)
end

local function SalePrice(item)
  local id, count, _, quality, locked, noValue, link = ns.BagSlotItem(item.bag, item.slot)
  if not SlotMatches(item, id, count, link) or locked or noValue or (quality and quality ~= 0) then return 0 end
  local name, _, itemQuality, _, _, _, _, _, _, _, price, classID, _, bind = GetItemInfo(link or id)
  if not name or itemQuality == nil or price == nil then return nil end
  if itemQuality ~= 0 or price <= 0 or classID == QUEST_ITEM or bind == BIND_ON_EQUIP
    or IsQuestItem(item.bag, item.slot) then return 0 end
  return price * count
end

local function Finish(sale)
  if not sale or currentSale ~= sale then return end
  currentSale = nil
  if sale.stacks > 0 then
    ns.Print(("Продано серого хлама (стопок: %d) · %s"):format(sale.stacks, GetMoneyString(sale.total, true)))
  end
end

local function Step(sale)
  if currentSale ~= sale then return end
  if not CanSell() then return Finish(sale) end

  local pending = sale.pending
  if pending then
    local item = pending.item
    local id, count, _, _, _, _, link = ns.BagSlotItem(item.bag, item.slot)
    if not SlotMatches(item, id, count, link) and GetMoney() >= pending.balance then
      sale.stacks = sale.stacks + 1
      sale.total = sale.total + pending.price
      sale.pending = nil
    elseif GetTime() < pending.deadline then
      C_Timer.After(STEP_DELAY, function() Step(sale) end)
      return
    else
      return Finish(sale)
    end
  end

  while sale.next <= #sale.items do
    local item = sale.items[sale.next]
    local price = SalePrice(item)
    if not price and GetTime() < sale.infoDeadline then
      C_Timer.After(STEP_DELAY, function() Step(sale) end)
      return
    end
    sale.next = sale.next + 1
    if price and price > 0 then
      -- Send one sale at a time and wait for the bag and wallet to reflect it.
      sale.pending = { item = item, price = price, balance = GetMoney() + price, deadline = GetTime() + 1.5 }
      if not pcall(UseContainerItem, item.bag, item.slot) then return Finish(sale) end
      C_Timer.After(STEP_DELAY, function() Step(sale) end)
      return
    end
  end
  Finish(sale)
end

local function Collect(sale)
  if currentSale ~= sale then return end
  if not CanSell() then return Finish(sale) end
  for _, bag in ipairs(ns.BagList()) do
    for slot = 1, ns.NumBagSlots(bag) do
      local id, count, _, quality, locked, noValue, link = ns.BagSlotItem(bag, slot)
      if id and count and count > 0 and not locked and not noValue and (not quality or quality == 0) then
        sale.items[#sale.items + 1] = { bag = bag, slot = slot, id = id, count = count, link = link }
        GetItemInfo(link or id)
      end
    end
  end
  sale.infoDeadline = GetTime() + 1
  Step(sale)
end

function ns.InitJunkSale()
  if not (UseContainerItem and GetItemInfo) then return end
  ns.On("MERCHANT_SHOW", function()
    Finish(currentSale)
    if not ns.db.autoSellJunk then return end
    local sale = { items = {}, next = 1, stacks = 0, total = 0 }
    currentSale = sale
    C_Timer.After(STEP_DELAY, function() Collect(sale) end)
  end)
  ns.On("MERCHANT_CLOSED", function() Finish(currentSale) end)
end
