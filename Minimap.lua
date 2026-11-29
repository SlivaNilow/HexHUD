-- The game's minimap as a hexagon in the middle of the HUD, with the zone name above it, coordinates below
-- it, a clock inside and the XP ring around it.
--
-- Gentler than HexPad: the Minimap frame itself is moved into the hexagon and masked (every minimap addon
-- does that; it is not a protected frame), but nothing else is touched: no hook on Minimap:SetPoint, no
-- sweep over every frame that happens to be anchored to the minimap, no replaced global GetMinimapShape,
-- no replaced scripts (the game's own mouse wheel zoom and click ping stay). The rest of the game's minimap
-- cluster (zone text, tracking button, clock) stays where it was and is only made transparent (Hider.lua).

local _, ns = ...
local L, root = ns.L, ns.root

local holder
local mapIcons = {}
local S3_2 = math.sqrt(3) / 2

-- The minimap does not follow its parent's alpha, so it gets the fade alpha too.
local function SetMapAlpha(a)
  holder:SetAlpha(a)
  if Minimap:GetParent() == holder then Minimap:SetAlpha(a) end
end

function ns.SetMapColor(c)
  if not holder then return end
  holder.border:SetVertexColor(c[1], c[2], c[3])
  holder.glow:SetVertexColor(c[1], c[2], c[3])
end

local function UpdateZone()
  if not holder then return end
  local text = GetMinimapZoneText and GetMinimapZoneText() or GetZoneText()
  holder.zone:SetText(text or "")
  local pvp = C_PvP and C_PvP.GetZonePVPInfo and C_PvP.GetZonePVPInfo()
  if pvp == "sanctuary" then
    holder.zone:SetTextColor(0.41, 0.8, 0.94)
  elseif pvp == "friendly" then
    holder.zone:SetTextColor(0.1, 1, 0.1)
  elseif pvp == "hostile" then
    holder.zone:SetTextColor(1, 0.1, 0.1)
  elseif pvp == "contested" then
    holder.zone:SetTextColor(1, 0.7, 0)
  else
    holder.zone:SetTextColor(1, 0.9, 0.66)
  end
end

-- XP as a ring around the minimap: a paused cooldown swipe with a hexagon ring as texture, filled clockwise
-- from 12 o'clock. Purple = normal, blue = rested. The ring disappears at max level.
local xp
local function UpdateXP()
  if not xp then return end
  local maxed = (IsPlayerAtEffectiveMaxLevel and IsPlayerAtEffectiveMaxLevel())
    or (IsXPUserDisabled and IsXPUserDisabled())
  local cur, max = UnitXP("player"), UnitXPMax("player")
  if maxed or not max or max <= 0 then
    xp:Hide()
    return
  end
  xp:Show()
  local frac = math.max(0, math.min(0.999, cur / max))
  local rested = GetXPExhaustion and (GetXPExhaustion() or 0) > 0
  if rested then xp.fill:SetSwipeColor(0.25, 0.55, 1, 1) else xp.fill:SetSwipeColor(0.72, 0.35, 0.95, 1) end
  if frac <= 0 then
    xp.fill:Clear()
  else
    xp.fill:SetCooldown(GetTime() - frac * 1000, 1000)
    xp.fill:Pause()
  end
end

local function CreateXPRing()
  local size = L.xpRing
  xp = CreateFrame("Frame", nil, holder)
  xp:SetSize(size, size)
  xp:SetPoint("CENTER")
  xp.track = ns.Tex(xp, "BACKGROUND", "hex_ring", size, size, 0.04, 0.05, 0.08, 0.85)
  local fill = CreateFrame("Cooldown", nil, xp, "CooldownFrameTemplate")
  fill:SetAllPoints()
  fill:SetSwipeTexture(ns.MEDIA .. "hex_ring")
  fill:SetReverse(true)
  fill:SetDrawEdge(false)
  fill:SetDrawBling(false)
  fill:SetHideCountdownNumbers(true)
  fill.noCooldownCount = true -- OmniCC and the like
  xp.fill = fill
  for _, e in ipairs({ "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION", "PLAYER_UPDATE_RESTING", "PLAYER_ENTERING_WORLD" }) do
    ns.On(e, UpdateXP)
  end
  UpdateXP()
end

local function CreateTexts()
  holder.zone = holder.over:CreateFontString(nil, "OVERLAY")
  holder.zone:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
  holder.zone:SetPoint("BOTTOM", holder, "CENTER", 0, L.mapR * S3_2 + 8)

  if ns.db.coords then
    -- inside the hexagon at its bottom edge (mirrors the clock at the top): below the map is the
    -- consumables strip
    local text = holder.over:CreateFontString(nil, "OVERLAY")
    text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    text:SetPoint("BOTTOM", holder, "CENTER", 0, -(L.mapR * S3_2 - 6))
    text:SetTextColor(0.85, 0.88, 0.95)
    C_Timer.NewTicker(0.25, function()
      local ok, x, y = pcall(function()
        local pos = C_Map.GetPlayerMapPosition(C_Map.GetBestMapForUnit("player"), "player")
        return pos:GetXY()
      end)
      if ok and x and (x > 0 or y > 0) then
        text:SetFormattedText("%.1f, %.1f", x * 100, y * 100)
      else
        text:SetText("")
      end
    end)
  end

  if ns.db.clock then
    local clock = holder.over:CreateFontString(nil, "OVERLAY")
    clock:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    clock:SetPoint("TOP", holder, "CENTER", 0, L.mapR * S3_2 - 6)
    clock:SetTextColor(1, 0.95, 0.82)
    local function Tick()
      clock:SetText((GameTime_GetTime and GameTime_GetTime(false)) or date("%H:%M"))
    end
    Tick()
    C_Timer.NewTicker(1, Tick)
  end
end

-- Moves the Minimap into the hexagon. Not in combat (it waits); called again on loading screens and Edit
-- Mode changes in case the game put it back.
local placed
local function Place()
  if InCombatLockdown() then
    placed = false
    return
  end
  local size = L.mapR * 2
  if Minimap:GetParent() ~= holder then Minimap:SetParent(holder) end
  Minimap:SetFrameLevel(holder:GetFrameLevel() + 1)
  holder.over:SetFrameLevel(Minimap:GetFrameLevel() + 10)
  for _, icon in ipairs(mapIcons) do icon:SetFrameLevel(holder.over:GetFrameLevel() + 2) end
  Minimap:SetSize(size - 6, size - 6)
  Minimap:SetMaskTexture(ns.MEDIA .. "hex")
  Minimap:ClearAllPoints()
  Minimap:SetPoint("CENTER", holder, "CENTER")
  -- the round rim art and the zoom buttons hang on the minimap itself and would stick out of the hexagon
  for _, f in ipairs({ _G.MinimapBackdrop, _G.MinimapCompassTexture, Minimap.ZoomIn, Minimap.ZoomOut }) do
    if f and f.SetAlpha then f:SetAlpha(0) end
  end
  -- the rest of the cluster stays behind, transparent: it should not catch clicks there either
  if MinimapCluster and not MinimapCluster:IsProtected() then pcall(MinimapCluster.EnableMouse, MinimapCluster, false) end
  placed = true
end

-- Right-click: the game's tracking menu (herbs, ore, ...), normally behind the cluster's tracking button.
local function SimpleTracking(_, menu)
  menu:CreateTitle(TRACKING or "Tracking")
  for i = 1, C_Minimap.GetNumTrackingTypes() do
    local info = C_Minimap.GetTrackingInfo(i)
    if info and info.name then
      menu:CreateCheckbox(info.name,
        function() local t = C_Minimap.GetTrackingInfo(i); return t and t.active end,
        function() local t = C_Minimap.GetTrackingInfo(i); C_Minimap.SetTracking(i, not (t and t.active)) end)
    end
  end
end

-- Forever's Gamepad interface style: the tracking button's own menu drives a gamepad binding group and must
-- not be opened from addon code there (EllesmereUI found the same), so use our own list from C_Minimap.
local function GamepadStyle()
  local style, types = C_InputInterfaceStyle, Enum and Enum.InputDeviceInterfaceType
  return style ~= nil and types ~= nil and style.GetCurrentStyle() == types.Gamepad
end

local function OpenTrackingMenu(owner)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
  local button = MinimapCluster and MinimapCluster.Tracking and MinimapCluster.Tracking.Button
  local generator = button and not GamepadStyle() and button.menuGenerator
  if not generator and C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo then
    generator = SimpleTracking
  end
  if generator then pcall(MenuUtil.CreateContextMenu, owner, generator) end
end

-- ---------- small icons next to the hexagon: tracking, calendar, mail ----------
-- Tracking sits beside the zone name, with mail and the calendar at the left and right tips.

local ICON_SIZE = 26

-- A spot next to one of the minimap's lower sides (angle of the side's outward direction), moved `along`
-- units up that side towards the left / right corner: clear of the consumables strip below the map.
local function SidePos(angle, along)
  local x, y = ns.RingPos(angle)
  local a = math.rad(angle)
  local tx, ty = -math.sin(a), math.cos(a)
  if ty < 0 then tx, ty = -tx, -ty end -- the direction along the side that goes up
  return x + tx * along, y + ty * along
end

-- A small hex button with a masked icon. template: nil or "SecureActionButtonTemplate".
local function MapIcon(name, x, y, template)
  local size = ICON_SIZE
  local b = CreateFrame("Button", name, holder, template)
  b:SetSize(size, size)
  b:SetPoint("CENTER", holder, "CENTER", x, y)
  b:SetFrameLevel(holder.over:GetFrameLevel() + 2)
  mapIcons[#mapIcons + 1] = b
  b.bg = ns.Tex(b, "BACKGROUND", "hex", size, size, 0.05, 0.06, 0.09, 0.9)
  b.glow = ns.Tex(b, "BACKGROUND", "hex_glow", size * 1.6, size * 1.6, 1, 0.82, 0.25, 0, "ADD")
  b.glow:SetDrawLayer("BACKGROUND", -1)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(size - 8, size - 8)
  b.icon:SetPoint("CENTER")
  ns.Mask(b, "hex", b.icon)
  b.sheen = ns.Tex(b, "OVERLAY", "hex_sheen", size, size, 1, 1, 1, 0.14)
  b.border = ns.Tex(b, "OVERLAY", ns.HexBorder(size), size, size, 0.36, 0.39, 0.48, 1)
  b.hover = ns.Tex(b, "HIGHLIGHT", "hex", size, size, 1, 1, 1, 0.12, "ADD")
  b:SetScript("OnLeave", function() if not GameTooltip:IsForbidden() then GameTooltip:Hide() end end)
  return b
end

local function TooltipAt(owner)
  if GameTooltip:IsForbidden() then return end
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
  return GameTooltip
end

local function CreateTracking()
  local b = MapIcon("HexHUDTracking", SidePos(210, 25))
  -- at the very top, just left of the zone name (it moves with the name's length): its menu then drops
  -- down from the top of the map instead of running into the consumables strip
  if holder.zone then
    b:ClearAllPoints()
    b:SetPoint("RIGHT", holder.zone, "LEFT", -4, 0)
  end
  b:RegisterForClicks("AnyUp")
  local function Active()
    local list = {}
    pcall(function()
      for i = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(i)
        if info and info.active and info.name then list[#list + 1] = info end
      end
    end)
    return list
  end
  local function Update()
    local active = Active()
    local texture = active[1] and active[1].texture
    if not texture and GetTrackingTexture then texture = GetTrackingTexture() end
    b.icon:SetTexture(texture or "Interface\\Minimap\\Tracking\\None")
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  end
  -- Gamepad interface style: any menu an addon opens gets the gamepad prompts, and closing it then runs the
  -- game's protected binding changes from addon code ("HexHUD has been blocked"). So there the game's own
  -- tracking button lies invisibly on top of our hex and takes the click itself: the game opens its menu
  -- from a real mouse press. Same fix as EllesmereUI. With keyboard and mouse our own click opens a menu.
  local function Adopt()
    local blz = MinimapCluster and MinimapCluster.Tracking and MinimapCluster.Tracking.Button
    if not (GamepadStyle() and type(blz) == "table" and blz.SetParent) then return end
    if (blz.IsForbidden and blz:IsForbidden()) or blz:IsProtected() or InCombatLockdown() then return end
    if blz:GetParent() ~= b then blz:SetParent(b) end
    blz:ClearAllPoints()
    blz:SetAllPoints(b)
    blz:SetAlpha(0)
    blz:SetFrameLevel(b:GetFrameLevel() + 5)
    blz:EnableMouse(true)
  end
  Adopt()
  -- in case the game lays its minimap cluster out again
  ns.On("PLAYER_ENTERING_WORLD", Adopt)
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, Adopt) end)
  b:SetScript("OnClick", function(self)
    if not GamepadStyle() then OpenTrackingMenu(self) end
  end)
  b:SetScript("OnEnter", function(self)
    local tip = TooltipAt(self)
    if not tip then return end
    tip:AddLine(TRACKING or "Tracking")
    for _, info in ipairs(Active()) do tip:AddLine(info.name, 1, 1, 1) end
    tip:AddLine("Click: choose what to track", 0.6, 0.6, 0.65)
    tip:Show()
  end)
  ns.On("MINIMAP_UPDATE_TRACKING", Update)
  ns.On("PLAYER_ENTERING_WORLD", Update)
  Update()
end

-- The calendar: today's date in the hex; clicking it is a secure click on the game's own calendar button,
-- so the game opens the calendar itself (opening it from addon code would taint it). Pending invites glow.
local function CreateCalendar()
  local game = _G.GameTimeFrame
  local clickable = type(game) == "table" and game.Click and not (game.IsForbidden and game:IsForbidden())
  local b = MapIcon("HexHUDCalendar", L.mapR, 0, clickable and "SecureActionButtonTemplate" or nil)
  b.icon:Hide()
  b.day = b:CreateFontString(nil, "OVERLAY")
  b.day:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
  b.day:SetPoint("CENTER", 0.5, 0)
  b.day:SetTextColor(1, 0.95, 0.82)
  if clickable then
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false) -- a mouse click acts on the release
    b:SetAttribute("type", "click")
    b:SetAttribute("clickbutton", game)
  end
  local pulse = ns.AddPulse(b.glow)
  local function Pending()
    local ok, n = pcall(function() return C_Calendar.GetNumPendingInvites() end)
    return (ok and type(n) == "number") and n or 0
  end
  local function Update()
    b.day:SetText(tonumber(date("%d")))
    if Pending() > 0 then
      b.border:SetVertexColor(1, 0.82, 0.25)
      if not pulse:IsPlaying() then pulse:Play() end
    else
      pulse:Stop()
      b.glow:SetAlpha(0)
      b.border:SetVertexColor(0.36, 0.39, 0.48)
    end
  end
  b:SetScript("OnEnter", function(self)
    local tip = TooltipAt(self)
    if not tip then return end
    tip:AddLine(date("%d.%m.%Y"))
    local n = Pending()
    if n > 0 then tip:AddLine(("Pending invites: %d"):format(n), 1, 0.82, 0.25) end
    if clickable then tip:AddLine("Click: calendar", 0.6, 0.6, 0.65) end
    tip:Show()
  end)
  ns.On("CALENDAR_UPDATE_PENDING_INVITES", Update)
  ns.On("PLAYER_ENTERING_WORLD", Update)
  C_Timer.NewTicker(60, Update) -- the date changes at midnight
  Update()
end

-- The left tip only shows a mail icon when there is new mail.
local function CreateMail()
  local b = MapIcon("HexHUDMail", -L.mapR, 0)
  b:EnableMouse(true)
  b.icon:SetTexture("Interface\\Minimap\\Tracking\\Mailbox")
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.border:SetVertexColor(1, 0.82, 0.25)
  b:SetScript("OnEnter", function(self)
    local tip = TooltipAt(self)
    if not tip then return end
    local senders = { GetLatestThreeSenders and GetLatestThreeSenders() }
    if #senders > 0 then
      tip:AddLine(HAVE_MAIL_FROM or "New mail from:")
      for _, s in ipairs(senders) do tip:AddLine(s, 1, 1, 1) end
    else
      tip:AddLine(HAVE_MAIL or "You have unread mail")
    end
    tip:Show()
  end)
  local function Update()
    local ok, has = pcall(HasNewMail)
    b:SetShown(ok and has and true or false)
  end
  for _, e in ipairs({ "UPDATE_PENDING_MAIL", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "PLAYER_ENTERING_WORLD" }) do
    ns.On(e, Update)
  end
  Update()
end

function ns.InitMinimap()
  if not Minimap then return end
  holder = ns.HexFrame(root, L.mapR * 2, "HexHUDMap")
  if ns.mapInCorner then
    holder:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -34, -36)
  else
    holder:SetPoint("CENTER", root, "CENTER")
  end
  holder.glow:SetAlpha(0.35)
  ns.FadeRegister("minimap", holder, SetMapAlpha, holder)
  CreateTexts()
  if ns.db.xpRing then pcall(CreateXPRing) end
  if ns.db.mapIcons then
    for _, create in ipairs({ CreateTracking, CreateCalendar, CreateMail }) do
      local ok, err = pcall(create)
      if not ok then ns.Print("|cffff5555minimap icon failed:|r " .. tostring(err)) end
    end
  end

  for _, e in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
    ns.On(e, UpdateZone)
  end
  UpdateZone()

  ns.HideRegister("MinimapCluster", function() return true end)
  Place()
  ns.On("PLAYER_ENTERING_WORLD", Place)

  -- Frames other addons hang next to the minimap without being its children (MinimapButtons' button and
  -- its panel) stayed on their own low frame level, under the moved minimap, whose square takes the mouse
  -- even outside the hexagon: they could not be clicked or dragged. Lift them above the hexagon.
  -- Only a frame in the HUD's own strata is lifted; one in a higher strata (MinimapButtons' panel is HIGH)
  -- is above it anyway and is left alone.
  local function LiftNeighbours()
    local level = holder.over:GetFrameLevel() + 6
    for _, name in ipairs({ "MinimapButtonsMain" }) do
      local f = _G[name]
      if type(f) == "table" and f.SetFrameLevel and not f:IsProtected()
        and f:GetFrameStrata() == holder:GetFrameStrata() and f:GetFrameLevel() < level then
        f:SetFrameLevel(level)
      end
    end
  end
  LiftNeighbours()
  ns.On("PLAYER_ENTERING_WORLD", LiftNeighbours)
  C_Timer.After(3, LiftNeighbours) -- they may be built after HexHUD
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, Place) end)
  ns.On("PLAYER_REGEN_ENABLED", function() if placed == false then Place() end end)

  -- a post-hook (HookScript): the game's own click (ping) still runs first. Not in the gamepad interface
  -- style: a menu opened from addon code breaks the game's gamepad bindings there (see CreateTracking).
  Minimap:HookScript("OnMouseUp", function(self, button)
    if button == "RightButton" and not GamepadStyle() then OpenTrackingMenu(self) end
  end)
end
