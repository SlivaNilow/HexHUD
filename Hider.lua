-- The game's frames HexHUD makes transparent (the XP bars, option "xpBar"; the Cooldown Manager, option
-- "hideCooldownTracker") or fades with its fade settings (Core.lua): the chat windows, their buttons and dock, the
-- quest list, the action bars (keyboard, pet, stance and GamepadMainActionBarFrame), BuffFrame and the Cooldown
-- Manager icons. What it does to them:
--   * SetAlpha, in and out of combat. The XP bars are kept at alpha 0: the game sets their alpha back now and then,
--     so it is checked every frame while they are hidden (that only reads GetAlpha() on a handful of frames; with
--     none hidden the OnUpdate is off, H11). The chat and the quest list
--     take the fade's alpha; the bars, BuffFrame and the icons keep their own alpha times the fade's. Core.lua's
--     fade puts it back when the game changes it.
--   * the hidden Cooldown Manager: its icons and its viewers (their own alpha is Edit Mode's opacity) at alpha 0
--     whatever the fade's conditions, except while its layout is edited. It stays on and shown, never Hide (owner's
--     decision): the outlines on the buttons read aura times from its shown viewers (ActionAuras.lua)
--   * EnableMouse (or SetMouseClickEnabled / SetMouseMotionEnabled) off on the transparent XP bars and on the hidden
--     Cooldown Manager's icons (no tooltips from invisible icons), only out of combat: a change asked for in combat
--     is made when it ends (H19). The mouse state is read first, to restore; read again when the game turns it back
--     on (each layout of a viewer gives its icons the tooltip setting anew).
--   * the chat background: vertex alpha of its textures (SetVertexColor), never the game's chat functions
--   * two post-hooks on each Cooldown Manager viewer (hooksecurefunc Layout, HookScript OnShow): they only
--     schedule a scan of its icons for the next frame; EventRegistry callbacks EditMode.Enter / Exit
--   * no SetParent, Hide, SetScript or UnregisterAllEvents, no fields written into the game's frames: they keep
--     working as before (events, Edit Mode, bindings), only drawn differently
-- With EllesmereUI its chat is faded through its own controller (Ellesmere.lua) and its quest tracker by alpha.
-- The hidden Cooldown Manager is the game's viewers and icons only, with EllesmereUICooldownManager too (it styles
-- the icons, so DesktopChrome.lua leaves their look alone); no frame of EllesmereUI is touched.
-- Turning an option off gives the frames their alpha and mouse back (only what HexHUD changed itself).

local _, ns = ...

local entries = {}   -- { name = global frame name, enabled = function() -> bool, mouse = function(frame) -> frames }
local active = {}    -- frames transparent right now
local touched = {}   -- frames HexHUD ever made transparent (to restore)
local mouseOff = {}  -- frame -> its mouse state before HexHUD turned it off (to restore)
local mousePending   -- a mouse change asked for in combat, made when it ends

-- name: global name of a game frame; enabled: function telling whether it should be transparent now;
-- mouse: optional function returning the frames that actually take the mouse (default: the frame itself).
function ns.HideRegister(name, enabled, mouse)
  entries[#entries + 1] = { name = name, enabled = enabled, mouse = mouse }
end

local function DB() return ns.db and ns.db.hide or {} end

-- The manager and its containers take no mouse: the bars inside do (each shows its tooltip), and so do the
-- tick buttons on some of them (XP: rested tick, artifact). The containers' Edit Mode selection is left alone.
local function StatusBarMouseFrames(manager)
  local frames = {}
  for _, container in ipairs(manager.barContainers or {}) do
    for _, bar in pairs(container.bars or {}) do
      frames[#frames + 1] = bar
      if bar.ExhaustionTick then frames[#frames + 1] = bar.ExhaustionTick end
      if bar.Tick then frames[#frames + 1] = bar.Tick end
    end
  end
  return frames
end

-- XP bars: the modern manager, and the older names in case this client still uses them (missing ones are skipped)
for _, name in ipairs({ "StatusTrackingBarManager", "MainMenuExpBar", "MainMenuBarMaxLevelBar", "ReputationWatchBar" }) do
  ns.HideRegister(name, function() return DB().xpBar end, name == "StatusTrackingBarManager" and StatusBarMouseFrames or nil)
end

local function Forbidden(f) return f.IsForbidden and f:IsForbidden() end

local function ReadMouse(f)
  return { enabled = f:IsMouseEnabled(), click = f.IsMouseClickEnabled and f:IsMouseClickEnabled(),
    motion = f.IsMouseMotionEnabled and f:IsMouseMotionEnabled() }
end

local function WriteMouse(f, state)
  if state.click ~= nil and state.motion ~= nil and f.SetMouseClickEnabled and f.SetMouseMotionEnabled then
    f:SetMouseClickEnabled(state.click)
    f:SetMouseMotionEnabled(state.motion)
  else
    f:EnableMouse(state.enabled)
  end
end

-- A transparent frame must not take the mouse (the invisible XP bar showed its tooltip over an empty place).
-- Only out of combat: a change asked for in combat waits for its end and then follows the settings of that moment.
local function ApplyMouse(want)
  if InCombatLockdown() then
    mousePending = true
    return
  end
  mousePending = nil
  for f, state in pairs(mouseOff) do
    if not want[f] then
      mouseOff[f] = nil
      if not Forbidden(f) then WriteMouse(f, state) end
    end
  end
  for f in pairs(want) do
    if f.EnableMouse and f.IsMouseEnabled and not Forbidden(f) then
      local state = ReadMouse(f)
      -- also a frame HexHUD turned off before: if the game turned it on again, its new state is the one to restore
      if state.enabled or state.click or state.motion then
        mouseOff[f] = state
        f:EnableMouse(false)
      end
    end
  end
end

-- Option hideCooldownTracker: the Cooldown Manager made invisible to the eye and the mouse, kept on and shown.
local function TrackerHidden() return ns.db and ns.db.hideCooldownTracker or false end

local function EditingCooldowns()
  if ns.IsLayoutEditing() then return true end
  for _, name in ipairs(ns.COOLDOWN_VIEWERS) do
    local viewer = _G[name]
    if viewer and viewer.IsEditing and viewer:IsEditing() then return true end
  end
  return false
end

-- The hidden tracker's icons take no mouse (an invisible icon showed its tooltip), except while its layout is
-- edited, where it shows as always.
local function CooldownMouseFrames(mouse)
  if not TrackerHidden() or EditingCooldowns() then return end
  for _, name in ipairs(ns.COOLDOWN_VIEWERS) do
    local viewer = _G[name]
    local pool = viewer and not Forbidden(viewer) and viewer.itemFramePool
    if pool and pool.EnumerateActive then
      for item in pool:EnumerateActive() do mouse[item] = true end
    end
  end
end

-- Keeps the transparent frames at alpha 0 each frame (its OnUpdate below): shown only while there are any (H11).
local enforcer = CreateFrame("Frame")
enforcer:Hide()

-- Recomputes which frames are transparent; frames that no longer should be get their alpha and mouse back.
function ns.ApplyHider()
  wipe(active)
  local mouse = {}
  for _, e in ipairs(entries) do
    local f = _G[e.name]
    if type(f) == "table" and f.SetAlpha and not (f.IsForbidden and f:IsForbidden()) then
      if e.enabled() then
        active[#active + 1] = f
        touched[f] = true
        for _, m in ipairs(e.mouse and e.mouse(f) or { f }) do mouse[m] = true end
      elseif touched[f] then
        touched[f] = nil
        f:SetAlpha(1)
      end
    end
  end
  enforcer:SetShown(#active > 0)
  CooldownMouseFrames(mouse)
  ApplyMouse(mouse)
end

-- Every frame, and on events and timers below: through ns.Guard (Core.lua), an error stops it instead of repeating
-- (H29). Then the XP bars get their alpha back; the mouse stays as it is until /reload.
local HIDER_GUARD = "frame hiding"
local function ShowHiddenFrames()
  wipe(active)
  enforcer:Hide()
  for f in pairs(touched) do
    if not Forbidden(f) then f:SetAlpha(1) end
  end
end
local ApplyHiderHook = ns.Guard(HIDER_GUARD, ns.ApplyHider, ShowHiddenFrames)

enforcer:SetScript("OnUpdate", ns.Guard(HIDER_GUARD, function()
  for i = 1, #active do
    local f = active[i]
    local alpha = f:GetAlpha()
    -- a secret alpha cannot be compared (H29): 0 is set all the same
    if ns.AnySecret(alpha) or alpha > 0.001 then f:SetAlpha(0) end
  end
end))

-- ---------- chat and quest list: shown on conditions ----------
-- The game's chat windows and quest list fade with the "chat" and "quests" settings (Core.lua): hidden,
-- and shown while LB is held, the mouse is over them, you type (chat), or a person just wrote (chat).
-- Only their alpha changes; the game's own chat fading is left alone.
-- With EllesmereUI the chat and the quest list are EllesmereUI's: HexHUD draws nothing on them and only
-- shows / hides them (its chat through its own fade controller, Ellesmere.lua; its tracker frame by alpha).

local registered = {}
local function Register(key, frame)
  if type(frame) == "table" and frame.SetAlpha and not registered[frame]
    and not (frame.IsForbidden and frame:IsForbidden()) then
    registered[frame] = true
    ns.FadeRegister(key, frame)
    return true
  end
end

local CHAT_EXTRAS = { "GeneralDockManager", "ChatFrameMenuButton", "ChatFrameChannelButton", "QuickJoinToastButton",
  "ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton", "ChatAlertFrame" }
local QUEST_FRAMES = { "ObjectiveTrackerFrame", "QuestWatchFrame", "WatchFrame", "Questie_BaseFrame" }

local stockChat = {} -- the game's chat frames faded by HexHUD itself (no EllesmereUI chat)

local function RegisterChatAndQuests()
  if ns.AttachEllesmereChat() then
    if not ns.ellesmereChat then
      ns.ellesmereChat = true
      -- Frames taken before EllesmereUI's chat was ready: give them back to it, fully shown.
      for frame in pairs(stockChat) do
        ns.FadeUnregister("chat", frame)
        registered[frame] = nil
        frame:SetAlpha(1)
      end
      wipe(stockChat)
      ns.ApplyChatBg() -- puts back a chat background HexHUD cleared before
    end
  else
    local function Stock(frame)
      if Register("chat", frame) then stockChat[frame] = true end
    end
    for i = 1, NUM_CHAT_WINDOWS or 10 do
      Stock(_G["ChatFrame" .. i])
      Stock(_G["ChatFrame" .. i .. "ButtonFrame"])
    end
    -- The stock tabs follow their dock.
    for _, name in ipairs(CHAT_EXTRAS) do Stock(_G[name]) end
  end

  local tracker = _G.EUI_CustomQuestTracker
  for _, name in ipairs(QUEST_FRAMES) do
    local frame = _G[name]
    if tracker and name ~= "Questie_BaseFrame" then
      if frame and registered[frame] then
        ns.FadeUnregister("quests", frame)
        registered[frame] = nil
      end
    else
      Register("quests", frame)
    end
  end
  Register("quests", tracker)
end

-- a person wrote: show the chat for its delay
local PERSON_EVENTS = { "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_SAY", "CHAT_MSG_YELL" }

-- No background behind the chat windows. This must not go through the game's chat functions
-- (FCF_SetWindowAlpha): called from an addon they store a tainted value on the chat frame. Only the vertex
-- alpha of the textures changes, which the game's own chat fading leaves alone.
local function SetTexAlpha(tex, a)
  if type(tex) ~= "table" or not tex.SetVertexColor then return end
  local r, g, b = tex:GetVertexColor()
  tex:SetVertexColor(r or 1, g or 1, b or 1, a)
end

function ns.ApplyChatBg()
  -- EllesmereUI draws its own chat background: leave the chat alone
  local hide = ns.db.hideChatBg and not ns.ellesmereChat
  if not hide and not ns.chatBgChanged then return end -- only restore what we changed ourselves
  local a = hide and 0 or 1
  for i = 1, NUM_CHAT_WINDOWS or 10 do
    local name = "ChatFrame" .. i
    if _G[name] then
      for _, part in ipairs(CHAT_FRAME_TEXTURES or { "Background" }) do SetTexAlpha(_G[name .. part], a) end
      for _, part in ipairs({ "EditBoxLeft", "EditBoxMid", "EditBoxRight" }) do SetTexAlpha(_G[name .. part], a) end
    end
  end
  ns.chatBgChanged = hide or nil
end

local function InitChatAndQuests()
  RegisterChatAndQuests()
  -- the events and timers below go through ns.Guard (Core.lua): an error stops them instead of repeating
  local registerHook = ns.Guard("chat and quest fade", RegisterChatAndQuests)
  local chatBgHook = ns.Guard("chat background", ns.ApplyChatBg)
  C_Timer.After(0, registerHook)
  ns.On("PLAYER_ENTERING_WORLD", registerHook)
  ns.On("ADDON_LOADED", function(_, name)
    if name == "EllesmereUIChat" or name == "EllesmereUIQuestTracker" or name == "Blizzard_ObjectiveTracker" then
      C_Timer.After(0, registerHook)
    end
  end)
  C_Timer.After(5, registerHook)
  ns.FadeForce("chat", function()
    for i = 1, NUM_CHAT_WINDOWS or 10 do
      local box = _G["ChatFrame" .. i .. "EditBox"]
      local focused = box and box:HasFocus()
      if not (issecretvalue and issecretvalue(focused)) and focused then return true end
    end
    return false
  end)
  for _, e in ipairs(PERSON_EVENTS) do
    ns.On(e, function()
      local cfg = ns.db.fadeCfg.chat
      if cfg and cfg.messages then ns.FadePulse("chat") end
    end)
  end
  ns.ApplyChatBg()
  ns.On("PLAYER_ENTERING_WORLD", chatBgHook)
  C_Timer.After(3, chatBgHook)
end

local nativeFadeFrames = {}
-- only (optional): the frame takes the fade only while only() is true, and then also while the game hides it (the
-- hidden tracker's viewers: an icon the game shows between two fade ticks is not seen)
local function RegisterNativeFade(key, frame, hover, only)
  if not frame or nativeFadeFrames[frame] or (frame.IsForbidden and frame:IsForbidden()) then return end
  nativeFadeFrames[frame] = true
  local nativeAlpha, appliedAlpha
  ns.FadeRegister(key, frame, function(alpha)
    if frame.IsForbidden and frame:IsForbidden() then return end
    if only then
      if not only() then alpha = 1 end
    else
      -- a hidden frame gets its own alpha back. A secret visibility is not tested (H29): the frame keeps the fade,
      -- unseen while it is hidden, so a shown one does not jump to full alpha (H50)
      local visible = frame:IsVisible()
      if not ns.AnySecret(visible) and not visible then alpha = 1 end
    end
    if alpha == 1 and not appliedAlpha then return end

    local current = frame:GetAlpha()
    if issecretvalue and issecretvalue(current) then return end
    if current ~= appliedAlpha then nativeAlpha = current end
    local desired = nativeAlpha * alpha
    if math.abs(current - desired) > 0.002 then
      frame:SetAlpha(desired)
      current = frame:GetAlpha()
      -- a secret read-back cannot be kept to compare with later (H29): the alpha just set stands for it
      if ns.AnySecret(current) then current = desired end
    end
    -- Remember the alpha the frame actually stored, including any client rounding.
    appliedAlpha = alpha < 1 and current or nil
  end, hover)
end

local function RegisterActionBars()
  local _, bars = ns.DesktopBarOptions(1)
  for _, bar in ipairs(bars) do RegisterNativeFade("actionbars", _G[bar[5]]) end
  RegisterNativeFade("actionbars", _G.PetActionBar or _G.PetActionBarFrame)
  RegisterNativeFade("actionbars", _G.StanceBar or _G.StanceBarFrame or _G.ShapeshiftBarFrame)
  if not ns.isRetail then RegisterNativeFade("actionbars", _G.GamepadMainActionBarFrame) end
end

local function RegisterCooldownItems(viewer)
  local pool = viewer.itemFramePool
  if not (pool and pool.EnumerateActive) then return end
  -- Fade the items independently of Blizzard's viewer fade so the tracker keeps updating.
  for item in pool:EnumerateActive() do RegisterNativeFade("cooldowns", item, viewer) end
end

-- After each layout of a viewer: its new icons take the fade, and the hidden tracker's icons lose the mouse the
-- layout gave them back (the game's tooltip setting)
local function ScanViewer(viewer)
  RegisterCooldownItems(viewer)
  if TrackerHidden() then ns.ApplyHider() end
end

local cooldownHooks = {}
-- The hooks below only set a flag and a timer and cannot fail; the scan they schedule runs after each layout of a
-- viewer, so it goes through ns.Guard (Core.lua): an error there stops it instead of repeating.
local ScanCooldownItems = ns.Guard("cooldown icon fade", ScanViewer)
local function RegisterAuraDisplays()
  RegisterNativeFade("buffs", _G.BuffFrame)
  for _, name in ipairs(ns.COOLDOWN_VIEWERS) do
    local viewer = _G[name]
    if viewer and not (viewer.IsForbidden and viewer:IsForbidden()) then
      RegisterCooldownItems(viewer)
      -- the viewer itself only while the tracker is hidden: the fade's conditions stay on its icons alone
      RegisterNativeFade("cooldowns", viewer, viewer, TrackerHidden)
      if not cooldownHooks[viewer] then
        cooldownHooks[viewer] = true
        local pending
        local function Schedule()
          if pending then return end
          pending = true
          C_Timer.After(0, function()
            pending = nil
            ScanCooldownItems(viewer)
          end)
        end
        if viewer.Layout then hooksecurefunc(viewer, "Layout", Schedule) end
        viewer:HookScript("OnShow", Schedule)
      end
    end
  end
  if TrackerHidden() then ns.ApplyHider() end -- the icons' mouse (the viewers may load after login)
end

function ns.InitHider()
  ns.ApplyHider()
  -- some of these frames are created later (load-on-demand UI, connecting a controller)
  ns.On("PLAYER_ENTERING_WORLD", ApplyHiderHook)
  C_Timer.After(3, ApplyHiderHook)
  ns.On("PLAYER_REGEN_ENABLED", function()
    if mousePending then ApplyHiderHook() end
  end)
  InitChatAndQuests()
  ns.FadeForce("actionbars", ns.IsLayoutEditing)
  ns.FadeForce("buffs", ns.IsLayoutEditing)
  ns.FadeForce("cooldowns", EditingCooldowns)
  ns.FadeHide("cooldowns", TrackerHidden)
  -- the hidden tracker's icons get their mouse back in Edit Mode and lose it again after
  if EventRegistry and EventRegistry.RegisterCallback then
    local function OnEditModeChanged()
      C_Timer.After(0, function() if TrackerHidden() then ApplyHiderHook() end end)
    end
    EventRegistry:RegisterCallback("EditMode.Enter", OnEditModeChanged, enforcer)
    EventRegistry:RegisterCallback("EditMode.Exit", OnEditModeChanged, enforcer)
  end
  RegisterActionBars()
  RegisterAuraDisplays()
  -- later registrations through ns.Guard (Core.lua): they set the fade's alpha on the game's frames and hook them
  local actionBarsHook = ns.Guard("action bar fade", RegisterActionBars)
  local aurasHook = ns.Guard("buff and cooldown fade", RegisterAuraDisplays)
  ns.On("PLAYER_ENTERING_WORLD", actionBarsHook)
  ns.On("PLAYER_ENTERING_WORLD", aurasHook)
  ns.On("ADDON_LOADED", function(_, name)
    if name == "Blizzard_GamepadActionBars" or name == "Blizzard_ActionBar" then actionBarsHook() end
    if name == "Blizzard_CooldownViewer" then aurasHook() end
  end)
end
