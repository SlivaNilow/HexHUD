-- Show / hide EllesmereUI's chat with HexHUD's "chat" fade settings (LB, hover, typing, messages).
-- It goes through EllesmereUI's own chat fade controller, so its separate panels, text and mouse state
-- stay together. HexHUD changes nothing else on the chat. Returns false (stock chat fading is used
-- instead) if EllesmereUI's chat is off or its internals changed in an update.
local _, ns = ...
local secret = _G.issecretvalue or function() return false end
local attached

local function CursorInPanel(frame, mx, my)
  local left, bottom, width, height = frame:GetRect()
  if secret(left) or secret(bottom) or secret(width) or secret(height)
    or not (left and bottom and width and height) then return false end
  local scale = frame:GetEffectiveScale()
  if secret(scale) then return false end
  mx, my = mx / scale, my / scale
  return mx >= left - 8 and mx <= left + width + 8
    and my >= bottom - 8 and my <= bottom + height + 8
end

function ns.AttachEllesmereChat()
  local ellesmere = _G.EllesmereUI
  local modules = ellesmere and ellesmere._ModuleNS
  local module = modules and modules.EllesmereUIChat
  if not (module and _G._ECHAT_RefreshAll) then return false end
  if module == attached then return true end
  local api, internals = module.ECHAT, module._internals
  if not (api and api.SetChatAlpha and api.SetIdleFadeAlpha and internals and internals.CFD) then return false end

  local hoverFrames, wasVisible = {}, {}
  -- Read from the fades' Hovered (Core.lua), whose error would stop every fade: a secret visibility of a panel is
  -- not tested (H29), the panel keeps the state of its last readable pass (H50).
  local function RememberPanels()
    local visible = {}
    local function Add(frame)
      if not frame then return end
      local shown = frame:IsVisible()
      if secret(shown) then shown = wasVisible[frame] else wasVisible[frame] = shown end
      if shown then visible[#visible + 1] = frame end
    end
    for i = 1, 20 do
      local cf = _G["ChatFrame" .. i]
      if cf then
        local data = internals.CFD(cf)
        if type(data) == "table" then
          Add(data.bg)
          if i == 1 then Add(data.sidebar) end
        end
      end
    end
    Add(module._chatTabStrip)
    if #visible > 0 then hoverFrames = visible end
  end

  local nextPanelRead = 0
  local function Hovered()
    local now = GetTime()
    if now >= nextPanelRead then
      nextPanelRead = now + 0.25
      RememberPanels()
    end
    local mx, my = GetCursorPosition()
    for _, frame in ipairs(hoverFrames) do
      if CursorInPanel(frame, mx, my) then return true end
    end
    -- ChatFrame1 still has a rect when EllesmereUI has fully hidden its panel.
    return #hoverFrames == 0 and _G.ChatFrame1 and CursorInPanel(_G.ChatFrame1, mx, my)
  end

  local applied, applying
  local function Apply(alpha)
    if applied == alpha then return end
    applied = alpha
    if alpha == 0 then RememberPanels() end
    applying = true
    if alpha == 0 or alpha == 1 then
      pcall(api.SetChatAlpha, alpha)
    else
      -- Its visibility API opens the whole chat stack at 1. Let its idle fade
      -- then animate to the partial opacity selected in HexHUD.
      pcall(api.SetChatAlpha, 1)
      pcall(api.SetIdleFadeAlpha, alpha)
    end
    applying = false
  end

  local function OnEllesmereFade()
    if not applying then applied = nil end
  end
  hooksecurefunc(api, "SetChatAlpha", OnEllesmereFade)
  hooksecurefunc(api, "SetIdleFadeAlpha", OnEllesmereFade)
  ns.SetFadeDriver("chat", Apply, Hovered)
  attached = module
  return true
end
