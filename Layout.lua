-- Sizes and positions of the HexHUD artwork.
-- Hexagons are "flat-top": points left and right. A hex with radius r is 2r wide and sqrt(3)*r high;
-- the textures are square, so a frame of 2r x 2r. Same numbers as HexPad (the bar textures depend on them).

local _, ns = ...

local S3 = math.sqrt(3)

local L = {
  btnR = 26,
  gridR = 28.5,
  clusterX = 190,
  clusterY = -6,
  mapControls = { size = 25 },
  -- Aura rows below the power bar (above the health bar with the game's "Buffs on top", Auras.lua), running inward
  -- from its portrait edge.
  auras = { size = 24, gap = 3, rows = 2 },
  -- health and power form one block; these numbers match the hp_* / pw_* textures
  bars = { inner = 114, top = 94, mid = 66, bottom = 57, tipY = 80, gap = 2 },
  portrait = { r = 40, x = 352, y = 84 },
}
ns.L = L

local layouts = {
  top = { mainY = L.portrait.y, buttonLift = -36 },
  middle = { mainY = 4, buttonLift = 96 },
  bottom = { mainY = -49, buttonLift = 32 },
}
-- When the map is in the corner, lift the bottom frames clear of the bag-item strip.
local compactBottom = { mainY = -16, buttonLift = 67 }
local compactMiddle = { mainY = 4, unitInset = -37, buttonLift = 6, buttonInset = 8 }
local placementAnchors = {}
local placementHandlers = {}
local placement = "top"
local nativePlacement
local handles = {}

function ns.IsLayoutEditing()
  return not InCombatLockdown() and EditModeManagerFrame and EditModeManagerFrame.editModeActive and true or false
end

local function LayoutFor(mode, corner)
  if corner then
    if mode == "bottom" then return compactBottom end
    if mode == "middle" then return compactMiddle end
  end
  return layouts[mode]
end

local function CurrentLayout()
  return LayoutFor(placement, ns.mapInCorner)
end

function ns.LayoutKey()
  return (ns.mapInCorner and "corner:" or "center:") .. placement
end

function ns.ButtonLift()
  return CurrentLayout().buttonLift
end

local clusterOffsets = {
  up = { 0, S3 / 2 * L.gridR }, right = { 1.5 * L.gridR, 0 },
  down = { 0, -S3 / 2 * L.gridR }, left = { -1.5 * L.gridR, 0 },
}

function ns.ClusterPos(side, pos)
  local layout = CurrentLayout()
  local center = (ns.mapInCorner and 82 or L.clusterX) - (layout.buttonInset or 0)
  local offset = clusterOffsets[pos]
  return side * center + offset[1], offset[2]
end

function ns.UnitX(x)
  if not ns.mapInCorner or x == 0 then return x end
  local inset = CurrentLayout().unitInset or 86
  return x + (x < 0 and inset or -inset)
end

function ns.LayoutOffset(group)
  local offset = group and ns.db and ns.db.layoutOffsets[group]
  return offset and offset.x or 0, offset and offset.y or 0
end

function ns.LayoutSnap(value)
  local step = ns.db.desktopBars.grid == false and 1 or 8
  return math.floor(value / step + 0.5) * step
end

local function PlaceForUnitPlacement(anchor)
  local options = anchor.options
  local layout = CurrentLayout()
  local x, y = anchor.x, anchor.y
  local position = options and options[placement]
  x = ns.UnitX((position and position.x) or x)
  if position and position.y then
    y = position.y + layout.mainY - layouts[placement].mainY
  else
    y = y + layout.mainY - L.portrait.y
  end
  local dx, dy = ns.LayoutOffset(options and options.group)
  anchor.frame:ClearAllPoints()
  anchor.frame:SetPoint("CENTER", ns.root, "CENTER", x + dx, y + dy)
end

function ns.AnchorForUnitPlacement(frame, x, y, options)
  local anchor = { frame = frame, x = x, y = y, options = options }
  placementAnchors[#placementAnchors + 1] = anchor
  PlaceForUnitPlacement(anchor)
  return anchor
end

function ns.OnUnitPlacement(handler)
  placementHandlers[#placementHandlers + 1] = handler
  local layout = CurrentLayout()
  handler(placement, layout.mainY)
end

local refreshPending
function ns.ApplyUnitPlacement(refresh)
  if InCombatLockdown() then
    if refresh == true then refreshPending = true end
    return
  end
  if refreshPending then refresh, refreshPending = true, nil end
  local mode = nativePlacement or ns.db.unitPlacement
  if not layouts[mode] then mode = "top" end
  if mode == placement and refresh ~= true then return end
  placement = mode
  for _, anchor in ipairs(placementAnchors) do PlaceForUnitPlacement(anchor) end
  local layout = CurrentLayout()
  for _, handler in ipairs(placementHandlers) do handler(placement, layout.mainY) end
end

local function SetOffset(group, x, y)
  local oldX, oldY = ns.LayoutOffset(group)
  if x == oldX and y == oldY then return end
  ns.db.layoutOffsets[group] = { x = x, y = y }
  ns.ApplyUnitPlacement(true)
end

function ns.RegisterLayoutHandle(group, title, anchor)
  local handle = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
  handle:SetFrameStrata("HIGH")
  handle:SetSize(110, 20)
  handle:SetPoint("BOTTOM", anchor, "TOP", 0, 5)
  handle:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8" })
  handle:SetBackdropColor(0.16, 0.12, 0.06, 0.9)
  handle:SetNormalFontObject(GameFontNormalSmall)
  handle:SetText(title)
  handle:RegisterForDrag("LeftButton")
  handle:SetScript("OnDragStart", function(self)
    if InCombatLockdown() then return end
    local startX, startY = ns.LayoutOffset(group)
    local x0, y0 = GetCursorPosition()
    self:SetScript("OnUpdate", function()
      if InCombatLockdown() then self:SetScript("OnUpdate", nil); return end
      local x, y = GetCursorPosition()
      local scale = ns.root:GetEffectiveScale()
      SetOffset(group, ns.LayoutSnap(startX + (x - x0) / scale), ns.LayoutSnap(startY + (y - y0) / scale))
    end)
  end)
  local function Stop(self) self:SetScript("OnUpdate", nil) end
  handle:SetScript("OnDragStop", Stop)
  handle:SetScript("OnHide", Stop)
  handles[#handles + 1] = handle
  handle:SetShown(ns.IsLayoutEditing())
end

function ns.RefreshLayoutHandles()
  local editing = ns.IsLayoutEditing()
  for _, handle in ipairs(handles) do handle:SetShown(editing) end
end

-- Action buttons and unit click areas are secure, so any change requested in combat waits.
ns.On("PLAYER_REGEN_ENABLED", ns.ApplyUnitPlacement)
ns.On("PLAYER_REGEN_DISABLED", ns.RefreshLayoutHandles)
ns.On("PLAYER_REGEN_ENABLED", ns.RefreshLayoutHandles)

-- Bounding box of the health and power shape, measured from the center outwards (u = |x|).
local function ShapeBox(top, bottom)
  local B, P = L.bars, L.portrait
  local k = 1 / S3
  local outer = P.x - P.r - B.gap * 2 / S3
  local function innerAt(y) return B.inner + math.abs(y - B.tipY) * k end
  local function outerAt(y) return outer + math.abs(y - P.y) * k end
  local u0 = math.min(innerAt(top), innerAt(bottom), (top >= B.tipY and B.tipY >= bottom) and B.inner or math.huge)
  local u1 = math.max(outerAt(top), outerAt(bottom))
  return u1 - u0, top - bottom, (u0 + u1) / 2, (top + bottom) / 2
end
local hw, hh, hx, hy = ShapeBox(L.bars.top, L.bars.mid)
local pw, ph, px, py = ShapeBox(L.bars.mid, L.bars.bottom)
L.health = { w = hw, h = hh, x = hx, y = hy }
-- How far the health bar's top corner on the portrait side sits inside its box (the portrait's slope): the target's
-- auras above the bar line up with that corner, as those below the power bar do with its bottom corner (H55).
L.health.topInset = math.max(0, math.abs(L.bars.mid - L.portrait.y) - math.abs(L.bars.top - L.portrait.y)) / S3
L.power = { w = pw, h = ph, x = px, y = py }

-- Both sides of this strip have the same slope. Shift the crop up and along
-- that slope to continue the health bar's cuts without changing their angle.
local castW, castH, castX = ShapeBox(L.bars.top, L.portrait.y)
local healthLeft = hx - hw / 2
L.targetCastCrop = { (castX - castW / 2 - healthLeft) / hw, (castX + castW / 2 - healthLeft) / hw, 0, castH / hh }

local function LayoutCopyKey(layoutType, name)
  if layoutType == Enum.EditModeLayoutType.Character then
    return (UnitGUID("player") or "") .. ":" .. name
  end
  return name
end

local function RefreshGamepadLayoutCopy()
  if InCombatLockdown() then return end
  local manager = EditModeManagerFrame
  local active = manager and manager:GetActiveLayoutInfo()
  nativePlacement = active and active.layoutType ~= Enum.EditModeLayoutType.Preset and active.layoutName
    and ns.db.gamepadLayoutCopies[LayoutCopyKey(active.layoutType, active.layoutName)] or nil
  if ns.RefreshMinimapLayout then ns.RefreshMinimapLayout() end
  ns.ApplyUnitPlacement()
end

function ns.InitGamepadLayoutCopies()
  local manager = EditModeManagerFrame
  if ns.isRetail or not (manager and manager.ShowRenameLayoutDialog and manager.RenameLayout
    and manager.DeleteLayout and EditModeLayoutDialog) then return end
  local originalName, layoutType, originalIndex
  local GUARD = "edit mode layout copies"
  hooksecurefunc(manager, "ShowRenameLayoutDialog", ns.Guard(GUARD, function(_, index, layout)
    originalName, layoutType, originalIndex = layout.layoutName, layout.layoutType, index
  end))
  hooksecurefunc(manager, "RenameLayout", ns.Guard(GUARD, function(_, index, name)
    local layout = manager:GetLayouts()[index]
    if index ~= originalIndex or not (layout and layout.layoutName == name) then return end
    local copies = ns.db.gamepadLayoutCopies
    local oldKey, newKey = LayoutCopyKey(layoutType, originalName), LayoutCopyKey(layoutType, name)
    if oldKey ~= newKey and copies[oldKey] then
      copies[newKey], copies[oldKey] = copies[oldKey], nil
    end
    originalName, layoutType, originalIndex = nil, nil, nil
    RefreshGamepadLayoutCopy()
  end))
  hooksecurefunc(manager, "DeleteLayout", ns.Guard(GUARD, function(_, index)
    local dialog = EditModeLayoutDialog
    -- a secret shown state of the dialog counts as closed (H29): the copy stays, as for a layout deleted without the
    -- dialog (H50)
    if not ns.ShownNotSecret(dialog) or dialog:GetLayoutIndex() ~= index then return end
    local layout = dialog:GetLayoutInfo()
    if layout and layout.layoutType ~= Enum.EditModeLayoutType.Preset and layout.layoutName then
      ns.db.gamepadLayoutCopies[LayoutCopyKey(layout.layoutType, layout.layoutName)] = nil
    end
  end))
  local function RefreshAfterLayoutChange() C_Timer.After(0, RefreshGamepadLayoutCopy) end
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", RefreshAfterLayoutChange)
  ns.On("PLAYER_SPECIALIZATION_CHANGED", RefreshAfterLayoutChange)
  ns.On("PLAYER_REGEN_ENABLED", RefreshGamepadLayoutCopy)
  EventRegistry:RegisterCallback("EditMode.SavedLayouts", RefreshAfterLayoutChange, ns)
  RefreshGamepadLayoutCopy()
end
