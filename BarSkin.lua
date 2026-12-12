-- Hexagon look for the game's standard action bars, for when the Gamepad UI is off (keyboard and mouse).
-- Upright hexagons. Draws only: the icon gets a hexagon mask, the square art of the
-- button is made transparent and a hexagon border is laid over it. The buttons themselves (their actions,
-- bindings, positions) are the game's and are never touched. Skipped when EllesmereUI's action bars run
-- (they replace the game's bars). /hexhud barskin on|off, then /reload.

local _, ns = ...

local BAR_BUTTONS = {
  { "ActionButton", 12 }, { "MultiBarBottomLeftButton", 12 }, { "MultiBarBottomRightButton", 12 },
  { "MultiBarRightButton", 12 }, { "MultiBarLeftButton", 12 }, { "MultiBar5Button", 12 },
  { "MultiBar6Button", 12 }, { "MultiBar7Button", 12 }, { "PetActionButton", 10 }, { "StanceButton", 10 },
}
local GOLD = { 1, 0.77, 0.3 }
local HIDE = { "SlotArt", "SlotBackground", "Border", "FloatingBG", "NormalTexture" }
local skinned = {}

local function GamepadUI()
  local ok, on = pcall(InputUtil and InputUtil.IsGamepadUIEnabled) -- no closure: the ticker asks every 2 s
  return ok and on and true or false
end

local function HideRegion(r)
  if r and r.SetAlpha then r:SetAlpha(0) end
end

local function HexTexture(tex, alpha, blend)
  if not (tex and tex.SetTexture) then return end
  tex:SetTexture(ns.MEDIA .. "hexv")
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetVertexColor(1, 1, 1, alpha)
  if blend then tex:SetBlendMode(blend) end
end

local function SkinButton(b)
  if skinned[b] then return end
  local icon = b.icon or b.Icon
  if not icon then return end
  -- the game's values are read before anything is made on the button: a secret size or level (H29) leaves it as it
  -- is, and it is skinned on a later pass (H52)
  local height, level = b:GetHeight(), b:GetFrameLevel()
  if ns.AnySecret(height, level) then return end
  local size = math.floor((height or 0) + 0.5)
  if size < 10 then size = 36 end

  -- the game's square art: transparent (alpha only, the regions stay)
  for _, key in ipairs(HIDE) do HideRegion(b[key]) end
  HideRegion(b.GetNormalTexture and b:GetNormalTexture())
  if b.IconMask then pcall(icon.RemoveMaskTexture, icon, b.IconMask) end

  local bg = ns.Tex(b, "BACKGROUND", "hexv", size, size, 0.05, 0.06, 0.09, 0.9)
  bg:SetDrawLayer("BACKGROUND", -8)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  ns.Mask(b, "hexv", icon)

  local cd = b.cooldown or b.Cooldown
  if cd and cd.SetSwipeTexture then
    cd:SetSwipeTexture(ns.MEDIA .. "hexv")
    cd:SetSwipeColor(0, 0, 0, 0.72)
  end
  HexTexture(b.GetHighlightTexture and b:GetHighlightTexture(), 0.12, "ADD")
  HexTexture(b.GetPushedTexture and b:GetPushedTexture(), 0.2, "ADD")
  local checked = b.GetCheckedTexture and b:GetCheckedTexture()
  if checked then
    checked:SetTexture(ns.MEDIA .. (size < 34 and "hex_border_sv" or "hex_borderv"))
    checked:SetTexCoord(0, 1, 0, 1)
    checked:SetVertexColor(1, 1, 1, 0.9)
  end

  -- the border, above the cooldown swipe (on its own frame: no mouse)
  local over = CreateFrame("Frame", nil, b)
  over:SetAllPoints()
  over:SetFrameLevel(level + 3)
  over:EnableMouse(false)
  ns.Tex(over, "ARTWORK", "hex_sheenv", size, size, 1, 1, 1, 0.14)
  local border = ns.Tex(over, "OVERLAY", size < 34 and "hex_border_sv" or "hex_borderv", size, size, GOLD[1], GOLD[2], GOLD[3], 0.9)
  -- keybinding and count text stay readable above our border
  for _, key in ipairs({ "HotKey", "Count", "Name" }) do
    local fs = b[key]
    if fs and fs.SetDrawLayer then fs:SetParent(over) end
  end
  -- The game's square Border marks an equipped item: it stays transparent, and our border takes the colour
  -- the game gives it while it is shown (post-hooks only, the button's own update path is left alone). The
  -- game's alpha (0.5) is not taken: our thin border keeps its own 0.9 (owner's decision).
  local equipped = b.Border
  if equipped and equipped.Show and equipped.Hide and equipped.GetVertexColor then
    local function Equipped()
      local r, g, bl = equipped:GetVertexColor()
      border:SetVertexColor(r, g, bl, 0.9)
    end
    local function Normal() border:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.9) end
    hooksecurefunc(equipped, "Show", ns.Guard("action button border", Equipped))
    hooksecurefunc(equipped, "Hide", ns.Guard("action button border", Normal))
    if ns.ShownNotSecret(equipped) then Equipped() end
  end
  skinned[b] = true
end

-- Through ns.Guard (Core.lua, H29, H54): an error stops the look, with its reason in hookFailures, instead of being
-- swallowed and the half-made button made again over itself every 2 s. Nothing is given back: the look only draws
-- (HexHUD's own textures, the square art at alpha 0) and the buttons keep working; the ones done keep it.
local SkinAll = ns.Guard("action bar look", function()
  if InCombatLockdown() or GamepadUI() then return end
  for _, set in ipairs(BAR_BUTTONS) do
    for i = 1, set[2] do
      local b = _G[set[1] .. i]
      if b then SkinButton(b) end
    end
  end
end)

function ns.InitBarSkin()
  if not ns.db.skinBars then return end
  local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or _G.IsAddOnLoaded
  if loaded and loaded("EllesmereUIActionBars") then return end
  SkinAll()
  ns.On("PLAYER_ENTERING_WORLD", SkinAll)
  ns.On("PLAYER_REGEN_ENABLED", SkinAll)
  -- the interface style can be switched while playing: skin the bars once it is keyboard and mouse
  C_Timer.NewTicker(2, SkinAll)
end
