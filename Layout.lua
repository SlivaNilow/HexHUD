-- All sizes and positions, relative to the center of the minimap (= center of the root frame).
-- Hexagons are "flat-top": points left and right. A hex with radius r is 2r wide and sqrt(3)*r high;
-- the textures are square, so a frame of 2r x 2r. Same numbers as HexPad (the bar textures depend on them).

local _, ns = ...

local S3 = math.sqrt(3)

local L = {
  btnR = 26,        -- action button
  gridR = 28.5,     -- radius used to lay out the honeycomb (btnR + a small gap)
  ringDist = 104,   -- distance minimap center -> ring hex
  mapR = 92,
  mapControls = { x = 0.63, y = 0.75, size = 25 }, -- mirrored launcher positions on the map
  xpRing = 197,     -- frame of the XP ring around the minimap (hex_ring texture)
  cast = { w = 200, h = 14, y = 118 },  -- cast bar above the zone name (cast texture)
  -- Aura rows below the power bar, running inward from its portrait edge.
  auras = { size = 24, gap = 3, rows = 2, x = 304 },
  -- target info (what the mouse-over tooltip says: level, class, guild, quest objectives) under the target
  -- portrait; x, y = its top-left corner (it grows to the right, away from the face buttons)
  targetInfo = { x = 272, y = 26, sideX = 410 },
  clusterX = 190,   -- center of the D-pad / face button honeycomb
  clusterY = -6,
  -- health and power form one block; these numbers match the hp_* / pw_* textures
  bars = { inner = 114, top = 94, mid = 66, bottom = 57, tipY = 80, gap = 2 },
  portrait = { r = 40, x = 352, y = 84 },
}
ns.L = L

local layouts = {
  -- Leave a gap between both aura rows and the top action hex.
  top = { mainY = L.portrait.y, buttonLift = -36 },
  -- The health bars' centers are four units below their portraits.
  middle = { mainY = 4, buttonLift = 96 },
  bottom = { mainY = -49, buttonLift = 32 },
}
-- When the map is in the corner, lift the bottom frames clear of the bag-item strip (and keep them clear of
-- the LB+LT / RB+RT buttons under the honeycomb).
local compactBottom = { mainY = -16, buttonLift = 67 }
-- In the horizontal row the action hexes occupy the gap between the unit bars.
local compactMiddle = { mainY = 4, buttonLift = 6, buttonInset = 8, unitInset = -37 }
local placementAnchors = {}
local placementHandlers = {}
local placement = "top"

local function CurrentLayout()
  if ns.mapInCorner then
    if placement == "bottom" then return compactBottom end
    if placement == "middle" then return compactMiddle end
  end
  return layouts[placement]
end

function ns.UnitX(x)
  if not ns.mapInCorner or x == 0 then return x end
  local inset = CurrentLayout().unitInset or 86
  return x + (x < 0 and inset or -inset)
end

local function PlaceForUnitPlacement(anchor)
  local options = anchor.options
  local layout = CurrentLayout()
  local x, y = anchor.x, anchor.y
  if options and options.actionButton then
    y = y + layout.buttonLift
    local inset = layout.buttonInset or 0
    if x ~= 0 then x = x + (x < 0 and inset or -inset) end
  else
    local position = options and options[placement]
    x = ns.UnitX((position and position.x) or x)
    if position and position.y then
      y = position.y + layout.mainY - layouts[placement].mainY
    else
      y = y + layout.mainY - L.portrait.y
    end
  end
  anchor.frame:ClearAllPoints()
  anchor.frame:SetPoint("CENTER", ns.root, "CENTER", x, y)
end

function ns.AnchorForUnitPlacement(frame, x, y, options)
  local anchor = { frame = frame, x = x, y = y, options = options }
  placementAnchors[#placementAnchors + 1] = anchor
  PlaceForUnitPlacement(anchor)
  return anchor
end

-- moves a frame anchored with AnchorForUnitPlacement to another base spot (out of combat)
function ns.MoveAnchor(anchor, x, y)
  anchor.x, anchor.y = x, y
  PlaceForUnitPlacement(anchor)
end

-- which of the six layouts is on: "center:top" ... "corner:bottom" (minimap placement : unit placement)
function ns.LayoutKey()
  return (ns.mapInCorner and "corner" or "center") .. ":" .. placement
end

-- how far the action buttons are lifted in the current layout
function ns.ButtonLift()
  return CurrentLayout().buttonLift
end

function ns.OnUnitPlacement(handler)
  placementHandlers[#placementHandlers + 1] = handler
  local layout = CurrentLayout()
  handler(placement, layout.mainY)
end

function ns.ApplyUnitPlacement()
  if InCombatLockdown() then return end
  local mode = ns.db.unitPlacement
  if not layouts[mode] then mode = "top" end
  if mode == placement then return end
  placement = mode
  for _, anchor in ipairs(placementAnchors) do PlaceForUnitPlacement(anchor) end
  local layout = CurrentLayout()
  for _, handler in ipairs(placementHandlers) do handler(placement, layout.mainY) end
end

-- Action buttons and unit click areas are secure, so any change requested in combat waits.
ns.On("PLAYER_REGEN_ENABLED", ns.ApplyUnitPlacement)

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
L.power = { w = pw, h = ph, x = px, y = py }

-- Both sides of this strip have the same slope. Shift the crop up and along
-- that slope to continue the health bar's cuts without changing their angle.
local castW, castH, castX, castY = ShapeBox(L.bars.top, L.portrait.y)
local castRise = castH + 2
local healthLeft = hx - hw / 2
L.targetCast = {
  x = castX + castRise / S3,
  y = castY + castRise,
  w = castW,
  h = castH,
  bottomInset = castH / S3,
  texCoords = { (castX - castW / 2 - healthLeft) / hw, (castX + castW / 2 - healthLeft) / hw, 0, castH / hh },
}

-- Honeycomb of 4: top/bottom touch, left/right slide in halfway between.
local CLUSTER = {
  up = { 0, S3 / 2 * L.gridR },
  right = { 1.5 * L.gridR, 0 },
  down = { 0, -S3 / 2 * L.gridR },
  left = { -1.5 * L.gridR, 0 },
}

-- Position of a ring hex against a slanted side of the minimap. angle in degrees.
function ns.RingPos(angle)
  local rad = math.rad(angle)
  return math.cos(rad) * L.ringDist, math.sin(rad) * L.ringDist
end

-- side: -1 left (D-pad), 1 right (face buttons)
function ns.ClusterPos(side, pos)
  local o = CLUSTER[pos]
  local clusterX = ns.mapInCorner and 82 or L.clusterX
  return side * clusterX + o[1], L.clusterY + o[2]
end
