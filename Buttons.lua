-- The honeycomb: eight hexagons that show what the game's own gamepad action bar shows right now.
--
-- The honeycomb binds nothing (the one exception in this file: the experimental pet panels further down, off by
-- default). The game keeps every gamepad button: its L2 / R2 layers, its pages, the targeting
-- bars on L1 / R1, and the fixed actions on the face buttons of its top bar (X interact / loot, Y target menu,
-- B back, A jump). We only read its frames and draw them as hexagons. For the mouse, each hex is also a
-- secure action button that casts the slot it shows (see SyncClick).
--
-- What we read (Blizzard_GamepadActionBars, build 1.60.1):
--   GamepadMainActionBarFrame.PageUnit.activeBar     the bar the game uses right now (top / left / right /
--                                                    bottom, or a targeting / possess / stance bar)
--   PageUnit.actionBars.topBar / leftBar / ...       to know which layer that is
--   bar.Left.ActionButton1-4   D-pad left, up, right, down
--   bar.Right.ActionButton1-4  X, Y, B, A (Square, Triangle, Circle, Cross)
--   button.action              the action slot on pageable bars (we ask the action API about it ourselves)
--   button.icon / .SpecialActionIcon / :GetButtonState()   on the other bars, and to flash on a press
-- Reading frames and fields never taints anything; we never write into them and never call their methods
-- that change state.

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
local vis            -- inside cluster: visible only while the game's gamepad bar is (see SetVisible)
local pageLabel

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
  if type(slot) == "number" and slot > 0 then return slot end
  if btn.GetAttribute then
    slot = btn:GetAttribute("action")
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
  -- smaller badge: its anchor offset is in its own (scaled) units, so divide to keep it in place
  local scale = style == "small" and 0.75 or 1
  badge:SetScale(scale)
  badge:ClearAllPoints()
  badge:SetPoint("CENTER", h, "CENTER", 0, -h.size * 0.31 / scale)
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

local function UpdateCooldown(h, slot)
  local cd = h.cooldown
  local ok = pcall(function()
    local info = CAB.GetActionCooldown and CAB.GetActionCooldown(slot)
    if not info and _G.GetActionCooldown then
      local start, duration, _, modRate = _G.GetActionCooldown(slot)
      info = { startTime = start, duration = duration, modRate = modRate }
    end
    ApplyCooldownInfo(cd, info, CAB.GetActionCharges and CAB.GetActionCharges(slot))
  end)
  if ok then return end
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
      if UnitPower("player", powerType) < required then return true end
    end
  end
  return false
end

-- Usable / out of mana / out of range: the game already works this out for its own button and tints that
-- button's icon, so the hex copies exactly that (tint and grey). Only a hex with no game button behind it
-- (the pet panels) asks the action API itself, the way the game's buttons do.
local function UpdateUsable(h, slot)
  local icon = h.icon
  local source = h.btn and (h.btn.icon or h.btn.Icon)
  local copied = source and source:IsShown() and pcall(function()
    local r, g, b = source:GetVertexColor()
    icon:SetVertexColor(r, g, b)
    icon:SetDesaturated(source.IsDesaturated and source:IsDesaturated() or false)
  end)
  if not copied then
    local r, g, b, grey = 1, 1, 1, false
    pcall(function()
      local usable, noMana = IsUsableAction(slot)
      local inRange = IsActionInRange(slot, "target")
      if inRange == false or inRange == 0 then
        r, g, b = 0.8, 0.3, 0.3
      elseif noMana then
        r, g, b = 0.5, 0.5, 1
      elseif not usable then
        r, g, b, grey = 0.4, 0.4, 0.4, true
      end
    end)
    icon:SetVertexColor(r, g, b)
    icon:SetDesaturated(grey)
  end
  local activeOK = pcall(function()
    h.active:SetShown(IsCurrentAction(slot) or IsAutoRepeatAction(slot))
  end)
  if not activeOK then
    h.active:Hide()
  end
end

local function SetProc(h, on)
  if on then
    h.proc:Show()
    if not h.procAnim:IsPlaying() then h.procAnim:Play() end
  else
    h.procAnim:Stop()
    h.proc:Hide()
  end
end

local function UpdateProc(h, slot)
  local glow = false
  pcall(function()
    local kind, id = GetActionInfo(slot)
    if kind == "spell" and id and IsSpellOverlayed then glow = IsSpellOverlayed(id) and true or false end
  end)
  SetProc(h, glow)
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
  SetProc(h, false)
end

-- An action slot of the game's pageable bars: everything from the action API.
local function ShowSlot(h, slot)
  local occupied = (HasAction or GetActionInfo)(slot)
  if not occupied or occupied == 0 then
    ClearHex(h)
    return
  end
  local texture = GetActionTexture(slot)
  if not texture then
    ClearHex(h)
    return
  end
  h.icon:SetTexture(texture)
  h.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  h.icon:Show()
  h.count:SetText("")
  pcall(function() h.count:SetText(GetActionDisplayCount(slot) or "") end)
  UpdateCooldown(h, slot)
  UpdateUsable(h, slot)
  UpdateProc(h, slot)
  return true
end

-- Anything else (targeting, possess and stance bars, special icons): copy what the game's button draws.
local function ShowCopy(h, btn, special, slot)
  h.count:SetText("")
  h.active:Hide()
  SetProc(h, false)
  local src = special or btn.icon or btn.Icon
  if not (src and src:IsShown() and (src:GetTexture() or (src.GetAtlas and src:GetAtlas()))) then
    ClearHex(h)
    return
  end
  CopyTexture(h.icon, src)
  h.icon:SetVertexColor(1, 1, 1)
  h.icon:SetDesaturated((src.IsDesaturated and src:IsDesaturated()) or btn:GetAlpha() < 0.9)
  h.icon:Show()
  if not special then
    local matchesOK, matches = pcall(function()
      local occupied = slot and (HasAction or GetActionInfo)(slot)
      local texture = occupied and occupied ~= 0 and GetActionTexture(slot)
      return texture and texture == src:GetTexture()
    end)
    if matchesOK and matches then
      UpdateUsable(h, slot)
    else
      local costOK, lacksPower = pcall(function()
        return LacksSpellPower(btn.spellID or (btn.GetAttribute and btn:GetAttribute("spell")))
      end)
      if costOK and lacksPower then
        h.icon:SetVertexColor(0.55, 0.55, 0.55)
        h.icon:SetDesaturated(true)
      end
    end
  end
  -- the cooldown, worked out as the game's button does it: by its spell (stance, possess and flyout buttons
  -- carry a spellID), else by its action slot; only failing both, read off the game's cooldown widget
  local spellID = btn.spellID
  if not spellID and slot then
    UpdateCooldown(h, slot)
    return
  end
  local ok = pcall(function()
    if spellID and C_Spell and C_Spell.GetSpellCooldown then
      ApplyCooldownInfo(h.cooldown, C_Spell.GetSpellCooldown(spellID),
        C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(spellID))
      return
    end
    local start, duration = btn.cooldown:GetCooldownTimes()
    if start and duration and duration > 0 then
      h.cooldown:SetCooldown(start / 1000, duration / 1000)
    else
      h.cooldown:Clear()
    end
  end)
  if not ok then h.cooldown:Clear() end
end

-- ---------- mouse clicks ----------
-- Each hex is a secure action button for the mouse only (no key is ever bound to it). It casts the action
-- slot the hex shows, if it shows one of the game's pageable slots; on everything else (the fixed LOOT / MENU
-- / BACK / JUMP buttons, targeting bars) a click does nothing. Attributes of a secure button cannot change in
-- combat, so a change during combat (L2 held, another page) is applied when combat ends.
local function SyncClick(h)
  if InCombatLockdown() or h.secureSlot == h.clickSlot then return end
  h.secureSlot = h.clickSlot
  if h.clickSlot then
    h:SetAttribute("type", "action")
    h:SetAttribute("action", h.clickSlot)
  else
    h:SetAttribute("type", "macro") -- empty macro: does nothing
    h:SetAttribute("action", nil)
  end
end

-- What hex h should show for the game's button btn on bar (layer = BarLayer). Full redraw.
local function UpdateHex(h)
  local btn, layer, bar = h.btn, h.layer, h.bar
  h.actionSlot = nil
  h.clickSlot = nil
  if not btn then
    ClearHex(h)
  else
    local special = btn.SpecialActionIcon
    special = special and special:IsShown() and special or nil
    local slot = ButtonSlot(btn)
    if layer == 1 and h.info.face then
      ShowCopy(h, btn, special)
    elseif type(layer) == "number" then
      -- Regular layers display only assigned actions. Their template can retain other textures.
      if not slot then
        ClearHex(h)
      elseif ShowSlot(h, slot) then
        h.actionSlot = slot
        if bar.supportsActionButtonPaging then h.clickSlot = slot end
      end
    elseif special then
      ShowCopy(h, btn, special)
    elseif bar.supportsActionButtonPaging and slot then
      if ShowSlot(h, slot) then h.actionSlot, h.clickSlot = slot, slot end
    else
      ShowCopy(h, btn, nil, slot)
    end
  end
  SyncClick(h)
end

local minis = {}     -- the LB+LT / RB+RT hexes, see below

local function UpdateAll()
  for _, h in ipairs(hexes) do UpdateHex(h) end
  if ns.UpdatePetPanel then ns.UpdatePetPanel() end
end
ns.UpdateAllButtons = UpdateAll

-- Border colors for the game's current layer.
local function SetLayerVisual(layer)
  local c = ns.LAYER_COLORS[layer] or ns.LAYER_COLORS.other
  for _, h in ipairs(hexes) do
    h.border:SetVertexColor(c[1], c[2], c[3])
    h.glow:SetVertexColor(c[1], c[2], c[3])
  end
  if ns.SetMapColor then ns.SetMapColor(c) end
end

-- ---------- building ----------

local function CreateHex(name, info, size, parent, plain)
  local h = CreateFrame("Button", name, parent, (not plain) and "SecureActionButtonTemplate" or nil)
  h.info, h.size = info, size
  h:SetSize(size, size)
  -- mouse only: act on the release, like a normal mouse click (see SyncClick)
  h:RegisterForClicks("AnyUp")
  h:SetAttribute("useOnKeyDown", false)
  h:SetAttribute("type", "macro")
  h:SetAttribute("macrotext", "")
  h:SetAttribute("checkselfcast", true)
  h:SetAttribute("checkfocuscast", true)
  h:SetScript("PostClick", function(self) self.flash:Stop(); self.flash:Play() end)
  h:SetScript("OnEnter", function(self)
    self.hover:Show()
    if self.clickSlot and not GameTooltip:IsForbidden() then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetAction(self.clickSlot)
      GameTooltip:Show()
    end
  end)
  h:SetScript("OnLeave", function(self)
    self.hover:Hide()
    if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
  end)

  h.bg = ns.Tex(h, "BACKGROUND", "hex", size, size, 0.05, 0.06, 0.09, 0.88)
  h.proc = ns.Tex(h, "BACKGROUND", "hex_glow", size * 1.6, size * 1.6, 1, 0.82, 0.25, 1, "ADD")
  h.proc:SetDrawLayer("BACKGROUND", -2)
  h.proc:Hide()
  h.procAnim = ns.AddPulse(h.proc)
  h.glow = ns.Tex(h, "BACKGROUND", "hex_glow", size * 1.6, size * 1.6, 1, 1, 1, 0, "ADD")
  h.glow:SetDrawLayer("BACKGROUND", -1)
  h.flash = ns.AddFlash(h.glow)

  h.icon = h:CreateTexture(nil, "ARTWORK")
  h.icon:SetSize(size - 5, size - 5)
  h.icon:SetPoint("CENTER")
  h.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  ns.Mask(h, "hex", h.icon)
  h.icon:Hide()

  h.cooldown = CreateFrame("Cooldown", "$parentCooldown", h, "CooldownFrameTemplate")
  h.cooldown:SetAllPoints(h.icon)
  h.cooldown:SetDrawSwipe(true)
  h.cooldown:SetSwipeTexture(ns.MEDIA .. "hex")
  h.cooldown:SetSwipeColor(0, 0, 0, 0.72)
  h.cooldown:SetDrawEdge(false)
  h.cooldown:SetDrawBling(false)

  local over = CreateFrame("Frame", nil, h)
  h.over = over
  over:SetAllPoints()
  over:SetFrameLevel(h.cooldown:GetFrameLevel() + 2)
  h.sheen = ns.Tex(over, "ARTWORK", "hex_sheen", size, size, 1, 1, 1, 0.16)
  h.inner = ns.Tex(over, "ARTWORK", "hex_inner", size, size, 1, 1, 1, 0.12)
  h.active = ns.Tex(over, "ARTWORK", ns.HexBorder(size - 6), size - 6, size - 6, 1, 1, 1, 0.9, "ADD")
  h.active:Hide()
  h.pushed = ns.Tex(over, "ARTWORK", "hex", size, size, 1, 1, 1, 0.14, "ADD")
  h.pushed:Hide()
  h.hover = ns.Tex(over, "ARTWORK", "hex", size, size, 1, 1, 1, 0.08, "ADD")
  h.hover:Hide()
  h.border = ns.Tex(over, "OVERLAY", ns.HexBorder(size), size, size, 1, 0.77, 0.3)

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
  UpdateAll()
end

-- ---------- the LB + LT / RB + RT class buttons ----------
-- The game's two class buttons (pet commands and pet spells for a pet class, a spell flyout for a few others)
-- as two small hexes near the honeycomb. Each is placed on its own: drag it while the HUD is unlocked; the
-- spots are kept per layout (each of the six layouts has room elsewhere). Display only: the game keeps them.

local CLASS_DEFS = {
  { id = "lblt", key = "LeftClassAction", label = "LB + LT", x = -262 },
  { id = "rbrt", key = "RightClassAction", label = "RB + RT", x = 262 },
}
local LAYERS_BASE_Y = L.clusterY + 82 -- their holder's base, above the honeycomb (it moves with the unit placement)
local layersFrame
local PlaceElement, PlaceElements -- below
local classHexes = {}
local layersShown, layersUnlocked

local function LayoutKey() return ns.LayoutKey() end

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

local function PlaceLayers()
  if not layersFrame or InCombatLockdown() then return end
  ns.MoveAnchor(layersFrame.anchor, 0, LAYERS_BASE_Y)
  if PlaceElements then PlaceElements() end
end

-- like SetVisible: only alpha in combat, mouse switched after it
local function SetLayersVisible(shown)
  layersFrame:SetAlpha(shown and 1 or 0)
  if InCombatLockdown() then return end
  for _, h in ipairs(minis) do h:EnableMouse(shown) end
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
    local alpha = layersUnlocked and 1 or 0
    if btn and btn:IsShown() then
      local special = btn.SpecialActionIcon
      ShowCopy(h, btn, special and special:IsShown() and special or nil)
      alpha = 1
    else
      ClearHex(h)
    end
    if h:GetAlpha() ~= alpha then
      h:SetAlpha(alpha)
      if not InCombatLockdown() then h:EnableMouse(alpha == 1) end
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
  if type(ns.db.classSpots) ~= "table" then ns.db.classSpots = {} end
  local key = LayoutKey()
  if type(ns.db.classSpots[key]) ~= "table" then ns.db.classSpots[key] = {} end
  return ns.db.classSpots[key]
end

local function ElementPos(e)
  local p = Spots()[e.id]
  if type(p) == "table" and p.x and p.y then return p.x, p.y end
  local preset = ELEMENT_DEFAULTS[LayoutKey()]
  preset = preset and preset[e.id]
  if preset then return preset[1], preset[2] - (LAYERS_BASE_Y + (ns.ButtonLift() or 0)) end
  return e.x, e.y
end

PlaceElement = function(e)
  local x, y = ElementPos(e)
  e.frame:ClearAllPoints()
  e.frame:SetPoint("CENTER", layersFrame, "CENTER", x, y)
end

PlaceElements = function()
  for _, e in ipairs(elements) do PlaceElement(e) end
end

local function CreateElementHandle(e)
  local handle = CreateFrame("Frame", nil, root, "BackdropTemplate")
  handle:SetFrameLevel(root:GetFrameLevel() + 70)
  handle:SetPoint("TOPLEFT", e.frame, "TOPLEFT", -3, 3)
  handle:SetPoint("BOTTOMRIGHT", e.frame, "BOTTOMRIGHT", 3, -3)
  handle:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  handle:SetBackdropColor(0.35, 0.7, 1, 0.12)
  handle:SetBackdropBorderColor(0.35, 0.7, 1, 0.9)
  handle:EnableMouse(true)
  handle:Hide()
  local text = Label(handle, e.name)
  text:SetPoint("TOP", handle, "BOTTOM", 0, -2)
  local drag
  handle:SetScript("OnMouseDown", function()
    if InCombatLockdown() then return end
    local mx, my = GetCursorPosition()
    local x, y = ElementPos(e)
    drag = { mx = mx, my = my, x = x, y = y }
  end)
  handle:SetScript("OnUpdate", function()
    if not drag then return end
    if InCombatLockdown() then drag = nil return end
    local scale = layersFrame:GetEffectiveScale()
    local mx, my = GetCursorPosition()
    Spots()[e.id] = {
      x = math.floor(drag.x + (mx - drag.mx) / scale + 0.5),
      y = math.floor(drag.y + (my - drag.my) / scale + 0.5),
    }
    PlaceElement(e)
  end)
  handle:SetScript("OnMouseUp", function() drag = nil end)
  e.handle = handle
end

local function AddElement(id, name, frame, x, y)
  local e = { id = id, name = name, frame = frame, x = x, y = y }
  elements[#elements + 1] = e
  frame.element = e
  CreateElementHandle(e)
  PlaceElement(e)
  return e
end

function ns.SetLayersUnlocked(unlocked)
  layersUnlocked = unlocked
  for _, e in ipairs(elements) do e.handle:SetShown(unlocked) end
  -- shown while you place them, even without the game's bar or a class button
  for _, h in ipairs(classHexes) do if unlocked then h:SetAlpha(1) end end
end

-- back to the default spots for the current layout
function ns.ResetLayersPos()
  if type(ns.db.classSpots) == "table" then ns.db.classSpots[LayoutKey()] = nil end
  PlaceLayers()
end

local function CreateLayers()
  layersFrame = CreateFrame("Frame", "HexHUDClassButtons", cluster)
  layersFrame:SetSize(560, 64)
  layersFrame:SetAlpha(0)
  layersFrame.anchor = ns.AnchorForUnitPlacement(layersFrame, 0, LAYERS_BASE_Y, { actionButton = true })
  for i, def in ipairs(CLASS_DEFS) do
    local h = CreateHex("HexHUDClassButton" .. i, { noBadge = true }, 30, layersFrame, true)
    h.classKey = def.key
    -- its name under it, small and close (as the game's button prompts): it needs no room of its own
    h.label = Label(h, def.label)
    h.label:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
    h.label:SetPoint("TOP", h, "BOTTOM", 0, 3)
    h:SetAlpha(0)
    AddElement(def.id, def.label, h, def.x, -6)
    classHexes[i] = h
    minis[#minis + 1] = h
  end
  ns.OnUnitPlacement(PlaceLayers)
  ns.On("PLAYER_REGEN_ENABLED", PlaceLayers)
  ns.SetLayersUnlocked(not ns.db.locked)
end

-- ---------- pet panels on LB + LT and RB + RT (experimental, off by default: /hexhud petpanel on) ----------
-- For a pet class the game opens two wheels: LB + LT the pet commands (GamepadPetActionFlyout), RB + RT the
-- pet's spells (GamepadPetSpellFlyout). Both are protected frames. With this on, HexHUD wraps their OnShow /
-- OnHide with Blizzard's secure handlers (they also run in combat): while a wheel is open it is made
-- invisible, and the D-pad and X / Y / B / A are bound (priority override bindings) to eight HexHUD buttons
-- shown where the main hexes are. One press = one action: the game closes the wheel on any button, and the
-- bindings go with it. This is the one place HexHUD binds keys; the wheels and their buttons are never
-- touched from normal (insecure) code, only read.
--   LB + LT: eight action slots of HexHUD's own (db.petSlot .. +7, bar 8 by default). Fill them with
--            /hexhud petmacros (pet command macros) or /hexhud petedit and drag spells / macros on.
--   RB + RT: filled by itself with the spells on the game's pet bar (a new pet in combat: after combat).

local PET_KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" } -- SLOTS order
local PANEL_DEFS = {
  { flyout = "GamepadPetActionFlyout", prefix = "HexHUDPetButton", label = "PET  ·  LB + LT",
    color = { 0.45, 1.00, 0.70 }, mode = "slots" },
  { flyout = "GamepadPetSpellFlyout", prefix = "HexHUDPetSpellButton", label = "PET  ·  RB + RT",
    color = { 1.00, 0.62, 0.30 }, mode = "pet" },
}
local panels = {}
local petShown, petEdit = false, false
local openPanel

local function PetSlot(i) return (tonumber(ns.db.petSlot) or 169) + i - 1 end

-- the spells on the game's pet bar (not the commands), in its order
local function PetSpells()
  local list = {}
  for i = 1, NUM_PET_ACTION_SLOTS or 10 do
    local ok, name, _, isToken = pcall(GetPetActionInfo, i)
    if ok and name and not isToken then list[#list + 1] = i end
  end
  return list
end

local function ShowPetAction(h, index)
  local ok, name, texture, isToken, isActive = pcall(GetPetActionInfo, index)
  if not (ok and name and texture) then
    ClearHex(h)
    return
  end
  h.icon:SetTexture(isToken and _G[texture] or texture)
  h.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  h.icon:Show()
  h.count:SetText("")
  SetProc(h, false)
  h.active:SetShown(isActive and true or false)
  local cdOK = pcall(function()
    local start, duration = GetPetActionCooldown(index)
    if start and duration and duration > 0 then h.cooldown:SetCooldown(start, duration) else h.cooldown:Clear() end
  end)
  if not cdOK then h.cooldown:Clear() end
  local usable = true
  pcall(function() if GetPetActionSlotUsable then usable = GetPetActionSlotUsable(index) and true or false end end)
  local shade = usable and 1 or 0.55
  h.icon:SetVertexColor(shade, shade, shade)
  h.icon:SetDesaturated(not usable)
end

local function UpdatePanel(p)
  if p.def.mode == "slots" then
    for i, h in ipairs(p.hexes) do
      local slot = PetSlot(i)
      if ShowSlot(h, slot) then h.actionSlot = slot else h.actionSlot = nil end
      h.clickSlot = slot
      SyncClick(h)
    end
    return
  end
  local spells = PetSpells()
  for i, h in ipairs(p.hexes) do
    local index = spells[i]
    if index then ShowPetAction(h, index) else ClearHex(h) end
    h.petIndex = index
    -- secure attributes: out of combat only (a pet summoned in combat is set up when it ends)
    if not InCombatLockdown() and h.securePet ~= (index or false) then
      h.securePet = index or false
      if index then
        h:SetAttribute("type", "pet")
        h:SetAttribute("action", index)
      else
        h:SetAttribute("type", "macro")
        h:SetAttribute("action", nil)
      end
    end
  end
end

local function UpdatePet()
  for _, p in ipairs(panels) do UpdatePanel(p) end
end
ns.UpdatePetPanel = UpdatePet

local function SetPanelVisible(p, on)
  p.frame:SetAlpha(on and 1 or 0)
  if InCombatLockdown() then return end
  for _, h in ipairs(p.hexes) do h:EnableMouse(on and petEdit and p.def.mode == "slots" or false) end
end

-- the secure part: a header per wheel + wraps, set up once out of combat
local function SetupHeader(p, index)
  if p.header or InCombatLockdown() then return end
  local fly = _G[p.def.flyout]
  if not (fly and SecureHandlerWrapScript) then return end
  local header = CreateFrame("Frame", "HexHUDPetHeader" .. index, UIParent, "SecureHandlerBaseTemplate")
  local n = 0
  local function AddKey(key, i)
    n = n + 1
    header:SetAttribute("key" .. n, key)
    header:SetAttribute("btn" .. n, p.def.prefix .. i)
  end
  for i, key in ipairs(PET_KEYS) do
    AddKey(key, i)
    -- the game may send the key with its shoulder prefix while a shoulder is still held
    for _, mod in ipairs({ _G.GAMEPAD_MOD_LEFT, _G.GAMEPAD_MOD_RIGHT }) do
      if type(mod) == "string" and mod ~= "" then AddKey(mod .. "-" .. key, i) end
    end
  end
  header:SetAttribute("nkeys", n)
  header:SetAttribute("enabled", ns.db.petPanel and true or false)
  SecureHandlerWrapScript(fly, "OnShow", header, [[
    if not owner:GetAttribute("enabled") then return end
    self:SetAlpha(0)
    owner:SetAttribute("held", false)
    for i = 1, owner:GetAttribute("nkeys") do
      owner:SetBindingClick(true, owner:GetAttribute("key" .. i), owner:GetAttribute("btn" .. i))
    end
    owner:SetAttribute("open", true)
  ]])
  SecureHandlerWrapScript(fly, "OnHide", header, [[
    self:SetAlpha(1)
    owner:SetAttribute("open", false)
    if not owner:GetAttribute("held") then owner:ClearBindings() end
  ]])
  for _, h in ipairs(p.hexes) do
    -- a key still held when the wheel closes: drop the bindings on its release, so the release reaches us
    -- (the post-body only runs when the pre-body returns a message: its second value)
    SecureHandlerWrapScript(h, "OnClick", header,
      [[ owner:SetAttribute("held", down and true or false) return nil, "held" ]],
      [[ if not down and not owner:GetAttribute("open") then owner:ClearBindings() end ]])
  end
  p.header = header
end

function ns.ApplyPetPanel()
  if InCombatLockdown() then return end
  for i, p in ipairs(panels) do
    if ns.db.petPanel then SetupHeader(p, i) end -- no wraps on the game's wheels until it is turned on
    if p.header then
      p.header:SetAttribute("enabled", ns.db.petPanel and true or false)
      if not ns.db.petPanel then ClearOverrideBindings(p.header) end
    end
  end
  UpdatePet()
end

function ns.SetPetEdit(on)
  if InCombatLockdown() then return false end
  petEdit = on and true or false
  ns.petEditOn = petEdit
  UpdatePet()
  return true
end

-- pet command macros (per character) on the empty LB + LT slots
local PET_MACROS = {
  { "HexPet Stay", "/petstay", "PET_WAIT_TEXTURE" },        -- D-pad left
  { "HexPet Attack", "/petattack", "PET_ATTACK_TEXTURE" },  -- D-pad up
  { "HexPet Move", "/petmoveto", "PET_MOVE_TO_TEXTURE" },   -- D-pad right
  { "HexPet Follow", "/petfollow", "PET_FOLLOW_TEXTURE" },  -- D-pad down
  { "HexPet Passive", "/petpassive", "PET_PASSIVE_TEXTURE" },   -- X
  { "HexPet Defend", "/petdefensive", "PET_DEFENSIVE_TEXTURE" }, -- Y
  { "HexPet Assist", "/petassist", "PET_ASSIST_TEXTURE" },  -- B
}                                                           -- A: free for a spell of your own

function ns.CreatePetMacros()
  if InCombatLockdown() then return ns.Print("not in combat.") end
  local made, placed = 0, 0
  for i, m in ipairs(PET_MACROS) do
    local name, body = m[1], m[2]
    if (GetMacroIndexByName(name) or 0) == 0 then
      local icon = _G[m[3]]
      icon = type(icon) == "string" and icon:gsub("^[Ii]nterface\\[Ii]cons\\", "") or 134400
      local ok = pcall(CreateMacro, name, icon, body, true)
      if ok and (GetMacroIndexByName(name) or 0) ~= 0 then made = made + 1 end
    end
    local slot = PetSlot(i)
    if (GetMacroIndexByName(name) or 0) ~= 0 and not HasAction(slot) then
      PickupMacro(name)
      api("PlaceAction")(slot)
      ClearCursor()
      placed = placed + 1
    end
  end
  UpdatePet()
  ns.Print(made .. " macros made, " .. placed .. " put on the LB + LT pet panel (slots " .. PetSlot(1) .. "-" .. PetSlot(8) .. ").")
end

local function CreatePetPanel()
  for pi, def in ipairs(PANEL_DEFS) do
    local p = { def = def, hexes = {} }
    p.frame = CreateFrame("Frame", nil, cluster)
    p.frame:SetAllPoints()
    p.frame:SetAlpha(0)
    local c = def.color
    for i, info in ipairs(SLOTS) do
      local h = CreateHex(def.prefix .. i, info, L.btnR * 2, p.frame)
      local x, y = ns.ClusterPos(info.side, info.pos)
      ns.AnchorForUnitPlacement(h, x, y, { actionButton = true })
      -- bindings press it: act on the key as the game's buttons do (ActionButtonUseKeyDown)
      h:RegisterForClicks("AnyDown", "AnyUp")
      h:SetAttribute("useOnKeyDown", nil)
      h:EnableMouse(false)
      h.border:SetVertexColor(c[1], c[2], c[3])
      h.glow:SetVertexColor(c[1], c[2], c[3])
      if def.mode == "slots" then
        -- filling it in edit mode: drop a spell / macro on it, drag one off it
        h:RegisterForDrag("LeftButton")
        h:SetScript("OnReceiveDrag", function(self)
          if InCombatLockdown() or not petEdit then return end
          api("PlaceAction")(self.clickSlot)
          UpdatePet()
        end)
        h:SetScript("OnDragStart", function(self)
          if InCombatLockdown() or not petEdit then return end
          api("PickupAction")(self.clickSlot)
          UpdatePet()
        end)
      else
        h:HookScript("OnEnter", function(self)
          if self.petIndex and not GameTooltip:IsForbidden() then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetPetAction(self.petIndex)
            GameTooltip:Show()
          end
        end)
      end
      p.hexes[i] = h
    end
    local label = p.frame:CreateFontString(nil, "OVERLAY")
    label:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    label:SetPoint("BOTTOM", p.hexes[2], "TOP", 0, 4)
    label:SetText(def.label)
    label:SetTextColor(c[1], c[2], c[3])
    panels[pi] = p
  end
  ns.ApplyPetPanel()
  ns.On("PLAYER_REGEN_ENABLED", ns.ApplyPetPanel)
  ns.On("UNIT_PET", function(_, unit) if unit == "player" then UpdatePet() end end)
  for _, e in ipairs({ "PET_BAR_UPDATE", "PET_BAR_UPDATE_COOLDOWN", "PET_BAR_UPDATE_USABLE" }) do
    ns.On(e, UpdatePet)
  end
end

-- every frame from Follow: show a pet panel instead of the main hexes while its wheel is open
local lastPetOpen = 0
local function FollowPet(shown)
  local want
  if petEdit then
    want = panels[1]
  elseif ns.db.petPanel and shown then
    for _, p in ipairs(panels) do
      local fly = _G[p.def.flyout]
      if fly and fly:IsShown() then want = p break end
    end
  end
  if want then lastPetOpen = GetTime() end
  if want ~= openPanel then
    if openPanel then SetPanelVisible(openPanel, false) end
    openPanel = want
    petShown = want and true or false
    if want then
      UpdatePanel(want)
      SetPanelVisible(want, true)
    end
    vis:SetAlpha((shown and not petShown) and 1 or 0)
  end
  -- safety: bindings left behind (a release that never came) are cleared a moment later out of combat
  if not InCombatLockdown() and GetTime() - lastPetOpen > 3 then
    for _, p in ipairs(panels) do
      if p.header and p.header:GetAttribute("held") then
        p.header:SetAttribute("held", false)
        ClearOverrideBindings(p.header)
      end
    end
  end
  if openPanel then
    for i, h in ipairs(openPanel.hexes) do
      local down = openPanel.header and IsKeyDown(PET_KEYS[i]) or false
      if down ~= h.down then
        h.down = down
        h.pushed:SetShown(down)
        if down then h.flash:Stop(); h.flash:Play() end
      end
    end
  end
end

-- ---------- following the game (main honeycomb) ----------

local lastBar, lastLayer, lastShown
local wait = 0

-- The honeycomb is shown while the game's gamepad bar is (not in vehicles, not without the gamepad UI).
-- The hexes are secure buttons, so their container cannot be shown or hidden in combat: it only changes its
-- alpha, and the hexes stop taking mouse clicks while hidden (that part out of combat).
local function SetVisible(shown)
  vis:SetAlpha((shown and not petShown) and 1 or 0)
  if InCombatLockdown() then return end
  for _, h in ipairs(hexes) do h:EnableMouse(shown) end
end

local function Follow(elapsed)
  local pu, main = PageUnit()
  local shown = main and main:IsShown() and pu and pu.activeBar and true or false
  if shown ~= lastShown then
    lastShown = shown
    SetVisible(shown)
  end
  -- the class buttons: with the game's bar, or while you place them (HUD unlocked)
  local layersOn = shown or layersUnlocked or false
  if layersOn ~= layersShown then
    layersShown = layersOn
    SetLayersVisible(layersOn)
  end
  FollowPet(shown)
  if not shown then return end

  local bar = pu.activeBar
  -- every frame: flash a hex when the game presses its button (short taps are only a few frames long)
  for _, h in ipairs(hexes) do
    local btn = GameButton(bar, h.info)
    local down = btn and btn.GetButtonState and btn:GetButtonState() == "PUSHED" or false
    if down ~= h.down then
      h.down = down
      h.pushed:SetShown(down)
      if down then h.flash:Stop(); h.flash:Play() end
    end
  end

  -- 20 times a second: did the bar, a slot or a special icon change?
  wait = wait - elapsed
  if wait > 0 then return end
  wait = 0.05

  local layer = BarLayer(bar, pu)
  if layersShown then UpdateLayers(pu) end
  if bar ~= lastBar or layer ~= lastLayer then
    lastBar, lastLayer = bar, layer
    SetLayerVisual(layer)
  end
  for _, h in ipairs(hexes) do
    local btn = GameButton(bar, h.info)
    local special = btn and btn.SpecialActionIcon
    local slot = btn and ButtonSlot(btn)
    local key = (special and special:IsShown()) and "special" or slot
    if btn ~= h.btn or key ~= h.key or bar ~= h.bar then
      h.btn, h.bar, h.layer, h.key = btn, bar, layer, key
      UpdateHex(h)
    elseif (layer == 1 and h.info.face) or key == "special" or not slot or not bar.supportsActionButtonPaging then
      UpdateHex(h) -- copied icons change without events (interact target, party portraits, ...)
    end
  end

  -- the game's page (LB + D-pad), shown when it is not page 1 or while the game's page tracker is open
  local tracker = pu.PageTracker
  local page = tracker and tracker.currentPage
  if page and (page ~= 1 or tracker:IsShown()) then
    pageLabel:SetText("PAGE " .. page)
  else
    pageLabel:SetText("")
  end
end

function ns.InitButtons()
  -- cluster: fades as "Action buttons"; vis (inside it): shown / hidden with the game's gamepad bar
  cluster = CreateFrame("Frame", "HexHUDCluster", root)
  cluster:SetAllPoints()
  vis = CreateFrame("Frame", nil, cluster)
  vis:SetAllPoints()
  vis:SetAlpha(0)
  for i, info in ipairs(SLOTS) do
    local h = CreateHex("HexHUDButton" .. i, info, L.btnR * 2, vis)
    local x, y = ns.ClusterPos(info.side, info.pos)
    ns.AnchorForUnitPlacement(h, x, y, { actionButton = true })
    hexes[i] = h
  end
  CreateLayers()
  CreatePetPanel()
  -- the game's page number, inside the minimap under the clock (below the map is the consumables strip);
  -- on a frame above the minimap so the map does not cover it
  local pageFrame = CreateFrame("Frame", nil, vis)
  pageFrame:SetAllPoints()
  pageFrame:SetFrameLevel(root:GetFrameLevel() + 40)
  pageLabel = pageFrame:CreateFontString(nil, "OVERLAY")
  pageLabel:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
  pageLabel:SetPoint("CENTER", _G.HexHUDMap or root, "CENTER", 0, L.mapR * math.sqrt(3) / 2 - 24)
  pageLabel:SetTextColor(1, 0.95, 0.82)
  ns.ApplyButtons()
  SetLayerVisual(1)

  -- Fail safe: if following the game's bar ever errors (a client update changed its frames), stop, give the
  -- game's own gamepad bar its visibility back and say so, instead of leaving you without visible buttons.
  local follower = CreateFrame("Frame")
  follower:SetScript("OnUpdate", function(self, elapsed)
    local ok, err = pcall(Follow, elapsed)
    if not ok then
      self:SetScript("OnUpdate", nil)
      ns.mirrorFailed = true
      lastShown = false
      SetVisible(false)
      layersShown = false
      SetLayersVisible(false)
      ns.ApplyHider()
      ns.Print("|cffff5555could not follow the game's gamepad bar|r, showing the game's own bar again. "
        .. "Error: " .. tostring(err) .. "  (/hexhud dump for a report)")
    end
  end)

  -- events: redraw everything once in the next frame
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
  -- after combat: apply what changed on the secure side meanwhile (clicked slots, mouse on / off)
  ns.On("PLAYER_REGEN_ENABLED", function()
    for _, h in ipairs(hexes) do SyncClick(h) end
    if lastShown ~= nil then SetVisible(lastShown) end
    if layersShown ~= nil then SetLayersVisible(layersShown) end
  end)
  -- a different controller (Xbox / PlayStation glyphs) or changed modifier bindings
  for _, e in ipairs({ "GAME_PAD_ACTIVE_CHANGED", "GAME_PAD_CONNECTED", "UPDATE_BINDINGS" }) do
    ns.On(e, function() ns.ApplyButtons() end)
  end

  -- range and usability change without an event
  C_Timer.NewTicker(0.2, function()
    for _, list in ipairs({ hexes, minis }) do
      for _, h in ipairs(list) do
        if h.actionSlot and h.icon:IsVisible() then
          UpdateUsable(h, h.actionSlot)
        end
      end
    end
  end)

  ns.FadeRegister("buttons", cluster)
end
