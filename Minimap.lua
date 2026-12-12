-- Decorate the native minimap without changing its parent, size or anchors.
local _, ns = ...
local holder, xp
local mapButtonPlacers = {}
local controls = {}
local OCTAGON_EDGE = 0.96875 -- matches scripts/generate_minimap_shapes.cjs

local function MapEdgeDistance(x, y, width, height)
  local dx, dy = math.abs(x) * 2 / width, math.abs(y) * 2 / height
  return OCTAGON_EDGE / math.max(dx, dy, (dx + dy) / math.sqrt(2))
end

local function RaiseMapControl(frame)
  frame:SetFrameStrata("HIGH")
  if frame.SetFixedFrameStrata then frame:SetFixedFrameStrata(true) end
  -- a secret level of the minimap is not counted with (H29): the control keeps its level this pass (H52)
  local level = Minimap:GetFrameLevel()
  if not ns.AnySecret(level) then frame:SetFrameLevel(level + 8) end
  if frame.SetFixedFrameLevel then frame:SetFixedFrameLevel(true) end
end

local CYCLE_ATLASES = {
  ["UI-HUD-Minimap-Frame-Cycle"] = true,
  ["UI-HUD-Minimap-DayCycle"] = true,
  ["UI-HUD-Minimap-NightCycle"] = true,
}
local cycleArt, cycleLayers = {}, {}
-- set when an addon has loaded since the last walk of MinimapCluster: the next refresh walks it again (H11)
local cycleStale

-- One texture of the day / night art (its atlas is one of CYCLE_ATLASES; frame: its parent, used the first time).
local function LiftCycleTexture(frame, texture)
  local atlas = texture.GetAtlas and texture:GetAtlas()
  if (issecretvalue and issecretvalue(atlas)) or not CYCLE_ATLASES[atlas] then return end
  local art = cycleArt[texture]
  if not art then
    -- The stock orb may share its parent with other minimap art. Lift only its own regions.
    local layer = cycleLayers[frame]
    if not layer then
      layer = CreateFrame("Frame", nil, frame)
      layer:SetAllPoints(frame)
      layer:EnableMouse(false)
      cycleLayers[frame], cycleLayers[layer] = layer, true
    end
    local copy = layer:CreateTexture(nil, "OVERLAY")
    local drawLayer, sublevel = texture:GetDrawLayer()
    copy:SetDrawLayer(drawLayer, sublevel or 0)
    copy:SetAllPoints(texture)
    art = { layer = layer, copy = copy }
    cycleArt[texture] = art
  end
  art.copy:SetAtlas(atlas, false)
  local alpha = texture:GetAlpha()
  -- a secret alpha cannot be tested and is not kept (H47); once one is kept, the stock texture goes to 0 all the
  -- same and its copy keeps the kept alpha (H48)
  local secret = issecretvalue and issecretvalue(alpha)
  if not secret and (alpha > 0 or art.alpha == nil) then art.alpha = alpha end
  if art.alpha ~= nil then texture:SetAlpha(0) end
  -- The copy follows the stock texture's shown state. SetShown takes no secret value from addon code (H29): a
  -- secret one shows the copy and picks its alpha, the kept one or 0; a readable one shows or hides it with the
  -- kept alpha (1 while none is kept, as a new texture has) (H49)
  local shown = texture:IsShown()
  if ns.AnySecret(shown) then
    art.copy:Show()
    art.copy:SetAlphaFromBoolean(shown, art.alpha or 1, 0)
  else
    art.copy:SetShown(shown)
    art.copy:SetAlpha(art.alpha or 1)
  end
  RaiseMapControl(art.layer)
end

-- Walks the whole tree for the day / night art, the map's pins too (Diel.lua makes it, the external event
-- button's border uses the same atlas), and remembers what it finds in cycleArt.
local function RaiseCycleArtwork(frame)
  if cycleLayers[frame] == true or (frame.IsForbidden and frame:IsForbidden()) then return end
  for _, texture in ipairs({ frame:GetRegions() }) do LiftCycleTexture(frame, texture) end
  for _, child in ipairs({ frame:GetChildren() }) do RaiseCycleArtwork(child) end
end

-- The art again: walk: the tree may hold new art (a load, UI scale, Edit Mode, a new day or night); else only
-- what was found, as after each combat, unless nothing was found yet or an addon has loaded since (H11).
local function RefreshCycleArtwork(walk)
  if walk or cycleStale or not next(cycleArt) then
    cycleStale = nil
    RaiseCycleArtwork(MinimapCluster)
    return
  end
  for texture in pairs(cycleArt) do LiftCycleTexture(nil, texture) end
end

function ns.SetMapColor(color)
  if not holder then return end
  holder.border:SetVertexColor(color[1], color[2], color[3])
  holder.glow:SetVertexColor(color[1], color[2], color[3])
end

local function UpdateXP()
  local maxed = (IsPlayerAtEffectiveMaxLevel and IsPlayerAtEffectiveMaxLevel())
    or (IsXPUserDisabled and IsXPUserDisabled())
  local cur, max = UnitXP("player"), UnitXPMax("player")
  if maxed or not max or max <= 0 then
    xp:Hide()
    return
  end

  xp:Show()
  local fraction = math.max(0, math.min(0.999, cur / max))
  local rested = GetXPExhaustion and (GetXPExhaustion() or 0) > 0
  if rested then xp.fill:SetSwipeColor(0.25, 0.55, 1, 1) else xp.fill:SetSwipeColor(0.72, 0.35, 0.95, 1) end
  if fraction <= 0 then
    xp.fill:Clear()
  else
    xp.fill:SetCooldown(GetTime() - fraction * 1000, 1000)
    xp.fill:Pause()
  end
end

local function CreateXPRing()
  xp = CreateFrame("Frame", nil, holder.over)
  xp:SetPoint("TOPLEFT", holder, "TOPLEFT", -5, 5)
  xp:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 5, -5)
  local track = ns.Tex(xp, "BACKGROUND", "minimap_8_ring", 1, 1, 0.04, 0.05, 0.08, 0.85)
  track:SetAllPoints(xp)
  local fill = CreateFrame("Cooldown", nil, xp, "CooldownFrameTemplate")
  fill:SetAllPoints(xp)
  fill:SetSwipeTexture(ns.MEDIA .. "minimap_8_ring")
  fill:SetReverse(true)
  fill:SetDrawEdge(false)
  fill:SetDrawBling(false)
  fill:SetHideCountdownNumbers(true)
  fill.noCooldownCount = true
  xp.fill = fill
  for _, event in ipairs({ "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION", "PLAYER_ENTERING_WORLD" }) do
    ns.On(event, UpdateXP)
  end
  UpdateXP()
end

local function CreateCoordinates()
  local text = holder.over:CreateFontString(nil, "OVERLAY")
  text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  text:SetTextColor(0.85, 0.88, 0.95)
  text:SetPoint("TOP", holder, "BOTTOM", 0, -4)
  C_Timer.NewTicker(0.25, function()
    if not holder:IsVisible() then return end
    local ok, x, y = pcall(function()
      local pos = C_Map.GetPlayerMapPosition(C_Map.GetBestMapForUnit("player"), "player")
      if pos then return pos:GetXY() end
    end)
    if ok and x and (x > 0 or y > 0) then
      text:SetFormattedText("%.1f, %.1f", x * 100, y * 100)
    else
      text:SetText("")
    end
  end)
end

function ns.RefreshMinimapLayout()
  if InCombatLockdown() or not holder then return end
  local mx, my = Minimap:GetCenter()
  local hx, hy = ns.root:GetCenter()
  local mapScale, hudScale = Minimap:GetEffectiveScale(), ns.root:GetEffectiveScale()
  local mapWidth, mapHeight = Minimap:GetSize()
  if ns.AnySecret(mx, my, hx, hy, mapScale, hudScale, mapWidth, mapHeight) then return end
  if not (mx and my and hx and hy) then return end
  local outsideHUD = math.abs(mx * mapScale - hx * hudScale) > mapWidth * mapScale / 2
    or math.abs(my * mapScale - hy * hudScale) > mapHeight * mapScale / 2
  if ns.mapInCorner == outsideHUD then return end
  ns.mapInCorner = outsideHUD
  ns.ApplyUnitPlacement(true)
end

function ns.RefreshMinimapButtonPositions()
  for _, place in pairs(mapButtonPlacers) do place() end
end

function ns.RegisterMinimapButtonDrag(button, key, defaultAngle)
  controls[button] = true
  RaiseMapControl(button)
  local function SavedAngle(width, height)
    local angles = ns.db.mapButtonAngles
    if angles[key] ~= nil then return angles[key] end
    local old = ns.db.mapButtonOffsets and ns.db.mapButtonOffsets[key]
    if type(old) == "table" then
      -- Translate the old bottom-corner offset to the nearest point on the rim.
      local side = key == "tray" and -1 or 1
      local x = side * (width / 2 - 11) + (tonumber(old.x) or 0)
      local y = -height / 2 + 10 + (tonumber(old.y) or 0)
      angles[key] = math.atan2(y, x)
      ns.db.mapButtonOffsets[key] = nil
      return angles[key]
    end
    return math.rad(defaultAngle)
  end

  local function Place()
    local width, height = Minimap:GetSize()
    if ns.AnySecret(width, height) or width <= 0 or height <= 0 then return end
    local angle = SavedAngle(width, height)
    local x, y = math.cos(angle), math.sin(angle)
    local distance = MapEdgeDistance(x, y, width, height) + button:GetWidth() / 2 + 4
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x * distance, y * distance)
  end

  local function StopDrag()
    button:SetScript("OnUpdate", nil)
  end

  mapButtonPlacers[key] = Place
  Place()
  button:RegisterForDrag("LeftButton")
  button:SetScript("OnDragStart", function()
    button:SetScript("OnUpdate", function()
      local mapX, mapY = Minimap:GetCenter()
      local scale = Minimap:GetEffectiveScale()
      if ns.AnySecret(mapX, mapY, scale) or not (mapX and mapY) then return end
      local cursorX, cursorY = GetCursorPosition()
      local dx, dy = cursorX / scale - mapX, cursorY / scale - mapY
      if dx == 0 and dy == 0 then return end
      ns.db.mapButtonAngles[key] = math.atan2(dy, dx)
      Place()
    end)
  end)
  button:SetScript("OnDragStop", StopDrag)
  button:HookScript("OnHide", StopDrag)
end

function ns.InitMinimap()
  if not (Minimap and MinimapCluster) then return end
  holder = ns.HexFrame(Minimap:GetParent(), math.max(100, Minimap:GetWidth()), "HexHUDMap")
  holder:SetAllPoints(Minimap)
  holder:EnableMouse(false)
  holder.bg:Hide()
  holder.inner:Hide()
  holder.glow:ClearAllPoints()
  holder.glow:SetPoint("TOPLEFT", holder, "TOPLEFT", -8, 8)
  holder.glow:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 8, -8)
  holder.glow:SetAlpha(0.22)
  holder.border:SetTexture(ns.MEDIA .. "minimap_8_border")
  holder.sheen:SetTexture(ns.MEDIA .. "minimap_8_sheen")
  holder.glow:SetTexture(ns.MEDIA .. "minimap_8_glow")
  holder.border:SetAllPoints(Minimap)
  holder.sheen:SetAllPoints(Minimap)
  ns.SetMapColor({ 0.89, 0.68, 0.34 })
  ns.FadeRegister("minimap", MinimapCluster, nil, Minimap)
  Minimap:HookScript("OnSizeChanged", ns.Guard("minimap button places", ns.RefreshMinimapButtonPositions))

  -- walk: look for the day / night art in the whole MinimapCluster tree (RefreshCycleArtwork)
  local function RefreshMap(walk)
    if InCombatLockdown() then return end
    Minimap:SetMaskTexture(ns.MEDIA .. "minimap_8_mask")
    -- a secret level of the minimap is not counted with (H29): the frames over it keep their levels this pass (H52)
    local mapLevel = Minimap:GetFrameLevel()
    if not ns.AnySecret(mapLevel) then
      holder:SetFrameLevel(mapLevel + 1)
      holder.over:SetFrameLevel(holder:GetFrameLevel())
    end
    for button in pairs(controls) do RaiseMapControl(button) end
    if not ns.isRetail then RefreshCycleArtwork(walk) end
    if MinimapCompassTexture then MinimapCompassTexture:SetAlpha(0) end
    if MinimapCompassTextureUnderlay then MinimapCompassTextureUnderlay:SetAlpha(0) end
    ns.RefreshMinimapLayout()
  end
  if ns.db.xpRing then CreateXPRing() end
  if ns.isRetail and ns.db.coords then CreateCoordinates() end
  -- events and timers through ns.Guard (Core.lua): an error stops the minimap look instead of repeating. After
  -- combat the day / night art found before is set again, without walking the tree (H11).
  local refreshHook = ns.Guard("minimap look", function() RefreshMap(true) end)
  ns.On("PLAYER_ENTERING_WORLD", refreshHook)
  ns.On("PLAYER_REGEN_ENABLED", ns.Guard("minimap look", function() RefreshMap(false) end))
  ns.On("UI_SCALE_CHANGED", function() C_Timer.After(0, refreshHook) end)
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, refreshHook) end)
  if not ns.isRetail then
    local cycleHook = ns.Guard("minimap look", function() RefreshCycleArtwork(true) end)
    ns.On("DIEL_CYCLE_CHANGED", function()
      C_Timer.After(0, cycleHook)
    end)
    ns.On("ADDON_LOADED", function() cycleStale = true end)
  end
  RefreshMap(true)
end
