-- The target's extras that Blizzard's target frame had (its children went transparent with it):
--   * auras: small hexagons under the target's power bar, from the portrait inwards; above its health bar when
--     the game's Edit Mode setting "Buffs on top" of the target frame is on (H55). Debuffs
--     first, colored by type (magic blue, curse purple, disease brown, poison green), then buffs.
--     Mouse-over shows the tooltip; the icons do not take clicks.
--   * target info: the mouse-over tooltip's text beside the target portrait.
-- And the player's own buffs and debuffs: Blizzard's frames, given the same hexagon look (see the end).
-- Aura data can be secret on some clients: it is only handed to widgets, anything else is in a pcall.

local _, ns = ...
local L = ns.L

local UNIT = "target"
local GetAuraDataByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
local GetAuraDuration = C_UnitAuras and C_UnitAuras.GetAuraDuration

local function GetAura(i, filter)
  if GetAuraDataByIndex then
    local ok, aura = pcall(GetAuraDataByIndex, UNIT, i, filter)
    if ok and not (issecretvalue and issecretvalue(aura)) then return aura end
    return
  end
  if UnitAura then
    local name, icon, count, dispel, duration, expires = UnitAura(UNIT, i, filter)
    if name then
      return { name = name, icon = icon, applications = count, dispelName = dispel, duration = duration, expirationTime = expires }
    end
  end
end

local function ShowTooltip(self)
  if GameTooltip:IsForbidden() then return end
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
  local id, ok = self.auraInstanceID, false
  if not (issecretvalue and issecretvalue(id)) and id then
    local method = self.harmful and GameTooltip.SetUnitDebuffByAuraInstanceID or GameTooltip.SetUnitBuffByAuraInstanceID
    ok = method and pcall(method, GameTooltip, UNIT, id)
  end
  if not ok and GameTooltip.SetUnitAura then pcall(GameTooltip.SetUnitAura, GameTooltip, UNIT, self.index, self.filter) end
  GameTooltip:Show()
end

local function CreateIcon(parent, size)
  local b = CreateFrame("Frame", nil, parent)
  b:SetSize(size, size)
  b.bg = ns.Tex(b, "BACKGROUND", "hex", size, size, 0.05, 0.06, 0.09, 0.9)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(size - 3, size - 3)
  b.icon:SetPoint("CENTER")
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  ns.Mask(b, "hex", b.icon)
  b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
  b.cd:SetAllPoints(b.icon)
  b.cd:SetSwipeTexture(ns.MEDIA .. "hex")
  b.cd:SetSwipeColor(0, 0, 0, 0.6)
  b.cd:SetDrawEdge(false)
  b.cd:SetDrawBling(false)
  b.cd:SetReverse(true)
  b.cd:SetHideCountdownNumbers(true)
  b.cd.noCooldownCount = true -- OmniCC and the like: too small for numbers
  local over = CreateFrame("Frame", nil, b)
  over:SetAllPoints()
  -- a secret level is not counted with (H29): the new frame keeps the level it was made with, above the icon (H51)
  local cdLevel = b.cd:GetFrameLevel()
  if not ns.AnySecret(cdLevel) then over:SetFrameLevel(cdLevel + 2) end
  b.border = ns.Tex(over, "OVERLAY", ns.HexBorder(size), size, size, 0.36, 0.39, 0.48, 1)
  b.count = over:CreateFontString(nil, "OVERLAY")
  b.count:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  b.count:SetPoint("BOTTOMRIGHT", 2, -1)
  -- hover for the tooltip, but let clicks through
  if b.SetMouseClickEnabled then
    b:SetMouseMotionEnabled(true)
    b:SetMouseClickEnabled(false)
  else
    b:EnableMouse(true)
  end
  b:SetScript("OnEnter", ShowTooltip)
  b:SetScript("OnLeave", function() if not GameTooltip:IsForbidden() then GameTooltip:Hide() end end)
  b:Hide()
  return b
end

local function SetDuration(b, aura)
  local ok = false
  local id = aura.auraInstanceID
  if not (issecretvalue and issecretvalue(id)) and id and GetAuraDuration and b.cd.SetCooldownFromDurationObject then
    ok = pcall(function()
      local d = GetAuraDuration(UNIT, id)
      assert(d)
      b.cd:SetCooldownFromDurationObject(d)
    end)
  end
  if not ok then
    ok = pcall(function()
      if aura.duration and aura.duration > 0 and aura.expirationTime then
        b.cd:SetCooldown(aura.expirationTime - aura.duration, aura.duration)
      else
        b.cd:Clear()
      end
    end)
  end
  if not ok then b.cd:Clear() end
end

local function SetIcon(b, aura, index, filter)
  b.index, b.filter, b.auraInstanceID = index, filter, aura.auraInstanceID
  b.harmful = filter:find("HARMFUL", 1, true) ~= nil
  b.icon:SetTexture(aura.icon)
  if not pcall(function()
    b.count:SetText((aura.applications and aura.applications > 1) and aura.applications or "")
  end) then b.count:SetText("") end
  if b.harmful then
    local ok = pcall(function()
      local c = (aura.dispelName and DebuffTypeColor[aura.dispelName]) or DebuffTypeColor.none
      b.border:SetVertexColor(c.r, c.g, c.b)
    end)
    if not ok then b.border:SetVertexColor(0.8, 0, 0) end
  else
    b.border:SetVertexColor(0.36, 0.39, 0.48)
  end
  SetDuration(b, aura)
  b:Show()
end

local function InitTargetAuras()
  local target = ns.GetUnitBlock(UNIT)
  if not target then return end
  local A = L.auras
  local f = CreateFrame("Frame", "HexHUDTargetAuras", target)
  f:SetAllPoints(target)
  local icons = {}
  local step = A.size + A.gap
  local columns = math.max(1, math.floor((L.power.w + A.gap) / step))
  for i = 1, columns * A.rows do icons[i] = CreateIcon(f, A.size) end

  -- The rows' side follows the game's target frame (H55): its Edit Mode setting "Buffs on top"
  -- (TargetFrame.buffsOnTop, on in the Gamepad preset) puts them above the health bar, above the combo points'
  -- row where the class has one (Units.lua); else under the power bar. The first row is the one next to the bars.
  local onTop
  -- the rows under the power bar: the target's cast bar goes under them (CastBar.lua, H56)
  local rowsShown = 0
  local function SyncCastBar()
    local below = onTop and 0 or rowsShown
    if below ~= target.auraRowsBelow then
      target.auraRowsBelow = below
      if ns.PlaceTargetCastBar then ns.PlaceTargetCastBar() end
    end
  end
  local function Place()
    local top = TargetFrame and TargetFrame.buffsOnTop == true or false
    if top == onTop then return end
    onTop = top
    local lift = 3 + (target.comboRowHeight or 0)
    for i, icon in ipairs(icons) do
      local column, row = (i - 1) % columns, math.floor((i - 1) / columns)
      icon:ClearAllPoints()
      if top then
        icon:SetPoint("BOTTOMRIGHT", target.health, "TOPRIGHT", -L.health.topInset - column * step, lift + row * step)
      else
        icon:SetPoint("TOPRIGHT", target.power, "BOTTOMRIGHT", -column * step, -3 - row * step)
      end
    end
    SyncCastBar()
  end
  Place()
  -- the setting changed in Edit Mode or a layout applied: a post-hook that only moves HexHUD's own icons, through
  -- ns.Guard (Core.lua, H29); the layouts' event as well, in the next frame, after the game has applied them
  local placeHook = ns.Guard("target auras side", Place)
  if TargetFrame and type(TargetFrame.UpdateSystemSettingBuffsOnTop) == "function" then
    hooksecurefunc(TargetFrame, "UpdateSystemSettingBuffsOnTop", placeHook)
  end
  ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, placeHook) end)
  ns.On("PLAYER_ENTERING_WORLD", placeHook)

  local filters = { all = { "HARMFUL", "HELPFUL" }, debuffs = { "HARMFUL" }, mine = { "HARMFUL|PLAYER" } }

  local function Update()
    if not UnitExists(UNIT) then
      f:Hide()
      rowsShown = 0
      SyncCastBar()
      return
    end
    f:Show()
    local shown = 0
    local limit = columns * A.rows
    for _, filter in ipairs(filters[ns.db.targetAuraFilter] or filters.all) do
      for i = 1, 40 do
        if shown >= limit then break end
        local aura = GetAura(i, filter)
        if not aura then break end
        shown = shown + 1
        SetIcon(icons[shown], aura, i, filter)
      end
    end
    for i = shown + 1, #icons do icons[i]:Hide() end
    rowsShown = math.ceil(shown / columns)
    SyncCastBar()
  end

  local ev = CreateFrame("Frame")
  pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", UNIT)
  ev:SetScript("OnEvent", Update)
  ns.On("PLAYER_TARGET_CHANGED", Update)
  ns.On("PLAYER_ENTERING_WORLD", Update)
  ns.RefreshTargetAuras = Update
  Update()
end

-- ---------- target info ----------
-- What the mouse-over tooltip says about the target (level, race, class, guild, creature type, quest
-- objectives that Questie and the game add), shown beside the target portrait in Gamepad UI. It is our own
-- tooltip frame (the game's GameTooltip is left alone); addons that add lines to unit tooltips, like Questie,
-- add them here too. No mouse, no clicks.

local function InitTargetInfo()
  local target = ns.GetUnitBlock(UNIT)
  if not target then return end
  local anchor = target.portrait

  local tip = CreateFrame("GameTooltip", "HexHUDTargetInfo", UIParent, "GameTooltipTemplate")
  tip:SetFrameStrata("LOW") -- under real tooltips and windows
  tip:SetClampedToScreen(true)
  tip:SetScale(ns.db.targetInfoScale or 1)
  -- HexHUD look: a dark panel with a thin border instead of the tooltip's frame
  if tip.NineSlice then tip.NineSlice:SetAlpha(0) end
  local bg = tip:CreateTexture(nil, "BACKGROUND", nil, -8)
  bg:SetAllPoints()
  bg:SetColorTexture(0.04, 0.05, 0.08, 0.82)
  local edges = {}
  for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local t = tip:CreateTexture(nil, "BACKGROUND", nil, -7)
    t:SetColorTexture(1, 1, 1, 1)
    if side == "TOP" or side == "BOTTOM" then
      t:SetPoint(side .. "LEFT")
      t:SetPoint(side .. "RIGHT")
      t:SetHeight(1)
    else
      t:SetPoint("TOP" .. side)
      t:SetPoint("BOTTOM" .. side)
      t:SetWidth(1)
    end
    edges[#edges + 1] = t
  end
  -- the tooltip's own health bar: the HUD already shows health
  local bar = tip.StatusBar or _G["HexHUDTargetInfoStatusBar"]
  if bar then
    bar:HookScript("OnShow", bar.Hide)
    bar:Hide()
  end

  -- fades with the player and target frames (it sits on UIParent, not in them); its hover area is the target
  -- frame's, which the block already has, so the mouse over the panel itself does not show the block
  local fadeAlpha = 1
  ns.FadeRegister("units", tip, function(alpha)
    fadeAlpha = alpha
    tip:SetAlpha(alpha)
  end, target:GetParent())

  local function GamepadUI()
    local ok, active = pcall(function() return InputUtil.IsGamepadUIEnabled() end)
    return ok and active and true or false
  end

  local function Refresh()
    if not ns.db.targetInfo or not GamepadUI() or not UnitExists(UNIT) then
      tip:Hide()
      return
    end
    local gap = 6
    tip:SetOwner(anchor, "ANCHOR_NONE")
    tip:ClearAllPoints()
    tip:SetPoint("TOPLEFT", anchor, "TOPRIGHT", gap, 0)
    tip:SetUnit(UNIT)
    tip:Show()
    -- the fade only sets alpha when it changes; the tooltip widget may reset it when it is filled and shown
    tip:SetAlpha(fadeAlpha)
    local right, width, screenRight = anchor:GetRight(), tip:GetWidth(), UIParent:GetRight()
    local anchorScale, tipScale, screenScale = anchor:GetEffectiveScale(), tip:GetEffectiveScale(),
      UIParent:GetEffectiveScale()
    if not ns.AnySecret(right, width, screenRight, anchorScale, tipScale, screenScale)
      and right and width and screenRight
      and right * anchorScale + (width + gap) * tipScale > screenRight * screenScale then
      tip:ClearAllPoints()
      tip:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, gap)
    end
    -- border in the target's color, dimmed
    local ok, r, g, b = pcall(function()
      if UnitIsPlayer(UNIT) then
        local _, class = UnitClass(UNIT)
        local c = class and RAID_CLASS_COLORS[class]
        if c then return c.r, c.g, c.b end
      end
      return UnitSelectionColor(UNIT)
    end)
    if not (ok and r) then r, g, b = 0.36, 0.39, 0.48 end
    for _, t in ipairs(edges) do t:SetVertexColor(r, g, b, 0.6) end
  end

  -- refresh once in the next frame, however many events come in
  local dirty = CreateFrame("Frame")
  dirty:Hide()
  dirty:SetScript("OnUpdate", function(self)
    self:Hide()
    Refresh()
  end)
  local function Soon() dirty:Show() end
  ns.RefreshTargetInfo = Soon
  ns.On("PLAYER_TARGET_CHANGED", Soon)
  ns.On("PLAYER_ENTERING_WORLD", Soon)
  for _, e in ipairs({ "QUEST_LOG_UPDATE", "UNIT_QUEST_LOG_CHANGED", "GROUP_ROSTER_UPDATE" }) do ns.On(e, Soon) end
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_FACTION", "UNIT_CLASSIFICATION_CHANGED", "UNIT_FLAGS", "UNIT_TARGET" }) do
    pcall(ev.RegisterUnitEvent, ev, e, UNIT)
  end
  ev:SetScript("OnEvent", Soon)
  local previousMode, nextRefresh = nil, 0
  C_Timer.NewTicker(0.2, function()
    local gamepad = ns.db.targetInfo and GamepadUI() or false
    local now = GetTime()
    if gamepad ~= previousMode or (gamepad and UnitExists(UNIT) and now >= nextRefresh) then
      previousMode, nextRefresh = gamepad, now + 2
      Soon()
    end
  end)
end

-- ---------- the player's buffs and debuffs: Blizzard's, in HexHUD's look ----------
-- This client has no secure aura header any more, so addon-made buff buttons could not be cancelled
-- reliably in combat. Blizzard's buff and debuff frames stay (right-click to cancel, the gamepad's buff
-- navigation, weapon enchants, timers, Edit Mode placement) and only get the target auras' look: the icon
-- masked to a hexagon on a dark hex, a sheen and a thin hex border, colored like the target's debuffs.
-- Our textures are added to their buttons and kept in our own table; nothing is written into their tables,
-- nothing of theirs is hooked. The border colors follow theirs, read a few times per second.

local skinned = {} -- Blizzard aura button -> { bg, mask, sheen, border }
local TYPE_COLORS = { magic = "Magic", curse = "Curse", disease = "Disease", poison = "Poison" }
local FALLBACK = { Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 } }

local function TypeColor(kind)
  local c = kind and DebuffTypeColor and DebuffTypeColor[kind]
  if c then return c.r, c.g, c.b end
  c = kind and FALLBACK[kind]
  if c then return c[1], c[2], c[3] end
  return 0.8, 0, 0 -- no type (physical, bleeds)
end

local function SkinButton(btn)
  if skinned[btn] then return end
  local icon = btn.Icon
  if not (icon and icon.AddMaskTexture) then return end -- private aura anchors have a frame there
  local s = {}
  s.bg = btn:CreateTexture(nil, "BACKGROUND", nil, -1)
  s.bg:SetTexture(ns.MEDIA .. "hex")
  s.bg:SetVertexColor(0.05, 0.06, 0.09, 0.9)
  s.bg:SetAllPoints(icon)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  s.mask = btn:CreateMaskTexture()
  s.mask:SetTexture(ns.MEDIA .. "hex", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  s.mask:SetAllPoints(icon)
  icon:AddMaskTexture(s.mask)
  s.sheen = btn:CreateTexture(nil, "OVERLAY", nil, 6)
  s.sheen:SetTexture(ns.MEDIA .. "hex_sheen")
  s.sheen:SetVertexColor(1, 1, 1, 0.14)
  s.sheen:SetAllPoints(icon)
  s.border = btn:CreateTexture(nil, "OVERLAY", nil, 7)
  s.border:SetTexture(ns.MEDIA .. ns.HexBorder(30))
  s.border:SetAllPoints(icon)
  s.border:SetVertexColor(0.36, 0.39, 0.48)
  -- their square borders go; the hex border shows the same information
  if btn.DebuffBorder then btn.DebuffBorder:SetAlpha(0) end
  if btn.TempEnchantBorder then btn.TempEnchantBorder:SetAlpha(0) end
  skinned[btn] = s
end

local function SyncBorder(btn, s)
  local r, g, b = 0.36, 0.39, 0.48 -- buff
  local debuff, enchant = btn.DebuffBorder, btn.TempEnchantBorder
  local debuffShown, enchantShown = debuff and debuff:IsShown(), enchant and enchant:IsShown()
  -- a secret shown state cannot be tested (H29): the hex border keeps its colour until the next pass
  if ns.AnySecret(debuffShown, enchantShown) then return end
  if debuffShown then
    -- Blizzard picks a border picture per debuff type: read the type from its name
    local kind
    pcall(function()
      local atlas = debuff:GetAtlas()
      atlas = type(atlas) == "string" and atlas:lower() or ""
      for key, name in pairs(TYPE_COLORS) do
        if atlas:find(key, 1, true) then kind = name end
      end
    end)
    r, g, b = TypeColor(kind)
  elseif enchantShown then
    r, g, b = 0.7, 0.35, 1 -- weapon enchant
  end
  s.border:SetVertexColor(r, g, b)
end

local function InitBuffSkin()
  local function SkinAll()
    for _, frame in ipairs({ _G.BuffFrame, _G.DebuffFrame }) do
      if type(frame) == "table" and type(frame.auraFrames) == "table" then
        for _, btn in ipairs(frame.auraFrames) do pcall(SkinButton, btn) end
      end
    end
  end
  SkinAll()
  -- on the game's buff frames five times a second: through ns.Guard (Core.lua), an error stops the look instead of
  -- repeating (H29)
  ns.On("PLAYER_ENTERING_WORLD", ns.Guard("player buff art", SkinAll))
  C_Timer.NewTicker(0.2, ns.Guard("player buff art", function()
    SkinAll()
    for btn, s in pairs(skinned) do
      -- a secret visibility of the game's button is not tested (H29): its border keeps its colour until the next
      -- pass, as for a secret border in SyncBorder (H49)
      local visible = btn:IsVisible()
      if not ns.AnySecret(visible) and visible then SyncBorder(btn, s) end
    end
  end))
end

function ns.InitAuras()
  if ns.db.skinBuffs then InitBuffSkin() end
  if not ns.db.units then return end
  if ns.db.targetAuras then InitTargetAuras() end
  InitTargetInfo()
end
