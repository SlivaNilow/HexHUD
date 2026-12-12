local _, ns = ...

local launcher, panel, empty
local buttons, records = {}, {}
local legacyLauncher
local scanQueued, scanAfterCombat
local COLS, GAP, PAD = 5, 5, 8
local isSecret = _G.issecretvalue or function() return false end
local ABOVE_PANEL = { DIALOG = true, FULLSCREEN = true, FULLSCREEN_DIALOG = true, TOOLTIP = true }

local function IsMapFrame(frame)
  return frame and (frame == Minimap or frame == _G.MinimapBackdrop or frame == MinimapCluster or frame == _G.HexHUDMap)
end

local function IsNearMap(frame)
  local parent = frame:GetParent()
  if IsMapFrame(parent) then return true end
  if parent ~= UIParent then return false end
  for i = 1, frame:GetNumPoints() do
    local _, relative = frame:GetPoint(i)
    if IsMapFrame(relative) then return true end
  end
  return false
end

local function AddonButtonName(name)
  -- every name taken below has "minimap" in it or starts with "LibDBIcon10_", in any case: tested first without
  -- lowering, which would make a new string for each of the thousands of globals in a scan (H11)
  if not (name:find("[Mm][Ii][Nn][Ii][Mm][Aa][Pp]") or name:find("^[Ll][Ii][Bb][Dd][Bb][Ii][Cc][Oo][Nn]10_")) then
    return false
  end
  local lower = name:lower()
  if lower:find("^hexhud") or lower:find("^minimapbuttons") then return false end
  if lower:find("^libdbicon10_") then return true end
  if lower:find("%d$") or lower:find("^handynotes") or lower:find("^questie")
    or lower:find("^gathermate") or lower:find("^tomtom") or lower:find("^herebedragons")
    or lower:find("^routes") or lower:find("^pin") then return false end
  return lower:find("minimapbutton") or lower:find("minimapbtn") or lower:find("minimapicon")
    or lower:find("minimapframe") or lower:find("[-_]minimap[-_]") or lower:find("minimap$")
end

local function CanMove(frame)
  return type(frame) == "table" and frame.IsObjectType and frame:IsObjectType("Frame")
    and not frame:IsForbidden() and not frame:IsProtected()
end

local function IsSmallButton(frame)
  if not CanMove(frame) then return false end
  if not (frame:IsObjectType("Button") or frame:GetScript("OnMouseUp") or frame:GetScript("OnMouseDown")) then return false end
  local w, h = frame:GetWidth(), frame:GetHeight()
  return not isSecret(w) and not isSecret(h) and w > 0 and h > 0 and w <= 80 and h <= 80
end

local function ReadStack(frame)
  return {
    strata = frame:GetFrameStrata(), level = frame:GetFrameLevel(),
    fixedStrata = frame.IsFixedFrameStrata and frame:IsFixedFrameStrata(),
    fixedLevel = frame.IsFixedFrameLevel and frame:IsFixedFrameLevel(),
  }
end

local function SetStack(frame, saved, strata, level, restore)
  if saved.fixedStrata ~= nil and frame.SetFixedFrameStrata then frame:SetFixedFrameStrata(false) end
  if saved.fixedLevel ~= nil and frame.SetFixedFrameLevel then frame:SetFixedFrameLevel(false) end
  frame:SetFrameStrata(strata)
  frame:SetFrameLevel(level)
  if restore then
    if saved.fixedStrata ~= nil and frame.SetFixedFrameStrata then frame:SetFixedFrameStrata(saved.fixedStrata) end
    if saved.fixedLevel ~= nil and frame.SetFixedFrameLevel then frame:SetFixedFrameLevel(saved.fixedLevel) end
  end
end

local function RaiseIcon(button, record)
  local strata = button:GetFrameStrata()
  local level = panel:GetFrameLevel() + 3
  if not ABOVE_PANEL[strata] and (strata ~= panel:GetFrameStrata() or button:GetFrameLevel() ~= level) then
    SetStack(button, record.stack, panel:GetFrameStrata(), level)
  end
end

local function MoveToPanel(frame, record)
  frame:SetParent(record.cell)
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", record.cell, "CENTER", 0, 0)
  RaiseIcon(frame, record)
  if record.ignoreAlpha ~= nil and frame.SetIgnoreParentAlpha then frame:SetIgnoreParentAlpha(false) end
end

local function RestoreAlpha(frame, record)
  if record.alpha == nil then return end
  local alpha = frame:GetAlpha()
  if not isSecret(alpha) and alpha == 1 then frame:SetAlpha(record.alpha) end
  record.alpha = nil
end

local function Restore(frame, record)
  if not CanMove(frame) then return end
  RestoreAlpha(frame, record)
  frame:SetParent(record.parent)
  frame:ClearAllPoints()
  for _, point in ipairs(record.points) do frame:SetPoint(unpack(point, 1, 5)) end
  local saved = record.stack
  SetStack(frame, saved, saved.strata, saved.level, true)
  if record.ignoreAlpha ~= nil and frame.SetIgnoreParentAlpha then frame:SetIgnoreParentAlpha(record.ignoreAlpha) end
end

local function TryCollect(frame, name, fromLibrary)
  if not IsSmallButton(frame) or (not fromLibrary and not IsNearMap(frame)) then return end
  if records[frame] then
    local record = records[frame]
    if frame:GetParent() ~= record.cell then MoveToPanel(frame, record) end
    return
  end

  local record = {
    name = name, parent = frame:GetParent(), stack = ReadStack(frame), points = {},
  }
  local getIgnoreAlpha = frame.IsIgnoringParentAlpha or frame.GetIgnoreParentAlpha
  if getIgnoreAlpha then record.ignoreAlpha = getIgnoreAlpha(frame) end
  for i = 1, frame:GetNumPoints() do record.points[i] = { frame:GetPoint(i) } end
  record.cell = CreateFrame("Frame", nil, panel)
  record.cell:SetSize(1, 1)
  record.cell:Hide()
  if not pcall(MoveToPanel, frame, record) then
    pcall(Restore, frame, record)
    return
  end
  records[frame] = record
  buttons[#buttons + 1] = frame
end

local function CollectLibraryButtons()
  local stub = _G.LibStub
  if not (type(stub) == "table" and stub.GetLibrary) then return end
  local library = stub:GetLibrary("LibDBIcon-1.0", true)
  if not (library and library.GetButtonList and library.GetMinimapButton) then return end
  for _, name in ipairs(library:GetButtonList() or {}) do
    if not isSecret(name) and type(name) == "string" then
      local ok, button = pcall(library.GetMinimapButton, library, name)
      if ok and button then pcall(TryCollect, button, name, true) end
    end
  end
end

local function IconSize(button, record)
  if not CanMove(button) or button:GetParent() ~= record.cell or not button:IsShown()
    or (button.IsEnabled and not button:IsEnabled()) then return end
  local alpha = button:GetAlpha()
  if isSecret(alpha) then return end
  if alpha <= 0.05 then
    record.alpha = nil
    return
  end
  -- The panel sets the common opacity. Remember any opacity the icon uses on its own.
  if panel:IsShown() and alpha < 1 then
    record.alpha = alpha
    button:SetAlpha(1)
  end
  if panel:IsShown() then RaiseIcon(button, record) end
  local point, relative, relativePoint, x, y = button:GetPoint(1)
  if button:GetNumPoints() ~= 1 or point ~= "CENTER" or relative ~= record.cell or relativePoint ~= "CENTER"
    or x ~= 0 or y ~= 0 then
    button:ClearAllPoints()
    button:SetPoint("CENTER", record.cell, "CENTER", 0, 0)
  end
  local scale = button:GetEffectiveScale() / panel:GetEffectiveScale()
  return button:GetWidth() * scale, button:GetHeight() * scale
end

local function RefreshPanel()
  if InCombatLockdown() then return end
  local visible, cellW, cellH = {}, 28, 28
  for _, button in ipairs(buttons) do
    local record = records[button]
    local ok, w, h = pcall(IconSize, button, record)
    if ok and w and not isSecret(w) and not isSecret(h) and w > 0 and h > 0 then
      visible[#visible + 1] = record.cell
      cellW, cellH = math.max(cellW, w), math.max(cellH, h)
    else
      record.cell:Hide()
    end
  end
  local count = #visible
  empty:SetShown(count == 0)
  if count == 0 then
    panel:SetSize(176, 30)
    return
  end
  local cols, rows = math.min(COLS, count), math.ceil(count / COLS)
  panel:SetSize(PAD * 2 + cols * cellW + (cols - 1) * GAP, PAD * 2 + rows * cellH + (rows - 1) * GAP)
  for i, cell in ipairs(visible) do
    local x = PAD + (i - 1) % COLS * (cellW + GAP) + cellW / 2
    local y = PAD + math.floor((i - 1) / COLS) * (cellH + GAP) + cellH / 2
    cell:SetPoint("CENTER", panel, "TOPLEFT", x, -y)
    cell:Show()
  end
end

local function UseLegacyPanel()
  local main = _G.MinimapButtonsMain
  local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or _G.IsAddOnLoaded
  if not main and not (isLoaded and isLoaded("MinimapButtons")) then return false end
  if main and main ~= legacyLauncher then
    if legacyLauncher then ns.FadeUnregister("minimap", legacyLauncher) end
    legacyLauncher = main
    -- A standalone launcher needs the fade applied directly. Descendants inherit it.
    local parent = main:GetParent()
    while parent and parent ~= MinimapCluster do parent = parent:GetParent() end
    if not parent then ns.FadeRegister("minimap", main) end
  end
  if launcher then
    launcher:Hide()
    panel:Hide()
  end
  for i = #buttons, 1, -1 do
    local button = buttons[i]
    local record = records[button]
    if button:GetParent() == record.cell then pcall(Restore, button, record) end
    if button:GetParent() ~= record.cell then
      record.cell:Hide()
      records[button] = nil
      table.remove(buttons, i)
    end
  end
  return true
end

local function Scan()
  if InCombatLockdown() then
    scanAfterCombat = true
    return
  end
  scanAfterCombat = false
  if UseLegacyPanel() or not panel then return end
  pcall(CollectLibraryButtons)
  -- Do not enumerate the minimap's children. They can include hundreds of map pins.
  for name, frame in pairs(_G) do
    if type(name) == "string" and not isSecret(name) and type(frame) == "table" and AddonButtonName(name)
      and not (issecurevariable and issecurevariable(_G, name)) then
      pcall(TryCollect, frame, name)
    end
  end
  table.sort(buttons, function(a, b) return records[a].name:lower() < records[b].name:lower() end)
  RefreshPanel()
end

local function QueueScan()
  if scanQueued then return end
  scanQueued = true
  C_Timer.After(0.3, function()
    scanQueued = false
    Scan()
  end)
end

local function CreateTray()
  local parent = MinimapCluster or UIParent
  local size = ns.L.mapControls.size
  launcher = CreateFrame("Button", "HexHUDAddonTrayButton", Minimap)
  launcher:SetSize(size, size)
  launcher:EnableMouse(true)
  ns.RegisterMinimapButtonDrag(launcher, "tray", -120)
  ns.Tex(launcher, "BACKGROUND", "hex", size, size, 0.06, 0.07, 0.10, 1)
  ns.Tex(launcher, "OVERLAY", ns.HexBorder(size), size, size, 1, 0.77, 0.3)
  ns.Tex(launcher, "HIGHLIGHT", "hex", size, size, 1, 0.77, 0.3, 0.18, "ADD")
  for row = -1, 1 do
    for column = -1, 1 do
      local dot = launcher:CreateTexture(nil, "ARTWORK")
      dot:SetSize(2.5, 2.5)
      dot:SetPoint("CENTER", launcher, "CENTER", column * 4, row * 4)
      dot:SetColorTexture(1, 0.77, 0.3)
    end
  end

  panel = CreateFrame("Frame", "HexHUDAddonTray", parent)
  panel:SetSize(176, 30)
  panel:SetFrameStrata("HIGH")
  panel:SetClampedToScreen(true)
  panel:SetPoint("TOP", Minimap, "BOTTOM", 0, -8)
  panel:Hide()

  -- Some addon artwork draws in its original strata. Keep the backdrop behind it.
  local backdrop = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  backdrop:SetFrameStrata("BACKGROUND")
  backdrop:SetFrameLevel(0)
  backdrop:SetAllPoints(panel)
  backdrop:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  backdrop:SetBackdropColor(0.06, 0.07, 0.1, 0.95)
  backdrop:SetBackdropBorderColor(0.55, 0.43, 0.24, 1)
  backdrop:Hide()
  empty = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  empty:SetPoint("CENTER")
  empty:SetText(ns.OptionsText("MAPBUTTONS_EMPTY"))

  launcher:RegisterForClicks("LeftButtonUp")
  launcher:SetScript("OnClick", function()
    if ns.IsLayoutEditing() then return end
    if panel:IsShown() then
      panel:Hide()
    else
      Scan()
      if not launcher:IsShown() then return end
      panel:Show()
      RefreshPanel()
    end
  end)
  launcher:SetScript("OnEnter", function(self)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(ns.OptionsText("MAPBUTTONS_TITLE"))
    GameTooltip:AddLine(ns.OptionsText("MINIMAP_DRAG_HINT"), 0.85, 0.88, 0.95)
    GameTooltip:Show()
  end)
  launcher:SetScript("OnLeave", function()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)
  local elapsed = 0
  panel:SetScript("OnShow", function() backdrop:Show() end)
  panel:SetScript("OnHide", function()
    backdrop:Hide()
    for _, button in ipairs(buttons) do pcall(RestoreAlpha, button, records[button]) end
  end)
  panel:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + delta
    if elapsed < 0.2 then return end
    elapsed = 0
    RefreshPanel()
  end)
end

function ns.InitMapButtons()
  if ns.db.mapButtonTray and Minimap then CreateTray() end
  -- Blizzard's own addons make no button the tray takes (their globals are secure: Scan skips them), so their
  -- loads, many on demand, start no scan (H11). A burst of other loads is one scan 0.3 s after the first (QueueScan).
  ns.On("ADDON_LOADED", function(_, addon)
    if not isSecret(addon) and type(addon) == "string" and addon:find("^Blizzard_") then return end
    QueueScan()
  end)
  ns.On("PLAYER_ENTERING_WORLD", QueueScan)
  ns.On("PLAYER_REGEN_ENABLED", function()
    if scanAfterCombat then QueueScan() end
  end)
  Scan()
  QueueScan()
end
