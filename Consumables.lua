-- A strip of the consumables in your bags under the minimap, in three segments: food | drink | potions
-- (with elixirs and flasks; bandages and scrolls too if you turn them on). One hexagon per item, not per
-- group: every kind of food gets its own button with its own count, so you see that one stack has 1 left
-- (eat it, free the slot) and another 35. Click to use (secure item buttons, also in combat). The hexagons
-- stand upright here (point up), so they line up edge to edge in a row; drag the strip while the HUD is
-- unlocked (/hexhud unlock).
--
-- Secure buttons cannot be added, removed or given another item in combat: during combat the counts,
-- cooldowns and usability keep updating, and items that are new or gone are sorted in when combat ends.

local _, ns = ...
local T = ns.Translate
local root = ns.root

local S3 = math.sqrt(3)
local CONSUMABLE = Enum and Enum.ItemClass and Enum.ItemClass.Consumable or 0

-- segments of the strip, left to right
local FOOD, DRINK, POTIONS = 1, 2, 3

-- consumable subclasses shown (item subclass numbers): segment, order inside it, border color, and the
-- setting that turns them on (nil = always). Food & drink (5) is split into food and drink by its spell.
local KINDS = {
  [5] = { segment = FOOD, order = 1, color = { 0.50, 0.85, 0.40 } },
  [1] = { segment = POTIONS, order = 1, color = { 1.00, 0.40, 0.40 } },                         -- potions
  [2] = { segment = POTIONS, order = 2, color = { 0.70, 0.45, 1.00 } },                         -- elixirs
  [3] = { segment = POTIONS, order = 3, color = { 1.00, 0.80, 0.30 } },                         -- flasks
  [7] = { segment = POTIONS, order = 4, color = { 0.90, 0.90, 0.90 }, setting = "consumBandages" }, -- bandages
  [4] = { segment = POTIONS, order = 5, color = { 0.85, 0.80, 0.65 }, setting = "consumScrolls" },  -- scrolls
}
local DRINK_KIND = { segment = DRINK, order = 1, color = { 0.40, 0.75, 1.00 } }

-- upright hexagon: circumradius R, so 2R high and sqrt(3)R wide; they touch edge to edge in a row
local R = 15
local SIZE = R * 2
local WIDTH = S3 * R
local STEP = WIDTH + 2      -- next hexagon in a segment
local SEGMENT_GAP = 14      -- extra space between food, drink and potions

local container, handle
local buttons = {}
local pendingLayout
local stripWidth = 3 * STEP

-- vertical strip (db.consumVertical, after a /reload): a column for a screen edge. There the hexagons lie
-- flat (point left / right) so they touch edge to edge downwards: HexPad's flat textures, not the *v ones.
local function Vertical() return ns.db.consumVertical and true or false end
local function T(name) return Vertical() and (name:gsub("v$", "")) or name end

-- ---------- reading the bags ----------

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
  local ok, _, _, _, _, icon, classID, subclassID = pcall(fn, itemID)
  if ok then return classID, subclassID, icon end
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
  if not (ok and spellName) then return false end -- not loaded yet: food for now, sorted again when it is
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

-- Every consumable kind in the bags, counts summed over stacks: a sorted list of { id, count, icon, kind }.
local function Scan()
  local byID, list = {}, {}
  for _, bag in ipairs(ns.BagList()) do
    for slot = 1, ns.NumBagSlots(bag) do
      local id, count, icon = ns.BagSlotItem(bag, slot)
      if id then
        local item = byID[id]
        if item then
          item.count = item.count + (count or 1)
        else
          local kind = Kind(id)
          if kind then
            item = { id = id, count = count or 1, icon = icon, kind = kind }
            byID[id] = item
            list[#list + 1] = item
          end
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if a.kind.segment ~= b.kind.segment then return a.kind.segment < b.kind.segment end
    if a.kind.order ~= b.kind.order then return a.kind.order < b.kind.order end
    return a.id < b.id
  end)
  return list, byID
end

-- x of every item on the strip (centered on the container), with a gap between the segments
local function Positions(list, n)
  local xs, x, last = {}, 0, nil
  for i = 1, n do
    local segment = list[i].kind.segment
    if last and segment ~= last then x = x + SEGMENT_GAP end
    xs[i] = x
    x = x + STEP
    last = segment
  end
  local width = n > 0 and (xs[n] + WIDTH) or 0
  for i = 1, n do xs[i] = xs[i] - width / 2 + WIDTH / 2 end
  return xs, width
end

-- ---------- drawing ----------

local function ItemCooldown(itemID)
  local fn = (C_Container and C_Container.GetItemCooldown) or _G.GetItemCooldown
  local ok, start, duration = pcall(fn, itemID)
  if ok then return start, duration end
end

local function IsUsable(itemID)
  local fn = (C_Item and C_Item.IsUsableItem) or _G.IsUsableItem
  local ok, usable = pcall(fn, itemID)
  return not ok or usable
end

local function SetCooldown(b)
  local start, duration = ItemCooldown(b.itemID)
  if start and duration and duration > 1.5 then
    pcall(b.cooldown.SetCooldown, b.cooldown, start, duration)
  else
    b.cooldown:Clear()
  end
end

local function Draw(b, count)
  if not b.itemID then return end
  count = count or 0
  b.count:SetText(count)
  if count <= 1 then b.count:SetTextColor(1, 0.55, 0.2) else b.count:SetTextColor(1, 1, 1) end
  local usable = count > 0 and IsUsable(b.itemID)
  local v = usable and 1 or 0.6
  b.icon:SetDesaturated(not usable)
  b.icon:SetVertexColor(v, v, v)
  SetCooldown(b)
end

-- the strip's area: the drag handle while unlocked, and what counts as "mouse over" for fading
local hoverArea

local function UpdateHandle()
  if not handle then return end
  local w = math.max(stripWidth, 3 * STEP) -- an empty strip still gets a handle to drag
  for _, f in ipairs({ handle, hoverArea }) do
    f:ClearAllPoints()
    if Vertical() then
      f:SetPoint("TOPLEFT", container, "CENTER", -R - 3, w / 2 + 3)
      f:SetPoint("BOTTOMRIGHT", container, "CENTER", R + 3, -w / 2 - 3)
    else
      f:SetPoint("TOPLEFT", container, "CENTER", -w / 2 - 3, R + 3)
      f:SetPoint("BOTTOMRIGHT", container, "CENTER", w / 2 + 3, -R - 3)
    end
  end
  handle:SetShown(not ns.db.locked)
end

-- Gives every button its item and place (out of combat only), then draws counts and cooldowns.
local function Refresh()
  local list, byID = Scan()
  if InCombatLockdown() then
    pendingLayout = true
  else
    pendingLayout = nil
    local n = math.min(#list, #buttons)
    local xs, width = Positions(list, n)
    stripWidth = width
    for i, b in ipairs(buttons) do
      local item = i <= n and list[i]
      if item then
        b:ClearAllPoints()
        if Vertical() then
          b:SetPoint("CENTER", container, "CENTER", 0, -xs[i])
        else
          b:SetPoint("CENTER", container, "CENTER", xs[i], 0)
        end
        if b.itemID ~= item.id then
          b.itemID = item.id
          b:SetAttribute("type", "item")
          b:SetAttribute("item", "item:" .. item.id)
          b.icon:SetTexture(item.icon)
        end
        local c = item.kind.color
        b.border:SetVertexColor(c[1], c[2], c[3])
        b:Show()
      else
        b.itemID = nil
        b:SetAttribute("type", "macro") -- empty macro: does nothing
        b:Hide()
      end
    end
    UpdateHandle()
  end
  for _, b in ipairs(buttons) do
    if b.itemID then
      local item = byID[b.itemID]
      Draw(b, item and item.count or 0) -- 0 = used up during combat: dimmed until it is sorted out
    end
  end
end
ns.RefreshConsumables = Refresh

local function UpdateCooldowns()
  for _, b in ipairs(buttons) do
    if b.itemID and b:IsVisible() then SetCooldown(b) end
  end
end

-- ---------- building ----------

local function CreateItemButton(i)
  local b = CreateFrame("Button", "HexHUDConsumable" .. i, container, "SecureActionButtonTemplate")
  b:SetSize(SIZE, SIZE)
  b:SetPoint("CENTER", container, "CENTER", 0, 0) -- placed for real once items are sorted in
  b:RegisterForClicks("AnyUp")
  b:SetAttribute("useOnKeyDown", false) -- a mouse click acts on the release
  b:SetAttribute("type", "macro")
  b:SetAttribute("macrotext", "")
  b:Hide()

  -- the upright ("v") versions of the hexagon textures
  b.bg = ns.Tex(b, "BACKGROUND", T("hexv"), SIZE, SIZE, 0.05, 0.06, 0.09, 0.9)
  b.glow = ns.Tex(b, "BACKGROUND", T("hex_glowv"), SIZE * 1.6, SIZE * 1.6, 1, 1, 1, 0, "ADD")
  b.glow:SetDrawLayer("BACKGROUND", -1)
  b.flash = ns.AddFlash(b.glow)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(SIZE, SIZE)
  b.icon:SetPoint("CENTER")
  b.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
  ns.Mask(b, T("hexv"), b.icon)
  b.cooldown = CreateFrame("Cooldown", "$parentCooldown", b, "CooldownFrameTemplate")
  b.cooldown:SetAllPoints(b.icon)
  b.cooldown:SetSwipeTexture(ns.MEDIA .. T("hexv"))
  b.cooldown:SetSwipeColor(0, 0, 0, 0.72)
  b.cooldown:SetDrawEdge(false)
  b.cooldown:SetDrawBling(false)
  b.cooldown:SetHideCountdownNumbers(true)
  local over = CreateFrame("Frame", nil, b)
  over:SetAllPoints()
  over:SetFrameLevel(b.cooldown:GetFrameLevel() + 2)
  b.sheen = ns.Tex(over, "ARTWORK", T("hex_sheenv"), SIZE, SIZE, 1, 1, 1, 0.16)
  b.hover = ns.Tex(over, "ARTWORK", T("hexv"), SIZE, SIZE, 1, 1, 1, 0.1, "ADD")
  b.hover:Hide()
  b.border = ns.Tex(over, "OVERLAY", T("hex_border_sv"), SIZE, SIZE, 0.36, 0.39, 0.48)
  b.count = over:CreateFontString(nil, "OVERLAY")
  b.count:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  b.count:SetPoint("BOTTOM", 0, 3)

  b:SetScript("PostClick", function(self) self.flash:Stop(); self.flash:Play() end)
  b:SetScript("OnEnter", function(self)
    self.hover:Show()
    if self.itemID and not GameTooltip:IsForbidden() then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetItemByID(self.itemID)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self)
    self.hover:Hide()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)
  return b
end

local function PlaceStrip(x, y)
  container:ClearAllPoints()
  container:SetPoint("CENTER", root, "CENTER", x, y)
end

-- its spot, per layout (db.consumSpots["center:top"] = { x, y }): each of the six layouts has room elsewhere.
-- The column has spots of its own ("center:top:v"): it grows up and down, so a row's spot would push it off
-- the screen. Row defaults: lower right with the map in the middle, centered with the map in the corner;
-- the column defaults to the right screen edge, centered vertically on the HUD's lower half.
local CONSUM_DEFAULTS = {
  ["center:top"] = { 330, -115 }, ["center:middle"] = { 330, -115 }, ["center:bottom"] = { 330, -115 },
  ["corner:top"] = { 0, -112 }, ["corner:middle"] = { 0, -112 }, ["corner:bottom"] = { 0, -112 },
}
local function SpotKey() return ns.LayoutKey() .. (Vertical() and ":v" or "") end

local function ConsumSpot()
  local s = type(ns.db.consumSpots) == "table" and ns.db.consumSpots[SpotKey()]
  if type(s) == "table" and s.x and s.y then return s.x, s.y end
  if Vertical() then
    local half = UIParent:GetWidth() * UIParent:GetEffectiveScale() / root:GetEffectiveScale() / 2
    return math.floor(half - R - 12), 120
  end
  local preset = CONSUM_DEFAULTS[ns.LayoutKey()]
  if preset then return preset[1], preset[2] end
  return ns.defaults.consumPos.x, ns.defaults.consumPos.y
end

function ns.ResetConsumablesPos()
  if type(ns.db.consumSpots) == "table" then ns.db.consumSpots[SpotKey()] = nil end
  -- the strip holds secure buttons: it cannot move in combat
  if container and not InCombatLockdown() then PlaceStrip(ConsumSpot()) end
end

-- drag overlay while the HUD is unlocked (out of combat: the buttons are secure)
local function CreateHandle()
  handle = CreateFrame("Frame", nil, root, "BackdropTemplate")
  handle:SetFrameLevel(root:GetFrameLevel() + 70)
  handle:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  handle:SetBackdropColor(0.45, 0.85, 0.45, 0.12)
  handle:SetBackdropBorderColor(0.45, 0.85, 0.45, 0.9)
  handle:EnableMouse(true)
  handle:Hide()
  local text = handle:CreateFontString(nil, "OVERLAY")
  text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  text:SetPoint("TOP", handle, "BOTTOM", 0, -2)
  text:SetText(T("Consumables"))
  local drag
  handle:SetScript("OnMouseDown", function()
    if InCombatLockdown() then return end
    local mx, my = GetCursorPosition()
    local x, y = ConsumSpot()
    drag = { mx = mx, my = my, x = x, y = y }
  end)
  handle:SetScript("OnUpdate", function()
    if not drag then return end
    if InCombatLockdown() then drag = nil return end
    local scale = root:GetEffectiveScale()
    local mx, my = GetCursorPosition()
    if not drag.moved and mx == drag.mx and my == drag.my then return end
    drag.moved = true
    if type(ns.db.consumSpots) ~= "table" then ns.db.consumSpots = {} end
    local p = { x = math.floor(drag.x + (mx - drag.mx) / scale + 0.5), y = math.floor(drag.y + (my - drag.my) / scale + 0.5) }
    ns.db.consumSpots[SpotKey()] = p
    PlaceStrip(p.x, p.y)
  end)
  handle:SetScript("OnMouseUp", function() drag = nil end)
end

function ns.SetConsumablesUnlocked(unlocked)
  if handle then handle:SetShown(unlocked and container ~= nil) end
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
  ns.Print(T("Bag items listed: %d. The report is saved as HexHUDDB.consumDump after you log out."):format(#lines))
end

function ns.InitConsumables()
  if not ns.db.consumables then return end
  container = CreateFrame("Frame", "HexHUDConsumables", root)
  container:SetSize(1, 1)
  ns.OnUnitPlacement(function() if not InCombatLockdown() then PlaceStrip(ConsumSpot()) end end)
  for i = 1, math.max(1, ns.db.consumMax or 24) do buttons[i] = CreateItemButton(i) end
  CreateHandle()
  hoverArea = CreateFrame("Frame", nil, root) -- no mouse: only measured for fading

  -- bags change in bursts: sort once in the next frame
  local dirty = CreateFrame("Frame")
  dirty:Hide()
  dirty:SetScript("OnUpdate", function(self)
    self:Hide()
    Refresh()
  end)
  local function Soon() dirty:Show() end
  for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "PLAYER_REGEN_DISABLED",
    "GET_ITEM_INFO_RECEIVED" }) do
    ns.On(e, Soon)
  end
  ns.On("PLAYER_REGEN_ENABLED", function() if pendingLayout then Soon() end end)
  ns.On("BAG_UPDATE_COOLDOWN", UpdateCooldowns)
  ns.On("SPELL_UPDATE_COOLDOWN", UpdateCooldowns)
  Refresh()
  ns.FadeRegister("consumables", container, nil, hoverArea)
end
