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
local CAB = C_ActionBar or {}
local GetActionInfo = _G.GetActionInfo or CAB.GetActionInfo
local GetActionTexture = _G.GetActionTexture or CAB.GetActionTexture
local GetActionDisplayCount = _G.GetActionDisplayCount or CAB.GetActionDisplayCount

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

local nativeSkin = {}
local resourceGlows = {}
local NATIVE_SLOT_ART = { "SlotArt", "SlotBackground", "CircleShadow", "SquareShadow" }
local NATIVE_FOCUS_ART = { "CircleGlowFocus", "SquareGlowFocus", "CircleShadowFocus", "SquareShadowFocus" }
local SHOULDER_ART = {
  "LeftShoulderBackground", "LeftShoulderIcon", "RightShoulderBackground", "RightShoulderIcon",
}
local shoulderAlpha = {}

function ns.ApplyGamepadShoulderArt()
  if not ns.db.hideGamepadShoulders then
    for texture, alpha in pairs(shoulderAlpha) do
      local current = texture:GetAlpha()
      if not (issecretvalue and issecretvalue(current)) and current == 0 then texture:SetAlpha(alpha) end
    end
    wipe(shoulderAlpha)
    return
  end

  local pu = PageUnit()
  if not pu then return end
  for _, key in ipairs(SHOULDER_ART) do
    local texture = pu[key]
    if texture then
      local alpha = texture:GetAlpha()
      if not (issecretvalue and issecretvalue(alpha)) and alpha > 0 then
        shoulderAlpha[texture] = alpha
        texture:SetAlpha(0)
      end
    end
  end
end

local scaleFrame, nativeScale, appliedScale
function ns.ApplyGamepadScale()
  if InCombatLockdown() then return end
  local _, main = PageUnit()
  if not main then return end
  local scale = main:GetScale()
  if type(scale) ~= "number" or (issecretvalue and issecretvalue(scale)) then return end
  if main ~= scaleFrame or not appliedScale or math.abs(scale - appliedScale) > 0.001 then
    scaleFrame, nativeScale = main, scale
  end
  appliedScale = nativeScale * ns.GetGamepadScale()
  if math.abs(scale - appliedScale) > 0.001 then main:SetScale(appliedScale) end
end

function ns.GetGamepadScale()
  return math.max(0.75, math.min(1.75, tonumber(ns.db.gamepadScale) or 1))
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
    return skin.rim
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
  local rim = ns.Tex(button, "OVERLAY", "hex_border", 1, 1, 1, 0.77, 0.3)
  rim:ClearAllPoints()
  rim:SetDrawLayer("OVERLAY", -2)
  rim:SetAllPoints(button.SquareMask)
  nativeSkin[button] = { rim = rim, halo = halo }
  ApplyNativeHexStyle(button)
  if button.SetShapeToCircle then hooksecurefunc(button, "SetShapeToCircle", ApplyNativeHexStyle) end
  if button.SetShapeToSquare then hooksecurefunc(button, "SetShapeToSquare", ApplyNativeHexStyle) end
  return rim
end

local function SkinNativeGamepadBar()
  if InCombatLockdown() then return end
  ns.ApplyGamepadScale()
  local pu = PageUnit()
  if not pu then return end
  local function SkinBar(bar)
    if not bar then return end
    local color = ns.LAYER_COLORS[BarLayer(bar, pu)] or ns.LAYER_COLORS.other
    for _, slot in ipairs(SLOTS) do
      local button = GameButton(bar, slot)
      local rim = SkinNativeGamepadButton(button)
      if rim then rim:SetVertexColor(color[1], color[2], color[3]) end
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
  local current = rule.power == 4 and GetComboPoints and GetComboPoints() or UnitPower("player", rule.power)
  return current >= rule.count
end

function ns.UpdateGamepadResourceGlow()
  local pu = PageUnit()
  local bar = not (ns.EngineView and ns.EngineView()) and pu and pu.activeBar
  local enabled = GetActionInfo and next(ns.db.resourceGlow)
  for _, info in ipairs(SLOTS) do
    local button = GameButton(bar, info)
    local ok, glow = false, false
    if enabled and nativeSkin[button] and button:IsVisible() then
      ok, glow = pcall(HasResourceGlow, ButtonSlot(button))
    end
    local previous = resourceGlows[info]
    if previous and (previous.button ~= button or not (ok and glow)) then
      previous.texture:Hide()
    end
    if ok and glow then
      local texture = resourceGlows[button]
      if not texture and not InCombatLockdown() then
        texture = ns.Tex(button, "OVERLAY", "hex_glow", 1, 1, 1, 0.82, 0.25, 0.9, "ADD")
        texture:ClearAllPoints()
        texture:SetPoint("TOPLEFT", button.SquareMask, "TOPLEFT", -6, 6)
        texture:SetPoint("BOTTOMRIGHT", button.SquareMask, "BOTTOMRIGHT", 6, -6)
        resourceGlows[button] = texture
      end
      if texture then
        texture:Show()
        if not previous or previous.button ~= button then resourceGlows[info] = { button = button, texture = texture } end
      end
    end
  end
end

local engineCluster, engineCells
local suppressedBars = {}
local STANDARD_BARS = { "topBar", "leftBar", "rightBar", "bottomBar" }
local FACE_COLORS = { X = { 0.25, 0.55, 1 }, Y = { 1, 0.82, 0.2 }, B = { 0.95, 0.3, 0.3 }, A = { 0.38, 0.85, 0.33 } }

local function RestoreNativeBars()
  for bar, alpha in pairs(suppressedBars) do
    local current = bar:GetAlpha()
    if not (issecretvalue and issecretvalue(current)) and current == 0 then bar:SetAlpha(alpha) end
    suppressedBars[bar] = nil
  end
end

local function SuppressNativeBars(bars)
  for _, key in ipairs(STANDARD_BARS) do
    local bar = bars[key]
    if bar then
      local alpha = bar:GetAlpha()
      if not (issecretvalue and issecretvalue(alpha)) and alpha > 0 then
        suppressedBars[bar] = alpha
        bar:SetAlpha(0)
      end
    end
  end
end

local function CreateEnginePanel()
  engineCluster = CreateFrame("Frame", "HexHUDCustomGamepadPanel", UIParent)
  engineCluster:SetAllPoints(UIParent)
  engineCluster:EnableMouse(false)
  engineCluster:SetAlpha(0)
  engineCells = {}
  ns.EngineDisplayButtons = engineCells
  for i, info in ipairs(SLOTS) do
    local cell = ns.HexFrame(engineCluster, 46)
    for _, region in ipairs({ cell.bg, cell.sheen, cell.inner, cell.border }) do
      region:ClearAllPoints()
      region:SetAllPoints(cell)
    end
    cell.bg:SetAlpha(1)
    cell.icon = cell:CreateTexture(nil, "ARTWORK")
    cell.icon:SetPoint("TOPLEFT", 2, -2)
    cell.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    cell.SquareMask = ns.Mask(cell, "hex", cell.icon)
    cell.SquareMask:SetAllPoints(cell.icon)
    local cooldown = CreateFrame("Cooldown", nil, cell, "CooldownFrameTemplate")
    cooldown:SetAllPoints(cell.icon)
    cooldown:SetSwipeTexture(ns.MEDIA .. "hex")
    cooldown:SetDrawEdge(false)
    cooldown:SetDrawBling(false)
    cell.cooldown = cooldown
    cell.count = cell.over:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    cell.count:SetPoint("BOTTOMRIGHT", -3, 3)
    cell.press = ns.Tex(cell.over, "OVERLAY", "hex_sheen", 1, 1, 1, 0.84, 0.5, 0.42, "ADD")
    cell.press:ClearAllPoints()
    cell.press:SetAllPoints(cell)
    cell.press:Hide()
    if info.arrow then
      local glyph = ns.Tex(cell.over, "OVERLAY", "glyph_arrow", 12, 12, 0.88, 0.92, 1)
      glyph:ClearAllPoints()
      glyph:SetPoint("TOP", cell, "BOTTOM", 0, 4)
      glyph:SetRotation(math.rad(info.arrow))
    else
      local glyph = cell.over:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      glyph:SetPoint("TOP", cell, "BOTTOM", 0, 4)
      glyph:SetText(info.face)
      glyph:SetTextColor(unpack(FACE_COLORS[info.face]))
    end
    engineCells[i] = cell
  end
end

local function PositionEnginePanel(main, bar)
  if InCombatLockdown() then return engineCluster.positioned end
  engineCluster.positioned = false
  local uiScale, panelScale = UIParent:GetEffectiveScale(), main:GetEffectiveScale()
  local left, bottom = UIParent:GetLeft(), UIParent:GetBottom()
  if issecretvalue and (issecretvalue(uiScale) or issecretvalue(panelScale)
    or issecretvalue(left) or issecretvalue(bottom)) then return end
  if not left or not bottom then return end
  local scale = panelScale / uiScale
  if engineCluster:GetScale() ~= scale then engineCluster:SetScale(scale) end
  local strata = main:GetFrameStrata()
  if engineCluster:GetFrameStrata() ~= strata then engineCluster:SetFrameStrata(strata) end
  for i, cell in ipairs(engineCells) do
    local native = GameButton(bar, SLOTS[i])
    local mask = native and native.SquareMask
    if not mask then return end
    local x, y = mask:GetCenter()
    local size, nativeScale = mask:GetWidth(), native:GetEffectiveScale()
    if issecretvalue and (issecretvalue(x) or issecretvalue(y) or issecretvalue(size)
      or issecretvalue(nativeScale)) then return end
    if not x or not y or not size or size <= 0 then return end

    -- These cells anchor secure click targets. Use the mask's geometry, but anchor only to a frame.
    local cellScale = cell:GetEffectiveScale()
    x = (x * nativeScale - left * uiScale) / cellScale
    y = (y * nativeScale - bottom * uiScale) / cellScale
    size = size * nativeScale / cellScale
    if cell.x ~= x or cell.y ~= y then
      cell:ClearAllPoints()
      cell:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
      cell.x, cell.y = x, y
    end
    if cell.size ~= size then
      cell:SetSize(size, size)
      cell.border:SetTexture(ns.MEDIA .. ns.HexBorder(size))
      cell.glow:SetSize(size * 1.6, size * 1.6)
      cell.size = size
    end
    local level = native:GetFrameLevel()
    if not (issecretvalue and issecretvalue(level)) and cell:GetFrameLevel() ~= level + 8 then
      cell:SetFrameLevel(level + 8)
      cell.over:SetFrameLevel(level + 14)
    end
  end
  engineCluster.positioned = true
  return true
end

local function UpdateEngineCooldown(cooldown, slot)
  if not slot then return cooldown:Clear() end
  local ok = pcall(function()
    local info = CAB.GetActionCooldown and CAB.GetActionCooldown(slot)
    if not info and _G.GetActionCooldown then
      local start, duration, _, rate = _G.GetActionCooldown(slot)
      info = { startTime = start, duration = duration, modRate = rate }
    end
    local charge = CAB.GetActionCharges and CAB.GetActionCharges(slot)
    if info and (info.isActive or (info.duration or 0) > 0) then
      cooldown:SetCooldown(info.startTime, info.duration, info.modRate)
    elseif charge and (charge.isActive or (charge.cooldownDuration or 0) > 0) then
      cooldown:SetCooldown(charge.cooldownStartTime, charge.cooldownDuration, charge.chargeModRate)
    else
      cooldown:Clear()
    end
  end)
  if ok then return end
  if CAB.GetActionCooldownDuration and cooldown.SetCooldownFromDurationObject then
    local read, duration = pcall(CAB.GetActionCooldownDuration, slot)
    if read and duration and pcall(cooldown.SetCooldownFromDurationObject, cooldown, duration) then return end
  end
  cooldown:Clear()
end

local function UpdateEngineCell(cell, slot, special, topBar, color)
  cell.actionSlot = not special and slot or nil
  if special then
    local native = GameButton(topBar, SLOTS[ns.ENGINE_SPECIAL_FACE[special]])
    local icon = native and (native.SpecialActionIcon or native.icon)
    local atlas = icon and icon:GetAtlas()
    if atlas then
      cell.icon:SetAtlas(atlas, false)
    else
      cell.icon:SetTexture(icon and icon:GetTexture())
      if icon then cell.icon:SetTexCoord(icon:GetTexCoord()) end
    end
  else
    local texture = slot and GetActionTexture and GetActionTexture(slot)
    cell.icon:SetTexture(texture or nil)
    cell.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  end
  local count = cell.actionSlot and GetActionDisplayCount and GetActionDisplayCount(cell.actionSlot)
  cell.count:SetText(count or "")
  cell.border:SetVertexColor(color[1], color[2], color[3])
  local ok, glow = pcall(HasResourceGlow, cell.actionSlot)
  cell.glow:SetVertexColor(1, 0.82, 0.25, ok and glow and 0.9 or 0)
  UpdateEngineCooldown(cell.cooldown, cell.actionSlot)
end

local function ShowNativePanel()
  if ns.EnginePanelVisible then
    ns.EnginePanelVisible = nil
    engineCluster:SetAlpha(0)
  end
  RestoreNativeBars()
end

local function FollowEngine(_, elapsed)
  local view = ns.EngineView and ns.EngineView()
  local pu, main = PageUnit()
  local bars = pu and pu.actionBars
  if not (view and main and main:IsVisible() and bars and bars.topBar) then
    return ShowNativePanel()
  end

  engineCluster.elapsed = (engineCluster.elapsed or 0) + elapsed
  if not ns.EnginePanelVisible or engineCluster.view ~= view or engineCluster.elapsed >= 0.05 then
    engineCluster.elapsed, engineCluster.view = 0, view
    local native = pu.activeBar
    local layer = BarLayer(native, pu)
    if not PositionEnginePanel(main, type(layer) == "number" and native or bars.topBar) then
      return ShowNativePanel()
    end
    local color = ns.LAYER_COLORS[ns.EngineColor(view)] or ns.LAYER_COLORS.other
    for i, cell in ipairs(engineCells) do
      pcall(UpdateEngineCell, cell, ns.EngineSlot(view, i), ns.EngineSpecial(view, i), bars.topBar, color)
    end
    SuppressNativeBars(bars)
    ns.EnginePanelVisible = true
  end
  local alpha = main:GetEffectiveAlpha()
  if not (issecretvalue and issecretvalue(alpha)) then engineCluster:SetAlpha(alpha) end
  for i, cell in ipairs(engineCells) do
    local ok, down = pcall(IsKeyDown, ns.ENGINE_KEYS[i])
    cell.press:SetShown(ok and not (issecretvalue and issecretvalue(down)) and down == true)
  end
end

function ns.InitNativeGamepadSkin()
  if ns.isRetail then return end
  SkinNativeGamepadBar()
  CreateEnginePanel()
  local follower = CreateFrame("Frame")
  follower:SetScript("OnUpdate", function(self, elapsed)
    local ok, err = pcall(FollowEngine, self, elapsed)
    if ok then return end
    self:SetScript("OnUpdate", nil)
    ns.engineDisplayFailed, ns.EnginePanelVisible = true, nil
    engineCluster:SetAlpha(0)
    RestoreNativeBars()
    if ns.ApplyEngine then ns.ApplyEngine() end
    ns.Print("HexHUD gamepad panel stopped: " .. tostring(err))
  end)
  ns.ApplyGamepadShoulderArt()
  ns.On("PLAYER_ENTERING_WORLD", SkinNativeGamepadBar)
  ns.On("PLAYER_REGEN_ENABLED", SkinNativeGamepadBar)
  C_Timer.NewTicker(1, SkinNativeGamepadBar)
  C_Timer.NewTicker(0.2, function()
    if ns.db.hideGamepadShoulders then ns.ApplyGamepadShoulderArt() end
    ns.UpdateGamepadResourceGlow()
  end)
end
