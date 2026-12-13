-- Native gamepad art and the optional HexHUD-owned action panel.
--
-- The game retains its pages and targeting controls. HexHUD styles the native buttons and can display its own panel.
--
-- What we read (Blizzard_GamepadActionBars, build 1.60.1):
--   GamepadMainActionBarFrame.PageUnit.activeBar     the bar the game uses right now (top / left / right /
--                                                    bottom, or a targeting / possess / stance bar)
--   PageUnit.actionBars.topBar / leftBar / ...       to know which layer that is
--   bar.Left.ActionButton1-4   D-pad left, up, right, down
--   bar.Right.ActionButton1-4  X, Y, B, A (Square, Triangle, Circle, Cross)
--   button.action              the action slot on pageable bars (we ask the action API about it ourselves)

local _, ns = ...
local L, root = ns.L, ns.root

local CAB = C_ActionBar or {}
local function api(name) return _G[name] or CAB[name] end
local GetActionTexture = api("GetActionTexture")
local HasAction = api("HasAction")
local IsUsableAction = api("IsUsableAction")
local IsActionInRange = api("IsActionInRange")
local IsCurrentAction = api("IsCurrentAction")
local IsAutoRepeatAction = api("IsAutoRepeatAction")
local IsAttackAction = api("IsAttackAction")
local GetActionDisplayCount = api("GetActionDisplayCount")
local GetActionInfo = api("GetActionInfo")
local GetSpellPowerCost = (C_Spell and C_Spell.GetSpellPowerCost) or _G.GetSpellPowerCost
local IsSpellOverlayed = (C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed) or _G.IsSpellOverlayed

-- index = the game's GAMEPADACTIONBUTTON number (Blizzard_GamepadActionBars/Bindings.xml)
local SLOTS = {
  { side = -1, pos = "left", group = "Left", n = 1, arrow = 180 },
  { side = -1, pos = "up", group = "Left", n = 2, arrow = 90 },
  { side = -1, pos = "right", group = "Left", n = 3, arrow = 0 },
  { side = -1, pos = "down", group = "Left", n = 4, arrow = -90 },
  { side = 1, pos = "left", group = "Right", n = 1, face = "X" },
  { side = 1, pos = "up", group = "Right", n = 2, face = "Y" },
  { side = 1, pos = "right", group = "Right", n = 3, face = "B" },
  { side = 1, pos = "down", group = "Right", n = 4, face = "A" },
}
ns.SLOTS = SLOTS

-- ---------- the game's gamepad bar ----------

local function PageUnit()
  local f = _G.GamepadMainActionBarFrame
  return f and f.PageUnit, f
end

local function GameButton(bar, s)
  local group = bar and bar[s.group]
  return group and group["ActionButton" .. s.n]
end

local function ButtonSlot(btn)
  local slot = btn.action
  if issecretvalue and issecretvalue(slot) then return end
  if type(slot) == "number" and slot > 0 then return slot end
  if btn.GetAttribute then
    slot = btn:GetAttribute("action")
    if issecretvalue and issecretvalue(slot) then return end
    slot = tonumber(slot)
    if slot and slot > 0 then return slot end
  end
end

-- 1 base, 2 left modifier, 3 right, 4 both; or "friendly" / "hostile" / "other" for the game's override bars
local function BarLayer(bar, pu)
  local b = pu and pu.actionBars
  if not (bar and b) then return 1 end
  if bar == b.topBar then return 1 end
  if bar == b.leftBar then return 2 end
  if bar == b.rightBar then return 3 end
  if bar == b.bottomBar then return 4 end
  if bar == b.friendlyTargetingBar then return "friendly" end
  if bar == b.hostileTargetingBar then return "hostile" end
  return "other"
end
ns.BarLayer = BarLayer
ns.GamepadPageUnit = PageUnit
ns.GameButton = GameButton
ns.ButtonSlot = ButtonSlot

local FACE = {
  xbox = {
    A = { text = "A", 0.38, 0.85, 0.33 }, B = { text = "B", 0.95, 0.30, 0.30 },
    X = { text = "X", 0.25, 0.55, 1.00 }, Y = { text = "Y", 1.00, 0.82, 0.20 },
  },
  ps = {
    A = { tex = "glyph_cross", 0.45, 0.60, 1.00 }, B = { tex = "glyph_circle", 1.00, 0.35, 0.40 },
    X = { tex = "glyph_square", 1.00, 0.50, 0.85 }, Y = { tex = "glyph_triangle", 0.30, 0.90, 0.70 },
  },
}

local hexes = {}     -- our eight hexes, by SLOTS index
local cluster        -- holds all of them; fades as "Action buttons"
local singleFrame, fullFrame
local singleGroups
local PlaceLayers
local fullRows = {}
local classHexes = {}
local panelLayout = "single"
local activePlacement, placementDraft
local singlePanelMouse = true
local FULL_SIZE = 34
local FULL_BUTTON_SCALE = (2 * L.btnR) / FULL_SIZE
local LEGACY_WIDE_MATRIX_SCALE = 0.85
local BASE_ROW_OFFSET = 0.43
-- Cross panel centers from the sketch, in units of the distance between
-- the D-pad and face-button groups within a panel.
local FULL_LAYERS = {
  { "base", "LAYER_BASE", 0, BASE_ROW_OFFSET },
  { "L", "L2", -1.74, 0 },
  { "R", "R2", 1.74, 0 },
  { "LR", "L2+R2", 0, -BASE_ROW_OFFSET },
}
local DIAMOND_X, DIAMOND_Y = { -0.83, 0, 0.83, 0 }, { 0, 0.48, 0, -0.48 }
local CROSS_PAIR_X = 1.39
local CROSS_PAIR_DISTANCE = 2 * CROSS_PAIR_X * FULL_SIZE
local LOWER_PANEL_STEP = (2 * (CROSS_PAIR_X + DIAMOND_X[3]) + 1) * FULL_SIZE + 4
local MATRIX_LAYOUTS = { matrix = "column", matrixCross = "cross", matrixRaised = "raised", matrixSides = "sides" }
local MATRIX_CELL_STEP = FULL_SIZE + 3
local MATRIX_CENTER_GAP = 24
local MATRIX_ROW_WIDTH = 2 * (MATRIX_CENTER_GAP + 3 * MATRIX_CELL_STEP + FULL_SIZE)
local MATRIX_PANEL_STEP = MATRIX_ROW_WIDTH + 10
local COMPACT_MATRIX_ROW_WIDTH = 7 * MATRIX_CELL_STEP + FULL_SIZE
local COMPACT_MATRIX_PANEL_STEP = COMPACT_MATRIX_ROW_WIDTH + 20
local MATRIX_LAYER_STEP = FULL_SIZE + 8
local MATRIX_CROSS_SIDE_OFFSET = 5 * MATRIX_CELL_STEP + 3
local MATRIX_STACKED_SIDE_OFFSET = 7 * MATRIX_CELL_STEP
local panelAnchor
local pageLabel
-- The frame whose OnUpdate runs Follow each frame (InitNativeGamepadSkin). With nothing to follow (the panels off,
-- the game's bar missing or hidden) it hides itself; ns.WakeGamepadPanel shows it again on whatever can change
-- that: the game's bar shown, the panels turned on, Edit Mode, the settings preview, the layout placed (H11).
local follower

function ns.WakeGamepadPanel()
  if follower then follower:Show() end
end

ns.GAMEPAD_BORDER_COLORS = {
  { "purple", "COLOR_PURPLE", { 0.68, 0.49, 1.00 } },
  { "gold", "COLOR_GOLD", { 1.00, 0.77, 0.30 } },
  { "blue", "COLOR_BLUE", { 0.30, 0.72, 1.00 } },
  { "silver", "COLOR_SILVER", { 0.82, 0.86, 0.92 } },
  { "pink", "COLOR_PINK", { 1.00, 0.55, 0.80 } },
  { "amber", "COLOR_AMBER", { 1.00, 0.57, 0.20 } },
  { "indigo", "COLOR_INDIGO", { 0.37, 0.47, 0.95 } },
  { "white", "COLOR_WHITE", { 0.98, 0.98, 0.99 } },
  { "class", "COLOR_CLASS" },
}

function ns.GetGamepadBorderColor(value)
  local selected = value or ns.db.gamepadBorderColor
  local default = ns.GAMEPAD_BORDER_COLORS[1]
  if selected == "class" then
    local _, class = UnitClass("player")
    local color = class and ((C_ClassColor and C_ClassColor.GetClassColor(class))
      or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
    return selected, color and { color.r, color.g, color.b } or default[3]
  end
  for _, choice in ipairs(ns.GAMEPAD_BORDER_COLORS) do
    if choice[1] == selected then return choice[1], choice[3] end
  end
  return default[1], default[3]
end

function ns.GetGamepadPanelLayout() return panelLayout end
function ns.GamepadPanelAcceptsMouse() return singlePanelMouse end

local function IsPanelLayout(layout)
  return layout == "single" or layout == "cross" or layout == "raised" or MATRIX_LAYOUTS[layout] ~= nil
end

local function IsCustomGamepadProfile(profile)
  return type(profile) == "table" and IsPanelLayout(profile.layout)
    and type(profile.offsets) == "table" and type(profile.shortcuts) == "table"
end

local function CleanProfileName(value)
  if type(value) ~= "string" then return end
  local name = value:match("^ *(.-) *$")
  if not name then return end
  -- Reduce allowed Cyrillic letters to one byte for the length and character checks.
  local letters = name:gsub("\208[\129\144-\191]", "a"):gsub("\209[\128-\143\145]", "a")
  if #letters <= 24 and letters:find("[A-Za-z0-9]") and not letters:find("[^A-Za-z0-9 _%-]") then return name end
end

function ns.GamepadProfileName(profile)
  return CleanProfileName(profile.name) or ns.OptionsText("PROFILE_DEFAULT_NAME")
end

local function ProfileNameTaken(name, exceptID)
  local key = ns.FoldOptionsText(name)
  for id, profile in ipairs(ns.db.gamepadCustomProfiles) do
    if id ~= exceptID and IsCustomGamepadProfile(profile)
      and ns.FoldOptionsText(ns.GamepadProfileName(profile)) == key then return true end
  end
  return false
end

local function NextProfileName()
  local number = #ns.db.gamepadCustomProfiles + 1
  local format = ns.OptionsText("PROFILE_NUMBERED")
  local name = format:format(number)
  while ProfileNameTaken(name) do
    number = number + 1
    name = format:format(number)
  end
  return name
end

function ns.SelectedGamepadProfile()
  if ns.db.gamepadPanelLayout ~= "custom" then return end
  local id = ns.db.gamepadCustomProfileID
  local profile = ns.db.gamepadCustomProfiles[id]
  if IsCustomGamepadProfile(profile) then return id, profile end
end

local function MigrateCustomGamepadProfile()
  local profile = ns.db.gamepadCustomLayout
  if IsCustomGamepadProfile(profile) then
    local current = ns.SelectedGamepadProfile()
    local id = #ns.db.gamepadCustomProfiles + 1
    local name = ns.OptionsText("PROFILE_DEFAULT_NAME")
    profile.name = ProfileNameTaken(name) and NextProfileName() or name
    ns.db.gamepadCustomProfiles[id] = profile
    if ns.db.gamepadPanelLayout == "custom" and not current then ns.db.gamepadCustomProfileID = id end
  end
  ns.db.gamepadCustomLayout = nil
end

local function UsesCompactMatrix()
  if panelLayout ~= "matrixCross" and panelLayout ~= "matrixRaised" then return false end
  -- Profiles saved before this preset revision keep the geometry their offsets were based on.
  return not activePlacement or activePlacement.matrixCompact == true
    or (panelLayout == "matrixCross" and activePlacement.matrixCrossCentered == true)
end

local function PlacementKey(layout)
  layout = layout or panelLayout
  local key = ns.LayoutKey()
  return layout == "single" and key or key .. ":" .. layout
end

local function PresetPanelSpots(layout)
  -- The revised Base Above preset defines all its row and label positions.
  if layout == "matrixRaised" then return end
  return ns.db.gamepadPanelSpots[PlacementKey(layout)]
end

local function PanelOffset(id, layout)
  layout = layout or panelLayout
  local spots
  if activePlacement and activePlacement.layout == layout then
    spots = activePlacement.offsets
  else
    spots = PresetPanelSpots(layout)
  end
  local saved = type(spots) == "table" and spots[id]
  if type(saved) == "table" and type(saved.x) == "number" and type(saved.y) == "number" then
    return saved.x, saved.y
  end
  return 0, 0
end

local function SavePanelOffset(id, x, y)
  placementDraft.offsets[id] = { x = x, y = y }
end

local nativeSkin = {}
local resourceGlows = {}
local NATIVE_SLOT_ART = { "SlotArt", "SlotBackground", "CircleShadow", "SquareShadow" }
local NATIVE_FOCUS_ART = { "CircleGlowFocus", "SquareGlowFocus", "CircleShadowFocus", "SquareShadowFocus" }
local function CustomPanelsEnabled()
  return type(ns.db.engine) == "table" and ns.db.engine.enabled
end

local scaleFrame, nativeScale, appliedScale

local function FullRowsWidth()
  local groupHalfWidth = MATRIX_LAYOUTS[panelLayout] and (3 * MATRIX_CELL_STEP + FULL_SIZE) / 2
    or (DIAMOND_X[3] + 0.5) * FULL_SIZE
  local halfWidth = 0
  for layer, row in pairs(fullRows) do
    local rowX = row.x + PanelOffset(layer)
    local labelX = rowX + PanelOffset("label-" .. layer)
    halfWidth = math.max(halfWidth, math.abs(labelX) + row.labelBox:GetWidth() / 2)
    for side, group in pairs(row.groups) do
      local x = rowX + group.layoutX + PanelOffset(layer .. "-" .. side)
      halfWidth = math.max(halfWidth, math.abs(x) + groupHalfWidth)
    end
  end
  return 2 * halfWidth
end

local function ApplyFullRowsScale()
  if not fullFrame then return end
  local scale = 1
  if panelLayout ~= "single" then
    local screenWidth, screenScale = UIParent:GetWidth(), UIParent:GetEffectiveScale()
    local clusterScale = cluster:GetEffectiveScale()
    if ns.AnySecret(screenWidth, screenScale, clusterScale) then return end
    local available = (screenWidth - 24) * screenScale / clusterScale
    scale = math.min(FULL_BUTTON_SCALE, available / FullRowsWidth())
  end
  if scale > 0 and fullFrame:GetScale() ~= scale then
    fullFrame:SetScale(scale)
    return true
  end
end

function ns.ApplyGamepadScale()
  if InCombatLockdown() then return end
  local desired = ns.GetGamepadScale()
  if cluster and cluster:GetScale() ~= desired then cluster:SetScale(desired) end
  if not placementDraft and ApplyFullRowsScale() and PlaceLayers then PlaceLayers() end
  local _, main = PageUnit()
  if not main then return end
  if cluster and main ~= panelAnchor then
    -- Edit Mode moves and saves this frame. The same anchor drives the live preview and gameplay.
    cluster:ClearAllPoints()
    cluster:SetPoint("CENTER", main, "CENTER")
    panelAnchor = main
    -- Follow waits for this anchor, and for it shown again (the Gamepad UI on, the interface back after Alt+Z or
    -- a cinematic): a post-hook that only shows HexHUD's own frame, so it cannot fail (H11, H29)
    main:HookScript("OnShow", ns.WakeGamepadPanel)
    ns.WakeGamepadPanel()
  end
  if CustomPanelsEnabled() then
    -- HexHUD's panels follow this frame and its Edit Mode scale: give back the scale it had before HexHUD's
    -- size was applied, unless the game has set another one since.
    if scaleFrame then
      local current = scaleFrame:GetScale()
      if type(current) == "number" and not (issecretvalue and issecretvalue(current))
        and math.abs(current - appliedScale) <= 0.001 and math.abs(current - nativeScale) > 0.001 then
        scaleFrame:SetScale(nativeScale)
      end
      scaleFrame, nativeScale, appliedScale = nil, nil, nil
    end
    return
  end
  local scale = main:GetScale()
  if type(scale) ~= "number" or (issecretvalue and issecretvalue(scale)) then return end
  if main ~= scaleFrame or not appliedScale or math.abs(scale - appliedScale) > 0.001 then
    scaleFrame, nativeScale = main, scale
  end
  appliedScale = nativeScale * desired
  if math.abs(scale - appliedScale) > 0.001 then main:SetScale(appliedScale) end
end

function ns.GetGamepadScale()
  return math.max(0.75, math.min(1.75, tonumber(ns.db.gamepadScale) or 1))
end

function ns.GetAppliedGamepadScale()
  if fullFrame and panelLayout ~= "single" and CustomPanelsEnabled() then
    return cluster:GetScale() * fullFrame:GetScale() / FULL_BUTTON_SCALE
  end
  return ns.GetGamepadScale()
end

local function SetNativeHexTexture(texture, asset)
  if not (texture and texture.SetTexture) then return end
  texture:SetTexture(ns.MEDIA .. asset)
  texture:SetTexCoord(0, 1, 0, 1)
end

local function HideNativeBackdrop(button)
  for _, key in ipairs(NATIVE_SLOT_ART) do
    local texture = button[key]
    if texture then texture:SetAlpha(0) end
  end
  for _, key in ipairs(NATIVE_FOCUS_ART) do
    local texture = button[key]
    if texture then texture:SetColorTexture(0, 0, 0, 0) end
  end
  local normal = button:GetNormalTexture()
  if normal then normal:SetAlpha(0) end
end

local function ApplyNativeHexStyle(button)
  HideNativeBackdrop(button)
  local skin = nativeSkin[button]
  local height = button:GetHeight()
  if type(height) == "number" and not (issecretvalue and issecretvalue(height)) then
    skin.rim:SetTexture(ns.MEDIA .. ns.HexBorder(height))
  end
  if button.cooldown then button.cooldown:SetSwipeTexture(ns.MEDIA .. "hex") end
  SetNativeHexTexture(button:GetPushedTexture(), "hex_sheen")
  SetNativeHexTexture(button:GetHighlightTexture(), "hex_sheen")
  SetNativeHexTexture(button:GetCheckedTexture(), "hex_border")
  SetNativeHexTexture(button.Border, "hex_border")
  SetNativeHexTexture(button.SpellHighlightTexture, "hex_glow")
end

local function SizeNativeHalo(button, halo)
  local width, height = button.SquareMask:GetSize()
  if issecretvalue and (issecretvalue(width) or issecretvalue(height)) then return end
  if width > 0 and height > 0 then
    -- The glow texture has a transparent margin. Its bright inner rim follows the button mask.
    halo:SetSize(width * 1.6, height * 1.6)
  end
end

local function SkinNativeGamepadButton(button)
  if not (button and button.CircleMask and button.SquareMask) then return end
  local skin = nativeSkin[button]
  if skin then
    HideNativeBackdrop(button)
    SizeNativeHalo(button, skin.halo)
    return
  end

  -- Keep Blizzard's mask bindings and shape transitions. Both shapes use our artwork.
  local hex = ns.MEDIA .. "hex"
  button.CircleMask:SetTexture(hex, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  button.SquareMask:SetTexture(hex, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  local halo = ns.Tex(button, "BACKGROUND", "hex_glow", 1, 1, 0.9, 0.79, 0.64, 0.65, "ADD")
  halo:ClearAllPoints()
  halo:SetPoint("CENTER", button.SquareMask, "CENTER")
  halo:SetDrawLayer("BACKGROUND", -8)
  SizeNativeHalo(button, halo)
  local bg = ns.Tex(button, "BACKGROUND", "hex", 1, 1, 0.05, 0.06, 0.09, 0.88)
  bg:ClearAllPoints()
  bg:SetDrawLayer("BACKGROUND", -7)
  bg:SetAllPoints(button.SquareMask)
  local sheen = ns.Tex(button, "ARTWORK", "hex_sheen", 1, 1, 1, 1, 1, 0.14)
  sheen:ClearAllPoints()
  sheen:SetAllPoints(button.SquareMask)
  local _, color = ns.GetGamepadBorderColor()
  local rim = ns.Tex(button, "OVERLAY", "hex_border", 1, 1, unpack(color))
  rim:ClearAllPoints()
  rim:SetDrawLayer("OVERLAY", -2)
  rim:SetAllPoints(button.SquareMask)
  nativeSkin[button] = { rim = rim, halo = halo }
  ApplyNativeHexStyle(button)
  local styleHook = ns.Guard("gamepad button art", ApplyNativeHexStyle)
  if button.SetShapeToCircle then hooksecurefunc(button, "SetShapeToCircle", styleHook) end
  if button.SetShapeToSquare then hooksecurefunc(button, "SetShapeToSquare", styleHook) end
end

local function SkinNativeGamepadBar()
  if InCombatLockdown() then return end
  ns.ApplyGamepadScale()
  if CustomPanelsEnabled() then return end
  local pu = PageUnit()
  if not pu then return end
  local function SkinBar(bar)
    if not bar then return end
    for _, slot in ipairs(SLOTS) do
      SkinNativeGamepadButton(GameButton(bar, slot))
    end
  end
  for _, bar in pairs(pu.actionBars or {}) do SkinBar(bar) end
  for _, bar in ipairs(pu.overrideBars or {}) do SkinBar(bar) end
  SkinBar(pu.activeBar)
  SkinNativeGamepadButton(pu.LeftClassAction)
  SkinNativeGamepadButton(pu.RightClassAction)
end

local function HasResourceGlow(slot)
  if not slot then return false end
  local kind, spell = GetActionInfo(slot)
  if kind ~= "spell" or not spell then return false end
  local rule = ns.db.resourceGlow[spell]
  if not rule then return false end
  local current
  if rule.power == 4 then
    -- combo points sit on the target (as Units.lua reads them)
    if GetComboPoints then
      current = GetComboPoints("player", "target")
    else
      current = UnitPower("player", Enum.PowerType.ComboPoints)
    end
  else
    current = UnitPower("player", rule.power)
  end
  return current >= rule.count
end

-- The glow from the settings' resource rules sits inside the button, over its icon: hex_glow is a soft ring,
-- drawn 1.3 times the button so its bright part lies just inside the edge; a hex mask cuts what is outside.
-- Two layers, added, for strength.
local RESOURCE_GLOW_SCALE = 1.3
local function ResourceGlow(parent, layer, mask)
  local list = {}
  for i = 1, 2 do
    local t = ns.Tex(parent, layer, "hex_glow", 1, 1, 1, 0.82, 0.25, 1, "ADD")
    t:AddMaskTexture(mask)
    t:Hide()
    list[i] = t
  end
  return list
end

local function ShowResourceGlow(list, on)
  for _, t in ipairs(list) do t:SetShown(on and true or false) end
end

-- ---------- glow styles ----------
-- Both glows of a cell, the game's proc and the settings' resource rule, take the look chosen in the settings
-- (db.glowStyle), the same look for both; so does the rule glow on the game's gamepad bar (owner's decision):
--   retail  HexHUD's own glow in the manner of the retail proc alert, drawn to the cell's shape: a burst, a glow
--           on the rim, two comets running round it (owner's decision: Blizzard's flipbooks are square)
--   sparks  sparks running along the cell's rim around a soft pulsing light inside
--   simple  the earlier look: the proc halo around the cell, the rule fill inside it
-- Only plain textures and animations, made on first use: they may be made and shown in combat too.

ns.GLOW_STYLES = { { "retail", "GLOW_STYLE_RETAIL" }, { "sparks", "GLOW_STYLE_SPARKS" },
  { "simple", "GLOW_STYLE_SIMPLE" } }

function ns.GetGlowStyle()
  local style = ns.db.glowStyle
  if style == "sparks" or style == "simple" then return style end
  return "retail"
end

local Glow = {}
do
  -- The point of light on the rim: the spark of Blizzard's AnimatedShine (Blizzard_AnimatedShine), 13 px on its
  -- 37 px frame.
  local SPARK_FILE = "Interface\\ItemSocketingFrame\\UI-ItemSockets"
  local SPARK_COORDS = { 0.3984375, 0.4453125, 0.40234375, 0.44921875 }
  local SPARK_SCALE = 13 / 37
  -- Sparks: four of them; they run a whole lap of the rim in the time AnimatedShine's take for one side.
  local SPARK_COUNT, SPARK_LAP = 4, 2.5
  -- By shape (octagonal or not): the mask and the soft light inside. hex_glow's ring lies 0.59 of the way to its
  -- edge, minimap_8_glow's on the edge: 0.79 puts the octagon's ring as deep inside the cell as 1.3 does the hex's.
  local ART = {
    [false] = { mask = "hex", glow = "hex_glow", light = RESOURCE_GLOW_SCALE },
    [true] = { mask = "minimap_8_mask", glow = "minimap_8_glow", light = 0.79 },
  }
  -- Retail: the ring comes in BURST_SCALE times larger and shrinks onto the rim in BURST_TIME, fading from full
  -- strength to its pulse, as the retail burst does; then it pulses softly. Two comets on opposite sides run round
  -- the rim in COMET_LAP, each with COMET_TAIL copies behind it, COMET_LAG of a lap apart, smaller and fainter.
  local BURST_SCALE, BURST_TIME = 1.5, 0.35
  local PULSE_HIGH, PULSE_LOW, PULSE_TIME = 0.8, 0.45, 0.7
  local COMET_LAP, COMET_TAIL, COMET_LAG, COMET_SHRINK, COMET_FADE = 1.25, 4, 0.025, 0.85, 0.7
  -- The ring by shape: its texture, then layers { size in cells, strength }, gold as the proc halo, added. hex_glow's
  -- ring lies 0.30 of its size from the centre: on a hex rim at 1.6 cells, two layers for strength.
  -- minimap_8_glow's ring lies on its own edge, so on the octagon's rim at 1.0, but only about a pixel wide:
  -- five layers spread around 1.0 make it a band.
  local RIMS = {
    [false] = { "hex_glow", { 1.6, 1 }, { 1.6, 1 } },
    [true] = { "minimap_8_glow", { 0.9, 0.25 }, { 0.95, 0.5 }, { 1, 0.6 }, { 1.05, 0.5 }, { 1.1, 0.25 } },
  }
  local RIM_LAYERS = 5

  -- The rims as Media/hex.tga and minimap_8_mask.tga draw them, in parts of the cell's size, clockwise from the
  -- left: a flat-topped hexagon, corners 0.488 from the centre; a regular octagon, sides 0.484 from it
  -- (scripts/generate_minimap_shapes.cjs).
  local function Path(points)
    local path, count = { length = 0 }, #points / 2
    for i = 1, count do
      local j = i % count + 1
      local x, y = points[2 * i - 1], points[2 * i]
      local dx, dy = points[2 * j - 1] - x, points[2 * j] - y
      local length = math.sqrt(dx * dx + dy * dy)
      path[i] = { x = x, y = y, dx = dx, dy = dy, length = length }
      path.length = path.length + length
    end
    return path
  end
  local PATHS = {
    [false] = Path({ -0.488, 0, -0.244, 0.423, 0.244, 0.423, 0.488, 0, 0.244, -0.423, -0.244, -0.423 }),
    [true] = Path({ -0.484, 0.2, -0.2, 0.484, 0.2, 0.484, 0.484, 0.2, 0.484, -0.2, 0.2, -0.484, -0.2, -0.484,
      -0.484, -0.2 }),
  }

  local function PathPoint(path, at)
    local distance = at * path.length
    for _, side in ipairs(path) do
      if distance <= side.length then
        local k = distance / side.length
        return side.x + side.dx * k, side.y + side.dy * k
      end
      distance = distance - side.length
    end
    return path[1].x, path[1].y
  end

  -- The points of the lit look (sparks or comets) in their places; point.at is a point's place in the lap.
  local function PlacePoints(fx)
    local path, lap = PATHS[fx.octagonal], fx.clock / fx.lap
    for _, point in ipairs(fx.points) do
      local x, y = PathPoint(path, (lap + point.at) % 1)
      point:SetPoint("CENTER", fx.anchor, "CENTER", x * fx.w, y * fx.h)
    end
  end

  -- One OnUpdate moves the points of every lit cell; it is shown only while some are lit. A hidden or fully
  -- faded cell is skipped: only what can be seen moves.
  local running, driver = {}, nil
  -- A cell can be a game button (the resource glow), and this OnUpdate runs with no pcall: a secret visibility is
  -- not tested (H29) and counts as seen, as a secret alpha does (H49).
  local function Seen(frame)
    local visible = frame:IsVisible()
    if ns.AnySecret(visible) then return true end
    if not visible then return false end
    local alpha = frame:GetEffectiveAlpha()
    return (issecretvalue and issecretvalue(alpha)) or alpha > 0
  end
  local function MovePoints(_, elapsed)
    for fx in pairs(running) do
      fx.clock = (fx.clock + elapsed) % fx.lap
      if Seen(fx.frame) then PlacePoints(fx) end
    end
  end
  local function Track(fx, on)
    running[fx] = on or nil
    if on and not driver then
      driver = CreateFrame("Frame")
      driver:SetScript("OnUpdate", MovePoints)
    end
    if driver then driver:SetShown(next(running) ~= nil) end
  end

  -- points: the textures to run round the rim, one lap in lap seconds.
  local function RunPoints(fx, points, lap)
    fx.points, fx.lap, fx.clock = points, lap, 0
    PlacePoints(fx)
    for _, point in ipairs(points) do point:Show() end
    Track(fx, true)
  end

  local function Point(fx, at)
    local point = fx.frame:CreateTexture(nil, "OVERLAY", nil, 3)
    point:SetTexture(SPARK_FILE)
    point:SetTexCoord(unpack(SPARK_COORDS))
    point:SetBlendMode("ADD")
    point:Hide()
    point.at = at
    return point
  end

  -- A ring layer over the cell, rim and all: the burst, then the pulse. The first layer's burst also sets the
  -- comets going, as the retail marching light follows the burst.
  local function RimLayer(fx, first)
    local rim = fx.frame:CreateTexture(nil, "OVERLAY", nil, 2)
    rim:SetBlendMode("ADD")
    rim:SetPoint("CENTER", fx.anchor, "CENTER")
    rim:SetAlpha(PULSE_HIGH)
    rim:Hide()
    rim.burst = rim:CreateAnimationGroup()
    local shrink = rim.burst:CreateAnimation("Scale")
    shrink:SetScaleFrom(BURST_SCALE, BURST_SCALE)
    shrink:SetScaleTo(1, 1)
    shrink:SetDuration(BURST_TIME)
    shrink:SetSmoothing("OUT")
    local fade = rim.burst:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(PULSE_HIGH)
    fade:SetDuration(BURST_TIME)
    rim.pulse = rim:CreateAnimationGroup()
    rim.pulse:SetLooping("BOUNCE")
    local breathe = rim.pulse:CreateAnimation("Alpha")
    breathe:SetFromAlpha(PULSE_HIGH)
    breathe:SetToAlpha(PULSE_LOW)
    breathe:SetDuration(PULSE_TIME)
    breathe:SetSmoothing("IN_OUT")
    rim.burst:SetScript("OnFinished", function()
      if fx.style ~= "retail" then return end
      rim.pulse:Play()
      if first then RunPoints(fx, fx.comets, COMET_LAP) end
    end)
    return rim
  end

  local function BuildRetail(fx)
    fx.rims = {}
    for i = 1, RIM_LAYERS do fx.rims[i] = RimLayer(fx, i == 1) end
    fx.comets = {}
    for head = 0, 1 do
      for step = 0, COMET_TAIL do
        local point = Point(fx, head / 2 - step * COMET_LAG)
        point.part = COMET_SHRINK ^ step
        point:SetVertexColor(1, 0.9, 0.6, COMET_FADE ^ step)
        fx.comets[#fx.comets + 1] = point
      end
    end
  end

  local function BuildSparks(fx)
    fx.cellMask = fx.frame:CreateMaskTexture()
    fx.cellMask:SetPoint("CENTER", fx.anchor, "CENTER")
    fx.light = ns.Tex(fx.frame, fx.lightLayer, "hex_glow", 1, 1, 1, 0.82, 0.25, 1, "ADD")
    fx.light:ClearAllPoints()
    fx.light:SetPoint("CENTER", fx.anchor, "CENTER")
    fx.light:AddMaskTexture(fx.cellMask)
    fx.light:Hide()
    fx.lightAnim = ns.AddPulse(fx.light)
    fx.sparks = {}
    for i = 1, SPARK_COUNT do fx.sparks[i] = Point(fx, (i - 1) / SPARK_COUNT) end
  end

  -- Sizes and shape of whatever parts are made.
  local function Place(fx)
    local w, h = fx.w, fx.h
    local size = math.min(w, h) * SPARK_SCALE
    if fx.rims then
      local rims = RIMS[fx.octagonal]
      for i, rim in ipairs(fx.rims) do
        local layer = rims[i + 1]
        rim.used = layer ~= nil
        if layer then
          rim:SetTexture(ns.MEDIA .. rims[1])
          rim:SetSize(w * layer[1], h * layer[1])
          rim:SetVertexColor(1, 0.82, 0.25, layer[2])
        end
      end
      for _, point in ipairs(fx.comets) do point:SetSize(size * point.part, size * point.part) end
    end
    if fx.cellMask then
      local art = ART[fx.octagonal]
      fx.cellMask:SetTexture(ns.MEDIA .. art.mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
      fx.cellMask:SetSize(w, h)
      fx.light:SetTexture(ns.MEDIA .. art.glow)
      fx.light:SetSize(w * art.light, h * art.light)
      for _, spark in ipairs(fx.sparks) do spark:SetSize(size, size) end
    end
  end

  local function Stop(fx)
    local style = fx.style
    fx.style = nil
    if style == "retail" then
      for _, rim in ipairs(fx.rims) do
        rim.burst:Stop()
        rim.pulse:Stop()
        rim:Hide()
      end
    elseif style == "sparks" then
      fx.lightAnim:Stop()
      fx.light:Hide()
    end
    if fx.points then
      Track(fx, false)
      for _, point in ipairs(fx.points) do point:Hide() end
      fx.points = nil
    end
  end

  -- frame owns the textures, anchor is the cell's outline; lightLayer: the draw layer of the light inside.
  function Glow.New(frame, anchor, lightLayer)
    return { frame = frame, anchor = anchor, lightLayer = lightLayer, w = 0, h = 0, octagonal = false }
  end

  -- A lit retail glow starts again in the new size or shape: the octagon's ring has more layers than the hex's.
  function Glow.Fit(fx, w, h, octagonal)
    octagonal = octagonal and true or false
    if fx.w == w and fx.h == h and fx.octagonal == octagonal then return end
    local restart = fx.style == "retail" and fx.style
    if restart then Stop(fx) end
    fx.w, fx.h, fx.octagonal = w, h, octagonal
    Place(fx)
    if restart then Glow.Show(fx, restart) end
  end

  -- style: "retail" or "sparks" to light it, nil to put it out. The same style again changes nothing, so a lit
  -- glow keeps running through the regular redraws.
  function Glow.Show(fx, style)
    if fx.style == style then return end
    Stop(fx)
    fx.style = style
    if style == "retail" then
      if not fx.rims then
        BuildRetail(fx)
        Place(fx)
      end
      for _, rim in ipairs(fx.rims) do
        if rim.used then
          rim:Show()
          rim.burst:Play()
        end
      end
    elseif style == "sparks" then
      if not fx.sparks then
        BuildSparks(fx)
        Place(fx)
      end
      fx.light:Show()
      fx.lightAnim:Play()
      RunPoints(fx, fx.sparks, SPARK_LAP)
    end
  end

  -- A HexHUD cell's animated glow, over its icon and rim, under its glyph badge.
  function Glow.Cell(h)
    if not h.fx then
      h.fx = Glow.New(h.over, h, "ARTWORK")
      Glow.Fit(h.fx, h.size, h.size, h.octagonal)
    end
    return h.fx
  end

  -- The rule glow on a game button in the chosen look. glow = { list = the simple look's textures, on, fx }.
  function Glow.ShowNative(button, glow, on)
    glow.on = on
    local style = on and ns.GetGlowStyle() or nil
    local w, h
    if style and style ~= "simple" then
      w, h = button.SquareMask:GetSize()
      if (issecretvalue and (issecretvalue(w) or issecretvalue(h))) or not (w and h and w > 0 and h > 0) then
        style = "simple" -- no size to draw the animation at
      end
    end
    ShowResourceGlow(glow.list, style == "simple")
    local animated = style ~= "simple" and style or nil
    if animated then
      glow.fx = glow.fx or Glow.New(button, button.SquareMask, "OVERLAY")
      Glow.Fit(glow.fx, w, h, false)
    end
    if glow.fx then Glow.Show(glow.fx, animated) end
  end
end

function ns.UpdateGamepadResourceGlow()
  local pu = PageUnit()
  local bar = not ns.EnginePanelVisible and pu and pu.activeBar
  local enabled = GetActionInfo and next(ns.db.resourceGlow)
  for _, info in ipairs(SLOTS) do
    local button = GameButton(bar, info)
    local ok, glow = false, false
    -- a secret visibility of the game's button is not tested (H29): it counts as visible, a glow on a hidden
    -- button is not seen (H49)
    local visible = enabled and nativeSkin[button] and button:IsVisible()
    if ns.AnySecret(visible) or visible then
      ok, glow = pcall(HasResourceGlow, ButtonSlot(button))
    end
    local previous = resourceGlows[info]
    if previous and (previous.button ~= button or not (ok and glow)) then
      Glow.ShowNative(previous.button, previous.glow, false)
    end
    if ok and glow then
      local skin = nativeSkin[button]
      local lit = skin.glow
      -- A texture is a region, not a protected frame: it can be created and anchored in combat too,
      -- when the resource is gathered.
      if not lit then
        local mask = button:CreateMaskTexture()
        mask:SetTexture(ns.MEDIA .. "hex", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(button.SquareMask)
        local texture = ResourceGlow(button, "OVERLAY", mask)
        local width, height = button.SquareMask:GetSize()
        local x, y = 0, 0
        if not (issecretvalue and (issecretvalue(width) or issecretvalue(height))) and width and height then
          x, y = width * (RESOURCE_GLOW_SCALE - 1) / 2, height * (RESOURCE_GLOW_SCALE - 1) / 2
        end
        for _, t in ipairs(texture) do
          t:ClearAllPoints()
          t:SetPoint("TOPLEFT", button.SquareMask, "TOPLEFT", -x, y)
          t:SetPoint("BOTTOMRIGHT", button.SquareMask, "BOTTOMRIGHT", x, -y)
        end
        lit = { list = texture }
        skin.glow = lit
      end
      Glow.ShowNative(button, lit, true)
      if not previous or previous.button ~= button then resourceGlows[info] = { button = button, glow = lit } end
    end
  end
end

-- ---------- controller glyphs ----------

function ns.GlyphSet()
  local g = ns.db.glyphs
  if g == "ps" or g == "xbox" then return g end
  local ok, style = pcall(function()
    local state = C_GamePad.GetDeviceMappedState(C_GamePad.GetActiveDeviceID())
    return state and state.labelStyle
  end)
  if ok and type(style) == "string" and style:lower():find("shape") then return "ps" end
  return "xbox"
end

-- ---------- appearance ----------

local function PlaceGlyphBadge(h)
  local badge = h.badge
  -- Keep matrix badges clear of the lower rim, including the thicker aura outline.
  local drop = h.octagonal and 0.24 or 0.31
  badge:ClearAllPoints()
  -- Anchor offsets are in the badge's own scaled units.
  badge:SetPoint("CENTER", h, "CENTER", 0, -h.size * drop / badge:GetScale())
end

local function SetGlyph(h)
  local s, badge = h.info, h.badge
  if s.noBadge then -- the small LB+LT / RB+RT hexes: no glyph
    badge:SetAlpha(0)
    return
  end
  local r, g, bl = 0.87, 0.9, 0.96
  badge.text:Hide()
  badge.tex:Hide()
  badge.tex:SetRotation(0)
  if s.arrow then
    badge.tex:SetTexture(ns.MEDIA .. "glyph_arrow")
    badge.tex:SetRotation(math.rad(s.arrow))
    badge.tex:Show()
  else
    local f = FACE[ns.GlyphSet()][s.face]
    r, g, bl = f[1], f[2], f[3]
    if f.tex then
      badge.tex:SetTexture(ns.MEDIA .. f.tex)
      badge.tex:Show()
    else
      badge.text:SetText(f.text)
      badge.text:Show()
    end
  end
  local style = ns.db.glyphStyle
  if style == "mono" then r, g, bl = 0.78, 0.8, 0.86 end
  badge.tex:SetVertexColor(r, g, bl)
  badge.text:SetTextColor(r, g, bl)
  badge.ring:SetVertexColor(r, g, bl, style == "mono" and 0.5 or 0.9)
  local scale = style == "small" and 0.75 or 1
  badge:SetScale(scale)
  PlaceGlyphBadge(h)
  badge:SetAlpha(style == "off" and 0 or 1)
end

-- The cooldown the way the game's own action buttons work it out (ActionButton_UpdateCooldown): the action's
-- cooldown while it is active, otherwise a recharging charge. Values go straight into the cooldown widget.
-- Only if that fails (a value the client keeps secret) the duration object is tried.
-- cooldown / charge info tables as the API gives them; older tables have no isActive: then a duration counts
local function Active(t, duration)
  if not t then return false end
  if t.isActive ~= nil then return t.isActive end
  return (t[duration] or 0) > 0
end

local function ApplyCooldownInfo(cd, info, charges)
  if Active(info, "duration") then
    cd:SetCooldown(info.startTime, info.duration, info.modRate)
  elseif Active(charges, "cooldownDuration") then
    cd:SetCooldown(charges.cooldownStartTime, charges.cooldownDuration, charges.chargeModRate)
  else
    cd:Clear()
  end
end

-- The bodies of the pcalls in a cell's redraw, made once: redrawing the 8 or 32 cells on every action event then
-- makes no new closures (H11). Each does what its closure did, and its pcall catches the same errors.
local Try = { oldCooldown = {} }

-- The action's cooldown from the action API. The old global API's values go into one reused table.
function Try.ActionCooldown(cd, slot)
  local info = CAB.GetActionCooldown and CAB.GetActionCooldown(slot)
  if not info and _G.GetActionCooldown then
    local start, duration, _, modRate = _G.GetActionCooldown(slot)
    info = Try.oldCooldown
    info.startTime, info.duration, info.modRate = start, duration, modRate
  end
  ApplyCooldownInfo(cd, info, CAB.GetActionCharges and CAB.GetActionCharges(slot))
end

local function UpdateCooldown(h, slot)
  local cd = h.cooldown
  if pcall(Try.ActionCooldown, cd, slot) then return end
  if CAB.GetActionCooldownDuration and cd.SetCooldownFromDurationObject then
    local okDur, dur = pcall(CAB.GetActionCooldownDuration, slot)
    if okDur and dur and pcall(cd.SetCooldownFromDurationObject, cd, dur) then return end
  end
  cd:Clear()
end

local function LacksSpellPower(spellID)
  if not GetSpellPowerCost or not spellID then return false end
  local costs = GetSpellPowerCost(spellID)
  if not costs then return false end
  for _, cost in ipairs(costs) do
    local powerType, required = cost.type, cost.cost
    if powerType and powerType >= 0 and required and required > 0
      and (not cost.requiredAuraID or cost.requiredAuraID == 0 or cost.hasRequiredAura) then
      -- Variable-cost spells only need their minimum to be cast.
      if cost.minCost and cost.minCost > 0 then
        required = math.min(required, cost.minCost)
      end
      local have = UnitPower("player", powerType)
      -- the game may keep these secret from addons: a test on one is an error, so the hex stays as it is
      if issecretvalue and (issecretvalue(have) or issecretvalue(required)) then return false end
      if have < required then return true end
    end
  end
  return false
end

-- Usable / out of mana / out of range: the game already works this out for its own button and tints that
-- button's icon, so the hex copies exactly that (tint and grey). Only a hex with no game button behind it
-- (an engine slot) asks the action API itself, the way the game's buttons do.
function Try.CopyTint(icon, source)
  local r, g, b = source:GetVertexColor()
  icon:SetVertexColor(r, g, b)
  icon:SetDesaturated(source.IsDesaturated and source:IsDesaturated() or false)
end

-- r, g, b, grey of an action: out of range, out of mana, not usable, else as it is
function Try.ActionTint(slot)
  local usable, noMana = IsUsableAction(slot)
  local inRange = IsActionInRange(slot, "target")
  if inRange == false or inRange == 0 then return 0.8, 0.3, 0.3, false end
  if noMana then return 0.5, 0.5, 1, false end
  if not usable then return 0.4, 0.4, 0.4, true end
  return 1, 1, 1, false
end

function Try.ShowActive(active, slot)
  active:SetShown(IsCurrentAction(slot) or IsAutoRepeatAction(slot))
end

-- ---------- the attack flash (H61) ----------
-- As the game's action buttons (ActionBarActionButtonMixin:UpdateFlash and OnUpdate): while auto attack or an
-- auto-repeat spell (Shoot, a wand) is on, its cell's red flash turns on and off every ATTACK_BUTTON_FLASH_TIME
-- (0.4 s), shown at once. One driver for all cells, running only while one flashes (H11).
local FLASH_TIME = ATTACK_BUTTON_FLASH_TIME or 0.4
local FLASH_ATLAS = "UI-HUD-ActionBar-IconFrame-Flash" -- Blizzard_ActionBar/Mainline/ActionButtonTemplate.xml
local attackFlash = { cells = {}, count = 0, on = true, left = 0 }
attackFlash.driver = CreateFrame("Frame")
attackFlash.driver:Hide()
attackFlash.driver:SetScript("OnUpdate", function(_, elapsed)
  local left = attackFlash.left - elapsed
  if left <= 0 then
    local over = -left
    if over >= FLASH_TIME then over = 0 end
    left = FLASH_TIME - over
    attackFlash.on = not attackFlash.on
    for h in pairs(attackFlash.cells) do h.attack:SetShown(attackFlash.on) end
  end
  attackFlash.left = left
end)

local function SetAttackFlash(h, on)
  on = on and true or nil
  local cells = attackFlash.cells
  if cells[h] == on then return end
  cells[h] = on
  if on then
    if attackFlash.count == 0 then
      attackFlash.on, attackFlash.left = true, FLASH_TIME
      attackFlash.driver:Show()
    end
    attackFlash.count = attackFlash.count + 1
    h.attack:SetShown(attackFlash.on)
  else
    attackFlash.count = attackFlash.count - 1
    h.attack:Hide()
    if attackFlash.count <= 0 then
      attackFlash.count = 0
      attackFlash.driver:Hide()
    end
  end
end

function Try.Attacking(slot)
  return (IsAttackAction(slot) and IsCurrentAction(slot)) or IsAutoRepeatAction(slot) or false
end

local function UpdateUsable(h, slot)
  local icon = h.icon
  local source = h.btn and (h.btn.icon or h.btn.Icon)
  local copied = source and ns.ShownNotSecret(source) and pcall(Try.CopyTint, icon, source)
  if not copied then
    local ok, r, g, b, grey = pcall(Try.ActionTint, slot)
    if not ok then r, g, b, grey = 1, 1, 1, false end
    icon:SetVertexColor(r, g, b)
    icon:SetDesaturated(grey)
  end
  if not pcall(Try.ShowActive, h.active, slot) then
    h.active:Hide()
  end
end

-- The attack flash of a cell: a copied game button flashes as that button does (the game flashes its interact
-- key, X, for auto attack and a hunter's auto shot itself, with its checked look: GamepadMainActionBarFrameMixin:
-- RefreshAttackFlash; the hostile targeting bar its ranged key), an action slot by its own state. A secret answer is
-- not tested (H29): no flash that pass.
local function UpdateAttackFlash(h, slot, btn)
  local on = btn ~= nil and btn.flashing == 1
  if on then
    h.active:Show()
  elseif slot then
    local ok, attacking = pcall(Try.Attacking, slot)
    on = ok and not ns.AnySecret(attacking) and attacking
  end
  SetAttackFlash(h, on)
end

-- In the simple look the game's proc is the halo around the cell and the resource rule the fill inside it; the
-- animated looks draw one glow for either (owner's decision). The state is kept for a change of look.
local function SetProc(h, on, resource)
  h.glowProc, h.glowResource = on, resource
  local style = ns.GetGlowStyle()
  local simple = style == "simple"
  ShowResourceGlow(h.resGlow, simple and resource)
  if simple and on then
    h.proc:Show()
    if not h.procAnim:IsPlaying() then h.procAnim:Play() end
  else
    h.procAnim:Stop()
    h.proc:Hide()
  end
  local animated = not simple and (on or resource) and style or nil
  if animated or h.fx then Glow.Show(Glow.Cell(h), animated) end
end

-- A look chosen in the settings applies at once, also to the glows that are lit now.
function ns.ApplyGlowStyle()
  local function Restyle(buttons)
    for _, h in ipairs(buttons) do SetProc(h, h.glowProc, h.glowResource) end
  end
  Restyle(hexes)
  Restyle(classHexes)
  for _, row in pairs(fullRows) do Restyle(row) end
  for button, skin in pairs(nativeSkin) do
    if skin.glow then Glow.ShowNative(button, skin.glow, skin.glow.on) end
  end
end

-- The game's proc glow is the halo around the cell; the settings' resource rules glow inside it.
function Try.Proc(slot)
  local kind, id = GetActionInfo(slot)
  return kind == "spell" and id and IsSpellOverlayed and IsSpellOverlayed(id) and true or false
end

-- the rule is read after the proc: its error (a secret UnitPower) leaves the proc as read, as the one pcall did
local function UpdateProc(h, slot)
  local okProc, proc = pcall(Try.Proc, slot)
  local okRule, resource = false, false
  if okProc then okRule, resource = pcall(HasResourceGlow, slot) end
  SetProc(h, okProc and proc or false, okRule and resource or false)
end

local function CopyTexture(dst, src)
  local atlas = src.GetAtlas and src:GetAtlas()
  if atlas then
    dst:SetAtlas(atlas, false)
    dst:SetTexCoord(0, 1, 0, 1)
  else
    dst:SetTexture(src:GetTexture())
    dst:SetTexCoord(src:GetTexCoord())
  end
end

local function ClearHex(h)
  h.icon:Hide()
  h.cooldown:Clear()
  h.count:SetText("")
  h.active:Hide()
  SetAttackFlash(h, false)
  SetProc(h, false)
end

function Try.ActionCount(count, slot)
  count:SetText(GetActionDisplayCount(slot) or "")
end

-- An action slot of the game's pageable bars: everything from the action API.
local function ShowSlot(h, slot)
  local occupied = (HasAction or GetActionInfo)(slot)
  if not (issecretvalue and issecretvalue(occupied)) and (not occupied or occupied == 0) then
    ClearHex(h)
    return
  end
  local texture = GetActionTexture(slot)
  if not (issecretvalue and issecretvalue(texture)) and not texture then
    ClearHex(h)
    return
  end
  h.icon:SetTexture(texture)
  h.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  h.icon:Show()
  h.count:SetText("")
  pcall(Try.ActionCount, h.count, slot)
  UpdateCooldown(h, slot)
  UpdateUsable(h, slot)
  UpdateAttackFlash(h, slot)
  UpdateProc(h, slot)
  return true
end

-- the game's button shows the icon of the action in its slot
function Try.SlotShowsIcon(slot, src)
  local occupied = slot and (HasAction or GetActionInfo)(slot)
  local texture = occupied and occupied ~= 0 and GetActionTexture(slot)
  return texture and texture == src:GetTexture()
end

function Try.ButtonLacksPower(btn)
  return LacksSpellPower(btn.spellID or (btn.GetAttribute and btn:GetAttribute("spell")))
end

-- a copied button's cooldown by its spell, else read off the game's cooldown widget
function Try.CopyCooldown(cd, btn, spellID)
  if spellID and C_Spell and C_Spell.GetSpellCooldown then
    ApplyCooldownInfo(cd, C_Spell.GetSpellCooldown(spellID),
      C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(spellID))
    return
  end
  local start, duration = btn.cooldown:GetCooldownTimes()
  if start and duration and duration > 0 then
    cd:SetCooldown(start / 1000, duration / 1000)
  else
    cd:Clear()
  end
end

-- Anything else (targeting, possess and stance bars, special icons): copy what the game's button draws.
local function ShowCopy(h, btn, special, slot)
  h.count:SetText("")
  h.active:Hide()
  SetProc(h, false)
  local src = special or btn.icon or btn.Icon
  if not (src and ns.ShownNotSecret(src) and (src:GetTexture() or (src.GetAtlas and src:GetAtlas()))) then
    ClearHex(h)
    return
  end
  CopyTexture(h.icon, src)
  h.icon:SetVertexColor(1, 1, 1)
  -- a secret alpha of the game's button cannot be compared (H29): then only the icon's own desaturation counts. A
  -- secret desaturation is not tested either: SetDesaturated takes it as it is (H50)
  local alpha = btn:GetAlpha()
  local grey = src.IsDesaturated and src:IsDesaturated()
  if ns.AnySecret(grey) then
    h.icon:SetDesaturated(grey)
  else
    h.icon:SetDesaturated(grey or (not ns.AnySecret(alpha) and alpha < 0.9))
  end
  h.icon:Show()
  local slotShown
  if not special then
    local matchesOK, matches = pcall(Try.SlotShowsIcon, slot, src)
    if matchesOK and matches then
      slotShown = slot
      UpdateUsable(h, slot)
    else
      local costOK, lacksPower = pcall(Try.ButtonLacksPower, btn)
      if costOK and lacksPower then
        h.icon:SetVertexColor(0.55, 0.55, 0.55)
        h.icon:SetDesaturated(true)
      end
    end
  end
  -- set once per redraw: special cells are redrawn every pass, and a flash turned off and on restarts its beat
  UpdateAttackFlash(h, slotShown, btn)
  -- the cooldown, worked out as the game's button does it: by its spell (stance, possess and flyout buttons
  -- carry a spellID), else by its action slot; only failing both, read off the game's cooldown widget
  local spellID = btn.spellID
  if not spellID and slot then
    UpdateCooldown(h, slot)
    return
  end
  if not pcall(Try.CopyCooldown, h.cooldown, btn, spellID) then h.cooldown:Clear() end
end

-- What hex h should show for the game's button btn on bar (layer = BarLayer). Full redraw.
local function UpdateHex(h)
  if h.eslot then -- a slot of HexHUD's button engine (Engine.lua)
    h.actionSlot = nil
    if ShowSlot(h, h.eslot) then h.actionSlot = h.eslot end
    return
  end
  if h.sbtn then -- an engine key set to one of the game's standard actions: that game button's look
    h.actionSlot = nil
    local icon = h.sbtn.SpecialActionIcon
    ShowCopy(h, h.sbtn, icon and ns.ShownNotSecret(icon) and icon or nil)
    return
  end
  local btn, layer, bar = h.btn, h.layer, h.bar
  h.actionSlot = nil
  if not btn then
    ClearHex(h)
  else
    local special = btn.SpecialActionIcon
    special = special and ns.ShownNotSecret(special) and special or nil
    local slot = ButtonSlot(btn)
    if layer == 1 and h.info.face then
      ShowCopy(h, btn, special)
    elseif type(layer) == "number" then
      -- Regular layers display only assigned actions. Their template can retain other textures.
      if not slot then
        ClearHex(h)
      elseif ShowSlot(h, slot) then
        h.actionSlot = slot
      end
    elseif special then
      ShowCopy(h, btn, special)
    elseif bar.supportsActionButtonPaging and slot then
      if ShowSlot(h, slot) then h.actionSlot = slot end
    else
      ShowCopy(h, btn, nil, slot)
    end
  end
end

local function UpdateAll()
  if not ns.EnginePanelVisible then return end
  if ns.EngineFullPanelVisible then
    for _, row in pairs(fullRows) do
      for _, h in ipairs(row) do UpdateHex(h) end
    end
  else
    for _, h in ipairs(hexes) do UpdateHex(h) end
  end
end

function ns.ApplyGamepadBorderColor()
  local _, color = ns.GetGamepadBorderColor()
  local function Tint(buttons)
    for _, h in ipairs(buttons) do h.border:SetVertexColor(unpack(color)) end
  end
  Tint(hexes)
  Tint(classHexes)
  for _, row in pairs(fullRows) do Tint(row) end
  for _, skin in pairs(nativeSkin) do skin.rim:SetVertexColor(unpack(color)) end
end

-- ---------- building ----------

local function CreateHex(name, info, size, parent)
  -- Engine.lua owns the secure click target for each action hex.
  local h = CreateFrame("Frame", name, parent)
  h.info, h.size = info, size
  h:SetSize(size, size)
  h:EnableMouse(false)

  h.bg = ns.Tex(h, "BACKGROUND", "hex", size, size, 0.05, 0.06, 0.09, 0.88)
  h.proc = ns.Tex(h, "BACKGROUND", "hex_glow", size * 1.6, size * 1.6, 1, 0.82, 0.25, 1, "ADD")
  h.proc:SetDrawLayer("BACKGROUND", -2)
  h.proc:Hide()
  h.procAnim = ns.AddPulse(h.proc)

  h.icon = h:CreateTexture(nil, "ARTWORK")
  h.icon:SetSize(size - 5, size - 5)
  h.icon:SetPoint("CENTER")
  h.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  h.SquareMask = ns.Mask(h, "hex", h.icon)
  h.icon:Hide()

  h.cooldown = CreateFrame("Cooldown", "$parentCooldown", h, "CooldownFrameTemplate")
  h.cooldown:SetAllPoints(h.icon)
  h.cooldown:EnableMouse(false)
  h.cooldown:SetDrawSwipe(true)
  h.cooldown:SetSwipeTexture(ns.MEDIA .. "hex")
  h.cooldown:SetSwipeColor(0, 0, 0, 0.72)
  h.cooldown:SetDrawEdge(false)
  h.cooldown:SetDrawBling(false)
  -- No countdown numbers (owner's decision): the game draws them far larger than a cell; the swipe shows the time.
  h.cooldown:SetHideCountdownNumbers(true)

  local over = CreateFrame("Frame", nil, h)
  h.over = over
  over:SetAllPoints()
  over:SetFrameLevel(h.cooldown:GetFrameLevel() + 2)
  h.sheen = ns.Tex(over, "ARTWORK", "hex_sheen", size, size, 1, 1, 1, 0.16)
  h.inner = ns.Tex(over, "ARTWORK", "hex_inner", size, size, 1, 1, 1, 0.12)
  h.resMask = over:CreateMaskTexture()
  h.resMask:SetTexture(ns.MEDIA .. "hex", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  h.resMask:SetAllPoints(h)
  h.resGlow = ResourceGlow(over, "ARTWORK", h.resMask)
  for _, t in ipairs(h.resGlow) do t:SetSize(size * RESOURCE_GLOW_SCALE, size * RESOURCE_GLOW_SCALE) end
  h.active = ns.Tex(over, "ARTWORK", ns.HexBorder(size - 6), size - 6, size - 6, 1, 1, 1, 0.9, "ADD")
  h.active:Hide()
  -- the attack flash: the game's own art, as its gamepad buttons stretch it over the whole button, in the cell's
  -- shape (H61); a client without that art gets a red cell
  h.attack = over:CreateTexture(nil, "ARTWORK", nil, -1)
  h.attack:SetAllPoints(h)
  if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(FLASH_ATLAS) then
    h.attack:SetAtlas(FLASH_ATLAS)
  else
    h.attack:SetTexture(ns.MEDIA .. "hex")
    h.attack:SetVertexColor(1, 0.15, 0.15, 0.55)
  end
  h.attack:AddMaskTexture(h.resMask)
  h.attack:Hide()
  h.pushed = ns.Tex(over, "ARTWORK", "hex", size, size, 1, 1, 1, 0.14, "ADD")
  h.hover = ns.Tex(over, "ARTWORK", "hex", size, size, 1, 1, 1, 0.08, "ADD") -- the mouse over it (H59)
  h.hover:Hide()
  h.pushed:Hide()
  local _, color = ns.GetGamepadBorderColor()
  h.border = ns.Tex(over, "OVERLAY", ns.HexBorder(size), size, size, unpack(color))
  h.pressRim = ns.Tex(over, "OVERLAY", ns.HexBorder(size), size, size, 1, 1, 1, 0.65, "ADD")
  h.pressRim:SetDrawLayer("OVERLAY", 1)
  h.pressRim:SetAlpha(0)
  h.flash = ns.AddFlash(h.pressRim)

  h.count = over:CreateFontString(nil, "OVERLAY", size < 40 and "NumberFontNormalSmall" or "NumberFontNormal")
  h.count:SetPoint("TOP", 0, -4)

  -- glyph badge: small hex with the controller button
  local badge = CreateFrame("Frame", nil, over)
  badge:SetSize(18, 18)
  badge:SetPoint("CENTER", h, "CENTER", 0, -size * 0.31)
  badge:SetFrameLevel(over:GetFrameLevel() + 1)
  badge.bg = ns.Tex(badge, "BACKGROUND", "hex", 18, 18, 0.02, 0.03, 0.05, 0.92)
  badge.ring = ns.Tex(badge, "BORDER", ns.HexBorder(18), 18, 18)
  badge.tex = ns.Tex(badge, "ARTWORK", "glyph_arrow", 11, 11)
  badge.text = badge:CreateFontString(nil, "ARTWORK")
  badge.text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  badge.text:SetPoint("CENTER", 0.5, 0)
  h.badge = badge

  SetGlyph(h)
  return h
end

-- Glyphs after a settings change or a controller change.
function ns.ApplyButtons()
  for _, h in ipairs(hexes) do SetGlyph(h) end
  for _, row in pairs(fullRows) do
    for _, h in ipairs(row) do SetGlyph(h) end
  end
  UpdateAll()
end

local function SetFullCellShape(h, octagonal)
  local shape = octagonal and "minimap_8_mask" or "hex"
  local border = octagonal and "action_octagon_border" or ns.HexBorder(h.size)
  local glow = octagonal and "minimap_8_glow" or "hex_glow"
  h.bg:SetTexture(ns.MEDIA .. shape)
  h.SquareMask:SetTexture(ns.MEDIA .. shape, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  h.cooldown:SetSwipeTexture(ns.MEDIA .. shape)
  h.pushed:SetTexture(ns.MEDIA .. shape)
  h.hover:SetTexture(ns.MEDIA .. shape)
  h.border:SetTexture(ns.MEDIA .. border)
  h.active:SetTexture(ns.MEDIA .. border)
  h.proc:SetTexture(ns.MEDIA .. glow)
  for _, t in ipairs(h.resGlow) do t:SetTexture(ns.MEDIA .. glow) end
  h.resMask:SetTexture(ns.MEDIA .. shape, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  if h.fx then Glow.Fit(h.fx, h.size, h.size, octagonal) end
  h.pressRim:SetTexture(ns.MEDIA .. border)
  h.sheen:SetTexture(ns.MEDIA .. (octagonal and "minimap_8_sheen" or "hex_sheen"))
  h.inner:SetShown(not octagonal)
  h.auraOutline = octagonal and "action_octagon_aura" or "hex_border_s"
  h.octagonal = octagonal
  PlaceGlyphBadge(h)
end

local function PlaceSinglePanel()
  local x, y = PanelOffset("single", "single")
  singleFrame:ClearAllPoints()
  singleFrame:SetPoint("CENTER", cluster, "CENTER", x, y)
end

local function CreateButtonGroups(parent)
  local groups = {}
  for _, side in ipairs({ "Left", "Right" }) do
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(1, 1)
    groups[side] = frame
  end
  return groups
end

local function PlaceButtonGroup(frame, id, x, y, layout)
  local dx, dy = PanelOffset(id, layout)
  frame.layoutX, frame.layoutY = x, y
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", frame:GetParent(), "CENTER", x + dx, y + dy)
end

local function PlaceSingleGroups()
  local center = ns.ClusterPos(1, "up")
  PlaceButtonGroup(singleGroups.Left, "single-Left", -center, 0, "single")
  PlaceButtonGroup(singleGroups.Right, "single-Right", center, 0, "single")
end

local function PlaceRow(layer, row)
  local x, y = PanelOffset(layer)
  row.frame:ClearAllPoints()
  row.frame:SetPoint("CENTER", fullFrame, "CENTER", row.x + x, row.y + y)
end

local function PlaceRowLabel(layer, row)
  local x, y = PanelOffset("label-" .. layer)
  row.labelBox:ClearAllPoints()
  row.labelBox:SetPoint(row.labelAnchor, row.frame, "CENTER", x, row.labelY + y)
end

local function PlaceFullRows()
  local matrix = MATRIX_LAYOUTS[panelLayout]
  local compactMatrix = UsesCompactMatrix()
  local stackedSides = matrix == "sides"
  local centerGap = (compactMatrix or stackedSides) and (MATRIX_CELL_STEP - FULL_SIZE) / 2 or MATRIX_CENTER_GAP
  local raised = panelLayout == "raised"
  for i, definition in ipairs(FULL_LAYERS) do
    local layer, _, crossX, crossY = unpack(definition)
    local row = fullRows[layer]
    local stacked = stackedSides and (layer == "L" or layer == "R")
    local x, y = 0, 0
    if matrix == "column" then
      y = (2.5 - i) * MATRIX_CELL_STEP
    elseif matrix == "cross" then
      if layer == "L" or layer == "R" then
        local sideOffset = compactMatrix and MATRIX_CROSS_SIDE_OFFSET or MATRIX_PANEL_STEP / 2
        x = layer == "L" and -sideOffset or sideOffset
      else
        y = (layer == "base" and 1 or -1) * MATRIX_LAYER_STEP
      end
    elseif matrix == "raised" then
      local sideOffset = compactMatrix and COMPACT_MATRIX_PANEL_STEP or MATRIX_PANEL_STEP
      if layer == "L" then x = -sideOffset elseif layer == "R" then x = sideOffset end
      y = (layer == "base" and 0.5 or -0.5) * MATRIX_LAYER_STEP
    elseif stackedSides then
      if stacked then
        x = layer == "L" and -MATRIX_STACKED_SIDE_OFFSET or MATRIX_STACKED_SIDE_OFFSET
      else
        y = (layer == "base" and 0.5 or -0.5) * MATRIX_LAYER_STEP
      end
    elseif raised then
      if layer == "L" then x = -LOWER_PANEL_STEP elseif layer == "R" then x = LOWER_PANEL_STEP end
      y = (layer == "base" and BASE_ROW_OFFSET or -BASE_ROW_OFFSET) * CROSS_PAIR_DISTANCE
    else
      x = crossX * CROSS_PAIR_DISTANCE
      y = crossY * CROSS_PAIR_DISTANCE
    end
    row.x, row.y = x, y
    if stackedSides then
      row.labelAnchor = "CENTER"
      row.labelY = stacked and MATRIX_LAYER_STEP / 2 + 31 or (layer == "base" and 31 or -31)
    elseif compactMatrix and matrix == "raised" then
      row.labelAnchor, row.labelY = "CENTER", layer == "base" and 31 or -31
    elseif compactMatrix then
      row.labelAnchor, row.labelY = "CENTER", (layer == "L" or layer == "R") and 25 or -31
    elseif matrix then
      row.labelAnchor, row.labelY = "CENTER", 0
    elseif layer == "LR" or (raised and layer ~= "base") then
      row.labelAnchor, row.labelY = "TOP", -FULL_SIZE
    else
      row.labelAnchor, row.labelY = "BOTTOM", FULL_SIZE
    end
    PlaceRow(layer, row)
    PlaceRowLabel(layer, row)

    local center = matrix and centerGap + 1.5 * MATRIX_CELL_STEP + FULL_SIZE / 2
      or CROSS_PAIR_X * FULL_SIZE
    local groupX = stacked and 0 or center
    local groupY = stacked and MATRIX_LAYER_STEP / 2 or 0
    PlaceButtonGroup(row.groups.Left, layer .. "-Left", -groupX, groupY)
    PlaceButtonGroup(row.groups.Right, layer .. "-Right", groupX, -groupY)
    for _, group in pairs(row.groups) do
      if group.gripAnchor then
        group.gripAnchor:ClearAllPoints()
        group.gripAnchor:SetPoint("CENTER", stacked and MATRIX_CELL_STEP or 0, matrix and 22 or 40)
      end
    end
    for index, h in ipairs(row) do
      local column = (index - 1) % 4
      if matrix then
        local fromCenter = h.info.side < 0 and 3 - column or column
        x, y = h.info.side * (fromCenter - 1.5) * MATRIX_CELL_STEP, 0
      else
        x, y = DIAMOND_X[column + 1] * FULL_SIZE, DIAMOND_Y[column + 1] * FULL_SIZE
      end
      h:ClearAllPoints()
      h:SetPoint("CENTER", row.groups[h.info.group], "CENTER", x, y)
      SetFullCellShape(h, matrix)
    end
  end
end

function ns.ApplyGamepadPanelLayout()
  -- after combat, a closed settings window, a layout chosen or placed: Follow reads it all again (H11)
  ns.WakeGamepadPanel()
  if not fullFrame or InCombatLockdown() then return end
  local desired = ns.db.gamepadPanelLayout
  local _, saved = ns.SelectedGamepadProfile()
  local custom = placementDraft or saved
  if custom then desired = custom.layout elseif not IsPanelLayout(desired) then desired = "single" end
  local changed = desired ~= panelLayout or custom ~= activePlacement
  if changed then
    panelLayout, activePlacement = desired, custom
    PlaceSinglePanel()
    PlaceSingleGroups()
    if desired ~= "single" then PlaceFullRows() end
  end
  local scaleChanged = ApplyFullRowsScale()
  if (changed or scaleChanged) and PlaceLayers then PlaceLayers() end

  -- Settings can preview the artwork while the live click targets stay put.
  if HexHUDOptions and HexHUDOptions:IsShown() then return end
  local mouse = panelLayout == "single"
  if mouse ~= singlePanelMouse then
    singlePanelMouse = mouse
    ns.EngineChanged()
  end
end

local function CreateFullRows()
  fullFrame = CreateFrame("Frame", nil, cluster)
  fullFrame:SetAllPoints(cluster)
  fullFrame:SetAlpha(0)
  for rowIndex, definition in ipairs(FULL_LAYERS) do
    local frame = CreateFrame("Frame", nil, fullFrame)
    frame:SetSize(1, 1)
    local labelBox = CreateFrame("Frame", nil, frame)
    local row = { frame = frame, groups = CreateButtonGroups(frame), labelBox = labelBox,
      label = labelBox:CreateFontString(nil, "OVERLAY") }
    row.label:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    row.label:SetText(ns.OptionsText and ns.OptionsText(definition[2]) or definition[2])
    labelBox:SetSize(math.max(20, row.label:GetStringWidth() + 4), math.max(12, row.label:GetStringHeight()))
    row.label:SetPoint("CENTER")
    for i, info in ipairs(SLOTS) do
      local h = CreateHex("HexHUDFull" .. rowIndex .. "Button" .. i, info, FULL_SIZE, frame)
      h.badge:SetSize(13, 13)
      h.badge.bg:SetSize(13, 13)
      h.badge.ring:SetSize(13, 13)
      h.badge.tex:SetSize(8, 8)
      h.badge.text:SetFont(STANDARD_TEXT_FONT, 8, "OUTLINE")
      row[i] = h
    end
    fullRows[definition[1]] = row
  end
  PlaceFullRows()
  ns.EngineFullRows = fullRows
end

-- ---------- the LB + LT / RB + RT class buttons ----------
-- The game's two class buttons (pet commands and pet spells for a pet class, a spell flyout for a few others)
-- as two small hexes near the honeycomb. Each is placed on its own: drag it while the HUD is unlocked; the
-- spots are kept per layout (each of the six layouts has room elsewhere). Display only: the game keeps them.

local CLASS_DEFS = {
  { id = "lblt", key = "LeftClassAction", label = "LB + LT", x = -262 },
  { id = "rbrt", key = "RightClassAction", label = "RB + RT", x = 262 },
}
local CLASS_OFFSET_Y = 82 -- saved class-button offsets are relative to a point above the main hexes
local layersFrame
local PlaceElements -- below
local layersUnlocked
local placementEditor
local placementUndo, undoButton
local placementProfileID, profileNameInput, profileNameError
local verticalGuide, horizontalGuide
local placementHandles = {}

local function ClassButtonsEditable()
  return layersUnlocked or (placementEditor and placementEditor:IsShown())
end

-- default spots per layout, in HUD coordinates (the minimap's center when the map is in the middle),
-- snapped from where you placed them: map in the middle, at the map's lower corners (the same spot in all
-- three); map in the corner, in the column of the inner hexes, about 5 units from them (above in "top",
-- where the label sits in between).
local ELEMENT_DEFAULTS = {
  ["center:top"] = { lblt = { -92, -70 }, rbrt = { 92, -70 } },
  ["center:middle"] = { lblt = { -92, -70 }, rbrt = { 92, -70 } },
  ["center:bottom"] = { lblt = { -92, -70 }, rbrt = { 92, -70 } },
  ["corner:top"] = { lblt = { -39, 9 }, rbrt = { 39, 9 } },       -- honeycomb at y -42, inner hexes x +-39
  ["corner:middle"] = { lblt = { -31, -43 }, rbrt = { 31, -43 } }, -- honeycomb at y 0, inner hexes x +-31
  ["corner:bottom"] = { lblt = { -39, 18 }, rbrt = { 39, 18 } },  -- honeycomb at y 61, inner hexes x +-39
}

-- Distance from the center and height relative to the class-button holder.
local FULL_SHORTCUTS = {
  cross = { 102, -139 },
  raised = { 95, -163 },
  matrix = { 193, -138 },
  matrixCross = { 83, -149 },
  matrixRaised = { 84, -133 },
}

local function AlignSavedShortcuts()
  local prior = ns.db.gamepadShortcutsAligned
  if prior == 2 then return end
  for key, spots in pairs(ns.db.classSpots) do
    local layout = type(key) == "string" and key:match(":([^:]+)$")
    if type(spots) == "table" and FULL_SHORTCUTS[layout] then
      local left, right = spots.lblt, spots.rbrt
      if type(left) == "table" and type(right) == "table" and type(left.x) == "number"
        and type(left.y) == "number" and type(right.x) == "number" and type(right.y) == "number"
        and left.x < 0 and right.x > 0 then
        if not prior then
          local x = math.floor((right.x - left.x) / 2 + 0.5)
          local y = math.floor((left.y + right.y) / 2 + 0.5)
          left.x, left.y = -x, y
          right.x, right.y = x, y
        end
        -- Remove only the previous preset pair so the new defaults apply.
        if layout == "matrixCross" and left.x == -83 and right.x == 83 and left.y == -149 and right.y == -149 then
          spots.lblt, spots.rbrt = nil, nil
        end
      end
    end
  end
  ns.db.gamepadShortcutsAligned = 2
end

PlaceLayers = function()
  if not layersFrame or InCombatLockdown() then return end
  local matrix = MATRIX_LAYOUTS[panelLayout]
  local referenceScale = (matrix == "cross" or matrix == "raised" or matrix == "sides")
    and LEGACY_WIDE_MATRIX_SCALE or 1
  -- Keep the old shortcut coordinates in their original units and scale them with the full rows.
  local scale = panelLayout == "single" and 1 or fullFrame:GetScale() / referenceScale
  if layersFrame:GetScale() ~= scale then layersFrame:SetScale(scale) end
  layersFrame:ClearAllPoints()
  layersFrame:SetPoint("CENTER", cluster, "CENTER", 0, CLASS_OFFSET_Y)
  if PlaceElements then PlaceElements() end
end

local function Label(parent, text, r, g, b)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  fs:SetText(text)
  fs:SetTextColor(r or 0.87, g or 0.9, b or 0.96)
  return fs
end

-- the class buttons have no action slot: copy what the game draws on them (the pet portrait, ...)
local function UpdateLayers(pu)
  for _, h in ipairs(classHexes) do
    local btn = pu[h.classKey]
    local alpha = ClassButtonsEditable() and 1 or 0
    if btn and ns.ShownNotSecret(btn) then
      local special = btn.SpecialActionIcon
      ShowCopy(h, btn, special and ns.ShownNotSecret(special) and special or nil)
      alpha = 1
    else
      ClearHex(h)
    end
    if h:GetAlpha() ~= alpha then
      h:SetAlpha(alpha)
    end
    local down = btn and btn.isPressed and true or false
    if down ~= h.down then
      h.down = down
      h.pushed:SetShown(down)
    end
  end
end

-- spots: db.classSpots["corner:middle"][element] = { x, y } (relative to the holder's base)
local elements = {}

local function Spots()
  if activePlacement then return activePlacement.shortcuts end
  local key = PlacementKey()
  if type(ns.db.classSpots[key]) ~= "table" then ns.db.classSpots[key] = {} end
  return ns.db.classSpots[key]
end

local function ElementPos(e)
  local p = Spots()[e.id]
  if type(p) == "table" and p.x and p.y then return p.x, p.y end
  if panelLayout == "matrixCross" and UsesCompactMatrix() then
    local scale = LEGACY_WIDE_MATRIX_SCALE
    local x = 2 * MATRIX_CELL_STEP * scale
    return e.x < 0 and -x or x, -(2 * MATRIX_LAYER_STEP + 3) * scale - CLASS_OFFSET_Y
  end
  if panelLayout == "matrixSides" then
    local x = 4.5 * MATRIX_CELL_STEP * LEGACY_WIDE_MATRIX_SCALE
    return e.x < 0 and -x or x, -CLASS_OFFSET_Y
  end
  local full = FULL_SHORTCUTS[panelLayout]
  if full then return e.x < 0 and -full[1] or full[1], full[2] end
  local preset = ELEMENT_DEFAULTS[ns.LayoutKey()]
  preset = preset and preset[e.id]
  -- The original presets are in HUD coordinates. Preserve their spacing from the main hexes.
  if preset then return preset[1], preset[2] - (L.clusterY + ns.ButtonLift() + CLASS_OFFSET_Y) end
  return e.x, e.y
end

local function PlaceShortcutLabel(e)
  local x, y = PanelOffset("label-" .. e.id)
  local box, frame = e.labelBox, e.frame
  box:ClearAllPoints()
  if panelLayout == "raised" then
    box:SetPoint("BOTTOM", frame, "TOP", x, y - 2)
  else
    box:SetPoint("TOP", frame, "BOTTOM", x, y + 3)
  end
end

local function PlaceElement(e)
  local x, y = ElementPos(e)
  local frame = e.frame
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", layersFrame, "CENTER", x, y)
  PlaceShortcutLabel(e)
end

PlaceElements = function()
  for _, e in ipairs(elements) do PlaceElement(e) end
end

local function ScreenCenter(frame)
  local x, y = frame:GetCenter()
  if not x or not y then return end
  local scale = frame:GetEffectiveScale()
  return x * scale, y * scale
end

local function HidePlacementGuides()
  if not verticalGuide then return end
  verticalGuide:Hide()
  horizontalGuide:Hide()
end

local function SnapPosition(handle, x, y)
  if not placementDraft or IsShiftKeyDown() then
    HidePlacementGuides()
    return x, y
  end
  local scale = UIParent:GetEffectiveScale()
  local snapX, snapY, distX, distY = nil, nil, 7 * scale, 7 * scale
  local function Consider(frame)
    local cx, cy = ScreenCenter(frame)
    if not cx then return end
    local dx, dy = math.abs(cx - x), math.abs(cy - y)
    if dx < distX then snapX, distX = cx, dx end
    if dy < distY then snapY, distY = cy, dy end
  end
  Consider(cluster)
  for _, other in ipairs(placementHandles) do
    if other ~= handle and other:IsVisible() and other.guideTarget:GetParent() ~= handle.guideTarget then
      Consider(other.guideTarget)
    end
  end
  HidePlacementGuides()
  if snapX then
    verticalGuide:ClearAllPoints()
    verticalGuide:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", snapX / scale, 0)
    verticalGuide:SetHeight(UIParent:GetHeight())
    verticalGuide:Show()
  end
  if snapY then
    horizontalGuide:ClearAllPoints()
    horizontalGuide:SetPoint("LEFT", UIParent, "BOTTOMLEFT", 0, snapY / scale)
    horizontalGuide:SetWidth(UIParent:GetWidth())
    horizontalGuide:Show()
  end
  return snapX or x, snapY or y
end

local function CreatePositionHandle(target, coordinateFrame, read, write, guideTarget)
  local handle = CreateFrame("Frame", nil, cluster, "BackdropTemplate")
  handle:SetFrameLevel(root:GetFrameLevel() + 70)
  handle:SetPoint("TOPLEFT", target, "TOPLEFT", -3, 3)
  handle:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 3, -3)
  handle:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  handle:SetBackdropColor(0.35, 0.7, 1, 0.12)
  handle:SetBackdropBorderColor(0.35, 0.7, 1, 0.9)
  handle:EnableMouse(true)
  handle:Hide()
  handle.guideTarget = guideTarget or target
  placementHandles[#placementHandles + 1] = handle
  local drag
  handle:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" or InCombatLockdown() then return end
    local cx, cy = ScreenCenter(handle.guideTarget)
    if not cx then return end
    local mx, my = GetCursorPosition()
    local x, y = read()
    drag = { mx = mx, my = my, cx = cx, cy = cy, x = x, y = y, lastX = x, lastY = y,
      layout = PlacementKey(), draft = placementDraft }
  end)
  local function Stop()
    if not drag then return end
    if placementDraft and drag.draft == placementDraft and (drag.lastX ~= drag.x or drag.lastY ~= drag.y) then
      placementUndo[#placementUndo + 1] = { write = write, x = drag.x, y = drag.y }
      undoButton:Enable()
    end
    drag = nil
    HidePlacementGuides()
  end
  local function Move()
    if not drag then return end
    if InCombatLockdown() or drag.layout ~= PlacementKey() or drag.draft ~= placementDraft then
      Stop()
      return
    end
    local scale = coordinateFrame:GetEffectiveScale()
    local mx, my = GetCursorPosition()
    if not drag.moved and mx == drag.mx and my == drag.my then return end
    drag.moved = true
    local sx, sy = SnapPosition(handle, drag.cx + mx - drag.mx, drag.cy + my - drag.my)
    local x = drag.x + (sx - drag.cx) / scale
    local y = drag.y + (sy - drag.cy) / scale
    if x == drag.lastX and y == drag.lastY then return end
    drag.lastX, drag.lastY = x, y
    write(x, y)
  end
  handle:SetScript("OnUpdate", Move)
  handle:SetScript("OnMouseUp", function(_, button)
    if button ~= "LeftButton" then return end
    Move()
    Stop()
  end)
  handle:SetScript("OnHide", Stop)
  return handle
end

local function CreateGroupGrip(group, y, id, layout)
  local anchor = CreateFrame("Frame", nil, group)
  anchor:SetSize(20, 8)
  anchor:SetPoint("CENTER", 0, y)
  group.gripAnchor = anchor
  local handle = CreatePositionHandle(anchor, group:GetParent(),
    function() return PanelOffset(id, layout) end,
    function(x, offsetY)
      SavePanelOffset(id, x, offsetY)
      PlaceButtonGroup(group, id, group.layoutX, group.layoutY, layout)
    end, group)
  for _, offset in ipairs({ -2, 2 }) do
    local line = handle:CreateTexture(nil, "OVERLAY")
    line:SetColorTexture(0.65, 0.85, 1, 1)
    line:SetSize(12, 1)
    line:SetPoint("CENTER", 0, offset)
  end
  return handle
end

local function CreatePanelHandles()
  local _, top = ns.ClusterPos(1, "up")
  for side, group in pairs(singleGroups) do
    group.grip = CreateGroupGrip(group, top + hexes[2].size / 2 + 7, "single-" .. side, "single")
  end
  for _, definition in ipairs(FULL_LAYERS) do
    local layer = definition[1]
    local row = fullRows[layer]
    for side, group in pairs(row.groups) do
      group.grip = CreateGroupGrip(group, 40, layer .. "-" .. side)
    end
    row.labelHandle = CreatePositionHandle(row.labelBox, row.frame,
      function() return PanelOffset("label-" .. layer) end,
      function(x, y)
        SavePanelOffset("label-" .. layer, x, y)
        PlaceRowLabel(layer, row)
      end)
  end
end

local function AddElement(id, name, frame, x, y)
  local box = CreateFrame("Frame", nil, frame)
  local label = Label(box, name)
  label:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  label:SetPoint("CENTER")
  box:SetSize(label:GetStringWidth() + 2, math.max(10, label:GetStringHeight()))
  local e = { id = id, frame = frame, labelBox = box, x = x, y = y }
  elements[#elements + 1] = e
  frame.element = e
  e.handle = CreatePositionHandle(frame, layersFrame,
    function() return ElementPos(e) end,
    function(newX, newY)
      Spots()[e.id] = { x = newX, y = newY }
      PlaceElement(e)
    end)
  e.labelHandle = CreatePositionHandle(box, frame,
    function() return PanelOffset("label-" .. id) end,
    function(newX, newY)
      SavePanelOffset("label-" .. id, newX, newY)
      PlaceShortcutLabel(e)
    end)
  e.labelHandle:SetFrameLevel(e.handle:GetFrameLevel() + 1)
  PlaceElement(e)
  return e
end

function ns.ApplyGamepadPanelLabels()
  local shown = not ns.db.hideGamepadPanelLabels or (placementEditor and placementEditor:IsShown()) or false
  for _, row in pairs(fullRows) do row.labelBox:SetShown(shown) end
  for _, e in ipairs(elements) do e.labelBox:SetShown(shown) end
end

local function RefreshPlacementHandles()
  ns.ApplyGamepadPanelLabels()
  local enabled = ClassButtonsEditable() and ns.EnginePanelVisible or false
  local editing = placementEditor and placementEditor:IsShown() and ns.EnginePanelVisible or false
  for _, e in ipairs(elements) do
    e.handle:SetShown(enabled)
    e.labelHandle:SetShown(editing)
  end
  for _, group in pairs(singleGroups) do
    group.grip:SetShown(editing and panelLayout == "single")
  end
  for _, row in pairs(fullRows) do
    local show = editing and ns.EngineFullPanelVisible or false
    for _, group in pairs(row.groups) do group.grip:SetShown(show) end
    row.labelHandle:SetShown(show)
  end
end

function ns.SetLayersUnlocked(unlocked)
  layersUnlocked = unlocked
  if placementEditor then RefreshPlacementHandles() end
end

local function CopyPanelOffsets(spots)
  local copy = {}
  if type(spots) == "table" then
    for id, spot in pairs(spots) do
      if type(spot) == "table" and type(spot.x) == "number" and type(spot.y) == "number" then
        copy[id] = { x = spot.x, y = spot.y }
      end
    end
  end
  return copy
end

function ns.BeginPanelPlacement(profileID)
  if not placementEditor or placementDraft or not CustomPanelsEnabled() or InCombatLockdown() then return false end
  local selectedID, selected = ns.SelectedGamepadProfile()
  if profileID and profileID ~= selectedID then return false end
  ns.ApplyGamepadPanelLayout()
  local base = activePlacement and activePlacement.offsets or PresetPanelSpots(panelLayout)
  placementDraft = {
    layout = panelLayout, offsets = CopyPanelOffsets(base), shortcuts = {},
    matrixCompact = UsesCompactMatrix() or nil,
  }
  for _, e in ipairs(elements) do
    local x, y = ElementPos(e)
    placementDraft.shortcuts[e.id] = { x = x, y = y }
  end
  placementUndo = {}
  placementProfileID = profileID
  profileNameInput:SetText(profileID and ns.GamepadProfileName(selected) or NextProfileName())
  profileNameError:SetText("")
  undoButton:Disable()
  ns.ApplyGamepadPanelLayout()
  placementEditor:Show()
  return true
end

function ns.CancelPanelPlacement()
  if placementDraft then placementEditor:Hide() end
end

-- back to the default spots for the current layout
function ns.ResetLayersPos()
  if activePlacement then
    wipe(activePlacement.shortcuts)
  else
    ns.db.classSpots[PlacementKey()] = nil
  end
  PlaceLayers()
end

local function CreateLayers()
  AlignSavedShortcuts()
  layersFrame = CreateFrame("Frame", "HexHUDClassButtons", cluster)
  layersFrame:SetSize(560, 64)
  PlaceLayers()
  for i, def in ipairs(CLASS_DEFS) do
    local h = CreateHex("HexHUDClassButton" .. i, { noBadge = true }, 30, layersFrame)
    h.classKey = def.key
    h:SetAlpha(0)
    AddElement(def.id, def.label, h, def.x, -6)
    classHexes[i] = h
  end
  ns.OnUnitPlacement(PlaceLayers)
  ns.On("PLAYER_REGEN_ENABLED", PlaceLayers)
  local guides = CreateFrame("Frame", nil, UIParent)
  guides:SetAllPoints(UIParent)
  guides:SetFrameStrata("HIGH")
  verticalGuide = guides:CreateTexture(nil, "OVERLAY")
  horizontalGuide = guides:CreateTexture(nil, "OVERLAY")
  verticalGuide:SetColorTexture(0.35, 0.75, 1, 0.72)
  horizontalGuide:SetColorTexture(0.35, 0.75, 1, 0.72)
  verticalGuide:SetWidth(1)
  horizontalGuide:SetHeight(1)
  HidePlacementGuides()

  placementEditor = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  placementEditor:SetSize(438, 166)
  placementEditor:SetPoint("TOP", UIParent, "TOP", 0, -48)
  placementEditor:SetFrameStrata("DIALOG")
  placementEditor:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  placementEditor:SetBackdropColor(0.06, 0.07, 0.10, 0.98)
  placementEditor:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  placementEditor:Hide()
  placementEditor:SetScript("OnShow", RefreshPlacementHandles)
  placementEditor:SetScript("OnHide", function()
    placementDraft, placementUndo, placementProfileID = nil, nil, nil
    profileNameInput:ClearFocus()
    HidePlacementGuides()
    ns.ApplyGamepadPanelLayout()
    RefreshPlacementHandles()
  end)

  local title = Label(placementEditor, ns.OptionsText("PLACEMENT_TITLE"), 1, 0.83, 0.35)
  title:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
  title:SetPoint("TOP", 0, -11)
  Label(placementEditor, ns.OptionsText("PLACEMENT_NAME")):SetPoint("TOPLEFT", 18, -38)
  profileNameInput = CreateFrame("EditBox", nil, placementEditor, "InputBoxTemplate")
  profileNameInput:SetPoint("TOPLEFT", 119, -32)
  profileNameInput:SetSize(293, 24)
  profileNameInput:SetAutoFocus(false)
  profileNameInput:SetMaxLetters(48)
  profileNameInput:SetScript("OnEnterPressed", profileNameInput.ClearFocus)
  profileNameInput:SetScript("OnEscapePressed", profileNameInput.ClearFocus)
  local hint = Label(placementEditor, ns.OptionsText("PLACEMENT_HINT"))
  hint:SetPoint("TOP", 0, -65)
  local details = Label(placementEditor, ns.OptionsText("PLACEMENT_SHIFT_HINT"))
  details:SetPoint("TOP", hint, "BOTTOM", 0, -5)
  profileNameError = Label(placementEditor, "", 1, 0.48, 0.46)
  profileNameError:SetPoint("TOP", 0, -99)
  profileNameError:SetWidth(400)
  profileNameError:SetWordWrap(true)
  profileNameInput:SetScript("OnTextChanged", function() profileNameError:SetText("") end)
  local done = CreateFrame("Button", nil, placementEditor, "UIPanelButtonTemplate")
  done:SetSize(98, 24)
  done:SetPoint("BOTTOM", -150, 9)
  done:SetText(ns.OptionsText("PLACEMENT_SAVE"))
  done:SetScript("OnClick", function()
    if not placementDraft or InCombatLockdown() then return end
    local name = CleanProfileName(profileNameInput:GetText())
    if not name then
      profileNameError:SetText(ns.OptionsText("PLACEMENT_NAME_RULES"))
      return
    end
    if ProfileNameTaken(name, placementProfileID) then
      profileNameError:SetText(ns.OptionsText("PLACEMENT_NAME_TAKEN"))
      return
    end
    local id = placementProfileID or (#ns.db.gamepadCustomProfiles + 1)
    placementDraft.name = name
    ns.db.gamepadCustomProfiles[id] = placementDraft
    ns.db.gamepadCustomProfileID = id
    ns.db.gamepadPanelLayout = "custom"
    placementEditor:Hide()
    ns.ShowGamepadSettings()
  end)
  undoButton = CreateFrame("Button", nil, placementEditor, "UIPanelButtonTemplate")
  undoButton:SetSize(184, 24)
  undoButton:SetPoint("BOTTOM", 0, 9)
  undoButton:SetText(ns.OptionsText("PLACEMENT_UNDO"))
  undoButton:SetScript("OnClick", function()
    if not placementDraft or InCombatLockdown() then return end
    local move = table.remove(placementUndo)
    if move then move.write(move.x, move.y) end
    undoButton:SetEnabled(#placementUndo > 0)
  end)
  local cancel = CreateFrame("Button", nil, placementEditor, "UIPanelButtonTemplate")
  cancel:SetSize(98, 24)
  cancel:SetPoint("BOTTOM", 150, 9)
  cancel:SetText(ns.OptionsText("PLACEMENT_CANCEL"))
  cancel:SetScript("OnClick", function()
    ns.CancelPanelPlacement()
    ns.ShowGamepadSettings()
  end)
  ns.SetLayersUnlocked(not ns.db.locked)
  ns.On("PLAYER_REGEN_DISABLED", ns.CancelPanelPlacement)
  ns.On("PLAYER_ENTERING_WORLD", ns.CancelPanelPlacement)
end

-- ---------- following the game (main honeycomb) ----------

local lastBar, lastView, lastShown
local wait = 0
local hiddenPageUnit, pageAlpha
local lootOpen
-- the game's gamepad bar visible or not, as the last pass of Follow that could read it saw it (H49)
local nativeWasShown

-- Hide the native artwork together (buttons, class prompts and shoulder decorations).
-- The game still owns the frame, page and bindings.
-- A secret alpha cannot be tested (H29) and is never kept: read before one is kept, the page unit is left as it is.
-- Once one is kept, a secret read hides the unit all the same and keeps the kept alpha; giving it back cannot tell
-- then whether the unit is still at HexHUD's 0, and gives the kept alpha back all the same (H48).
local function NativeArtwork(pu)
  if hiddenPageUnit ~= pu then
    if hiddenPageUnit then
      local alpha = hiddenPageUnit:GetAlpha()
      if ns.AnySecret(alpha) or alpha == 0 then hiddenPageUnit:SetAlpha(pageAlpha) end
    end
    hiddenPageUnit, pageAlpha = nil, nil
  end
  if pu then
    local alpha = pu:GetAlpha()
    if ns.AnySecret(alpha) then
      if hiddenPageUnit then pu:SetAlpha(0) end
    elseif alpha > 0 then
      hiddenPageUnit, pageAlpha = pu, alpha
      pu:SetAlpha(0)
    end
  end
end

-- formLayer: the layer the active form replaces (ns.EngineFormLayer); its keys show the form's slots, an empty
-- one stays empty as in the game (owner's decision), and no special keys.
local function RenderEngineRow(buttons, view, topBar, formLayer)
  local form = formLayer ~= nil and view:match("%-(%a+)$") == formLayer
  for i, h in ipairs(buttons) do
    local formSlot = form and ns.EngineFormSlot(i)
    local special = not formSlot and ns.EngineSpecial(view, i) or nil
    local slot = formSlot or ns.EngineSlot(view, i) or 0
    local what = special or (slot > 0 and slot) or "empty"
    if special or what ~= h.what then
      h.btn, h.bar, h.key = nil, nil, nil
      h.eslot = not special and slot > 0 and slot or nil
      h.sbtn = special and topBar and GameButton(topBar, SLOTS[ns.ENGINE_SPECIAL_FACE[special]]) or nil
      UpdateHex(h)
    end
    h.what = what
  end
end

local function SetPressed(h, down)
  if down == h.down then return end
  h.down = down
  h.pushed:SetShown(down)
  if down then h.flash:Stop(); h.flash:Play() end
end

-- ---------- the mouse on a cell (H59) ----------
-- Each cell on screen has a secure button of HexHUD's over it (Engine.lua: click, drag out, drop in, as the game's
-- gamepad buttons). These post-hooks on it, insecure, only draw on HexHUD's own cell: the tooltip of what the cell
-- does, the hover highlight and the pressed look, which Follow keeps with the controller's.
local function CellTip(self)
  if GameTooltip:IsForbidden() then return end
  if GetCVar("UberTooltips") == "1" then
    GameTooltip_SetDefaultAnchor(GameTooltip, self)
  else
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  end
  local slot = self:GetAttribute("dragslot")
  if slot and GameTooltip:SetAction(slot) then
    self.UpdateTooltip = CellTip
    return
  end
  self.UpdateTooltip = nil
  local label = ns.ENGINE_SPECIAL_LABEL and ns.ENGINE_SPECIAL_LABEL[self:GetAttribute("special")]
  if label then
    GameTooltip:SetText(ns.OptionsText(label))
    GameTooltip:Show()
  else
    GameTooltip:Hide()
  end
end

local function CellEnter(self)
  self.cell.hover:Show()
  CellTip(self)
end

local function CellLeave(self)
  self.cell.hover:Hide()
  self.UpdateTooltip = nil
  if not GameTooltip:IsForbidden() and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

local function CellMouseDown(self)
  self.cell.mouseDown = true
  SetPressed(self.cell, true)
end

local function CellMouseUp(self)
  self.cell.mouseDown = nil
  SetPressed(self.cell, false)
end

function ns.CellMouse(button, cell)
  button.cell = cell
  button:HookScript("OnEnter", CellEnter)
  button:HookScript("OnLeave", CellLeave)
  button:HookScript("OnMouseDown", CellMouseDown)
  button:HookScript("OnMouseUp", CellMouseUp)
  button:HookScript("OnDragStart", CellMouseUp) -- a drag takes the press: no mouse-up comes
end

local function ControllerDown(i)
  local ok, down = pcall(IsKeyDown, ns.ENGINE_KEYS[i])
  return ok and not (issecretvalue and issecretvalue(down)) and down == true
end

-- UpdateAll draws only the cells on screen: hidden ones forget what they show and are redrawn when shown again.
local function ForgetHexes(buttons)
  for _, h in ipairs(buttons) do
    h.what, h.key, h.bar = nil, nil, nil
    h.eslot, h.sbtn, h.btn = nil, nil, nil
  end
end

-- Cells going out of sight put their glow out, so no animation runs unseen; the redraw lights it again.
local function DimHexes(buttons)
  for _, h in ipairs(buttons) do
    SetProc(h, false)
    SetAttackFlash(h, false)
  end
end

-- A row of cells copying what one of the game's bars draws (LB/RB's targeting bars, possess, ...).
local function CopyBarRow(buttons, bar, layer)
  for _, h in ipairs(buttons) do
    if h.what then h.what, h.eslot, h.sbtn, h.btn = nil, nil, nil, nil end -- back from the engine: redraw
    local btn = GameButton(bar, h.info)
    local special = btn and btn.SpecialActionIcon
    local slot = btn and ButtonSlot(btn)
    local key = (special and ns.ShownNotSecret(special)) and "special" or slot
    if btn ~= h.btn or key ~= h.key or bar ~= h.bar then
      h.btn, h.bar, h.layer, h.key = btn, bar, layer, key
      UpdateHex(h)
    elseif (layer == 1 and h.info.face) or key == "special" or not slot or not bar.supportsActionButtonPaging then
      UpdateHex(h) -- copied icons change without events (interact target, party portraits, ...)
    end
  end
end

-- copyBar: the game's targeting bar while LB/RB is held; the base row shows it, the other rows stay.
local function ShowFullRows(view, topBar, activeLayer, formLayer, copyBar, copyLayer)
  local set = view:match("^(%a+)%-")
  for layer, row in pairs(fullRows) do
    local key = set .. "-" .. layer
    local alpha = layer == activeLayer and 1 or 0.67
    if row.alpha ~= alpha then -- 20 times a second: set only when it changes (H11)
      row.alpha = alpha
      row.frame:SetAlpha(alpha)
    end
    if copyBar and layer == "base" then
      CopyBarRow(row, copyBar, copyLayer)
    else
      RenderEngineRow(row, key, topBar, formLayer)
    end
  end
end

local function Follow(elapsed)
  local pu, main = PageUnit()
  local editing = ns.IsLayoutEditing()
  local settingsPreview = ns.IsGamepadLayoutPreviewShown and ns.IsGamepadLayoutPreviewShown()
  local preview = editing or settingsPreview
  local placingLayout = placementEditor and placementEditor:IsShown()
  -- an error here stops the whole panel: a secret shown state of the loot window counts as closed (the loot events
  -- still count), and a secret visibility of the game's bar keeps the last readable one, so the panel neither
  -- blinks nor goes away; the next pass reads them again (H29, H49)
  local looting = lootOpen or (LootFrame and ns.ShownNotSecret(LootFrame))
  local topBar = pu and pu.actionBars and pu.actionBars.topBar
  local bar = pu and (pu.activeBar or ((preview or placingLayout or looting) and topBar))
  local nativeShown = main and main:IsVisible()
  local nativeSecret = ns.AnySecret(nativeShown)
  if nativeSecret then nativeShown = nativeWasShown else nativeWasShown = nativeShown end
  -- Edit Mode can show the native frame even when the gamepad UI is disabled.
  local useHoneycomb = CustomPanelsEnabled() and main and main == panelAnchor
    and (nativeShown or preview or placingLayout) and pu and ns.IsGamepadUIMode() ~= false
  if not useHoneycomb or (not bar and not preview) then
    -- A gap between native bars leaves the cells empty without flashing the stock artwork.
    NativeArtwork(useHoneycomb and pu or nil)
    if lastShown ~= false then
      cluster:SetAlpha(0)
      DimHexes(hexes)
      for _, row in pairs(fullRows) do DimHexes(row) end
      ns.EnginePanelVisible, ns.EngineFullPanelVisible, lastShown, lastBar, lastView = nil, nil, false, nil, nil
      ns.SetLayersUnlocked(layersUnlocked)
    end
    -- true: nothing to follow, the follower sleeps until ns.WakeGamepadPanel (H11). A gap between the game's bars
    -- and a secret visibility of its bar are read again next frame.
    return not useHoneycomb and not nativeSecret
  end
  if not lastShown then
    wait = 0
    ns.EnginePanelVisible, lastShown = true, true
    ns.SetLayersUnlocked(layersUnlocked)
    ForgetHexes(hexes)
    for _, row in pairs(fullRows) do ForgetHexes(row) end
  end
  -- LB/RB and the class wheels give input back to the game. The honeycomb
  -- mirrors that active bar even if the secure engine still reports its old view.
  local layer = BarLayer(bar, pu)
  -- While a form is up the game's stance bar can be the native active bar: the engine plays it too (Engine.lua).
  local engineBar = type(layer) == "number" or (bar ~= nil and bar == (pu.actionBars and pu.actionBars.stanceBar))
  local view = not preview and engineBar and ns.EngineView() or nil
  -- A window has the keys: the panel shows the target's panel all the same, the single one too (Q34), with the
  -- active form, as the cells' mouse acts on it (Engine.lua CELL).
  local yielded = not preview and engineBar and not view and ns.EngineYielding()
  -- only the live view: the preview shows the page itself
  local formLayer = (view or yielded) and ns.EngineFormLayer() or nil
  local shownView = view or ((settingsPreview or yielded) and ns.EnginePreviewView()) or nil
  if shownView and topBar then bar = topBar end
  -- A window can temporarily own the keys even though the player is still
  -- using the same normal action bar. Keep the selected artwork in place.
  -- LB/RB hold the game's targeting bar: the full layout stays and its base row shows that bar, as the game's
  -- own panel does (owner's decision).
  local targeting = not preview and (layer == "friendly" or layer == "hostile")
  local showFull = panelLayout ~= "single" and (preview or placingLayout or looting or engineBar or targeting)
  local fullView = showFull and (shownView or ns.EnginePreviewView()) or nil
  local full = fullView ~= nil
  if full ~= ns.EngineFullPanelVisible then
    ns.EngineFullPanelVisible = full
    singleFrame:SetAlpha(full and 0 or 1)
    fullFrame:SetAlpha(full and 1 or 0)
    if full then
      for _, row in pairs(fullRows) do ForgetHexes(row) end
      DimHexes(hexes)
    else
      ForgetHexes(hexes)
      for _, row in pairs(fullRows) do DimHexes(row) end
    end
    RefreshPlacementHandles()
    lastBar = nil
  end
  -- Follow the native fade without inheriting the alpha used to suppress PageUnit; each frame, so set only when it
  -- changes (H11). The cluster is HexHUD's own frame: its alpha, set only from readable values, is not secret.
  local alpha = (preview or placingLayout) and 1 or main:GetEffectiveAlpha()
  if not (issecretvalue and issecretvalue(alpha)) and alpha ~= cluster:GetAlpha() then cluster:SetAlpha(alpha) end
  NativeArtwork(nativeShown and pu or nil)
  -- Short taps are only visible for a few frames.
  local activeLayer
  if full then
    if not looting and view then activeLayer = view:match("%-(%a+)$") end
    if targeting then activeLayer = "base" end
    for key, row in pairs(fullRows) do
      for i, h in ipairs(row) do SetPressed(h, key == activeLayer and ControllerDown(i) or h.mouseDown or false) end
    end
  else
    for i, h in ipairs(hexes) do
      local btn = not preview and not shownView and GameButton(bar, h.info)
      local state = btn and btn.GetButtonState and btn:GetButtonState()
      -- a secret button state of the game's button is not compared (H29): the hex keeps its look that pass (H50)
      if not ns.AnySecret(state) then
        local down = view and ControllerDown(i) or state == "PUSHED"
        SetPressed(h, down or h.mouseDown or false)
      end
    end
  end

  -- 20 times a second: did the bar, a slot or a special icon change?
  wait = wait - elapsed
  local displayView = fullView or shownView
  if wait > 0 and bar == lastBar and displayView == lastView then return end
  wait = 0.05
  lastBar, lastView = bar, displayView
  UpdateLayers(pu)
  if full then
    ShowFullRows(fullView, topBar, activeLayer or (preview and "base"), formLayer, targeting and bar, layer)
    pageLabel:SetText("")
    return
  end
  if shownView then
    RenderEngineRow(hexes, shownView, topBar, formLayer)
  else
    CopyBarRow(hexes, bar, layer)
  end

  -- the game's page (LB + D-pad), shown when it is not page 1 or while the game's page tracker is open
  local tracker = pu.PageTracker
  local page = tracker and tracker.currentPage
  if shownView then
    pageLabel:SetText("") -- the engine picks the page itself; the border colour shows the panel
  elseif page and (page ~= 1 or ns.ShownNotSecret(tracker)) then
    pageLabel:SetText(ns.OptionsText("HUD_PAGE"):format(page))
  else
    pageLabel:SetText("")
  end
end

function ns.InitNativeGamepadSkin()
  if ns.isRetail then return end
  MigrateCustomGamepadProfile()
  cluster = CreateFrame("Frame", "HexHUDCluster", root)
  cluster:SetSize(root:GetSize())
  cluster:SetAlpha(0)
  singleFrame = CreateFrame("Frame", nil, cluster)
  singleFrame:SetSize(cluster:GetSize())
  singleGroups = CreateButtonGroups(singleFrame)
  ns.EngineDisplayButtons = hexes
  for i, info in ipairs(SLOTS) do
    hexes[i] = CreateHex("HexHUDButton" .. i, info, L.btnR * 2, singleFrame)
  end
  CreateFullRows()
  ns.OnUnitPlacement(function()
    PlaceSinglePanel()
    PlaceSingleGroups()
    if panelLayout ~= "single" then PlaceFullRows() end
    for _, h in ipairs(hexes) do
      local x, y = ns.ClusterPos(h.info.side, h.info.pos)
      local center = ns.ClusterPos(h.info.side, "up")
      h:ClearAllPoints()
      h:SetPoint("CENTER", singleGroups[h.info.group], "CENTER", x - center, y)
    end
  end)
  CreatePanelHandles()
  CreateLayers()
  ns.ApplyGamepadPanelLayout()
  ns.On("PLAYER_REGEN_ENABLED", ns.ApplyGamepadPanelLayout)
  ns.On("LOOT_OPENED", function() lootOpen = true end)
  ns.On("LOOT_CLOSED", function() lootOpen = nil end)
  ns.On("PLAYER_ENTERING_WORLD", function() lootOpen = nil end)
  pageLabel = cluster:CreateFontString(nil, "OVERLAY")
  pageLabel:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
  pageLabel:SetPoint("BOTTOM", hexes[2], "TOP", 0, 2)
  pageLabel:SetTextColor(1, 0.95, 0.82)
  ns.ApplyButtons()

  -- Fail safe: if following the game's bar ever errors (a client update changed its frames), stop, give the
  -- game's own gamepad bar its visibility back and say so, instead of leaving you without visible buttons.
  -- Each frame while there is something to follow: with nothing (Follow returns true) the follower hides until
  -- ns.WakeGamepadPanel (H11).
  follower = CreateFrame("Frame")
  follower:SetScript("OnUpdate", function(self, elapsed)
    local ok, result = pcall(Follow, elapsed)
    if ok then
      if result then self:Hide() end
    else
      self:SetScript("OnUpdate", nil)
      ns.engineDisplayFailed, ns.EnginePanelVisible, ns.EngineFullPanelVisible = true, nil, nil
      if placementEditor then placementEditor:Hide() end
      ns.SetLayersUnlocked(false)
      cluster:SetAlpha(0)
      NativeArtwork(nil)
      ns.ApplyEngine()
      ns.Print(ns.OptionsText("MSG_PANEL_STOPPED"):format(tostring(result)))
    end
  end)
  -- The wakes on the game's events; the others: the game's bar shown (ApplyGamepadScale), HexHUD's own calls
  -- (ApplyGamepadPanelLayout, ApplyEngine) and the settings preview (Options.lua).
  for _, e in ipairs({ "INPUT_DEVICE_INTERFACE_TRANSITION", "PLAYER_ENTERING_WORLD", "EDIT_MODE_LAYOUTS_UPDATED" }) do
    ns.On(e, ns.WakeGamepadPanel)
  end
  if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", ns.WakeGamepadPanel, follower)
    EventRegistry:RegisterCallback("EditMode.Exit", ns.WakeGamepadPanel, follower)
  end

  -- events: redraw everything once in the next frame, however many came in it. The cooldown events too: they name
  -- no slot, so any cell on screen may have changed, and the redraw also catches icon and count changes HexHUD has
  -- no event of its own for (SPELL_UPDATE_ICON). A redraw makes no new closures or tables (Try above, H11).
  local updater = CreateFrame("Frame")
  updater:Hide()
  updater:SetScript("OnUpdate", function(self)
    self:Hide()
    UpdateAll()
  end)
  local function dirty() updater:Show() end
  for _, e in ipairs({
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_USABLE", "ACTIONBAR_UPDATE_STATE",
    "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_CHARGES", "SPELL_UPDATE_USABLE", "UPDATE_SHAPESHIFT_FORM",
    "UPDATE_BONUS_ACTIONBAR", "PLAYER_TARGET_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD",
    "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", "START_AUTOREPEAT_SPELL",
    "STOP_AUTOREPEAT_SPELL", "PLAYER_ENTER_COMBAT", "PLAYER_LEAVE_COMBAT", "UPDATE_MACROS",
  }) do
    ns.On(e, dirty)
  end
  -- a different controller (Xbox / PlayStation glyphs) or changed modifier bindings
  for _, e in ipairs({ "GAME_PAD_ACTIVE_CHANGED", "GAME_PAD_CONNECTED", "UPDATE_BINDINGS" }) do
    ns.On(e, function() ns.ApplyButtons() end)
  end
  -- a form came or went, or the stance bar setting changed: render the engine rows on the next frame. The engine
  -- learns of a form a frame later (its state driver); the next 0.05 s pass of Follow shows that.
  for _, e in ipairs({ "UPDATE_BONUS_ACTIONBAR", "GAMEPAD_STANCE_BAR_OVERRIDE_CHANGED" }) do
    ns.On(e, function() wait = 0 end)
  end

  -- range and usability change without an event; UpdateRow made once, not on each tick (H11)
  local function UpdateRow(row)
    for _, h in ipairs(row) do
      if h.actionSlot and h.icon:IsVisible() then
        UpdateUsable(h, h.actionSlot)
        UpdateAttackFlash(h, h.actionSlot)
        UpdateProc(h, h.actionSlot)
      end
    end
  end
  C_Timer.NewTicker(0.2, function()
    if not ns.EnginePanelVisible then return end
    if ns.EngineFullPanelVisible then
      for _, row in pairs(fullRows) do UpdateRow(row) end
    else
      UpdateRow(hexes)
    end
  end)

  SkinNativeGamepadBar()
  -- on the game's gamepad bar, through ns.Guard (Core.lua): an error stops it instead of repeating (H29); the rule
  -- glows on the game's buttons then go out
  local skinHook = ns.Guard("gamepad bar look", SkinNativeGamepadBar)
  ns.On("PLAYER_ENTERING_WORLD", skinHook)
  ns.On("PLAYER_REGEN_ENABLED", skinHook)
  C_Timer.NewTicker(1, skinHook)
  C_Timer.NewTicker(0.2, ns.Guard("resource glow", ns.UpdateGamepadResourceGlow, function()
    for _, lit in pairs(resourceGlows) do Glow.ShowNative(lit.button, lit.glow, false) end
  end))
end
